"""Homebrew Cask generator and validator for WeavePivot releases (stdlib-only)."""

from __future__ import annotations

from pathlib import Path
import json
import re
import shutil
import subprocess
import tempfile
from typing import Any

from . import (
    BUNDLE_IDENTIFIERS,
    GITHUB_REPO,
    HOMEBREW_CASK_TOKEN,
    HOMEBREW_TAP_NAME,
    HOMEBREW_TAP_REPO,
)
from .bundle_verify import VerificationError
from .versioning import SEMVER_RE, parse_release_tag

SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
GITHUB_REPO_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
RELEASE_URL_REPO_RE = re.compile(r"^https://github\.com/([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/releases/")

HOMEBREW_MIN_MACOS_SYMBOL = ":tahoe"
HOMEBREW_CASK_DESC = "Productivity hub for clipboard history, capture, file staging, and workflows"

ZAP_TRASH_PATHS: tuple[str, ...] = (
    "~/Library/Application Support/WeavePivot",
    "~/Library/Caches/com.willxue.pw.weavepivot",
    "~/Library/Caches/WeavePivot",
    "~/Library/Containers/com.willxue.pw.weavepivot.jscworker",
    "~/Library/Preferences/com.willxue.pw.weavepivot.plist",
    "~/Library/Saved Application State/com.willxue.pw.weavepivot.savedState",
)


def _validate_sha256(value: str, label: str) -> str:
    digest = value.strip().lower()
    if not SHA256_RE.match(digest):
        raise VerificationError(
            f"Invalid SHA-256 digest for {label}: {value!r} (expected 64 lowercase hex characters)."
        )
    return digest


def _validate_repo(repo: str) -> str:
    cleaned = repo.strip()
    if not GITHUB_REPO_RE.match(cleaned):
        raise VerificationError(f"Invalid GitHub repository {repo!r}. Expected owner/repo.")
    return cleaned


def _validate_version(version: str) -> str:
    cleaned = version.strip().lstrip("v")
    if not SEMVER_RE.match(cleaned):
        raise VerificationError(
            f"Invalid Homebrew Cask version {version!r}. Expected stable SemVer X.Y.Z (e.g. 0.1.1)."
        )
    return cleaned


def _infer_dmg_architecture(item: dict[str, Any]) -> str | None:
    arch = item.get("architecture")
    if isinstance(arch, str) and arch in {"arm64", "x86_64", "universal"}:
        return arch
    name = str(item.get("name", ""))
    for candidate in ("arm64", "x86_64", "universal"):
        if name.endswith(f"-{candidate}.dmg"):
            return candidate
    return None


def _extract_repo_from_manifest(manifest: dict[str, Any]) -> str:
    release_url = str(manifest.get("releaseUrl", ""))
    match = RELEASE_URL_REPO_RE.match(release_url)
    if match:
        return match.group(1)
    for item in manifest.get("artifacts", []) or []:
        if isinstance(item, dict):
            dl_match = RELEASE_URL_REPO_RE.match(str(item.get("downloadUrl", "")))
            if dl_match:
                return dl_match.group(1)
    return GITHUB_REPO


