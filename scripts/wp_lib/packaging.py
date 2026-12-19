"""Release builder & packager supporting both Community Direct Distribution (no Apple Developer account)
and optional Developer ID + Apple Notarization upgrade (ADR-008)."""

from __future__ import annotations

from datetime import datetime, timezone
from pathlib import Path
import hashlib
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile

from . import (
    GITHUB_REPO,
    HOMEBREW_CASK_TOKEN,
    HOMEBREW_TAP_NAME,
    REQUIRED_DEPLOYMENT_TARGET,
    ROOT,
)
from .changelog import default_changelog_path, extract_release_notes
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
from .dmg_layout import build_finder_dmg_image, verify_finder_layout
from .versioning import parse_release_tag

DISTRIBUTION_LEGAL_FILES: tuple[str, ...] = (
    "LICENSE",
    "NOTICE",
    "THIRD_PARTY_NOTICES.md",
)
DMG_ARCHITECTURES = ("universal", "arm64", "x86_64")


def stage_legal_notices(dest_dir: Path, *, root: Path = ROOT) -> list[Path]:
    """Copy required GPL-3.0-only / attribution / third-party notices alongside packaged binaries."""
    staged: list[Path] = []
    dest_dir.mkdir(parents=True, exist_ok=True)
    for rel_name in DISTRIBUTION_LEGAL_FILES:
        src = root / rel_name
        if not src.is_file():
            raise VerificationError(f"Missing required distribution legal notice: {src}")
        dst = dest_dir / rel_name
        shutil.copy2(src, dst)
        staged.append(dst)
    return staged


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
    notes: str | None = None,
) -> dict[str, object]:
    """Build static JSON metadata consumed by the website and optional user-triggered update checks."""
    manifest: dict[str, object] = {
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
    if notes is not None:
        cleaned_notes = notes.strip()
        if cleaned_notes:
            manifest["notes"] = cleaned_notes
    return manifest


def render_release_notes_appendix(
    *,
    version: str,
    tag: str,
    signing_mode: str,
    repo: str,
    artifacts: list[dict[str, object]],
) -> str:
    """Render bilingual download, checksum, and macOS first-run guidance for GitHub Releases."""
    lines: list[str] = [
        "## 安装包与校验（Downloads & Verification）",
        "",
        f"- **版本（Version）**：`{version}` (`{tag}`)",
        f"- **系统要求（Requirements）**：macOS `{REQUIRED_DEPLOYMENT_TARGET}+`。Apple 芯片选 `arm64`，Intel 芯片选 `x86_64`，通用包支持两种芯片。",
        "- **隐私与安全（Privacy & Security）**：核心功能本地运行。Release 启用 Hardened Runtime，`WeaveJSCWorker` 启用 macOS App Sandbox。",
        "",
    ]

    if artifacts:
        lines.extend(
            [
                "| 文件（Artifact） | 大小（Size） | SHA-256 |",
                "| --- | --- | --- |",
            ]
        )
        for item in artifacts:
            name = str(item["name"])
            size_mib = int(item["sizeBytes"]) / (1024 * 1024)
            digest = str(item["sha256"])
            url = str(item.get("downloadUrl", f"https://github.com/{repo}/releases/download/{tag}/{name}"))
            lines.append(f"| [`{name}`]({url}) | {size_mib:.2f} MiB | `{digest}` |")
        lines.append("")

    lines.extend(
        [
            "### Homebrew 安装与升级（Install or Upgrade via Homebrew）",
            "```bash",
            f"brew tap {HOMEBREW_TAP_NAME}",
            f"brew install --cask {HOMEBREW_CASK_TOKEN}",
            "```",
            "已安装用户可通过 `brew upgrade --cask weavepivot` 升级至最新正式版。",
            "",
            "### 校验文件完整性（Verify Checksums）",
            "```bash",
            "shasum -a 256 -c SHA256SUMS.txt",
            "```",
            "",
        ]
    )

    if signing_mode == "developer-id-notarized":
        lines.extend(
            [
                "### 签名状态（Signing）",
                "- 本版本已通过 Apple Developer ID 签名与公证（Notarized），下载后拖入 `/Applications/` 即可直接打开。",
                "",
            ]
        )
    else:
        lines.extend(
            [
                "### 首次打开说明（macOS Gatekeeper · Community Direct Build）",
                "本版本为社区直发包（Ad-hoc + Hardened Runtime，未接入 Apple Developer ID 付费公证）。首次从浏览器下载打开时，macOS 可能提示「无法验证开发者」或「已损坏」。核对上方 SHA-256 无误后，请按以下任一方式放行：",
                "",
                "1. 打开 `.dmg`，将 `WeavePivot.app` 拖入 `/Applications/`；",
                "2. **方式 A（系统设置）**：打开 **系统设置 → 隐私与安全性 → 安全性**，点击 **仍要打开（Open Anyway）**；",
                "3. **方式 B（终端命令）**：移除浏览器下载隔离属性：",
                "   ```bash",
                "   xattr -dr com.apple.quarantine /Applications/WeavePivot.app",
                "   ```",
                "",
            ]
        )

    lines.extend(
        [
            "### 开源许可与对应源码（License & Corresponding Source）",
            f"- 软件源码与技术文档采用 **GPL-3.0-only** 开源许可；安装包内已随附 `LICENSE`、`NOTICE` 与 `THIRD_PARTY_NOTICES.md`。",
            f"- 本版本对应源码（Corresponding Source）：`https://github.com/{repo}/tree/{tag}`",
            f"- 独立品牌标识与指定视觉资产受 `TRADEMARKS.md` 与 `ASSET_LICENSE.md` 保护，不限制 GPL 代码的合法使用与再分发。",
            "",
            "### 官网与固定下载地址（Stable Links）",
            f"- 通用版：`https://github.com/{repo}/releases/latest/download/WeavePivot-universal.dmg`",
            f"- Apple 芯片版：`https://github.com/{repo}/releases/latest/download/WeavePivot-arm64.dmg`",
            f"- Intel 芯片版：`https://github.com/{repo}/releases/latest/download/WeavePivot-x86_64.dmg`",
            f"- 最新版本元数据：`https://github.com/{repo}/releases/latest/download/latest.json`",
            "",
        ]
    )
    return "\n".join(lines)


def _create_dmg(app_path: Path, output_dmg: Path, *, staging_root: Path) -> None:
    """Stage the drag-to-install contents and build the Finder disk image."""
    dmg_src = staging_root / "dmg-root"
    if dmg_src.exists():
        shutil.rmtree(dmg_src)
    dmg_src.mkdir(parents=True, exist_ok=True)

    staged_app = dmg_src / app_path.name
    subprocess.run(["ditto", str(app_path), str(staged_app)], check=True)
    (dmg_src / "Applications").symlink_to("/Applications")
    stage_legal_notices(dmg_src)

    build_finder_dmg_image(dmg_src, output_dmg)


def _notarize(artifact: Path, *, profile: str) -> None:
    result = subprocess.check_output(
        ["xcrun", "notarytool", "submit", str(artifact), "--keychain-profile", profile,
         "--wait", "--output-format", "json"],
        text=True,
    )
    status = json.loads(result).get("status")
    if status != "Accepted":
        raise VerificationError(f"Apple notarization failed for {artifact.name}: {status!r}")


def _notarize_app(app_path: Path, *, profile: str, staging_root: Path) -> None:
    submission = staging_root / "submission.zip"
    subprocess.run(["ditto", "-c", "-k", "--keepParent", str(app_path), str(submission)], check=True)
    _notarize(submission, profile=profile)
    subprocess.run(["xcrun", "stapler", "staple", str(app_path)], check=True)
    submission.unlink()


def _make_thin_bundle(universal: Path, destination: Path, *, architecture: str, identity: str) -> None:
    """Copy and thin the app and embedded executable code from one universal build."""
    subprocess.run(["ditto", str(universal), str(destination)], check=True)
    macos_dir = destination / "Contents/MacOS"
    for executable in sorted(macos_dir.iterdir()) + sorted((destination / "Contents/Frameworks").glob("*.dylib")):
        if not executable.is_file():
            continue
        with tempfile.TemporaryDirectory(prefix=".slice-", dir=destination.parent) as tmp_dir:
            thinned = Path(tmp_dir) / executable.name
            subprocess.run(["lipo", str(executable), "-thin", architecture, "-o", str(thinned)], check=True)
            thinned.chmod(stat.S_IMODE(executable.stat().st_mode))
            thinned.replace(executable)
    resign_inside_out(destination, identity, timestamp=identity != "-")


def _verify_archived_app(
    directory: Path,
    *,
    architecture: str,
    expected_version: str,
    distribution: bool,
    sign_id: str | None,
) -> None:
    app = directory / "WeavePivot.app"
    verify_info_plist(app, expected_version=expected_version, require_lsui=True)
    verify_macho_binaries(
        app,
        require_universal=architecture == "universal",
        required_architectures=None if architecture == "universal" else (architecture,),
    )
    verify_release_bundle(app, distribution=distribution, sign_id=sign_id)
    for notice in DISTRIBUTION_LEGAL_FILES:
        if not (directory / notice).is_file():
            raise VerificationError(f"Distribution archive missing legal notice: {notice}")
    if distribution:
        subprocess.run(["xcrun", "stapler", "validate", str(app)], check=True)
        subprocess.run(["spctl", "--assess", "--type", "execute", "--verbose=2", str(app)], check=True)


def _verify_dmg(
    dmg: Path,
    mount: Path,
    *,
    architecture: str,
    expected_version: str,
    distribution: bool,
    sign_id: str | None,
) -> None:
    """Verify final image integrity and test the bundle as mounted read-only."""
    subprocess.run(["hdiutil", "verify", str(dmg)], check=True)
    mount.mkdir()
    subprocess.run(
        ["hdiutil", "attach", str(dmg), "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", str(mount)],
        check=True,
    )
    try:
        applications = mount / "Applications"
        if not applications.is_symlink() or os.readlink(applications) != "/Applications":
            raise VerificationError(f"DMG missing the Applications drag destination: {dmg.name}")
        verify_finder_layout(mount)
        _verify_archived_app(
            mount, architecture=architecture, expected_version=expected_version,
            distribution=distribution, sign_id=sign_id,
        )
    finally:
        detached = subprocess.run(["hdiutil", "detach", str(mount)], check=False)
        if detached.returncode != 0:
            subprocess.run(["hdiutil", "detach", str(mount), "-force"], check=True)


def stage_release_asset_indexes(
    canonical_artifacts: list[tuple[Path, str]], *, staging: Path, tag: str, repo: str, stable_alias: bool,
) -> tuple[list[Path], list[Path], list[dict[str, object]]]:
    """Write the optional ZIP alias, per-file SHA-256 sidecars, and the aggregate checksum list."""
    artifacts: list[Path] = []
    indexes: list[Path] = []
    metadata: list[dict[str, object]] = []
    checksums: list[str] = []
    for artifact, architecture in canonical_artifacts:
        digest = sha256_file(artifact)
        metadata.append({
            "name": artifact.name,
            "kind": artifact.suffix.lstrip("."),
            "architecture": architecture,
            "sizeBytes": artifact.stat().st_size,
            "sha256": digest,
            "downloadUrl": f"https://github.com/{repo}/releases/download/{tag}/{artifact.name}",
        })
        paths = [artifact]
        if stable_alias and artifact.suffix == ".zip":
            alias = staging / f"WeavePivot-{architecture}{artifact.suffix}"
            shutil.copy2(artifact, alias)
            paths.append(alias)
        for path in paths:
            artifacts.append(path)
            line = f"{digest}  {path.name}\n"
            checksums.append(line)
            sidecar = staging / f"{path.name}.sha256"
            sidecar.write_text(line, encoding="utf-8")
            indexes.append(sidecar)
    checksum_file = staging / "SHA256SUMS.txt"
    checksum_file.write_text("".join(checksums), encoding="utf-8")
    indexes.append(checksum_file)
    return artifacts, indexes, metadata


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
    notes_out: Path | None = None,
) -> dict[str, object]:
    """Build once, then verify and package universal and architecture-specific DMGs."""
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
    else:
        clean_derived_data(dd)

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
        "COMPILER_INDEX_STORE_ENABLE=NO",
        "build",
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
    tag_info = parse_release_tag(tag or f"v{app_version}")
    release_tag = str(tag_info["tag"])
    if tag_info["baseVersion"] != app_version:
        raise VerificationError(f"Release tag {release_tag} does not match bundle version {app_version}.")

    if sign_id:
        print("[3/4] Re-signing inside-out with Developer ID + Hardened Runtime...", flush=True)
        resign_inside_out(app_path, sign_id, timestamp=True)
    else:
        print("[3/4] Verifying Community Ad-hoc + Hardened Runtime + Worker Sandbox...", flush=True)

    sign_summary = verify_release_bundle(app_path, distribution=distribution, sign_id=sign_id or None)
    signing_mode = "developer-id-notarized" if distribution else "adhoc-hardened"

    produced_files: list[Path] = []
    unregister_app_if_present(dd)

    if create_zip or create_dmg:
        print("[4/4] Packaging distribution artifacts...", flush=True)
        out_dir.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=".weavepivot-package-", dir=str(out_dir)) as tmp_str:
            staging = Path(tmp_str)
            canonical_artifacts: list[tuple[Path, str]] = []
            bundles = {"universal": app_path}

            if create_dmg:
                for architecture in DMG_ARCHITECTURES[1:]:
                    slice_dir = staging / architecture
                    slice_dir.mkdir()
                    variant = slice_dir / app_path.name
                    _make_thin_bundle(app_path, variant, architecture=architecture, identity=sign_id or "-")
                    bundles[architecture] = variant

            if distribution:
                for bundle in bundles.values():
                    _notarize_app(bundle, profile=notary, staging_root=staging)

            if create_zip:
                zip_name = f"WeavePivot-{release_tag}-universal.zip"
                staged_zip = staging / zip_name
                zip_root = staging / "zip-root"
                zip_root.mkdir(parents=True, exist_ok=True)
                subprocess.run(["ditto", str(app_path), str(zip_root / app_path.name)], check=True)
                stage_legal_notices(zip_root)
                extracted_dir = staging / "extracted"
                subprocess.run(["ditto", "-c", "-k", str(zip_root), str(staged_zip)], check=True)
                subprocess.run(["ditto", "-x", "-k", str(staged_zip), str(extracted_dir)], check=True)
                _verify_archived_app(
                    extracted_dir, architecture="universal", expected_version=app_version,
                    distribution=distribution, sign_id=sign_id or None,
                )
                canonical_artifacts.append((staged_zip, "universal"))

            if create_dmg:
                for architecture in DMG_ARCHITECTURES:
                    staged_dmg = staging / f"WeavePivot-{architecture}.dmg"
                    _create_dmg(bundles[architecture], staged_dmg, staging_root=staging)
                    if distribution:
                        subprocess.run(["codesign", "--timestamp", "--sign", sign_id, str(staged_dmg)], check=True)
                        _notarize(staged_dmg, profile=notary)
                        subprocess.run(["xcrun", "stapler", "staple", str(staged_dmg)], check=True)
                        subprocess.run(["xcrun", "stapler", "validate", str(staged_dmg)], check=True)
                        verify_codesign_strict(staged_dmg, deep=False)
                    _verify_dmg(
                        staged_dmg, staging / f"mount-{architecture}", architecture=architecture,
                        expected_version=app_version, distribution=distribution, sign_id=sign_id or None,
                    )
                    canonical_artifacts.append((staged_dmg, architecture))

            staged_artifacts, indexes, manifest_artifacts = stage_release_asset_indexes(
                canonical_artifacts, staging=staging, tag=release_tag, repo=github_repo, stable_alias=stable_alias,
            )

            changelog_excerpt_path = out_dir / "RELEASE_CHANGELOG.md"
            changelog_excerpt_text: str | None = None
            if default_changelog_path().is_file():
                try:
                    changelog_excerpt_text = extract_release_notes(release_tag)
                except VerificationError:
                    changelog_excerpt_text = None

            manifest = build_latest_manifest(
                version=app_version,
                tag=release_tag,
                signing_mode=signing_mode,
                repo=github_repo,
                artifacts=manifest_artifacts,
                notes=changelog_excerpt_text,
            )
            manifest_path = staging / "latest.json"
            manifest_path.write_text(
                json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
                encoding="utf-8",
            )

            appendix_text = render_release_notes_appendix(
                version=app_version,
                tag=release_tag,
                signing_mode=signing_mode,
                repo=github_repo,
                artifacts=manifest_artifacts,
            )
            appendix_path = notes_out.resolve() if notes_out is not None else out_dir / "RELEASE_NOTES_APPENDIX.md"
            appendix_path.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(prefix=".weavepivot-notes-", dir=appendix_path.parent) as notes_tmp:
                staged_notes = Path(notes_tmp) / appendix_path.name
                staged_notes.write_text(appendix_text, encoding="utf-8")
                staged_changelog: Path | None = None
                if changelog_excerpt_text is not None:
                    staged_changelog = Path(notes_tmp) / changelog_excerpt_path.name
                    staged_changelog.write_text(changelog_excerpt_text, encoding="utf-8")
                # Keep the previous release intact until all individual archives pass verification.
                for source in (*staged_artifacts, *indexes, manifest_path):
                    source.replace(out_dir / source.name)
                staged_notes.replace(appendix_path)
                if staged_changelog is not None:
                    staged_changelog.replace(changelog_excerpt_path)
            produced_files = [out_dir / artifact.name for artifact in staged_artifacts]

            summary_files = [*produced_files, out_dir / "SHA256SUMS.txt", out_dir / manifest_path.name, appendix_path]
            if changelog_excerpt_text is not None:
                summary_files.append(changelog_excerpt_path)
            print(f"Created release artifacts in {out_dir}:", flush=True)
            for p in summary_files:
                print(f"  - {p.name}", flush=True)
    else:
        print("[4/4] Artifact archiving skipped (pass --zip and/or --dmg to package).", flush=True)

    print(f"Release verification complete: {app_path}", flush=True)
    return {
        "appPath": str(app_path),
        "version": app_version,
        "tag": release_tag,
        "signingMode": signing_mode,
        "signing": sign_summary,
        "artifacts": [str(p) for p in produced_files],
    }
