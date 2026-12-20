#!/usr/bin/env python3
"""WeavePivot unified Python engineering CLI (stdlib-only).

Subcommands:
  check        Run the 49-rule engineering standards gate (optional --self-test / --strict)
  verify       Tiered verification runner (--quick incremental | --full clean | --release)
  build-local  Build Release WeavePivot.app into .build/WeavePivot.app with stable signing & LS sync
  package      Build once, package universal, Apple silicon, and Intel DMGs, and write release indexes
  homebrew     Render and validate the Homebrew Cask definition (Casks/weavepivot.rb)
  changelog    Validate Keep a Changelog 1.1.0 bilingual CHANGELOG.md or extract version release notes
  version      Inspect, bump, or tag-validate MARKETING_VERSION / CURRENT_PROJECT_VERSION
  hooks        Install or remove the managed Git pre-commit hook
  icons        Run Jade dynamic icon verification (forwards args to verify_jade_icons.py)
  plugin       Run WeavePivot plugin CLI (forwards args to weave-plugin.py)
  size-audit   Audit Swift file line budgets, String Catalog balance, Assets.xcassets & PoC bloat
  clean        Safely reclaim .build/ caches and poc/*/.build artifacts
"""

from __future__ import annotations

from pathlib import Path
import argparse
import json
import plistlib
import shutil
import subprocess
import sys
import tempfile

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from wp_lib import ROOT
from wp_lib.bundle_verify import (
    VerificationError,
    assert_no_swift_warnings,
    extract_swift_version_flags,
    find_swift_warnings,
    read_localized_info,
    run_streaming,
    sanitize_text,
)
from wp_lib.clean import clean_artifacts, collect_clean_targets
from wp_lib.changelog import (
    extract_release_notes,
    validate_changelog,
)
from wp_lib.homebrew import (
    extract_cask_inputs_from_manifest,
    generate_cask_from_manifest,
    render_homebrew_cask,
    validate_cask_file,
    write_cask_atomic,
)
from wp_lib.hooks import install_hooks, remove_hooks
from wp_lib.local_build import (
    apply_dev_variant_bundle_customization,
    build_local_app,
    variant_config,
)
from wp_lib.packaging import (
    DMG_ARCHITECTURES,
    DISTRIBUTION_LEGAL_FILES,
    build_latest_manifest,
    package_release,
    render_release_notes_appendix,
    stage_legal_notices,
    stage_release_asset_indexes,
)
from wp_lib.size_audit import format_size_audit_report, run_size_audit
from wp_lib.versioning import (
    parse_release_tag,
    read_project_versions,
    set_project_version,
    verify_tag_matches_project,
)


def _run_step(cmd: list[str], *, cwd: Path = ROOT) -> None:
    res = subprocess.run(cmd, cwd=cwd)
    if res.returncode != 0:
        raise VerificationError(f"Command failed (exit {res.returncode}): {' '.join(cmd)}")


def cmd_check(args: argparse.Namespace) -> int:
    checker = ROOT / "scripts/check-engineering-standards.py"
    if args.check_self_test:
        _run_step([sys.executable, str(checker), "--self-test"])
    cmd = [sys.executable, str(checker)]
    if args.strict:
        cmd.append("--strict")
    _run_step(cmd)
    return 0


def cmd_verify(args: argparse.Namespace) -> int:
    mode = "release" if args.release else ("full" if args.full else "quick")
    log_dir = ROOT / ".build/verify-all"
    log_dir.mkdir(parents=True, exist_ok=True)

    if not args.skip_stage1:
        print("==> [Stage 1] Unified Engineering Standards Gate & Self-Tests...", flush=True)
        _run_step([sys.executable, str(ROOT / "scripts/check-engineering-standards.py"), "--self-test"])
        _run_step([sys.executable, str(ROOT / "scripts/check-engineering-standards.py")])
        _run_step([sys.executable, str(ROOT / "scripts/weave-plugin.py"), "--self-test"])
        if run_self_tests() != 0:
            raise VerificationError("wp.py --self-test failed")
    else:
        print("==> [Stage 1] Skipped (--skip-stage1; already verified upstream).", flush=True)

    clean_spm = args.clean or mode in {"full", "release"}
    spm_scratch = log_dir / "spm-scratch"
    spm_release_scratch = log_dir / "spm-scratch-release"
    if clean_spm:
        configs = (
            (("Debug", [], spm_scratch),)
            if args.debug_only
            else (("Debug", [], spm_scratch), ("Release", ["-c", "release"], spm_release_scratch))
        )
        label = "Clean Debug" if args.debug_only else "Clean Debug & Release"
        print(f"==> [Stage 2] SwiftPM module DAG {label} (0 Warnings)...", flush=True)
        for cfg_label, extra, scratch_path in configs:
            if scratch_path.exists():
                shutil.rmtree(scratch_path)
            log_path = log_dir / f"spm-{cfg_label.lower()}.log"
            code, out = run_streaming(
                ["swift", "build", *extra, "--scratch-path", str(scratch_path)],
                cwd=ROOT,
                log_path=log_path,
            )
            if code != 0:
                raise VerificationError(f"SwiftPM {cfg_label} build failed (exit {code})")
            assert_no_swift_warnings(f"SwiftPM {cfg_label}", out, allow_warnings=args.allow_swift_warnings)
    else:
        print("==> [Stage 2] SwiftPM module DAG Incremental Debug (0 Warnings)...", flush=True)
        log_path = log_dir / "spm-debug-incremental.log"
        code, out = run_streaming(
            ["swift", "build", "--scratch-path", str(spm_scratch)],
            cwd=ROOT,
            log_path=log_path,
        )
        if code != 0:
            raise VerificationError(f"SwiftPM incremental Debug build failed (exit {code})")
        assert_no_swift_warnings("SwiftPM incremental Debug", out, allow_warnings=args.allow_swift_warnings)

    if not args.skip_tests:
        print("==> [Stage 2b] Headless SwiftPM Core Unit Tests (WeaveCoreTests via swift test)...", flush=True)
        spm_test_log = log_dir / "spm-test.log"
        code, out = run_streaming(
            ["swift", "test", "--scratch-path", str(spm_scratch)],
            cwd=ROOT,
            log_path=spm_test_log,
        )
        if code != 0:
            raise VerificationError(f"SwiftPM WeaveCoreTests failed (exit {code})")
        assert_no_swift_warnings("SwiftPM swift test", out, allow_warnings=args.allow_swift_warnings)

    if args.icons:
        print("==> [Icons] Verifying Changed Jade Dynamic Icons...", flush=True)
        _run_step(
            [sys.executable, str(ROOT / ".agents/skills/jade-icons/scripts/verify_jade_icons.py"), "--changed"]
        )

    if mode in {"full", "release"}:
        print(
            f"==> [Stage 3] Native Xcode Baseline, Isolated XCTest ({args.test_plan}), Entitlements & Smoke (trials={args.smoke_trials})...",
            flush=True,
        )
        verify_cmd = [
            sys.executable,
            str(ROOT / "scripts/verify-app.py"),
            "--smoke-trials",
            str(args.smoke_trials),
            "--test-plan",
            args.test_plan,
        ]
        if args.incremental:
            verify_cmd.append("--incremental")
        if args.skip_tests:
            verify_cmd.append("--skip-tests")
        if args.allow_swift_warnings:
            verify_cmd.append("--allow-swift-warnings")
        _run_step(verify_cmd)

    if mode == "release":
        print("==> [Stage 4] Universal Release Build, Hardened Runtime & Worker Sandbox Gate...", flush=True)
        package_release(
            create_zip=False,
            create_dmg=False,
            incremental=args.incremental,
            allow_swift_warnings=args.allow_swift_warnings,
        )

    print(f"==> WeavePivot verification ({mode}) PASSED.", flush=True)
    return 0