def extract_cask_inputs_from_manifest(manifest: dict[str, Any]) -> dict[str, Any]:
    """Extract validated Homebrew Cask inputs from a release latest.json manifest.

    Prefers architecture-specific arm64 + x86_64 DMGs when both are present, and falls back
    to the universal DMG for legacy releases (such as v0.1.1).
    """
    tag_raw = str(manifest.get("tag", "")).strip()
    if not tag_raw:
        raise VerificationError("Release manifest missing required 'tag' field.")
    tag_info = parse_release_tag(tag_raw)
    if tag_info["prerelease"]:
        raise VerificationError(
            f"Refusing to generate stable Homebrew Cask from prerelease tag {tag_raw!r}."
        )
    version = _validate_version(str(manifest.get("version", tag_info["baseVersion"])))
    if version != tag_info["baseVersion"]:
        raise VerificationError(
            f"Manifest version {version!r} disagrees with tag {tag_raw!r}."
        )

    artifacts = manifest.get("artifacts")
    if not isinstance(artifacts, list) or not artifacts:
        raise VerificationError("Release manifest contains no artifacts.")

    dmgs_by_arch: dict[str, dict[str, Any]] = {}
    for item in artifacts:
        if not isinstance(item, dict):
            continue
        if item.get("kind") != "dmg":
            continue
        arch = _infer_dmg_architecture(item)
        if arch:
            dmgs_by_arch[arch] = item

    repo = _validate_repo(_extract_repo_from_manifest(manifest))
    signing_mode = str(manifest.get("signingMode", "adhoc-hardened")).strip() or "adhoc-hardened"

    if "arm64" in dmgs_by_arch and "x86_64" in dmgs_by_arch:
        return {
            "version": version,
            "repo": repo,
            "signingMode": signing_mode,
            "mode": "arch-specific",
            "arm64Sha256": _validate_sha256(str(dmgs_by_arch["arm64"].get("sha256", "")), "arm64 DMG"),
            "x86_64Sha256": _validate_sha256(str(dmgs_by_arch["x86_64"].get("sha256", "")), "x86_64 DMG"),
            "universalSha256": None,
        }

    if "universal" in dmgs_by_arch:
        return {
            "version": version,
            "repo": repo,
            "signingMode": signing_mode,
            "mode": "universal",
            "arm64Sha256": None,
            "x86_64Sha256": None,
            "universalSha256": _validate_sha256(
                str(dmgs_by_arch["universal"].get("sha256", "")),
                "universal DMG",
            ),
        }

    raise VerificationError(
        "Release manifest has neither an arm64/x86_64 DMG pair nor a universal DMG."
    )


def render_homebrew_cask(
    *,
    version: str,
    arm64_sha256: str | None = None,
    x86_64_sha256: str | None = None,
    universal_sha256: str | None = None,
    signing_mode: str = "adhoc-hardened",
    repo: str = GITHUB_REPO,
) -> str:
    """Render a brew-style compliant Homebrew Cask definition for WeavePivot."""
    clean_version = _validate_version(version)
    clean_repo = _validate_repo(repo)
    bundle_id = BUNDLE_IDENTIFIERS["WeavePivot"]

    has_arch_pair = arm64_sha256 is not None or x86_64_sha256 is not None
    if has_arch_pair:
        if not arm64_sha256 or not x86_64_sha256:
            raise VerificationError(
                "Both arm64_sha256 and x86_64_sha256 must be provided for architecture-specific Casks."
            )
        arm_digest = _validate_sha256(arm64_sha256, "arm64 DMG")
        intel_digest = _validate_sha256(x86_64_sha256, "x86_64 DMG")
        header_lines = [
            f'cask "{HOMEBREW_CASK_TOKEN}" do',
            '  arch arm: "arm64", intel: "x86_64"',
            "",
            f'  version "{clean_version}"',
            f'  sha256 arm:   "{arm_digest}",',
            f'         intel: "{intel_digest}"',
            "",
            f'  url "https://github.com/{clean_repo}/releases/download/v#{{version}}/WeavePivot-#{{arch}}.dmg"',
        ]
    elif universal_sha256:
        univ_digest = _validate_sha256(universal_sha256, "universal DMG")
        header_lines = [
            f'cask "{HOMEBREW_CASK_TOKEN}" do',
            f'  version "{clean_version}"',
            f'  sha256 "{univ_digest}"',
            "",
            f'  url "https://github.com/{clean_repo}/releases/download/v#{{version}}/WeavePivot-universal.dmg"',
        ]
    else:
        raise VerificationError(
            "Provide either (arm64_sha256 and x86_64_sha256) or universal_sha256."
        )

    lines: list[str] = [
        *header_lines,
        '  name "WeavePivot"',
        '  name "织枢"',
        f'  desc "{HOMEBREW_CASK_DESC}"',
        f'  homepage "https://github.com/{clean_repo}"',
        "",
        "  livecheck do",
        "    url :url",
        "    strategy :github_latest",
        "  end",
        "",
        f"  depends_on macos: \">= {HOMEBREW_MIN_MACOS_SYMBOL}\"",
        "",
        '  app "WeavePivot.app"',
        "",
        f'  uninstall quit: "{bundle_id}"',
        "",
        "  zap trash: [",
        *(f'    "{path}",' for path in ZAP_TRASH_PATHS),
        "  ]",
    ]

    if signing_mode != "developer-id-notarized":
        lines.extend(
            [
                "",
                "  caveats <<~EOS",
                "    WeavePivot community builds use ad-hoc code signing with Hardened Runtime",
                "    and are not yet Apple Developer ID notarized. If macOS Gatekeeper blocks",
                "    the first launch, approve it in System Settings -> Privacy & Security or run:",
                "",
                '      xattr -dr com.apple.quarantine "#{appdir}/WeavePivot.app"',
                "  EOS",
            ]
        )

    lines.append("end")
    return "\n".join(lines) + "\n"


