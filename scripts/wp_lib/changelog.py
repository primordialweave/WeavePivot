"""Keep a Changelog 1.1.0 bilingual validator and release-notes extractor (stdlib-only)."""

from __future__ import annotations

from datetime import date
from pathlib import Path
import re
from typing import Any

from . import ROOT
from .bundle_verify import VerificationError

KEEP_A_CHANGELOG_URL = "https://keepachangelog.com/en/1.1.0/"
SEMVER_SPEC_URL = "https://semver.org/spec/v2.0.0.html"
KEEP_A_CHANGELOG_CATEGORIES = (
    "Added",
    "Changed",
    "Deprecated",
    "Removed",
    "Fixed",
    "Security",
)

UNRELEASED_HEADING = "## [Unreleased]"
RELEASE_HEADING_RE = re.compile(
    r"^## \[(?P<version>(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:-[0-9A-Za-z][0-9A-Za-z.-]*)?)\]"
    r" - (?P<date>\d{4}-\d{2}-\d{2})(?P<yanked> \[YANKED\])?$"
)
SUBHEADING_RE = re.compile(r"^### (?P<category>.+?)\s*$")
LINK_REF_RE = re.compile(r"^\[(?P<label>[^\]]+)\]:\s*(?P<url>https://\S+)\s*$")
HORIZONTAL_RULE_RE = re.compile(r"^\s*(?:---+|\*\*\*+|___+)\s*$")
CJK_RE = re.compile(r"[\u4e00-\u9fff]")
LATIN_WORD_RE = re.compile(r"[A-Za-z]{3,}")


def default_changelog_path() -> Path:
    return ROOT / "CHANGELOG.md"


def normalize_version_token(version_or_tag: str) -> str:
    token = version_or_tag.strip()
    if token.startswith("v") and len(token) > 1 and token[1].isdigit():
        return token[1:]
    return token


def _validate_section_entries(
    section_label: str,
    body_lines: list[str],
    *,
    require_non_empty: bool,
) -> dict[str, Any]:
    categories: list[str] = []
    seen_categories: set[str] = set()
    current_category: str | None = None
    category_entries: dict[str, list[str]] = {}
    current_entry_lines: list[str] = []

    def flush_entry() -> None:
        nonlocal current_entry_lines
        if not current_entry_lines:
            return
        assert current_category is not None
        joined = "\n".join(current_entry_lines).strip()
        if not CJK_RE.search(joined) or not LATIN_WORD_RE.search(joined):
            preview = current_entry_lines[0][:80]
            raise VerificationError(
                f"CHANGELOG.md [{section_label}] -> '### {current_category}' entry must be bilingual "
                f"(Simplified Chinese + English): {preview!r}"
            )
        category_entries[current_category].append(joined)
        current_entry_lines = []

    for raw_line in body_lines:
        stripped = raw_line.strip()
        if not stripped:
            continue
        if HORIZONTAL_RULE_RE.match(raw_line):
            raise VerificationError(
                f"CHANGELOG.md [{section_label}] contains a Markdown horizontal rule ({stripped!r}); "
                "omit horizontal rules to conform to Keep a Changelog 1.1.0 and preserve in-app release note parsing."
            )
        sub_match = SUBHEADING_RE.match(raw_line)
        if sub_match:
            flush_entry()
            category = sub_match.group("category").strip()
            if category not in KEEP_A_CHANGELOG_CATEGORIES:
                allowed = ", ".join(KEEP_A_CHANGELOG_CATEGORIES)
                raise VerificationError(
                    f"CHANGELOG.md [{section_label}] uses non-standard heading '### {category}'. "
                    f"Allowed Keep a Changelog 1.1.0 categories: {allowed}."
                )
            if category in seen_categories:
                raise VerificationError(
                    f"CHANGELOG.md [{section_label}] repeats category '### {category}'."
                )
            seen_categories.add(category)
            categories.append(category)
            current_category = category
            category_entries[category] = []
            continue

        if raw_line.startswith("- "):
            if current_category is None:
                raise VerificationError(
                    f"CHANGELOG.md [{section_label}] has bullet item outside a '### <Category>' heading: {stripped[:80]!r}"
                )
            flush_entry()
            current_entry_lines = [raw_line]
        elif raw_line.startswith(("  ", "\t")) and current_entry_lines:
            current_entry_lines.append(raw_line)
        else:
            raise VerificationError(
                f"CHANGELOG.md [{section_label}] has unexpected line outside bilingual bullet structure: {stripped[:80]!r}"
            )

    flush_entry()

    for category in categories:
        if not category_entries.get(category):
            raise VerificationError(
                f"CHANGELOG.md [{section_label}] has empty '### {category}' subsection; "
                "omit unused subheadings per Keep a Changelog 1.1.0."
            )

    total_entries = sum(len(items) for items in category_entries.values())
    if require_non_empty and total_entries == 0:
        raise VerificationError(
            f"CHANGELOG.md [{section_label}] must contain at least one Keep a Changelog category and bilingual entry."
        )

    return {
        "categories": categories,
        "entryCount": total_entries,
    }