def cmd_build_local(args: argparse.Namespace) -> int:
    build_local_app(
        variant=args.variant,
        dev_ui=not args.no_dev_ui,
        register_only=args.register_only,
        arch_mode=args.arch,
        sign_identity_override=args.sign_identity,
        allow_swift_warnings=args.allow_swift_warnings,
        install_to_applications=args.install,
    )
    return 0


def cmd_package(args: argparse.Namespace) -> int:
    package_release(
        derived_data=args.derived_data,
        output_dir=args.output_dir,
        expected_version=args.expected_version,
        tag=args.tag,
        create_zip=args.zip,
        create_dmg=args.dmg,
        stable_alias=args.stable_alias,
        incremental=args.incremental,
        distribution=args.distribution,
        allow_swift_warnings=args.allow_swift_warnings,
        signing_identity=args.sign_identity,
        notary_profile=args.notary_profile,
        github_repo=args.github_repo,
        notes_out=args.notes_out,
    )
    return 0


def cmd_homebrew(args: argparse.Namespace) -> int:
    if args.manifest is not None:
        cask_text, inputs = generate_cask_from_manifest(args.manifest, output_path=args.output)
        summary = f"version={inputs['version']} mode={inputs['mode']} signing={inputs['signingMode']}"
    else:
        if not args.version:
            raise VerificationError("Pass either --manifest <latest.json> or --version with SHA-256 checksum(s).")
        cask_text = render_homebrew_cask(
            version=args.version,
            arm64_sha256=args.arm64_sha256,
            x86_64_sha256=args.x86_64_sha256,
            universal_sha256=args.universal_sha256,
            signing_mode=args.signing_mode,
            repo=args.github_repo,
        )
        if args.output is not None:
            write_cask_atomic(cask_text, args.output)
        mode = "arch-specific" if args.arm64_sha256 else "universal"
        summary = f"version={args.version.lstrip('v')} mode={mode} signing={args.signing_mode}"

    if args.validate:
        if args.output is not None:
            validate_cask_file(args.output, require_brew=args.require_brew)
        else:
            with tempfile.TemporaryDirectory(prefix="weavepivot-cask-validate-") as tmp_dir:
                tmp_cask = Path(tmp_dir) / "Casks" / "weavepivot.rb"
                write_cask_atomic(cask_text, tmp_cask)
                validate_cask_file(tmp_cask, require_brew=args.require_brew)

    if args.output is not None:
        print(f"Wrote Homebrew Cask ({summary}) -> {args.output}", flush=True)
    else:
        print(cask_text, end="", flush=True)
    return 0


def cmd_changelog(args: argparse.Namespace) -> int:
    if args.extract:
        notes = extract_release_notes(
            args.extract,
            args.path,
            include_heading=not args.no_heading,
        )
        if args.output is not None:
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(notes, encoding="utf-8")
            print(f"Extracted release notes for {args.extract} -> {args.output}", flush=True)
        else:
            print(notes, end="", flush=True)
        return 0

    result = validate_changelog(args.path, require_version=args.require_version)
    if args.json:
        print(json.dumps(result, indent=2), flush=True)
    else:
        matched_suffix = (
            f", verified [{result['matchedVersion']}]"
            if result.get("matchedVersion")
            else ""
        )
        print(
            f"CHANGELOG.md OK (Keep a Changelog 1.1.0 bilingual: "
            f"{result['releaseCount']} releases, latest {result['latestVersion']} on {result['latestDate']}, "
            f"{result['unreleasedEntries']} unreleased entries{matched_suffix}).",
            flush=True,
        )
    return 0


def cmd_version(args: argparse.Namespace) -> int:
    if args.check_tag:
        result = verify_tag_matches_project(args.check_tag)
    elif args.set_version or args.build is not None or args.bump_build:
        result = set_project_version(
            args.set_version,
            build=args.build,
            bump_build=args.bump_build,
        )
    else:
        result = read_project_versions()

    if args.json:
        print(json.dumps(result, indent=2), flush=True)
    elif args.check_tag:
        kind = "prerelease" if result["prerelease"] else "stable"
        print(
            f"Tag {result['tag']} matches MARKETING_VERSION={result['marketingVersion']} "
            f"(build {result['buildNumber']}, {kind}).",
            flush=True,
        )
    elif args.set_version or args.build is not None or args.bump_build:
        print(
            f"Updated project.pbxproj -> MARKETING_VERSION={result['marketingVersion']} "
            f"(CURRENT_PROJECT_VERSION={result['buildNumber']}, "
            f"{result['marketingCount']} configs).",
            flush=True,
        )
    else:
        print(
            f"WeavePivot {result['marketingVersion']} (build {result['buildNumber']}, "
            f"{result['marketingCount']} Xcode configs in sync)",
            flush=True,
        )
    return 0


def cmd_hooks(args: argparse.Namespace) -> int:
    if args.remove:
        remove_hooks()
    else:
        install_hooks()
    return 0


def cmd_icons(args: argparse.Namespace) -> int:
    icon_script = ROOT / ".agents/skills/jade-icons/scripts/verify_jade_icons.py"
    forwarded = list(args.extra)
    if forwarded and forwarded[0] == "--":
        forwarded = forwarded[1:]
    res = subprocess.run([sys.executable, str(icon_script), *forwarded], cwd=ROOT)
    return res.returncode


