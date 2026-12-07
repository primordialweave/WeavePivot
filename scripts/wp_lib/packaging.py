"""Release builder & packager supporting both Community Direct Distribution (no Apple Developer account)
and optional Developer ID + Apple Notarization upgrade (ADR-008)."""

from __future__ import annotations

from datetime import datetime, timezone
from pathlib import Path
import hashlib
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile

from . import GITHUB_REPO, REQUIRED_DEPLOYMENT_TARGET, ROOT
from .bundle_verify import (
    VerificationError,
    assert_no_swift_warnings,
    assert_swift6_only,
    clean_derived_data,
    resign_inside_out,
    run_streaming,
    unregister_app_if_present,
    verify_codesign_strict,
    verify_info_plist,
    verify_macho_binaries,
    verify_release_bundle,
)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def build_latest_manifest(
    *,
    version: str,
    tag: str,
    signing_mode: str,
    repo: str,
    artifacts: list[dict[str, object]],
) -> dict[str, object]:
    """Build static JSON metadata consumed by the website and optional user-triggered update checks."""
    return {
        "schemaVersion": 1,
        "product": "WeavePivot",
        "version": version,
        "tag": tag,
        "publishedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "minMacOS": REQUIRED_DEPLOYMENT_TARGET,
        "architectures": ["arm64", "x86_64"],
        "signingMode": signing_mode,
        "releaseUrl": f"https://github.com/{repo}/releases/tag/{tag}",
        "artifacts": artifacts,
    }


def _create_dmg(app_path: Path, output_dmg: Path, *, staging_root: Path) -> None:
    """Create a compressed UDZO .dmg with an /Applications drag-install symlink using native hdiutil."""
    dmg_src = staging_root / "dmg-root"
    if dmg_src.exists():
        shutil.rmtree(dmg_src)
    dmg_src.mkdir(parents=True, exist_ok=True)

    staged_app = dmg_src / app_path.name
    subprocess.run(["ditto", str(app_path), str(staged_app)], check=True)
    (dmg_src / "Applications").symlink_to("/Applications")

    temp_dmg = staging_root / "WeavePivot-temp.dmg"
    if temp_dmg.exists():
        temp_dmg.unlink()

    subprocess.run(
        [
            "hdiutil",
            "create",
            "-volname",
            "WeavePivot",
            "-srcfolder",
            str(dmg_src),
            "-ov",
            "-format",
            "UDZO",
            str(temp_dmg),
        ],
        check=True,
    )

    # Verify DMG image integrity via hdiutil verify
    subprocess.run(["hdiutil", "verify", str(temp_dmg)], check=True)

    output_dmg.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(str(temp_dmg), str(output_dmg))


