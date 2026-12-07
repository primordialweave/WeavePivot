"""Single-source version inspection, bump, and release-tag validation for WeavePivot.xcodeproj."""

from __future__ import annotations

from pathlib import Path
import re
import shutil
import subprocess

from . import ROOT
from .bundle_verify import VerificationError

SEMVER_RE = re.compile(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")
TAG_RE = re.compile(r"^v(?P<base>(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*))(?P<pre>-[0-9A-Za-z][0-9A-Za-z.-]*)?$")
MARKETING_LINE_RE = re.compile(r"^([ \t]*MARKETING_VERSION\s*=\s*)([^;\s]+)(;.*)$", re.MULTILINE)
BUILD_LINE_RE = re.compile(r"^([ \t]*CURRENT_PROJECT_VERSION\s*=\s*)([^;\s]+)(;.*)$", re.MULTILINE)


def default_pbxproj_path() -> Path:
    return ROOT / "WeavePivot.xcodeproj/project.pbxproj"


def parse_release_tag(tag: str) -> dict[str, object]:
    """Parse and validate a SemVer release tag (e.g. v1.0.0 or v1.0.0-rc.1)."""
    match = TAG_RE.match(tag.strip())
    if not match:
        raise VerificationError(
            f"Invalid release tag {tag!r}. Expected vX.Y.Z or vX.Y.Z-prerelease (e.g. v1.0.0, v1.0.0-rc.1)."
        )
    pre = match.group("pre")
    return {
        "tag": tag.strip(),
        "baseVersion": match.group("base"),
        "prerelease": pre is not None,
        "prereleaseLabel": pre.lstrip("-") if pre else None,
    }


def read_project_versions(pbxproj_path: Path | None = None) -> dict[str, object]:
    """Read MARKETING_VERSION and CURRENT_PROJECT_VERSION from project.pbxproj and verify consistency."""
    path = pbxproj_path or default_pbxproj_path()
    if not path.is_file():
        raise VerificationError(f"Xcode project file not found: {path}")
    content = path.read_text(encoding="utf-8")

    marketing_matches = [m.group(2) for m in MARKETING_LINE_RE.finditer(content)]
    build_matches = [m.group(2) for m in BUILD_LINE_RE.finditer(content)]
    if not marketing_matches:
        raise VerificationError(f"No MARKETING_VERSION entries found in {path}")
    if not build_matches:
        raise VerificationError(f"No CURRENT_PROJECT_VERSION entries found in {path}")

    unique_marketing = sorted(set(marketing_matches))
    unique_build = sorted(set(build_matches))
    if len(unique_marketing) != 1:
        raise VerificationError(
            f"Inconsistent MARKETING_VERSION values in {path}: {unique_marketing}"
        )
    if len(unique_build) != 1:
        raise VerificationError(
            f"Inconsistent CURRENT_PROJECT_VERSION values in {path}: {unique_build}"
        )

    marketing = unique_marketing[0]
    build_raw = unique_build[0]
    if not SEMVER_RE.match(marketing):
        raise VerificationError(f"MARKETING_VERSION is not SemVer X.Y.Z: {marketing!r}")
    if not build_raw.isdigit():
        raise VerificationError(f"CURRENT_PROJECT_VERSION is not a positive integer: {build_raw!r}")

    return {
        "marketingVersion": marketing,
        "buildNumber": int(build_raw),
        "marketingCount": len(marketing_matches),
        "buildCount": len(build_matches),
        "pbxproj": str(path),
    }


def verify_tag_matches_project(tag: str, pbxproj_path: Path | None = None) -> dict[str, object]:
    """Ensure a git release tag matches MARKETING_VERSION in project.pbxproj."""
    parsed = parse_release_tag(tag)
    current = read_project_versions(pbxproj_path)
    if parsed["baseVersion"] != current["marketingVersion"]:
        raise VerificationError(
            f"Release tag {parsed['tag']!r} expects MARKETING_VERSION={parsed['baseVersion']}, "
            f"but project.pbxproj has {current['marketingVersion']}. "
            f"Run: python3 scripts/wp.py version --set {parsed['baseVersion']} --bump-build"
        )
    return {
        **parsed,
        "marketingVersion": current["marketingVersion"],
        "buildNumber": current["buildNumber"],
    }


def set_project_version(
    version: str | None = None,
    *,
    build: int | None = None,
    bump_build: bool = False,
    pbxproj_path: Path | None = None,
    lint: bool = True,
) -> dict[str, object]:
    """Update MARKETING_VERSION and/or CURRENT_PROJECT_VERSION consistently in project.pbxproj."""
    path = pbxproj_path or default_pbxproj_path()
    current = read_project_versions(path)

    target_version = version if version is not None else str(current["marketingVersion"])
    if not SEMVER_RE.match(target_version):
        raise VerificationError(f"Invalid version {target_version!r}. Expected SemVer X.Y.Z (e.g. 1.0.1).")

    if build is not None and bump_build:
        raise VerificationError("Pass either --build or --bump-build, not both.")
    if build is not None:
        if build <= 0:
            raise VerificationError(f"Build number must be a positive integer, got {build}.")
        target_build = build
    elif bump_build:
        target_build = int(current["buildNumber"]) + 1
    else:
        target_build = int(current["buildNumber"])

    content = path.read_text(encoding="utf-8")
    updated, m_count = MARKETING_LINE_RE.subn(rf"\g<1>{target_version}\g<3>", content)
    updated, b_count = BUILD_LINE_RE.subn(rf"\g<1>{target_build}\g<3>", updated)

    if m_count != current["marketingCount"] or b_count != current["buildCount"]:
        raise VerificationError("Unexpected replacement count while updating project.pbxproj.")

    path.write_text(updated, encoding="utf-8")

    if lint and shutil.which("plutil"):
        res = subprocess.run(["plutil", "-lint", str(path)], capture_output=True, text=True)
        if res.returncode != 0:
            raise VerificationError(f"plutil -lint failed after version update: {res.stderr or res.stdout}")

    return {
        "marketingVersion": target_version,
        "buildNumber": target_build,
        "marketingCount": m_count,
        "buildCount": b_count,
        "pbxproj": str(path),
    }