def cmd_plugin(args: argparse.Namespace) -> int:
    plugin_script = ROOT / "scripts/weave-plugin.py"
    forwarded = list(args.extra)
    if forwarded and forwarded[0] == "--":
        forwarded = forwarded[1:]
    res = subprocess.run([sys.executable, str(plugin_script), *forwarded], cwd=ROOT)
    return res.returncode


def cmd_clean(args: argparse.Namespace) -> int:
    include_poc = not args.derived_only
    include_derived = not args.poc_only
    clean_artifacts(
        include_poc=include_poc,
        include_derived=include_derived,
        include_all=args.all,
        dry_run=args.dry_run,
    )
    return 0


def cmd_size_audit(args: argparse.Namespace) -> int:
    report = run_size_audit(ROOT)
    if args.json:
        print(json.dumps(report, indent=2), flush=True)
    else:
        print(format_size_audit_report(report), flush=True)
    if args.strict and not report["passed"]:
        raise VerificationError(
            f"size-audit failed with {report['summary']['errorCount']} violation(s)."
        )
    return 0


def run_self_tests() -> int:
    """Deterministic offline unit tests for wp_lib & icon verification helpers."""
    # 1. sanitize_text strips repo root, user home, UUIDs, and device IDs
    sample = f"{ROOT}/WeavePivot/App.swift {Path.home()}/secret 12345678-1234-5678-9abc-def012345678 00001111-0011223344556677"
    sanitized = sanitize_text(sample)
    assert "<REPO>/WeavePivot/App.swift" in sanitized, sanitized
    assert "<USER_HOME>/secret" in sanitized, sanitized
    assert "<UUID>" in sanitized and "<DEVICE_ID>" in sanitized, sanitized

    # 2. Swift warning & -swift-version extractors
    fake_log = (
        "swiftc -swift-version 6 Foo.swift\n"
        f"{ROOT}/WeavePivot/Foo.swift:12:4: warning: unused variable 'x'\n"
    )
    warnings = find_swift_warnings(fake_log)
    assert len(warnings) == 1 and warnings[0].startswith("<REPO>/WeavePivot/Foo.swift:12:4: warning:"), warnings
    assert extract_swift_version_flags(fake_log) == ["6"]

    # 3. latest.json manifest builder
    manifest = build_latest_manifest(
        version="0.1.0",
        tag="v0.1.0",
        signing_mode="adhoc-hardened",
        repo="primordialweave/WeavePivot",
        artifacts=[{"name": "WeavePivot-v0.1.0-universal.dmg", "kind": "dmg", "sizeBytes": 1024, "sha256": "abc"}],
    )
    assert manifest["schemaVersion"] == 1
    assert manifest["minMacOS"] == "26.0"
    assert manifest["signingMode"] == "adhoc-hardened"
    assert "notes" not in manifest
    manifest_with_notes = build_latest_manifest(
        version="0.3.0",
        tag="v0.3.0",
        signing_mode="developer-id-notarized",
        repo="primordialweave/WeavePivot",
        artifacts=[{"name": "WeavePivot-v0.3.0-arm64.dmg", "kind": "dmg", "sizeBytes": 2048, "sha256": "def"}],
        notes="### Added\n\n- **更新**：双语说明\n",
    )
    assert manifest_with_notes["notes"] == "### Added\n\n- **更新**：双语说明"
    with tempfile.TemporaryDirectory() as tmp_str:
        staging = Path(tmp_str)
        images = []
        for architecture in DMG_ARCHITECTURES:
            image = staging / f"WeavePivot-{architecture}.dmg"
            image.write_bytes(architecture.encode())
            images.append((image, architecture))
        zip_archive = staging / "WeavePivot-v0.1.0-universal.zip"
        zip_archive.write_bytes(b"zip")
        archives = [*images, (zip_archive, "universal")]
        canonical_names = {path.name for path, _ in archives}
        no_alias, _, _ = stage_release_asset_indexes(
            archives, staging=staging, tag="v0.1.0", repo="primordialweave/WeavePivot", stable_alias=False
        )
        assert {path.name for path in no_alias} == canonical_names
        public_files, indexes, metadata = stage_release_asset_indexes(
            archives, staging=staging, tag="v0.1.0", repo="primordialweave/WeavePivot", stable_alias=True
        )
        zip_alias = staging / "WeavePivot-universal.zip"
        expected_names = canonical_names | {zip_alias.name}
        assert len(public_files) == len(expected_names)
        assert {path.name for path in public_files} == expected_names
        assert {item["name"] for item in metadata} == canonical_names
        assert {item["architecture"] for item in metadata if item["kind"] == "dmg"} == set(DMG_ARCHITECTURES)
        assert len({item["sha256"] for item in metadata}) == len(canonical_names)
        digest_by_name = {item["name"]: item["sha256"] for item in metadata}
        digest_by_name[zip_alias.name] = digest_by_name[zip_archive.name]
        assert zip_alias.read_bytes() == zip_archive.read_bytes()
        checksums = (staging / "SHA256SUMS.txt").read_text().splitlines()
        assert checksums == [f"{digest_by_name[path.name]}  {path.name}" for path in public_files]
        assert len(indexes) == len(expected_names) + 1
        for path in public_files:
            assert (staging / f"{path.name}.sha256").read_text() == f"{digest_by_name[path.name]}  {path.name}\n"
        for item in metadata:
            assert item["downloadUrl"] == (
                f"https://github.com/primordialweave/WeavePivot/releases/download/v0.1.0/{item['name']}"
            )

    # 4. Safe clean target discovery preserves local built .app bundles unless --all
    with tempfile.TemporaryDirectory() as tmp_str:
        fake_root = Path(tmp_str)
        (fake_root / ".build/WeavePivot.app").mkdir(parents=True)
        (fake_root / ".build/WeavePivot Dev.app").mkdir(parents=True)
        (fake_root / ".build/verify-all").mkdir(parents=True)
        (fake_root / "poc/demo/.build").mkdir(parents=True)
        default_targets = {p.relative_to(fake_root).as_posix() for p in collect_clean_targets(root=fake_root)}
        assert ".build/WeavePivot.app" not in default_targets, default_targets
        assert ".build/WeavePivot Dev.app" not in default_targets, default_targets
        assert ".build/verify-all" in default_targets, default_targets
        assert "poc/demo/.build" in default_targets, default_targets
        all_targets = {p.relative_to(fake_root).as_posix() for p in collect_clean_targets(root=fake_root, include_all=True)}
        assert ".build" in all_targets and "poc/demo/.build" in all_targets, all_targets

        # 4b. Dev variant config & bundle customization isolates Bundle ID, URL scheme, doc rank & localized names
        dev_cfg = variant_config("dev")
        prod_cfg = variant_config("prod")
        assert dev_cfg["bundle_id"] == "com.willxue.pw.weavepivot.dev"
        assert dev_cfg["worker_bundle_id"] == "com.willxue.pw.weavepivot.dev.jscworker"
        assert prod_cfg["bundle_id"] == "com.willxue.pw.weavepivot"
        fake_dev_app = fake_root / "WeavePivot Dev.app"
        (fake_dev_app / "Contents/Resources/en.lproj").mkdir(parents=True)
        (fake_dev_app / "Contents/Resources/zh-Hans.lproj").mkdir(parents=True)
        (fake_dev_app / "Contents/Info.plist").write_bytes(
            plistlib.dumps(
                {
                    "CFBundleIdentifier": "com.willxue.pw.weavepivot",
                    "CFBundleDisplayName": "WeavePivot",
                    "CFBundleName": "WeavePivot",
                    "CFBundleURLTypes": [
                        {
                            "CFBundleURLName": "com.willxue.pw.weavepivot.deeplink",
                            "CFBundleURLSchemes": ["weavepivot"],
                        }
                    ],
                    "CFBundleDocumentTypes": [
                        {
                            "CFBundleTypeName": "WeavePivot Flow",
                            "LSHandlerRank": "Owner",
                        }
                    ],
                },
                fmt=plistlib.FMT_XML,
            )
        )
        (fake_dev_app / "Contents/Resources/en.lproj/InfoPlist.strings").write_bytes(
            plistlib.dumps(
                {
                    "CFBundleDisplayName": "WeavePivot",
                    "CFBundleName": "WeavePivot",
                    "NSCalendarsFullAccessUsageDescription": "Calendar permission",
                },
                fmt=plistlib.FMT_BINARY,
            )
        )
        (fake_dev_app / "Contents/Resources/zh-Hans.lproj/InfoPlist.strings").write_bytes(
            plistlib.dumps(
                {
                    "CFBundleDisplayName": "织枢",
                    "CFBundleName": "织枢",
                    "NSCalendarsFullAccessUsageDescription": "日历权限",
                },
                fmt=plistlib.FMT_BINARY,
            )
        )
        apply_dev_variant_bundle_customization(fake_dev_app, icon_source_dir=None)
        patched_info = plistlib.loads((fake_dev_app / "Contents/Info.plist").read_bytes())
        assert patched_info["CFBundleIdentifier"] == "com.willxue.pw.weavepivot.dev"
        assert patched_info["CFBundleDisplayName"] == "WeavePivot Dev"
        assert patched_info["CFBundleURLTypes"][0]["CFBundleURLSchemes"] == ["weavepivot-dev"]
        assert patched_info["CFBundleDocumentTypes"][0]["LSHandlerRank"] == "Alternate"
        patched_en = read_localized_info(fake_dev_app / "Contents/Resources/en.lproj/InfoPlist.strings")
        patched_zh = read_localized_info(fake_dev_app / "Contents/Resources/zh-Hans.lproj/InfoPlist.strings")
        assert patched_en["CFBundleDisplayName"] == "WeavePivot Dev"
        assert patched_en["NSCalendarsFullAccessUsageDescription"] == "Calendar permission"
        assert patched_zh["CFBundleDisplayName"] == "织枢 Dev"
        assert patched_zh["NSCalendarsFullAccessUsageDescription"] == "日历权限"

        # 5. Managed pre-commit hook install & remove inside an isolated git repo
        subprocess.run(["git", "init", "-q", str(fake_root)], check=True)
        hook_file = install_hooks(fake_root)
        assert hook_file.is_file()
        assert "scripts/wp.py" in hook_file.read_text(encoding="utf-8")
        assert remove_hooks(fake_root) is True
        assert not hook_file.exists()

    # 6. verify_jade_icons helper parity
    icon_scripts_dir = str(ROOT / ".agents/skills/jade-icons/scripts")
    if icon_scripts_dir not in sys.path:
        sys.path.insert(0, icon_scripts_dir)
    import verify_jade_icons  # type: ignore

    assert verify_jade_icons.dedupe_csv(" pin , copy, pin , , search ") == ["pin", "copy", "search"]
    assert verify_jade_icons.expected_targeted_proofs(36) == ["prod-icon-targeted-review.png"]
    assert verify_jade_icons.expected_targeted_proofs(37) == [
        "prod-icon-targeted-review-p1.png",
        "prod-icon-targeted-review-p2.png",
    ]

    # 7. CLI argument parsing disambiguation (no --self-test collision with `check --self-test`, plus --test-plan)
    parser = build_parser()
    parsed_root = parser.parse_args(["--self-test"])
    assert parsed_root.self_test is True and parsed_root.command is None
    parsed_check = parser.parse_args(["check", "--self-test"])
    assert parsed_check.command == "check" and parsed_check.check_self_test is True and parsed_check.self_test is False
    parsed_verify = parser.parse_args(["verify", "--full", "--test-plan", "coverage"])
    assert parsed_verify.command == "verify" and parsed_verify.full is True and parsed_verify.test_plan == "coverage"
    parsed_local_default = parser.parse_args(["build-local"])
    assert parsed_local_default.variant == "dev" and parsed_local_default.install is False
    parsed_local_install = parser.parse_args(["build-local", "--variant", "dev", "--arch", "host", "--install"])
    assert parsed_local_install.variant == "dev" and parsed_local_install.arch == "host" and parsed_local_install.install is True

    # 8. Versioning helper: tag parsing, pbxproj round-trip, and tag mismatch rejection
    stable_tag = parse_release_tag("v1.2.3")
    assert stable_tag["baseVersion"] == "1.2.3" and stable_tag["prerelease"] is False
    pre_tag = parse_release_tag("v1.2.3-rc.1")
    assert pre_tag["baseVersion"] == "1.2.3" and pre_tag["prerelease"] is True
    with tempfile.TemporaryDirectory() as tmp_str:
        fake_pbx = Path(tmp_str) / "project.pbxproj"
        fake_pbx.write_text(
            "\t\t\t\tCURRENT_PROJECT_VERSION = 100;\n\t\t\t\tMARKETING_VERSION = 1.0.0;\n"
            "\t\t\t\tCURRENT_PROJECT_VERSION = 100;\n\t\t\t\tMARKETING_VERSION = 1.0.0;\n",
            encoding="utf-8",
        )
        updated = set_project_version("1.0.1", bump_build=True, pbxproj_path=fake_pbx, lint=False)
        assert updated["marketingVersion"] == "1.0.1" and updated["buildNumber"] == 101
        matched = verify_tag_matches_project("v1.0.1-beta.1", pbxproj_path=fake_pbx)
        assert matched["prerelease"] is True
        try:
            verify_tag_matches_project("v9.9.9", pbxproj_path=fake_pbx)
            raise AssertionError("Expected mismatch to raise VerificationError")
        except VerificationError:
            pass

    # 9. Release notes appendix rendering (Community Ad-hoc vs Developer ID Notarized)
    sample_artifacts = [
        {
            "name": "WeavePivot-universal.dmg",
            "kind": "dmg",
            "architecture": "universal",
            "sizeBytes": 12 * 1024 * 1024,
            "sha256": "0" * 64,
            "downloadUrl": "https://github.com/primordialweave/WeavePivot/releases/download/v1.0.0/WeavePivot-universal.dmg",
        }
    ]
    adhoc_notes = render_release_notes_appendix(
        version="1.0.0",
        tag="v1.0.0",
        signing_mode="adhoc-hardened",
        repo="primordialweave/WeavePivot",
        artifacts=sample_artifacts,
    )
    assert "xattr -dr com.apple.quarantine" in adhoc_notes and "SHA256SUMS.txt" in adhoc_notes
    assert "brew tap primordialweave/tap" in adhoc_notes and "brew install --cask weavepivot" in adhoc_notes
    assert "GPL-3.0-only" in adhoc_notes and "/tree/v1.0.0" in adhoc_notes
    notarized_notes = render_release_notes_appendix(
        version="1.0.0",
        tag="v1.0.0",
        signing_mode="developer-id-notarized",
        repo="primordialweave/WeavePivot",
        artifacts=sample_artifacts,
    )
    assert "Notarized" in notarized_notes and "com.apple.quarantine" not in notarized_notes
    assert "GPL-3.0-only" in notarized_notes
    with tempfile.TemporaryDirectory() as tmp_str:
        staged_notices = stage_legal_notices(Path(tmp_str) / "pkg")
        assert {p.name for p in staged_notices} == set(DISTRIBUTION_LEGAL_FILES)

    # 10. Scale & size governance audit (passes clean layout, catches oversized Swift/catalog/PNG)
    with tempfile.TemporaryDirectory() as tmp_str:
        fake_root = Path(tmp_str)
        (fake_root / "WeavePivot/App").mkdir(parents=True)
        (fake_root / "Tests/Unit").mkdir(parents=True)
        (fake_root / "WeavePivot/Resources/Assets.xcassets/bg-demo.imageset").mkdir(parents=True)
        (fake_root / "WeavePivot/App/Small.swift").write_text("// ok\n" * 10, encoding="utf-8")
        (fake_root / "Tests/Unit/SmallTests.swift").write_text("// ok\n" * 10, encoding="utf-8")
        (fake_root / "WeavePivot/Resources/Localizable.xcstrings").write_text(
            '{"sourceLanguage":"en","strings":{"a":{}}}\n', encoding="utf-8"
        )
        ok_report = run_size_audit(fake_root, prod_max_lines=20, test_max_lines=20, xcstrings_max_lines=20)
        assert ok_report["passed"] is True, ok_report

        (fake_root / "WeavePivot/App/Bloated.swift").write_text("// bloat\n" * 25, encoding="utf-8")
        (fake_root / "WeavePivot/Resources/Assets.xcassets/bg-demo.imageset/bg.png").write_bytes(b"0" * (300 * 1024))
        bad_report = run_size_audit(fake_root, prod_max_lines=20, test_max_lines=20, xcstrings_max_lines=20)
        assert bad_report["passed"] is False and bad_report["summary"]["errorCount"] == 2, bad_report

    # 11. Logs reach disk before process exit, are sanitized, and retain failure status.
    with tempfile.TemporaryDirectory() as tmp_str:
        log_path = Path(tmp_str) / "stream.log"
        probe = """
import pathlib, sys, time
log = pathlib.Path(sys.argv[1])
print(sys.argv[2], flush=True)
deadline = time.monotonic() + 5
while time.monotonic() < deadline:
    if log.exists() and '<REPO>/probe <UUID>' in log.read_text():
        print('observed live sanitized log', flush=True)
        sys.exit(7)
    time.sleep(0.01)
sys.exit(9)
"""
        code, raw = run_streaming(
            [sys.executable, "-c", probe, str(log_path), f"{ROOT}/probe 12345678-1234-5678-9abc-def012345678"],
            log_path=log_path, echo=False, sanitize=True,
        )
        assert code == 7, (code, raw)
        assert "observed live sanitized log" in log_path.read_text(), raw
        assert str(ROOT) in raw and str(ROOT) not in log_path.read_text()

    # 12. Homebrew Cask extraction & rendering (arch-specific, universal fallback, notarized, validation)
    arch_manifest = {
        "schemaVersion": 1,
        "product": "WeavePivot",
        "version": "0.2.0",
        "tag": "v0.2.0",
        "signingMode": "adhoc-hardened",
        "releaseUrl": "https://github.com/primordialweave/WeavePivot/releases/tag/v0.2.0",
        "artifacts": [
            {"name": "WeavePivot-universal.dmg", "kind": "dmg", "architecture": "universal", "sha256": "1" * 64},
            {"name": "WeavePivot-arm64.dmg", "kind": "dmg", "architecture": "arm64", "sha256": "a" * 64},
            {"name": "WeavePivot-x86_64.dmg", "kind": "dmg", "architecture": "x86_64", "sha256": "b" * 64},
        ],
    }
    arch_inputs = extract_cask_inputs_from_manifest(arch_manifest)
    assert arch_inputs["mode"] == "arch-specific" and arch_inputs["arm64Sha256"] == "a" * 64
    arch_cask = render_homebrew_cask(
        version=arch_inputs["version"],
        arm64_sha256=arch_inputs["arm64Sha256"],
        x86_64_sha256=arch_inputs["x86_64Sha256"],
        signing_mode=arch_inputs["signingMode"],
        repo=arch_inputs["repo"],
    )
    assert 'arch arm: "arm64", intel: "x86_64"' in arch_cask
    assert 'WeavePivot-#{arch}.dmg' in arch_cask
    assert 'depends_on macos: ">= :tahoe"' in arch_cask
    assert 'uninstall quit: "com.willxue.pw.weavepivot"' in arch_cask
    assert "xattr -dr com.apple.quarantine" in arch_cask

    legacy_manifest = {
        "version": "0.1.1",
        "tag": "v0.1.1",
        "signingMode": "adhoc-hardened",
        "releaseUrl": "https://github.com/primordialweave/WeavePivot/releases/tag/v0.1.1",
        "artifacts": [
            {"name": "WeavePivot-v0.1.1-universal.dmg", "kind": "dmg", "sha256": "f" * 64},
        ],
    }
    legacy_inputs = extract_cask_inputs_from_manifest(legacy_manifest)
    assert legacy_inputs["mode"] == "universal" and legacy_inputs["universalSha256"] == "f" * 64
    universal_cask = render_homebrew_cask(
        version=legacy_inputs["version"],
        universal_sha256=legacy_inputs["universalSha256"],
        signing_mode=legacy_inputs["signingMode"],
    )
    assert "arch arm:" not in universal_cask and "WeavePivot-universal.dmg" in universal_cask

    notarized_cask = render_homebrew_cask(
        version="1.0.0",
        arm64_sha256="c" * 64,
        x86_64_sha256="d" * 64,
        signing_mode="developer-id-notarized",
    )
    assert "caveats" not in notarized_cask and "com.apple.quarantine" not in notarized_cask

    try:
        render_homebrew_cask(version="0.1.1", universal_sha256="not-a-sha")
        raise AssertionError("Expected invalid SHA-256 to raise VerificationError")
    except VerificationError:
        pass
    try:
        extract_cask_inputs_from_manifest({**arch_manifest, "tag": "v0.2.0-rc.1"})
        raise AssertionError("Expected prerelease manifest to raise VerificationError")
    except VerificationError:
        pass
    parsed_brew = parser.parse_args(["homebrew", "--manifest", "latest.json", "--validate"])
    assert parsed_brew.command == "homebrew" and parsed_brew.validate is True

    # 8. DMG Finder layout invariants (keeps icon labels above worst-case 124pt chrome fold)
    from wp_lib.dmg_layout import (
        APPLICATIONS_POSITION,
        APP_POSITION,
        BACKGROUND_ASSET,
        HIDDEN_LEGAL_NOTICES,
        ICON_SIZE,
        WINDOW_HEIGHT,
        WINDOW_WIDTH,
        _finder_store,
    )
    assert WINDOW_WIDTH == 660 and WINDOW_HEIGHT == 460
    assert ICON_SIZE == 104
    assert APP_POSITION[1] == APPLICATIONS_POSITION[1]
    max_chrome_viewport_h = WINDOW_HEIGHT - 124  # 28 title + 40 tab + 26 path + 30 status
    label_bottom_y = APP_POSITION[1] + 74        # empirically measured on macOS 26 Finder for 104pt icons
    assert max_chrome_viewport_h - label_bottom_y >= 48, (
        f"DMG icon labels too close to max-chrome bottom fold: {max_chrome_viewport_h - label_bottom_y}pt"
    )
    assert BACKGROUND_ASSET.is_file()
    assert set(HIDDEN_LEGAL_NOTICES) == set(DISTRIBUTION_LEGAL_FILES)
    sample_store = _finder_store(b"alias")
    assert sample_store[4:8] == b"Bud1" and len(sample_store) == 4 + 8192 + 8192

    # 13. Keep a Changelog 1.1.0 bilingual validator & release-notes extractor
    live_cl = validate_changelog(require_version="v0.3.0")
    assert live_cl["releaseCount"] >= 4 and live_cl["matchedVersion"] == "0.3.0", live_cl
    extracted_030 = extract_release_notes("v0.3.0")
    assert "## [0.3.0] - 2026-12-19" in extracted_030 and "### Added" in extracted_030
    assert "**Full Changelog**:" in extracted_030
    with tempfile.TemporaryDirectory() as tmp_str:
        bad_cl = Path(tmp_str) / "CHANGELOG.md"
        bad_cl.write_text(
            "# Changelog\n\n"
            "Based on https://keepachangelog.com/en/1.1.0/ and https://semver.org/spec/v2.0.0.html.\n\n"
            "## [Unreleased]\n\n"
            "## [0.1.0] - 2026-12-07\n\n"
            "### Added\n\n"
            "- English only item without Chinese translation.\n\n"
            "[unreleased]: https://github.com/primordialweave/WeavePivot/compare/v0.1.0...HEAD\n"
            "[0.1.0]: https://github.com/primordialweave/WeavePivot/releases/tag/v0.1.0\n",
            encoding="utf-8",
        )
        try:
            validate_changelog(bad_cl)
            raise AssertionError("Expected monolingual CHANGELOG entry to raise VerificationError")
        except VerificationError:
            pass

        good_cl = Path(tmp_str) / "GOOD_CHANGELOG.md"
        good_cl.write_text(
            "# Changelog\n\n"
            "Based on https://keepachangelog.com/en/1.1.0/ and https://semver.org/spec/v2.0.0.html.\n\n"
            "## [Unreleased]\n\n"
            "## [0.1.0] - 2026-12-07\n\n"
            "### Added\n\n"
            "- **首个版本**：发布织枢首个公开版本。\n"
            "  - **Initial Release**: Publish the first public release of WeavePivot.\n\n"
            "[unreleased]: https://github.com/primordialweave/WeavePivot/compare/v0.1.0...HEAD\n"
            "[0.1.0]: https://github.com/primordialweave/WeavePivot/releases/tag/v0.1.0\n",
            encoding="utf-8",
        )
        assert validate_changelog(good_cl, require_version="v0.1.0")["matchedVersion"] == "0.1.0"
        try:
            validate_changelog(good_cl, require_version="v0.2.0")
            raise AssertionError("Expected missing release version in CHANGELOG to raise VerificationError")
        except VerificationError:
            pass
    parsed_cl = parser.parse_args(["changelog", "--require-version", "v0.3.0"])
    assert parsed_cl.command == "changelog" and parsed_cl.require_version == "v0.3.0"

    # On macOS exercise actual Xcode strings encodings with the same reader used by packaging.
    if sys.platform == "darwin":
        with tempfile.TemporaryDirectory() as temp:
            target = Path(temp) / "InfoPlist.strings"
            sample_info = {"CFBundleDisplayName": "织枢"}
            xml = plistlib.dumps(sample_info)
            for raw in (xml, xml.decode().encode("utf-16"), plistlib.dumps(sample_info, fmt=plistlib.FMT_BINARY)):
                target.write_bytes(raw)
                assert read_localized_info(target) == sample_info
                assert target.read_bytes() == raw
            target.write_bytes(b"<broken")
            try:
                read_localized_info(target)
            except VerificationError:
                pass
            else:
                raise AssertionError("Broken InfoPlist.strings accepted")
    print("wp.py --self-test PASSED.", flush=True)
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="wp.py",
        description="WeavePivot unified Python engineering CLI (stdlib-only).",
    )
    parser.add_argument("--self-test", action="store_true", help="Run deterministic offline self-tests for wp.py and wp_lib.")
    sub = parser.add_subparsers(dest="command")

    p_check = sub.add_parser("check", help="Run the 40-rule engineering standards gate.")
    p_check.add_argument("--self-test", dest="check_self_test", action="store_true", help="Also run negative rule self-tests first.")
    p_check.add_argument("--strict", action="store_true", help="Pass --strict to check-engineering-standards.py.")
    p_check.set_defaults(func=cmd_check)

    p_verify = sub.add_parser("verify", help="Run tiered verification (--quick | --full | --release).")
    tier = p_verify.add_mutually_exclusive_group()
    tier.add_argument("--quick", action="store_true", help="Static gates + incremental SwiftPM Debug build & swift test (default).")
    tier.add_argument("--full", action="store_true", help="Clean SwiftPM Debug/Release + swift test + verify-app.py (XCTest + smoke).")
    tier.add_argument("--release", action="store_true", help="--full + Universal Release Hardened Runtime verification.")
    p_verify.add_argument("--clean", action="store_true", help="Force clean SwiftPM Debug & Release even in --quick mode.")
    p_verify.add_argument("--debug-only", action="store_true", help="Skip SwiftPM Release compilation during clean SwiftPM checks.")
    p_verify.add_argument("--skip-stage1", action="store_true", help="Skip Stage 1 static/CLI checks (when already verified in an upstream CI job).")
    p_verify.add_argument("--incremental", action="store_true", help="Pass --incremental to verify-app / package stages.")
    p_verify.add_argument("--smoke-trials", type=int, default=1, help="Number of --smoke launches in --full/--release (default: 1).")
    p_verify.add_argument(
        "--test-plan",
        choices=("default", "coverage", "tsan"),
        default="default",
        help="Xcode Test Plan for --full/--release (default | coverage | tsan).",
    )
    p_verify.add_argument("--icons", action="store_true", help="Also run Jade dynamic icon verification (--changed).")
    p_verify.add_argument("--skip-tests", action="store_true", help="Skip swift test and forward --skip-tests to verify-app.py.")
    p_verify.add_argument("--allow-swift-warnings", action="store_true", help="Do not fail on Swift compiler warnings.")
    p_verify.set_defaults(func=cmd_verify)

    p_local = sub.add_parser(
        "build-local",
        help="Build isolated WeavePivot Dev.app (default) or prod WeavePivot.app with stable signing & LS sync.",
    )
    p_local.add_argument(
        "--variant",
        choices=("dev", "prod"),
        default="dev",
        help="Build isolated Dev variant (default, com.willxue.pw.weavepivot.dev) or prod variant.",
    )
    p_local.add_argument("--no-dev-ui", action="store_true", help="Disable -DWEAVE_DEV_UI debug tools.")
    p_local.add_argument("--register-only", action="store_true", help="Skip compilation; only clean & sync LaunchServices.")
    p_local.add_argument("--arch", choices=("universal", "host"), default="universal", help="Build universal or host-only slice (default: universal).")
    p_local.add_argument("--sign-identity", default=None, help="Explicit signing identity or '-' for ad-hoc.")
    p_local.add_argument("--install", action="store_true", help="Atomically install built app into /Applications and sync LaunchServices to it.")
    p_local.add_argument("--allow-swift-warnings", action="store_true", help="Do not fail on Swift compiler warnings.")
    p_local.set_defaults(func=cmd_build_local)

    p_pkg = sub.add_parser("package", help="Build once, package three DMG architectures, and write release indexes.")
    p_pkg.add_argument("--zip", action="store_true", help="Create verified WeavePivot-<tag>-universal.zip.")
    p_pkg.add_argument("--dmg", action="store_true", help="Create verified universal, arm64, and x86_64 DMGs with /Applications links.")
    p_pkg.add_argument("--stable-alias", action="store_true", help="Also emit the unversioned ZIP alias when building a ZIP.")
    p_pkg.add_argument("--output-dir", type=Path, default=None, help="Output directory for release artifacts (default: .build/release).")
    p_pkg.add_argument("--derived-data", type=Path, default=None, help="DerivedData directory (default: .build/m0/ReleaseDerivedData).")
    p_pkg.add_argument("--expected-version", default=None, help="Require Info.plist CFBundleShortVersionString to match.")
    p_pkg.add_argument("--tag", default=None, help="Release tag used in the ZIP filename and release metadata (default: v<version>).")
    p_pkg.add_argument("--incremental", action="store_true", help="Reuse DerivedData instead of clean build.")
    p_pkg.add_argument("--distribution", action="store_true", help="Require Developer ID + Apple Notarization.")
    p_pkg.add_argument("--sign-identity", default=None, help="Developer ID identity (or DEVELOPER_ID_SIGNING_IDENTITY env var).")
    p_pkg.add_argument("--notary-profile", default=None, help="notarytool keychain profile (or NOTARY_KEYCHAIN_PROFILE env var).")
    p_pkg.add_argument("--github-repo", default="primordialweave/WeavePivot", help="GitHub owner/repo for download URLs in latest.json.")
    p_pkg.add_argument("--notes-out", type=Path, default=None, help="Optional path for generated release notes appendix Markdown.")
    p_pkg.add_argument("--allow-swift-warnings", action="store_true", help="Do not fail on Swift compiler warnings.")
    p_pkg.set_defaults(func=cmd_package)

    p_brew = sub.add_parser("homebrew", help="Render and validate the Homebrew Cask definition (Casks/weavepivot.rb).")
    p_brew.add_argument("--manifest", type=Path, default=None, help="Path to release latest.json manifest.")
    p_brew.add_argument("--version", default=None, help="Stable SemVer version (X.Y.Z) when not using --manifest.")
    p_brew.add_argument("--arm64-sha256", dest="arm64_sha256", default=None, help="SHA-256 for WeavePivot-arm64.dmg.")
    p_brew.add_argument("--x86-64-sha256", dest="x86_64_sha256", default=None, help="SHA-256 for WeavePivot-x86_64.dmg.")
    p_brew.add_argument("--universal-sha256", dest="universal_sha256", default=None, help="SHA-256 for WeavePivot-universal.dmg.")
    p_brew.add_argument(
        "--signing-mode",
        choices=("adhoc-hardened", "developer-id-notarized"),
        default="adhoc-hardened",
        help="Signing mode used to determine Gatekeeper caveats (default: adhoc-hardened).",
    )
    p_brew.add_argument("--github-repo", default="primordialweave/WeavePivot", help="GitHub owner/repo for download URLs.")
    p_brew.add_argument("--output", type=Path, default=None, help="Write rendered Cask to this path (default: stdout).")
    p_brew.add_argument("--validate", action="store_true", help="Run ruby -c and (if installed) brew style on the generated Cask.")
    p_brew.add_argument("--require-brew", action="store_true", help="Fail --validate if brew is not installed on PATH.")
    p_brew.set_defaults(func=cmd_homebrew)

    p_cl = sub.add_parser(
        "changelog",
        help="Validate Keep a Changelog 1.1.0 bilingual CHANGELOG.md or extract version release notes.",
    )
    p_cl.add_argument("--path", type=Path, default=None, help="Optional path to CHANGELOG.md (default: repo root).")
    p_cl.add_argument(
        "--require-version",
        default=None,
        help="Require a finalized release section for this version or git tag (e.g. v0.3.0 or 0.3.0).",
    )
    p_cl.add_argument(
        "--extract",
        default=None,
        help="Extract curated bilingual release notes for this version or git tag.",
    )
    p_cl.add_argument("--no-heading", action="store_true", help="Omit the '## [X.Y.Z] - YYYY-MM-DD' line when using --extract.")
    p_cl.add_argument("--output", type=Path, default=None, help="Write extracted release notes to this path (default: stdout).")
    p_cl.add_argument("--json", action="store_true", help="Emit machine-readable JSON validation report.")
    p_cl.set_defaults(func=cmd_changelog)

    p_ver = sub.add_parser("version", help="Inspect, update, or tag-validate Xcode MARKETING_VERSION / CURRENT_PROJECT_VERSION.")
    p_ver.add_argument("--set", dest="set_version", default=None, help="Set MARKETING_VERSION across all Xcode configs (SemVer X.Y.Z).")
    p_ver.add_argument("--build", type=int, default=None, help="Set explicit CURRENT_PROJECT_VERSION integer.")
    p_ver.add_argument("--bump-build", action="store_true", help="Increment CURRENT_PROJECT_VERSION by 1.")
    p_ver.add_argument("--check-tag", default=None, help="Verify a release tag (e.g. v1.0.0 or v1.0.0-rc.1) matches MARKETING_VERSION.")
    p_ver.add_argument("--json", action="store_true", help="Emit machine-readable JSON output.")
    p_ver.set_defaults(func=cmd_version)

    p_hooks = sub.add_parser("hooks", help="Install or remove managed Git pre-commit hook.")
    h_grp = p_hooks.add_mutually_exclusive_group()
    h_grp.add_argument("--install", action="store_true", default=True, help="Install managed pre-commit hook (default).")
    h_grp.add_argument("--remove", action="store_true", help="Remove managed pre-commit hook.")
    p_hooks.set_defaults(func=cmd_hooks)

    p_icons = sub.add_parser("icons", help="Run Jade dynamic icon verification.")
    p_icons.add_argument("extra", nargs=argparse.REMAINDER, help="Arguments forwarded to verify_jade_icons.py.")
    p_icons.set_defaults(func=cmd_icons)

    p_plugin = sub.add_parser("plugin", help="Run WeavePivot plugin developer CLI.")
    p_plugin.add_argument("extra", nargs=argparse.REMAINDER, help="Arguments forwarded to weave-plugin.py.")
    p_plugin.set_defaults(func=cmd_plugin)

    p_audit = sub.add_parser("size-audit", help="Audit Swift line budgets, String Catalogs, Assets.xcassets & PoC bloat.")
    p_audit.add_argument("--strict", action="store_true", help="Exit non-zero if any size/line budget error is found.")
    p_audit.add_argument("--json", action="store_true", help="Emit machine-readable JSON report.")
    p_audit.set_defaults(func=cmd_size_audit)

    p_clean = sub.add_parser("clean", help="Safely reclaim local .build/ and poc/*/.build caches.")
    c_grp = p_clean.add_mutually_exclusive_group()
    c_grp.add_argument("--poc-only", action="store_true", help="Only clean poc/*/.build and poc/*/output.")
    c_grp.add_argument("--derived-only", action="store_true", help="Only clean .build caches (preserving .build/WeavePivot.app).")
    c_grp.add_argument("--all", action="store_true", help="Clean all of .build (including .build/WeavePivot.app) and poc caches.")
    p_clean.add_argument("--dry-run", action="store_true", help="List reclaimable paths and sizes without deleting.")
    p_clean.set_defaults(func=cmd_clean)

    return parser