def package_release(
    *,
    derived_data: Path | None = None,
    output_dir: Path | None = None,
    expected_version: str | None = None,
    tag: str | None = None,
    create_zip: bool = False,
    create_dmg: bool = False,
    stable_alias: bool = False,
    incremental: bool = False,
    distribution: bool = False,
    allow_swift_warnings: bool = False,
    signing_identity: str | None = None,
    notary_profile: str | None = None,
    github_repo: str = GITHUB_REPO,
) -> dict[str, object]:
    """Build Universal Release, verify Hardened Runtime + worker sandbox, and optionally package artifacts."""
    dd = (derived_data or Path(os.environ.get("DERIVED_DATA", str(ROOT / ".build/m0/ReleaseDerivedData")))).resolve()
    out_dir = (output_dir or ROOT / ".build/release").resolve()
    app_path = dd / "Build/Products/Release/WeavePivot.app"

    sign_id = signing_identity if signing_identity is not None else os.environ.get("DEVELOPER_ID_SIGNING_IDENTITY", "")
    notary = notary_profile if notary_profile is not None else os.environ.get("NOTARY_KEYCHAIN_PROFILE", "")
    if notary:
        distribution = True

    if distribution:
        if (not create_zip and not create_dmg) or not sign_id or not notary:
            raise VerificationError(
                "Production Developer ID distribution requires --zip/--dmg, DEVELOPER_ID_SIGNING_IDENTITY, and NOTARY_KEYCHAIN_PROFILE."
            )

    print("[1/4] Building Release Universal Binary (arm64 + x86_64, macOS 26.0+)...", flush=True)
    if incremental:
        print(
            "Note: --incremental enabled; reusing DerivedData (full Swift warning audit skipped for unchanged files).",
            file=sys.stderr,
            flush=True,
        )
        build_actions = ["build"]
    else:
        clean_derived_data(dd)
        build_actions = ["clean", "build"]

    dd.mkdir(parents=True, exist_ok=True)
    build_log_path = dd / "package-release-build.log"
    cmd = [
        "xcodebuild",
        "-project",
        str(ROOT / "WeavePivot.xcodeproj"),
        "-scheme",
        "WeavePivot",
        "-configuration",
        "Release",
        "-derivedDataPath",
        str(dd),
        "ARCHS=arm64 x86_64",
        "ONLY_ACTIVE_ARCH=NO",
        "CODE_SIGNING_ALLOWED=YES",
        *build_actions,
    ]
    code, build_log = run_streaming(cmd, cwd=ROOT, log_path=build_log_path)
    if code != 0:
        raise VerificationError(f"Release xcodebuild failed with exit {code}")

    assert_no_swift_warnings("Release build", build_log, allow_warnings=allow_swift_warnings)
    if not incremental:
        assert_swift6_only("Release build", build_log, incremental=False)

    print("[2/4] Verifying Universal architectures, Version, Hardened Runtime & minimum OS...", flush=True)
    verify_macho_binaries(app_path, require_universal=True, required_minos=REQUIRED_DEPLOYMENT_TARGET)
    info = verify_info_plist(
        app_path,
        expected_version=expected_version or os.environ.get("EXPECTED_VERSION"),
        require_lsui=True,
    )
    app_version = str(info["CFBundleShortVersionString"])
    release_tag = tag or f"v{app_version}"

    if sign_id:
        print("[3/4] Re-signing inside-out with Developer ID + Hardened Runtime...", flush=True)
        resign_inside_out(app_path, sign_id, timestamp=True)
    else:
        print("[3/4] Verifying Community Ad-hoc + Hardened Runtime + Worker Sandbox...", flush=True)

    sign_summary = verify_release_bundle(app_path, distribution=distribution, sign_id=sign_id or None)
    signing_mode = "developer-id-notarized" if distribution else "adhoc-hardened"

    produced_files: list[Path] = []
    manifest_artifacts: list[dict[str, object]] = []

    if create_zip or create_dmg:
        print("[4/4] Packaging distribution artifacts...", flush=True)
        out_dir.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=".weavepivot-package-", dir=str(out_dir)) as tmp_str:
            staging = Path(tmp_str)

            if distribution:
                submission = staging / "submission.zip"
                subprocess.run(["ditto", "-c", "-k", "--keepParent", str(app_path), str(submission)], check=True)
                notary_out = subprocess.check_output(
                    [
                        "xcrun",
                        "notarytool",
                        "submit",
                        str(submission),
                        "--keychain-profile",
                        notary,
                        "--wait",
                        "--output-format",
                        "json",
                    ],
                    text=True,
                )
                notary_status = plistlib.loads(notary_out.encode("utf-8")) if notary_out.lstrip().startswith("<") else json.loads(notary_out)
                status_val = notary_status.get("status") if isinstance(notary_status, dict) else None
                if status_val != "Accepted":
                    raise VerificationError(f"Apple notarization failed with status: {status_val!r}")
                subprocess.run(["xcrun", "stapler", "staple", str(app_path)], check=True)

            if create_zip:
                zip_name = f"WeavePivot-{release_tag}-universal.zip"
                staged_zip = staging / zip_name
                extracted_dir = staging / "extracted"
                subprocess.run(["ditto", "-c", "-k", "--keepParent", str(app_path), str(staged_zip)], check=True)
                subprocess.run(["ditto", "-x", "-k", str(staged_zip), str(extracted_dir)], check=True)
                unpacked_app = extracted_dir / "WeavePivot.app"
                verify_codesign_strict(unpacked_app, deep=True)
                if distribution:
                    subprocess.run(["xcrun", "stapler", "validate", str(unpacked_app)], check=True)
                    subprocess.run(["spctl", "--assess", "--type", "execute", "--verbose=2", str(unpacked_app)], check=True)

                final_zip = out_dir / zip_name
                shutil.move(str(staged_zip), str(final_zip))
                produced_files.append(final_zip)

                if stable_alias:
                    alias_zip = out_dir / "WeavePivot-universal.zip"
                    shutil.copy2(final_zip, alias_zip)
                    produced_files.append(alias_zip)

            if create_dmg:
                dmg_name = f"WeavePivot-{release_tag}-universal.dmg"
                final_dmg = out_dir / dmg_name
                _create_dmg(app_path, final_dmg, staging_root=staging)
                produced_files.append(final_dmg)

                if stable_alias:
                    alias_dmg = out_dir / "WeavePivot-universal.dmg"
                    shutil.copy2(final_dmg, alias_dmg)
                    produced_files.append(alias_dmg)

            checksum_lines: list[str] = []
            for artifact in produced_files:
                digest = sha256_file(artifact)
                checksum_lines.append(f"{digest}  {artifact.name}")
                (artifact.parent / f"{artifact.name}.sha256").write_text(
                    f"{digest}  {artifact.name}\n", encoding="utf-8"
                )
                # Only list versioned canonical files in latest.json (aliases share identical sha256)
                if release_tag in artifact.name:
                    manifest_artifacts.append(
                        {
                            "name": artifact.name,
                            "kind": artifact.suffix.lstrip("."),
                            "sizeBytes": artifact.stat().st_size,
                            "sha256": digest,
                            "downloadUrl": f"https://github.com/{github_repo}/releases/download/{release_tag}/{artifact.name}",
                        }
                    )

            sums_path = out_dir / "SHA256SUMS.txt"
            sums_path.write_text("\n".join(checksum_lines) + "\n", encoding="utf-8")

            manifest = build_latest_manifest(
                version=app_version,
                tag=release_tag,
                signing_mode=signing_mode,
                repo=github_repo,
                artifacts=manifest_artifacts,
            )
            manifest_path = out_dir / "latest.json"
            manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
            print(f"Created release artifacts in {out_dir}:", flush=True)
            for p in [*produced_files, sums_path, manifest_path]:
                print(f"  - {p.name}", flush=True)
    else:
        print("[4/4] Artifact archiving skipped (pass --zip and/or --dmg to package).", flush=True)

    unregister_app_if_present(dd)
    print(f"Release verification complete: {app_path}", flush=True)
    return {
        "appPath": str(app_path),
        "version": app_version,
        "tag": release_tag,
        "signingMode": signing_mode,
        "signing": sign_summary,
        "artifacts": [str(p) for p in produced_files],
    }