def parse_and_validate_changelog(
    path: Path | None = None,
    *,
    require_version: str | None = None,
) -> dict[str, Any]:
    """Validate CHANGELOG.md against Keep a Changelog 1.1.0 and bilingual rules."""
    changelog_path = path or default_changelog_path()
    if not changelog_path.is_file():
        raise VerificationError(f"CHANGELOG.md not found at {changelog_path}")

    raw_text = changelog_path.read_text(encoding="utf-8")
    all_lines = raw_text.splitlines()

    first_non_empty = next((ln.strip() for ln in all_lines if ln.strip()), "")
    if first_non_empty != "# Changelog":
        raise VerificationError(
            f"CHANGELOG.md must start with '# Changelog' (found {first_non_empty!r})."
        )

    # Separate bottom link reference block from document body
    link_refs: dict[str, str] = {}
    content_lines: list[str] = []
    for line in all_lines:
        ref_match = LINK_REF_RE.match(line)
        if ref_match:
            label = ref_match.group("label").strip()
            key = label.lower()
            if key in link_refs:
                raise VerificationError(f"CHANGELOG.md defines duplicate reference link [{label}].")
            link_refs[key] = ref_match.group("url").strip()
        else:
            content_lines.append(line)

    section_indices = [idx for idx, ln in enumerate(content_lines) if ln.startswith("## ")]
    if not section_indices:
        raise VerificationError("CHANGELOG.md contains no '## [...]' version headings.")

    preamble = "\n".join(content_lines[: section_indices[0]])
    if KEEP_A_CHANGELOG_URL not in preamble:
        raise VerificationError(
            f"CHANGELOG.md preamble must reference Keep a Changelog 1.1.0 ({KEEP_A_CHANGELOG_URL})."
        )
    if SEMVER_SPEC_URL not in preamble:
        raise VerificationError(
            f"CHANGELOG.md preamble must declare Semantic Versioning 2.0.0 ({SEMVER_SPEC_URL})."
        )

    if content_lines[section_indices[0]].strip() != UNRELEASED_HEADING:
        raise VerificationError(
            f"First level-2 section in CHANGELOG.md must be '{UNRELEASED_HEADING}' "
            f"(found {content_lines[section_indices[0]].strip()!r})."
        )

    unreleased_end = section_indices[1] if len(section_indices) > 1 else len(content_lines)
    unreleased_body = content_lines[section_indices[0] + 1 : unreleased_end]
    unreleased_summary = _validate_section_entries(
        "Unreleased",
        unreleased_body,
        require_non_empty=False,
    )

    releases: list[dict[str, Any]] = []
    releases_by_version: dict[str, dict[str, Any]] = {}
    previous_date: date | None = None

    for pos, start_idx in enumerate(section_indices[1:], start=1):
        end_idx = section_indices[pos + 1] if pos + 1 < len(section_indices) else len(content_lines)
        heading_line = content_lines[start_idx].strip()
        match = RELEASE_HEADING_RE.match(heading_line)
        if not match:
            raise VerificationError(
                f"Invalid release heading {heading_line!r} in CHANGELOG.md. "
                "Expected '## [X.Y.Z] - YYYY-MM-DD' (ISO 8601 date)."
            )
        ver = match.group("version")
        date_str = match.group("date")
        yanked = match.group("yanked") is not None
        try:
            parsed_date = date.fromisoformat(date_str)
        except ValueError as exc:
            raise VerificationError(
                f"Invalid ISO 8601 date {date_str!r} for version [{ver}] in CHANGELOG.md."
            ) from exc

        if ver in releases_by_version:
            raise VerificationError(f"Duplicate release section [{ver}] in CHANGELOG.md.")
        if previous_date is not None and parsed_date > previous_date:
            raise VerificationError(
                f"CHANGELOG.md releases must be in reverse chronological order: "
                f"[{ver}] ({date_str}) is newer than preceding release ({previous_date.isoformat()})."
            )
        previous_date = parsed_date

        sec_body = content_lines[start_idx + 1 : end_idx]
        sec_summary = _validate_section_entries(ver, sec_body, require_non_empty=True)

        if ver.lower() not in link_refs:
            raise VerificationError(
                f"CHANGELOG.md is missing bottom comparison/tag reference link for [{ver}]."
            )

        record = {
            "version": ver,
            "date": date_str,
            "yanked": yanked,
            "heading": heading_line,
            "categories": sec_summary["categories"],
            "entryCount": sec_summary["entryCount"],
            "body": "\n".join(sec_body).strip(),
            "compareUrl": link_refs[ver.lower()],
        }
        releases.append(record)
        releases_by_version[ver] = record

    if not releases:
        raise VerificationError("CHANGELOG.md must document at least one released version.")
    if "unreleased" not in link_refs:
        raise VerificationError("CHANGELOG.md is missing bottom '[unreleased]: https://...' link reference.")

    matched_release: dict[str, Any] | None = None
    if require_version is not None:
        normalized = normalize_version_token(require_version)
        if normalized in releases_by_version:
            matched_release = releases_by_version[normalized]
        elif "-" in normalized:
            base_ver = normalized.split("-", 1)[0]
            matched_release = releases_by_version.get(base_ver)

        if matched_release is None:
            raise VerificationError(
                f"CHANGELOG.md has no release section for {require_version!r} (expected '## [{normalized}] - YYYY-MM-DD'). "
                "Move pending items from '## [Unreleased]' into the new version heading and update bottom compare links before releasing."
            )

    return {
        "path": str(changelog_path),
        "unreleasedEntries": unreleased_summary["entryCount"],
        "unreleasedCategories": unreleased_summary["categories"],
        "latestVersion": releases[0]["version"],
        "latestDate": releases[0]["date"],
        "releaseCount": len(releases),
        "releases": releases,
        "matchedRelease": matched_release,
        "unreleasedUrl": link_refs["unreleased"],
    }