def main(argv: list[str] | None = None) -> int:
    raw_argv = list(sys.argv[1:] if argv is None else argv)

    # Pass-through subcommands forward all flags verbatim (avoids argparse.REMAINDER flag-eating).
    if raw_argv and raw_argv[0] in ("icons", "plugin"):
        extra = raw_argv[1:]
        if extra and extra[0] == "--":
            extra = extra[1:]
        target = (
            ROOT / ".agents/skills/jade-icons/scripts/verify_jade_icons.py"
            if raw_argv[0] == "icons"
            else ROOT / "scripts/weave-plugin.py"
        )
        res = subprocess.run([sys.executable, str(target), *extra], cwd=ROOT)
        return res.returncode

    parser = build_parser()
    args = parser.parse_args(raw_argv)
    if args.command is None and args.self_test:
        return run_self_tests()
    if not getattr(args, "func", None):
        parser.print_help()
        return 0
    try:
        return int(args.func(args))
    except VerificationError as exc:
        print(f"Error: {exc}", file=sys.stderr, flush=True)
        return 1
    except subprocess.CalledProcessError as exc:
        print(f"Command failed (exit {exc.returncode}): {' '.join(map(str, exc.cmd))}", file=sys.stderr, flush=True)
        return exc.returncode or 1


if __name__ == "__main__":
    raise SystemExit(main())
