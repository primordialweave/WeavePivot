"""Local Release builder with stable code signing and LaunchServices hygiene.

Solves two macOS TCC / System Settings pitfalls during local development:
  1. Duplicate .app copies across DerivedData/.build cause LaunchServices to resolve
     the bundle ID to an outdated bundle on "Quit & Reopen".
  2. Ad-hoc signing ('-') rotates the CDHash on every rebuild, invalidating Screen Recording
     and Accessibility TCC grants. Using a local self-signed Code Signing certificate in Keychain
     (e.g. "WeavePivot Local") or Apple Development / Developer ID keeps TCC grants stable.
"""

from __future__ import annotations

from pathlib import Path
import os
import shutil
import subprocess
import sys
import tempfile

from . import BUNDLE_IDENTIFIERS, HOST_ARCH, REQUIRED_DEPLOYMENT_TARGET, ROOT
from .bundle_verify import (
    VerificationError,
    assert_no_swift_warnings,
    assert_swift6_only,
    discover_local_signing_identity,
    resign_inside_out,
    run_streaming,
    sync_launch_services,
    unregister_app_if_present,
    verify_macho_binaries,
    verify_release_bundle,
)
from .packaging import sha256_file


def build_local_app(
    *,
    dev_ui: bool = True,
    register_only: bool = False,
    arch_mode: str = "universal",
    sign_identity_override: str | None = None,
    allow_swift_warnings: bool = False,
) -> Path:
    target_app = ROOT / ".build/WeavePivot.app"
    target_dsym = ROOT / ".build/WeavePivot.app.dSYM"
    bundle_id = BUNDLE_IDENTIFIERS["WeavePivot"]

    if register_only:
        sync_launch_services(target_app, bundle_id)
        return target_app

    override = sign_identity_override or os.environ.get("WEAVE_SIGN_IDENTITY")
    sign_id, sign_kind = discover_local_signing_identity(override)

    (ROOT / ".build").mkdir(parents=True, exist_ok=True)
    temp_dd = Path(tempfile.mkdtemp(prefix="weavepivot-local-build-"))
    staging_app: Path | None = None
    prev_app: Path | None = None

    try:
        swift_flags = "$(inherited) -DWEAVE_DEV_UI" if dev_ui else "$(inherited)"
        require_universal = arch_mode == "universal"
        archs_arg = "arm64 x86_64" if require_universal else HOST_ARCH
        only_active = "NO" if require_universal else "YES"

        print(
            f"[1/5] Building Release ({archs_arg}, WEAVE_DEV_UI={int(dev_ui)})...",
            flush=True,
        )
        build_log_path = temp_dd / "xcodebuild-release.log"
        cmd = [
            "xcodebuild",
            "-project",
            str(ROOT / "WeavePivot.xcodeproj"),
            "-scheme",
            "WeavePivot",
            "-configuration",
            "Release",
            "-derivedDataPath",
            str(temp_dd),
            f"ARCHS={archs_arg}",
            f"ONLY_ACTIVE_ARCH={only_active}",
            "CODE_SIGNING_ALLOWED=YES",
            f"OTHER_SWIFT_FLAGS={swift_flags}",
            "build",
        ]
        code, build_log = run_streaming(cmd, cwd=ROOT, log_path=build_log_path)
        if code != 0:
            raise VerificationError(f"Local Release xcodebuild failed with exit {code}")

        assert_no_swift_warnings("Local Release build", build_log, allow_warnings=allow_swift_warnings)
        assert_swift6_only("Local Release build", build_log, incremental=False)

        built_app = temp_dd / "Build/Products/Release/WeavePivot.app"
        built_dsym = temp_dd / "Build/Products/Release/WeavePivot.app.dSYM"
        unregister_app_if_present(built_app)

        print(f"[2/5] Signing bundle (mode: {sign_kind})...", flush=True)
        if sign_id == "-":
            print(
                "Warning: No signing certificate found in Keychain (Developer ID / Apple Development / self-signed 'WeavePivot*').\n"
                "         Falling back to ad-hoc signing ('-'); macOS TCC permissions will reset on each rebuild.\n"
                "         Tip: Create a free local 'WeavePivot Local' Code Signing cert in Keychain Access to keep TCC stable.",
                file=sys.stderr,
                flush=True,
            )
        else:
            resign_inside_out(
                built_app,
                sign_id,
                timestamp=(sign_kind == "developer-id"),
            )

        print(
            "[3/5] Verifying architectures, minos 26.0, Hardened Runtime, Worker sandbox & Designated Requirement...",
            flush=True,
        )
        verify_macho_binaries(
            built_app,
            require_universal=require_universal,
            required_minos=REQUIRED_DEPLOYMENT_TARGET,
        )
        summary = verify_release_bundle(built_app, distribution=False, sign_id=sign_id)
        if sign_id != "-":
            print(
                f"    Signed with: {summary['authority']} (TeamIdentifier={summary['teamIdentifier']}, stable non-cdhash DR)",
                flush=True,
            )

        print(f"[4/5] Atomically installing into {target_app}...", flush=True)
        pid = os.getpid()
        staging_app = ROOT / f".build/.WeavePivot.app.staging.{pid}"
        prev_app = ROOT / f".build/.WeavePivot.app.prev.{pid}"
        subprocess.run(["ditto", str(built_app), str(staging_app)], check=True)
        if target_app.exists():
            target_app.rename(prev_app)
        staging_app.rename(target_app)
        staging_app = None

        if prev_app.exists():
            unregister_app_if_present(prev_app)
            shutil.rmtree(prev_app)
            prev_app = None

        if built_dsym.is_dir():
            if target_dsym.exists():
                shutil.rmtree(target_dsym)
            subprocess.run(["ditto", str(built_dsym), str(target_dsym)], check=True)

        print("[5/5] Syncing LaunchServices database...", flush=True)
        sync_launch_services(target_app, bundle_id)

        digest = sha256_file(target_app / "Contents/MacOS/WeavePivot")
        print(f"Done: {target_app}", flush=True)
        print(f"Binary SHA-256: {digest}", flush=True)

        running = subprocess.run(
            ["pgrep", "-f", str(target_app / "Contents/MacOS/WeavePivot")],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        if running.returncode == 0 and running.stdout.strip():
            pids = " ".join(running.stdout.split())
            print(
                f"\nNotice: A previous WeavePivot process is still running (PID: {pids}).\n"
                f"        Quit it (⌘Q / menu bar Quit) and relaunch {target_app} so macOS loads the new binary.",
                flush=True,
            )
        return target_app
    finally:
        unregister_app_if_present(temp_dd)
        shutil.rmtree(temp_dd, ignore_errors=True)
        for leftover in (staging_app, prev_app):
            if leftover and leftover.exists():
                unregister_app_if_present(leftover)
                shutil.rmtree(leftover, ignore_errors=True)
