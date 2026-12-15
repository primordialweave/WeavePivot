#!/usr/bin/env python3
"""Verify WeavePivot native Xcode build baseline, unit tests, entitlements, and smoke suite.

Checks enforced:
  1. ADR-007 project build settings (Debug & Release, all 3 targets: macOS 26.0, Swift 6, exact Bundle IDs).
  2. Debug app build, 0 Swift compiler warnings, Mach-O minos 26.0, Info.plist Bundle ID.
  3. Strict codesign & entitlement verification for WeavePivot.app and sandboxed WeaveJSCWorker (BEFORE test build).
  4. N independent launches (default 3) of `WeavePivot --smoke` + idle CPU/RSS sampling + `--negative-control` exit-1 proof.
  5. Non-hosted XCTest suite (reuses AppDerivedData for default plan so all 14 SwiftPM modules compile only once;
     uses isolated TestDerivedData for coverage/tsan plans), 0 Swift compiler warnings, 0 failed/skipped tests.
  6. Privacy-sanitized evidence bundle saved under --evidence-dir.
"""
from pathlib import Path
import argparse
import hashlib
import json
import plistlib
import statistics
import subprocess
import sys
import uuid

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from wp_lib import (
    BUNDLE_IDENTIFIERS,
    HOST_ARCH,
    REQUIRED_DEPLOYMENT_TARGET,
    REQUIRED_SWIFT_LANGUAGE_MODE,
    ROOT,
)
from wp_lib.bundle_verify import (
    VerificationError,
    assert_no_swift_warnings,
    clean_derived_data,
    extract_swift_version_flags,
    read_macho_minos,
    run_streaming,
    sanitize_text,
    unregister_app_if_present,
    verify_debug_bundle,
)

TARGETS = set(BUNDLE_IDENTIFIERS)
TEST_PLANS = {
    "default": "WeavePivot",
    "coverage": "WeavePivot-Coverage",
    "tsan": "WeavePivot-TSan",
}
# Run these integrations in fresh XCTest processes to isolate native framework state.
ISOLATED_TEST_GROUPS = {
    "mp4": (
        "WeavePivotTests/TaskCaptureDeskTests/testQuickRecorderFinishingWhilePausedRetainsTheStaticTail",
        "WeavePivotTests/TaskCaptureDeskTests/testQuickRecorderPipelineResumeForcedFrameHostClockAnchorAndAudioValidation",
        "WeavePivotTests/TaskCaptureDeskTests/testQuickRecorderStaticMP4PauseResumeClearsDynamicOverlaysAndPreservesDuration",
    ),
    "gif": (
        "WeavePivotTests/TaskCaptureDeskTests/testQuickRecorderGIFFrameLimitCannotRetainAnOverlay",
        "WeavePivotTests/TaskCaptureDeskTests/testTrimmedRecordingUsesBothHistoriesAndCopiesOriginalGIFBytes",
    ),
    "gif-timing": (
        "WeavePivotTests/TaskCaptureDeskTests/testQuickRecorderPreservesSourceFrameTimingDespiteCallbackDelay",
    ),
    "gif-resume": (
        "WeavePivotTests/TaskCaptureDeskTests/testQuickRecorderLatePreResumeFrameCannotReplaceOverlayBackground",
    ),
    "gif-overlay": (
        "WeavePivotTests/TaskCaptureDeskTests/testQuickRecorderCancelStopsPendingOverlayRefresh",
        "WeavePivotTests/TaskCaptureDeskTests/testQuickRecorderStaticGIFRefreshesAndClearsInputOverlays",
    ),
    "transcode": (
        "WeavePivotTests/ToolboxDevAndMediaToolsTests/testMediaTranscodeSynthesizedVideoToMP4GIFAndM4AAudio",
    ),
    "vision": ("WeavePivotTests/ToolboxDocumentAndCodecTests/testQRBarcodeGenerationAndOfflineVisionDecodeRoundTrip",),
}
SOURCES = [
    "Package.swift",
    "WeavePivot.xctestplan",
    "WeavePivot-Coverage.xctestplan",
    "WeavePivot-TSan.xctestplan",
    "scripts/verify-app.py",
    "WeavePivot",
    "Tests",
    "WeavePivot.xcodeproj",
]


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence-dir", type=Path, default=ROOT / ".build/verify-app/evidence")
    parser.add_argument(
        "--derived-data",
        type=Path,
        default=None,
        help="Optional DerivedData path for Debug build & default-plan tests (default: .build/verify-app/AppDerivedData).",
    )
    parser.add_argument("--smoke-trials", type=int, default=3, help="Number of independent --smoke launches (default: 3).")
    parser.add_argument(
        "--test-plan",
        choices=tuple(TEST_PLANS.keys()),
        default="default",
        help="Xcode Test Plan to run: default (WeavePivot), coverage (WeavePivot-Coverage), or tsan (WeavePivot-TSan).",
    )
    parser.add_argument("--skip-tests", action="store_true", help="Skip xcodebuild test (e.g. when already executed in a prior CI step).")
    parser.add_argument("--isolate-media-tests", action="store_true", help="Run selected AVFoundation, ImageIO and Vision tests in fresh XCTest processes.")
    parser.add_argument("--allow-swift-warnings", action="store_true", help="Record Swift compiler warnings without failing the gate.")
    parser.add_argument("--incremental", action="store_true", help="Reuse existing AppDerivedData/TestDerivedData caches (skips clean full-warning audit).")
    args = parser.parse_args()
    if args.smoke_trials < 1:
        parser.error("--smoke-trials must be >= 1")
    return args