def generate_cask_from_manifest(
    manifest_path: Path,
    *,
    output_path: Path | None = None,
) -> tuple[str, dict[str, Any]]:
    """Load latest.json, render the Cask, and optionally write it atomically to disk."""
    if not manifest_path.is_file():
        raise VerificationError(f"Release manifest not found: {manifest_path}")
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise VerificationError(f"Invalid JSON in release manifest {manifest_path}: {exc}") from exc

    inputs = extract_cask_inputs_from_manifest(manifest)
    cask_text = render_homebrew_cask(
        version=inputs["version"],
        arm64_sha256=inputs["arm64Sha256"],
        x86_64_sha256=inputs["x86_64Sha256"],
        universal_sha256=inputs["universalSha256"],
        signing_mode=inputs["signingMode"],
        repo=inputs["repo"],
    )

    if output_path is not None:
        write_cask_atomic(cask_text, output_path)

    return cask_text, inputs


def write_cask_atomic(cask_text: str, output_path: Path) -> None:
    """Atomically write a generated Cask file to disk."""
    output_path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".weavepivot-cask-", dir=output_path.parent) as tmp_dir:
        staged = Path(tmp_dir) / output_path.name
        staged.write_text(cask_text, encoding="utf-8")
        staged.replace(output_path)


def validate_cask_file(cask_path: Path, *, require_brew: bool = False) -> None:
    """Validate Ruby syntax and (when Homebrew is installed) brew style compliance."""
    if not cask_path.is_file():
        raise VerificationError(f"Cask file not found for validation: {cask_path}")

    ruby = shutil.which("ruby")
    if ruby:
        res = subprocess.run([ruby, "-c", str(cask_path)], capture_output=True, text=True)
        if res.returncode != 0:
            raise VerificationError(
                f"Ruby syntax check failed for {cask_path}: {(res.stderr or res.stdout).strip()}"
            )

    brew = shutil.which("brew")
    if not brew:
        if require_brew:
            raise VerificationError("Homebrew (`brew`) is not installed on PATH.")
        return

    # Homebrew's RuboCop configuration matches `**/Casks/*.rb` and excludes dot-prefixed ancestor directories.
    is_visible_casks_dir = (
        cask_path.parent.name == "Casks"
        and not any(part.startswith(".") for part in cask_path.resolve().parts)
    )
    if is_visible_casks_dir:
        res = subprocess.run([brew, "style", str(cask_path)], capture_output=True, text=True)
    else:
        with tempfile.TemporaryDirectory(prefix="weavepivot-brew-style-") as tmp_dir:
            staged = Path(tmp_dir) / "Casks" / f"{HOMEBREW_CASK_TOKEN}.rb"
            staged.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(cask_path, staged)
            res = subprocess.run([brew, "style", str(staged)], capture_output=True, text=True)
    if res.returncode != 0:
        raise VerificationError(
            f"`brew style` failed for {cask_path}:\n{(res.stdout + res.stderr).strip()}"
        )


__all__ = [
    "HOMEBREW_CASK_DESC",
    "HOMEBREW_CASK_TOKEN",
    "HOMEBREW_MIN_MACOS_SYMBOL",
    "HOMEBREW_TAP_NAME",
    "HOMEBREW_TAP_REPO",
    "ZAP_TRASH_PATHS",
    "extract_cask_inputs_from_manifest",
    "generate_cask_from_manifest",
    "render_homebrew_cask",
    "validate_cask_file",
    "write_cask_atomic",
]
