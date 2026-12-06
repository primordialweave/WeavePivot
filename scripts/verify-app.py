#!/usr/bin/env python3
"""Verify WeavePivot native Xcode build baseline, unit tests, entitlements, and smoke suite.

Checks enforced:
  1. ADR-007 project build settings (Debug & Release, all 3 targets: macOS 26.0, Swift 6, exact Bundle IDs).
  2. Isolated Debug app build (AppDerivedData), 0 Swift compiler warnings, Mach-O minos 26.0, Info.plist Bundle ID.
  3. Isolated non-hosted XCTest suite (TestDerivedData), 0 Swift compiler warnings, 0 failed/skipped tests.
  4. Strict codesign & entitlement verification for WeavePivot.app and sandboxed WeaveJSCWorker.
  5. N independent launches (default 3) of `WeavePivot --smoke` + idle CPU/RSS sampling + `--negative-control` exit-1 proof.
  6. Privacy-sanitized evidence bundle saved under --evidence-dir.
"""
from pathlib import Path
import argparse
import hashlib
import json
import platform
import plistlib
import re
import shutil
import statistics
import subprocess
import sys
import uuid

ROOT = Path(__file__).resolve().parent.parent
LSREGISTER = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

REQUIRED_DEPLOYMENT_TARGET = "26.0"  # ADR-007
REQUIRED_SWIFT_LANGUAGE_MODE = "6"  # ADR-007
HOST_ARCH = "arm64" if platform.machine().lower() in ("arm64", "aarch64") else platform.machine()
BUNDLE_IDENTIFIERS = {
    "WeavePivot": "com.willxue.pw.weavepivot",
    "WeavePivotTests": "com.willxue.pw.weavepivot.tests",
    "WeaveJSCWorker": "com.willxue.pw.weavepivot.jscworker",
}
TARGETS = set(BUNDLE_IDENTIFIERS)
ALLOWED_DEBUG_WORKER_ENTITLEMENTS = {
    "com.apple.security.app-sandbox",
    "com.apple.security.cs.allow-jit",
    "com.apple.security.get-task-allow",
}
SOURCES = ["Package.swift", "scripts/verify-app.py", "WeavePivot", "Tests", "WeavePivot.xcodeproj"]
SWIFT_WARNING_RE = re.compile(r"^.*\.swift:\d+:\d+: warning:.*$", re.M)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence-dir", type=Path, default=ROOT / ".build/verify-app/evidence")
    parser.add_argument("--smoke-trials", type=int, default=3, help="Number of independent --smoke launches (default: 3).")
    parser.add_argument("--skip-tests", action="store_true", help="Skip xcodebuild test (e.g. when already executed in a prior CI step).")
    parser.add_argument("--allow-swift-warnings", action="store_true", help="Record Swift compiler warnings without failing the gate.")
    parser.add_argument("--incremental", action="store_true", help="Reuse existing AppDerivedData/TestDerivedData caches (skips clean full-warning audit).")
    args = parser.parse_args()
    if args.smoke_trials < 1:
        parser.error("--smoke-trials must be >= 1")
    return args


ARGS = parse_args()
EVIDENCE = ARGS.evidence_dir.resolve()
EVIDENCE.mkdir(parents=True, exist_ok=True)
DERIVED = ROOT / ".build/verify-app/AppDerivedData"
TEST_DERIVED = ROOT / ".build/verify-app/TestDerivedData"
RESULT = ROOT / ".build/verify-app" / ("Tests-" + uuid.uuid4().hex + ".xcresult")


def sanitize(value: str) -> str:
    value = value.replace(str(ROOT), "<REPO>").replace(str(Path.home()), "<USER_HOME>")
    value = re.sub(r"\b[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\b", "<UUID>", value)
    return re.sub(r"\b[0-9a-fA-F]{8}-[0-9a-fA-F]{16}\b", "<DEVICE_ID>", value)