def parse_json_records(text: str) -> list[dict]:
    """Parse trailing/valid JSON object lines while tolerating system framework stderr lines."""
    records: list[dict] = []
    for line in reversed(text.splitlines()):
        stripped = line.strip()
        if not (stripped.startswith("{") and stripped.endswith("}")):
            continue
        try:
            obj = json.loads(stripped)
        except json.JSONDecodeError:
            continue
        if isinstance(obj, dict):
            records.append(obj)
    records.reverse()
    return records


def capture(argv: list[str]) -> str:
    return subprocess.check_output(argv, cwd=ROOT, text=True, stderr=subprocess.STDOUT).strip()


def build_settings(configuration: str) -> dict[str, dict[str, str | None]]:
    """Resolved per-target settings, read from the project instead of written here by hand."""
    result = subprocess.run(
        ["xcodebuild", "-project", "WeavePivot.xcodeproj", "-alltargets", "-configuration", configuration, "-showBuildSettings", "-json"],
        cwd=ROOT,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    if result.returncode:
        print(f"Could not read the {configuration} build settings.", flush=True)
        sys.exit(result.returncode)
    keys = ["MACOSX_DEPLOYMENT_TARGET", "SWIFT_VERSION", "PRODUCT_BUNDLE_IDENTIFIER", "CODE_SIGN_IDENTITY"]
    return {entry["target"]: {key: entry["buildSettings"].get(key) for key in keys} for entry in json.loads(result.stdout)}


def main() -> None:
    args = parse_args()
    evidence = args.evidence_dir.resolve()
    evidence.mkdir(parents=True, exist_ok=True)
    derived = (args.derived_data or (ROOT / ".build/verify-app/AppDerivedData")).resolve()
    use_shared_test_derived = args.test_plan == "default"
    test_derived = derived if use_shared_test_derived else (ROOT / ".build/verify-app/TestDerivedData").resolve()
    result_bundle = ROOT / ".build/verify-app" / ("Tests-" + uuid.uuid4().hex + ".xcresult")

    def run(name: str, argv: list[str]) -> str:
        print(f"{name}: started", flush=True)
        code, output = run_streaming(argv, log_path=evidence / name, sanitize=True)
        print(f"{name}: exit={code}", flush=True)
        if code:
            cleaned = sanitize_text(output)
            errors = [s for s in cleaned.splitlines() if ("error:" in s or '"status":"fail"' in s) and len(s) < 500]
            print("\n".join(errors) if errors else cleaned[-3000:], flush=True)
            raise subprocess.CalledProcessError(code, argv, output=output)
        return output

    def check_warnings(stage_name: str, log_text: str) -> list[str]:
        try:
            return assert_no_swift_warnings(stage_name, log_text, allow_warnings=args.allow_swift_warnings)
        except VerificationError as exc:
            print(str(exc), flush=True)
            sys.exit(1)

    hardware = json.loads(capture(["system_profiler", "SPHardwareDataType", "-json"]))["SPHardwareDataType"][0]
    environment = {
        "hardware": {k: hardware.get(k) for k in ["machine_name", "machine_model", "chip_type", "physical_memory", "number_processors"]},
        "os": capture(["sw_vers"]),
        "xcode": capture(["xcodebuild", "-version"]),
        "swift": capture(["swift", "--version"]),
        "baseSHA": capture(["git", "rev-parse", "HEAD"]),
        "uncommittedSourceChanges": bool(capture(["git", "status", "--porcelain", "--", *SOURCES])),
        "configuration": (
            "Debug local verification (app verified before test build; default test plan reuses AppDerivedData)"
            if use_shared_test_derived
            else "Debug local verification (AppDerivedData & TestDerivedData isolated)"
        ),
        "buildMode": (
            "incremental (full Swift warning & -swift-version audit skipped for unchanged files)"
            if args.incremental
            else "clean (DerivedData cleared before build/test)"
        ),
        "deploymentBaseline": "see adr-007-baseline.json, read from the project and the built binaries",
        "identity": "ad-hoc local development signing, no team; ADR-008 release packaging is handled by scripts/wp.py package",
        "services": "full native app bundle in isolated in-memory smoke mode (zero touches to user pasteboard or persistent disk store)",
        "testPlan": TEST_PLANS[args.test_plan],
        "xcresultLocalPath": str(result_bundle.relative_to(ROOT)),
    }
    (evidence / "environment.json").write_text(json.dumps(environment, indent=2) + "\n", encoding="utf-8")

    paths = [
        ROOT / "Package.swift",
        *ROOT.glob("WeavePivot*.xctestplan"),
        ROOT / "scripts/verify-app.py",
        ROOT / "scripts/wp.py",
        *ROOT.glob("scripts/wp_lib/*.py"),
        *ROOT.glob("WeavePivot/**/*.swift"),
        *ROOT.glob("WeavePivot/**/*.xcstrings"),
        *ROOT.glob("Tests/**/*.swift"),
        ROOT / "WeavePivot.xcodeproj/project.pbxproj",
        *ROOT.glob("WeavePivot.xcodeproj/xcshareddata/**/*.xcscheme"),
    ]
    (evidence / "source-sha256.json").write_text(
        json.dumps({str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(paths) if p.is_file()}, indent=2) + "\n",
        encoding="utf-8",
    )

    baseline: dict[str, object] = {
        "buildMode": (
            "incremental (full Swift warning & -swift-version audit skipped for unchanged files)"
            if args.incremental
            else "clean (DerivedData cleared before build/test)"
        ),
        "required": {
            "MACOSX_DEPLOYMENT_TARGET": REQUIRED_DEPLOYMENT_TARGET,
            "swiftLanguageMode": REQUIRED_SWIFT_LANGUAGE_MODE,
            "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_IDENTIFIERS,
        },
        "buildSettings": {configuration: build_settings(configuration) for configuration in ["Debug", "Release"]},
    }

    def save_baseline() -> None:
        (evidence / "adr-007-baseline.json").write_text(json.dumps(baseline, indent=2) + "\n", encoding="utf-8")

    save_baseline()
    build_settings_map = baseline["buildSettings"]
    assert isinstance(build_settings_map, dict)
    drift = [
        f"{configuration}/{target}"
        for configuration, targets in build_settings_map.items()
        for target in sorted(TARGETS | targets.keys())
        if targets.get(target, {}).get("MACOSX_DEPLOYMENT_TARGET") != REQUIRED_DEPLOYMENT_TARGET
        or str(targets.get(target, {}).get("SWIFT_VERSION")).split(".")[0] != REQUIRED_SWIFT_LANGUAGE_MODE
        or targets.get(target, {}).get("PRODUCT_BUNDLE_IDENTIFIER") != BUNDLE_IDENTIFIERS.get(target)
    ]
    if drift:
        print("Project baseline rejected (deployment target, Swift language mode or bundle identifier): " + ", ".join(drift), flush=True)
        sys.exit(1)

    common = [
        "xcodebuild",
        "-project",
        "WeavePivot.xcodeproj",
        "-scheme",
        "WeavePivot",
        "-configuration",
        "Debug",
        "-destination",
        f"platform=macOS,arch={HOST_ARCH}",
        "-derivedDataPath",
        str(derived),
        "COMPILER_INDEX_STORE_ENABLE=NO",
    ]
    try:
        if args.incremental:
            print(
                "Note: --incremental enabled; reusing DerivedData caches "
                "(full Swift compiler warning & -swift-version audit skipped for unchanged files).",
                flush=True,
            )
        else:
            clean_derived_data(derived)
            print(
                "Clean build enabled: cleared AppDerivedData for full Swift warning & language-mode audit.",
                flush=True,
            )
        build_log = run("build.log", common + ["build"])
        baseline["swiftWarningsInBuildLog"] = check_warnings("build.log", build_log)
        baseline["swiftVersionFlagsInBuildLog"] = extract_swift_version_flags(build_log)

        macos_dir = derived / "Build/Products/Debug/WeavePivot.app/Contents/MacOS"
        baseline["binaryMinimumOS"] = {
            item.name: read_macho_minos(item)
            for item in sorted(macos_dir.iterdir())
            if item.is_file()
        }
        baseline["builtInfoPlistBundleIdentifier"] = plistlib.loads(
            (derived / "Build/Products/Debug/WeavePivot.app/Contents/Info.plist").read_bytes()
        ).get("CFBundleIdentifier")
        save_baseline()

        binary_minos = baseline["binaryMinimumOS"]
        swift_flags = baseline["swiftVersionFlagsInBuildLog"]
        assert isinstance(binary_minos, dict) and isinstance(swift_flags, list)
        if (
            not binary_minos
            or "WeavePivot" not in binary_minos
            or "WeaveJSCWorker" not in binary_minos
            or any(found != [REQUIRED_DEPLOYMENT_TARGET] for found in binary_minos.values())
            or (not args.incremental and not swift_flags)
            or any(mode != REQUIRED_SWIFT_LANGUAGE_MODE for mode in swift_flags)
            or baseline["builtInfoPlistBundleIdentifier"] != BUNDLE_IDENTIFIERS["WeavePivot"]
        ):
            print(
                "Built-app baseline rejected (minimum OS, embedded worker, compiler flags or Info.plist identifier): "
                + json.dumps(binary_minos)
                + " "
                + json.dumps(swift_flags)
                + " "
                + json.dumps(baseline["builtInfoPlistBundleIdentifier"]),
                flush=True,
            )
            sys.exit(1)

        # Verify pure Debug app signature, entitlements, and --smoke BEFORE xcodebuild test
        # runs (xcodebuild test re-signs products with testmanagerd temporary exceptions).
        app = derived / "Build/Products/Debug/WeavePivot.app"
        binary = app / "Contents/MacOS/WeavePivot"
        worker_binary = app / "Contents/MacOS/WeaveJSCWorker"

        run("signature.log", ["codesign", "--verify", "--deep", "--strict", "--verbose=2", str(app)])
        run("entitlements.log", ["codesign", "-d", "--entitlements", "-", "--xml", str(app)])
        run("worker-signature.log", ["codesign", "--verify", "--strict", "--verbose=2", str(worker_binary)])
        run("worker-entitlements.log", ["codesign", "-d", "--entitlements", "-", "--xml", str(worker_binary)])
        try:
            entitlements, worker_entitlements = verify_debug_bundle(app)
        except VerificationError as exc:
            print(str(exc), flush=True)
            sys.exit(1)
        (evidence / "entitlements-summary.json").write_text(json.dumps(entitlements, indent=2) + "\n", encoding="utf-8")
        (evidence / "worker-entitlements-summary.json").write_text(json.dumps(worker_entitlements, indent=2) + "\n", encoding="utf-8")

        samples: list[dict] = []
        trials: list[dict] = []
        for trial in range(1, args.smoke_trials + 1):
            output = run(f"native-run-{trial}.jsonl", [str(binary), "--smoke"])
            records = parse_json_records(output)
            results = [r for r in records if {"total", "passed", "failed", "skipped"} <= r.keys()]
            if [r["bundleIdentifier"] for r in records if "bundleIdentifier" in r] != [BUNDLE_IDENTIFIERS["WeavePivot"]]:
                print("Running app reported an unexpected bundle identifier.", flush=True)
                sys.exit(1)
            if len(results) != 1 or not results[0]["total"] or results[0]["passed"] != results[0]["total"] or results[0]["failed"] or results[0]["skipped"]:
                print("Native result rejected: " + json.dumps(results), flush=True)
                sys.exit(1)
            trials.extend(results)
            samples.extend(r for r in records if "idleSample" in r)
            print(f"Native trial {trial}: " + json.dumps(results[0]), flush=True)

        negative = subprocess.run([str(binary), "--negative-control"], cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        (evidence / "negative-control.jsonl").write_text(sanitize_text(negative.stdout), encoding="utf-8")
        negative_records = [r for r in parse_json_records(negative.stdout) if {"total", "passed", "failed", "skipped"} <= r.keys()]
        if negative.returncode != 1 or len(negative_records) != 1 or negative_records[0].get("failed") != 1:
            print("Expected failure-control exit1 was not preserved.", flush=True)
            sys.exit(1)

        expected_samples = 3 * args.smoke_trials
        if len(samples) != expected_samples:
            print(f"Missing {expected_samples} actual idle samples (got {len(samples)}).", flush=True)
            sys.exit(1)

        def stats(key: str) -> dict[str, object]:
            values = [s[key] for s in samples if key in s]
            return {"sampleCount": len(values), "min": min(values), "median": statistics.median(values), "max": max(values)} if values else {"sampleCount": 0}

        (evidence / "resource-summary.json").write_text(
            json.dumps(
                {
                    "trials": trials,
                    "independentLaunches": args.smoke_trials,
                    "intervalSeconds": stats("seconds"),
                    "processCPUPercent": stats("processCPUPercent"),
                    "residentBytes": stats("residentBytes"),
                    "budget": "Debug baseline sampling; refer to TC-PERF-01 for release acceptance",
                },
                indent=2,
            )
            + "\n",
            encoding="utf-8",
        )

        if not args.skip_tests:
            test_plan_name = TEST_PLANS[args.test_plan]
            test_command = common.copy()
            test_command[test_command.index("-derivedDataPath") + 1] = str(test_derived)
            test_command.extend([
                "-testPlan", test_plan_name,
                "-test-timeouts-enabled", "YES",
                "-maximum-test-execution-time-allowance", "120",
            ])
            if not args.incremental and not use_shared_test_derived:
                clean_derived_data(test_derived)
                print(
                    f"Clean test enabled ({test_plan_name}): cleared TestDerivedData for isolated instrumented test build.",
                    flush=True,
                )
            elif not args.incremental and use_shared_test_derived:
                print(
                    f"Unified test build ({test_plan_name}): reusing freshly built AppDerivedData 14-module objects; compiling WeavePivotTests cleanly.",
                    flush=True,
                )
            test_actions = ["test"]
            groups = ISOLATED_TEST_GROUPS if args.isolate_media_tests else {}
            isolated_tests = [test for tests in groups.values() for test in tests]
            run_isolated = bool(groups)
            main_result = result_bundle.with_suffix(".main.xcresult") if run_isolated else result_bundle
            main_filters = [f"-skip-testing:{test}" for test in isolated_tests]
            summary_bundle = main_result
            test_failure = None
            try:
                tests_log = run("tests.log", test_command + main_filters + ["-resultBundlePath", str(main_result)] + test_actions)
            except subprocess.CalledProcessError as exc:
                tests_log = exc.output
                test_failure = exc

            completed_isolated_tests = []
            if groups and main_result.is_dir():
                result_paths = [str(main_result)]
                for name, selected_tests in groups.items():
                    group_result = result_bundle.with_suffix(f".{name}.xcresult")
                    group_filters = [f"-only-testing:{test}" for test in selected_tests]
                    try:
                        group_log = run(
                            f"tests-{name}.log",
                            test_command + group_filters + ["-resultBundlePath", str(group_result), "test-without-building"],
                        )
                    except subprocess.CalledProcessError as exc:
                        group_log = exc.output
                        test_failure = test_failure or exc
                    tests_log += "\n" + group_log
                    isolated_summary = subprocess.run(
                        ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(group_result)],
                        cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                    )
                    if isolated_summary.returncode == 0:
                        result_paths.append(str(group_result))
                        if json.loads(isolated_summary.stdout).get("totalTestCount") == len(selected_tests):
                            completed_isolated_tests.extend(selected_tests)
                    else:
                        (evidence / f"test-summary-{name}-error.log").write_text(
                            sanitize_text(isolated_summary.stdout), encoding="utf-8",
                        )
                if len(result_paths) > 1:
                    run("tests-merge.log", ["xcrun", "xcresulttool", "merge", "--output-path", str(result_bundle), *result_paths])
                    summary_bundle = result_bundle

            # Retain structured results even when xcodebuild exits with test failures.
            summary_result = subprocess.run(
                ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(summary_bundle)],
                cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            )
            if summary_result.returncode == 0:
                summary = json.loads(summary_result.stdout)
                safe_summary = {k: summary.get(k) for k in ["totalTestCount", "passedTests", "failedTests", "skippedTests", "expectedFailures", "result"]}
                safe_summary["testPlan"] = test_plan_name
                safe_summary["swiftVersionFlagsInTestLog"] = extract_swift_version_flags(tests_log)
                if run_isolated:
                    safe_summary["isolatedMediaTests"] = completed_isolated_tests
                (evidence / "test-summary.json").write_text(json.dumps(safe_summary, indent=2) + "\n", encoding="utf-8")
            else:
                (evidence / "test-summary-error.log").write_text(sanitize_text(summary_result.stdout), encoding="utf-8")
                if test_failure is None:
                    raise VerificationError("Could not read the Xcode test summary.")
            if test_failure is not None:
                raise test_failure
            if completed_isolated_tests != isolated_tests:
                raise VerificationError("Xcode did not report every test from the isolated media groups.")
            test_warnings = check_warnings("tests.log", tests_log)
            test_swift_flags = extract_swift_version_flags(tests_log)
            if (not args.incremental and not test_swift_flags) or any(mode != REQUIRED_SWIFT_LANGUAGE_MODE for mode in test_swift_flags):
                print(
                    "Test build baseline rejected (Swift language mode flags): " + json.dumps(test_swift_flags),
                    flush=True,
                )
                sys.exit(1)
            safe_summary["swiftWarningsCount"] = len(test_warnings)
            (evidence / "test-summary.json").write_text(json.dumps(safe_summary, indent=2) + "\n", encoding="utf-8")
            if (
                not summary.get("totalTestCount")
                or summary.get("passedTests") != summary.get("totalTestCount")
                or summary.get("failedTests")
                or summary.get("skippedTests")
                or summary.get("expectedFailures")
            ):
                print("Xcode test summary rejected: " + json.dumps(safe_summary), flush=True)
                sys.exit(1)
        else:
            print("tests.log: skipped (--skip-tests)", flush=True)

        print("Expected negative control exit1. Xcode/native verification passed and evidence saved.", flush=True)
    finally:
        unregister_app_if_present(derived)
        if test_derived != derived:
            unregister_app_if_present(test_derived)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as exc:
        sys.exit(exc.returncode)
    except VerificationError as exc:
        print(str(exc), flush=True)
        sys.exit(1)