def validate_changelog(
    path: Path | None = None,
    *,
    require_version: str | None = None,
) -> dict[str, Any]:
    """Validate CHANGELOG.md and return machine-readable summary metadata."""
    parsed = parse_and_validate_changelog(path, require_version=require_version)
    return {
        "path": parsed["path"],
        "unreleasedEntries": parsed["unreleasedEntries"],
        "unreleasedCategories": parsed["unreleasedCategories"],
        "latestVersion": parsed["latestVersion"],
        "latestDate": parsed["latestDate"],
        "releaseCount": parsed["releaseCount"],
        "versions": [item["version"] for item in parsed["releases"]],
        "matchedVersion": parsed["matchedRelease"]["version"] if parsed["matchedRelease"] else None,
    }


def extract_release_notes(
    version_or_tag: str,
    path: Path | None = None,
    *,
    include_heading: bool = True,
    include_compare_url: bool = True,
) -> str:
    """Extract curated bilingual release notes for a specific version or git tag from CHANGELOG.md."""
    parsed = parse_and_validate_changelog(path, require_version=version_or_tag)
    release = parsed["matchedRelease"]
    assert release is not None

    parts: list[str] = []
    if include_heading:
        parts.append(release["heading"])
    parts.append(release["body"])
    if include_compare_url and release.get("compareUrl"):
        parts.append(f"**Full Changelog**: {release['compareUrl']}")
    return "\n\n".join(parts).strip() + "\n"