def run(name: str, argv: list[str]) -> str:
    result = subprocess.run(argv, cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    cleaned = sanitize(result.stdout)
    (EVIDENCE / name).write_text(cleaned, encoding="utf-8")
    print(f"{name}: exit={result.returncode}", flush=True)
    if result.returncode:
        errors = [s for s in cleaned.splitlines() if ("error:" in s or '"status":"fail"' in s) and len(s) < 500]
        print("\n".join(errors) if errors else cleaned[-3000:], flush=True)
        sys.exit(result.returncode)
    return result.stdout


def capture(argv: list[str]) -> str:
    return subprocess.check_output(argv, cwd=ROOT, text=True, stderr=subprocess.STDOUT).strip()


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


def unregister_app_if_present(derived_root: Path) -> None:
    if not Path(LSREGISTER).is_file() or not derived_root.exists():
        return
    for app_bundle in sorted(derived_root.glob("Build/Products/*/*.app")):
        subprocess.run([LSREGISTER, "-u", str(app_bundle)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def clean_derived_data(derived_root: Path) -> None:
    unregister_app_if_present(derived_root)
    if derived_root.exists():
        shutil.rmtree(derived_root)


def check_swift_warnings(stage_name: str, log_text: str) -> list[str]:
    warnings = sorted(set(sanitize(m.group(0).strip()) for m in SWIFT_WARNING_RE.finditer(log_text)))
    if warnings and not ARGS.allow_swift_warnings:
        print(f"Swift compiler warnings rejected in {stage_name} ({len(warnings)}):", flush=True)
        for line in warnings[:20]:
            print(f"  {line}", flush=True)
        sys.exit(1)
    if warnings:
        print(f"Warning: {len(warnings)} Swift compiler warning(s) noted in {stage_name} (--allow-swift-warnings).", flush=True)
    return warnings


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
    hardware = json.loads(capture(["system_profiler", "SPHardwareDataType", "-json"]))["SPHardwareDataType"][0]
    environment = {
        "hardware": {k: hardware.get(k) for k in ["machine_name", "machine_model", "chip_type", "physical_memory", "number_processors"]},
        "os": capture(["sw_vers"]),
        "xcode": capture(["xcodebuild", "-version"]),
        "swift": capture(["swift", "--version"]),
        "baseSHA": capture(["git", "rev-parse", "HEAD"]),
        "uncommittedSourceChanges": bool(capture(["git", "status", "--porcelain", "--", *SOURCES])),
        "configuration": "Debug local verification (AppDerivedData & TestDerivedData isolated)",
        "buildMode": (
            "incremental (full Swift warning & -swift-version audit skipped for unchanged files)"
            if ARGS.incremental
            else "clean (DerivedData cleared before build/test)"
        ),
        "deploymentBaseline": "see adr-007-baseline.json, read from the project and the built binaries",
        "identity": "ad-hoc local development signing, no team; ADR-008 Developer ID signing is applied by scripts/package-release.sh",
        "services": "full native app bundle in isolated in-memory smoke mode (zero touches to user pasteboard or persistent disk store)",
        "xcresultLocalPath": str(RESULT.relative_to(ROOT)),
    }
    (EVIDENCE / "environment.json").write_text(json.dumps(environment, indent=2) + "\n", encoding="utf-8")

    paths = [
        ROOT / "Package.swift",
        ROOT / "scripts/verify-app.py",
        *ROOT.glob("WeavePivot/**/*.swift"),
        *ROOT.glob("WeavePivot/**/*.xcstrings"),
        *ROOT.glob("Tests/**/*.swift"),
        ROOT / "WeavePivot.xcodeproj/project.pbxproj",
        *ROOT.glob("WeavePivot.xcodeproj/xcshareddata/**/*.xcscheme"),
    ]
    (EVIDENCE / "source-sha256.json").write_text(
        json.dumps({str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(paths) if p.is_file()}, indent=2) + "\n",
        encoding="utf-8",
    )

    baseline: dict[str, object] = {
        "buildMode": (
            "incremental (full Swift warning & -swift-version audit skipped for unchanged files)"
            if ARGS.incremental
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
        (EVIDENCE / "adr-007-baseline.json").write_text(json.dumps(baseline, indent=2) + "\n", encoding="utf-8")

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
        str(DERIVED),
    ]
    try:
        if ARGS.incremental:
            print(
                "Note: --incremental enabled; reusing AppDerivedData/TestDerivedData caches "
                "(full Swift compiler warning & -swift-version audit skipped for unchanged files).",
                flush=True,
            )
            build_actions = ["build"]
        else:
            clean_derived_data(DERIVED)
            print(
                "Clean build enabled: cleared .build/verify-app/AppDerivedData for full Swift warning & language-mode audit.",
                flush=True,
            )
            build_actions = ["clean", "build"]
        build_log = run("build.log", common + build_actions)
        baseline["swiftWarningsInBuildLog"] = check_swift_warnings("build.log", build_log)
        baseline["swiftVersionFlagsInBuildLog"] = sorted(set(re.findall(r"-swift-version (\S+)", build_log)))

        macos_dir = DERIVED / "Build/Products/Debug/WeavePivot.app/Contents/MacOS"
        baseline["binaryMinimumOS"] = {
            item.name: sorted(
                set(
                    re.findall(
                        r"^\s*minos (\S+)\s*$",
                        subprocess.run(["xcrun", "vtool", "-show-build", str(item)], text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT).stdout,
                        re.M,
                    )
                )
            )
            for item in sorted(macos_dir.iterdir())
            if item.is_file()
        }
        baseline["builtInfoPlistBundleIdentifier"] = plistlib.loads(
            (DERIVED / "Build/Products/Debug/WeavePivot.app/Contents/Info.plist").read_bytes()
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
            or (not ARGS.incremental and not swift_flags)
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

        if not ARGS.skip_tests:
            test_command = common.copy()
            test_command[test_command.index("-derivedDataPath") + 1] = str(TEST_DERIVED)
            if ARGS.incremental:
                test_actions = ["test"]
            else:
                clean_derived_data(TEST_DERIVED)
                print(
                    "Clean test enabled: cleared .build/verify-app/TestDerivedData for full test-target Swift warning audit.",
                    flush=True,
                )
                test_actions = ["clean", "test"]
            tests_log = run("tests.log", test_command + ["-resultBundlePath", str(RESULT)] + test_actions)
            test_warnings = check_swift_warnings("tests.log", tests_log)
            test_swift_flags = sorted(set(re.findall(r"-swift-version (\S+)", tests_log)))
            if (not ARGS.incremental and not test_swift_flags) or any(mode != REQUIRED_SWIFT_LANGUAGE_MODE for mode in test_swift_flags):
                print(
                    "Test build baseline rejected (Swift language mode flags): " + json.dumps(test_swift_flags),
                    flush=True,
                )
                sys.exit(1)
            summary = json.loads(capture(["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(RESULT)]))
            safe_summary = {k: summary.get(k) for k in ["totalTestCount", "passedTests", "failedTests", "skippedTests", "expectedFailures", "result"]}
            safe_summary["swiftWarningsCount"] = len(test_warnings)
            safe_summary["swiftVersionFlagsInTestLog"] = test_swift_flags
            (EVIDENCE / "test-summary.json").write_text(json.dumps(safe_summary, indent=2) + "\n", encoding="utf-8")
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

        app = DERIVED / "Build/Products/Debug/WeavePivot.app"
        binary = app / "Contents/MacOS/WeavePivot"
        worker_binary = app / "Contents/MacOS/WeaveJSCWorker"
        if not worker_binary.is_file():
            print(f"Missing embedded helper binary: {worker_binary}", flush=True)
            sys.exit(1)

        run("signature.log", ["codesign", "--verify", "--deep", "--strict", "--verbose=2", str(app)])
        run("entitlements.log", ["codesign", "-d", "--entitlements", "-", "--xml", str(app)])
        entitlement_result = subprocess.run(
            ["codesign", "-d", "--entitlements", "-", "--xml", str(app)], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE
        )
        entitlements = plistlib.loads(entitlement_result.stdout) if entitlement_result.stdout else {}
        (EVIDENCE / "entitlements-summary.json").write_text(json.dumps(entitlements, indent=2) + "\n", encoding="utf-8")
        if any(key != "com.apple.security.get-task-allow" for key in entitlements):
            print("Unexpected ordinary-app entitlement keys: " + json.dumps(sorted(entitlements)), flush=True)
            sys.exit(1)

        run("worker-signature.log", ["codesign", "--verify", "--strict", "--verbose=2", str(worker_binary)])
        run("worker-entitlements.log", ["codesign", "-d", "--entitlements", "-", "--xml", str(worker_binary)])
        worker_ent_result = subprocess.run(
            ["codesign", "-d", "--entitlements", "-", "--xml", str(worker_binary)], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE
        )
        worker_entitlements = plistlib.loads(worker_ent_result.stdout) if worker_ent_result.stdout else {}
        (EVIDENCE / "worker-entitlements-summary.json").write_text(json.dumps(worker_entitlements, indent=2) + "\n", encoding="utf-8")
        unexpected_worker_keys = sorted(set(worker_entitlements.keys()) - ALLOWED_DEBUG_WORKER_ENTITLEMENTS)
        if worker_entitlements.get("com.apple.security.app-sandbox") is not True or unexpected_worker_keys:
            print(
                "WeaveJSCWorker Debug entitlements rejected (missing app-sandbox or unexpected keys): "
                + json.dumps(worker_entitlements),
                flush=True,
            )
            sys.exit(1)

        samples: list[dict] = []
        trials: list[dict] = []
        for trial in range(1, ARGS.smoke_trials + 1):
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
        (EVIDENCE / "negative-control.jsonl").write_text(sanitize(negative.stdout), encoding="utf-8")
        negative_records = [r for r in parse_json_records(negative.stdout) if {"total", "passed", "failed", "skipped"} <= r.keys()]
        if negative.returncode != 1 or len(negative_records) != 1 or negative_records[0].get("failed") != 1:
            print("Expected failure-control exit1 was not preserved.", flush=True)
            sys.exit(1)

        expected_samples = 3 * ARGS.smoke_trials
        if len(samples) != expected_samples:
            print(f"Missing {expected_samples} actual idle samples (got {len(samples)}).", flush=True)
            sys.exit(1)

        def stats(key: str) -> dict[str, object]:
            values = [s[key] for s in samples if key in s]
            return {"sampleCount": len(values), "min": min(values), "median": statistics.median(values), "max": max(values)} if values else {"sampleCount": 0}

        (EVIDENCE / "resource-summary.json").write_text(
            json.dumps(
                {
                    "trials": trials,
                    "independentLaunches": ARGS.smoke_trials,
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
        print("Expected negative control exit1. Xcode/native verification passed and evidence saved.", flush=True)
    finally:
        unregister_app_if_present(DERIVED)
        unregister_app_if_present(TEST_DERIVED)


if __name__ == "__main__":
    main()
