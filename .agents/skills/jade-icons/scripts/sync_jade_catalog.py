#!/usr/bin/env python3
"""
WeavePivot Jade Icon Catalog SSOT Synchronizer & Validator.

Reads the Swift Single Source of Truth (`JadeIconSystem.swift` + `JadeIconPaths*.swift`)
and `Localizable.xcstrings`, validates 100% localization & displayName alignment, and
generates or verifies `.agents/skills/jade-icons/references/catalog-index.md`.

Zero third-party dependencies (Python 3 stdlib only).

Usage:
  python3 .agents/skills/jade-icons/scripts/sync_jade_catalog.py --write
  python3 .agents/skills/jade-icons/scripts/sync_jade_catalog.py --check
"""
from __future__ import annotations

import argparse
import difflib
import json
import pathlib
import re
import sys
from collections import OrderedDict

REPO_ROOT = pathlib.Path(__file__).resolve().parents[4]
ICON_SYSTEM_PATH = REPO_ROOT / "WeavePivot/DesignSystem/Jade/JadeIconSystem.swift"
PATH_FILES = [
    ("WeavePivot/DesignSystem/Jade/JadeIconPathsCore.swift", ["modules"]),
    ("WeavePivot/DesignSystem/Jade/JadeIconPathsActions.swift", ["actions"]),
    ("WeavePivot/DesignSystem/Jade/JadeIconPathsContent.swift", ["content", "settings"]),
    ("WeavePivot/DesignSystem/Jade/JadeIconPathsTools.swift", ["tools", "editor"]),
]
L10N_PATH = REPO_ROOT / "WeavePivot/Resources/Localizable.xcstrings"
CATALOG_PATH = REPO_ROOT / ".agents/skills/jade-icons/references/catalog-index.md"

CATEGORY_META = [
    ("modules", "A", "Core Workspace Modules", "JadeIconPathsCore.swift"),
    ("actions", "B", "Toolbar & High-Frequency Actions", "JadeIconPathsActions.swift"),
    ("content", "C", "Content, File Types & Asset Formats", "JadeIconPathsContent.swift"),
    ("tools", "D", "Toolbox, OCR & Processing", "JadeIconPathsTools.swift"),
    ("settings", "E", "Settings, System & Status", "JadeIconPathsContent.swift"),
    ("editor", "F", "Capture & Annotation Editor", "JadeIconPathsTools.swift"),
]


CATEGORY_FILE_BY_KEY = {cat_key: filename for cat_key, _, _, filename in CATEGORY_META}


def strip_swift_comments(src: str) -> str:
    """Strip Swift `//` and nested `/* ... */` comments while preserving string literals and newlines."""
    out: list[str] = []
    i = 0
    n = len(src)
    in_str = False
    escaped = False
    block_depth = 0
    while i < n:
        ch = src[i]
        nxt = src[i + 1] if i + 1 < n else ""
        if block_depth > 0:
            if ch == "/" and nxt == "*":
                block_depth += 1
                out.append("  ")
                i += 2
            elif ch == "*" and nxt == "/":
                block_depth -= 1
                out.append("  ")
                i += 2
            else:
                out.append("\n" if ch == "\n" else " ")
                i += 1
            continue
        if in_str:
            out.append(ch)
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_str = False
            i += 1
            continue
        if ch == '"':
            in_str = True
            out.append(ch)
            i += 1
        elif ch == "/" and nxt == "/":
            while i < n and src[i] != "\n":
                out.append(" ")
                i += 1
        elif ch == "/" and nxt == "*":
            block_depth = 1
            out.append("  ")
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def extract_brace_block(src: str, header_pattern: str) -> str:
    cleaned = strip_swift_comments(src)
    match = re.search(header_pattern, cleaned)
    if not match:
        raise ValueError(f"Could not find block matching: {header_pattern}")
    start = cleaned.find("{", match.end() - 1)
    if start == -1:
        raise ValueError(f"Missing opening brace for: {header_pattern}")
    depth = 0
    in_str = False
    escaped = False
    for idx in range(start, len(cleaned)):
        ch = cleaned[idx]
        if in_str:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_str = False
            continue
        if ch == '"':
            in_str = True
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return cleaned[start + 1 : idx]
    raise ValueError(f"Unclosed brace block for: {header_pattern}")


def parse_icon_cases(enum_body: str) -> list[str]:
    """Parse top-level `case ...` declarations in a Swift enum body, skipping nested declarations."""
    cleaned = strip_swift_comments(enum_body)
    cases: list[str] = []
    depth = 0
    in_str = False
    escaped = False
    for raw_line in cleaned.splitlines():
        if depth == 0 and not in_str:
            stripped = raw_line.strip()
            if stripped.startswith("case ") and ":" not in stripped:
                names = stripped[5:].split(",")
                for name in names:
                    ident = name.strip().split("=")[0].strip()
                    if ident and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", ident):
                        cases.append(ident)
        for ch in raw_line:
            if in_str:
                if escaped:
                    escaped = False
                elif ch == "\\":
                    escaped = True
                elif ch == '"':
                    in_str = False
            elif ch == '"':
                in_str = True
            elif ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
    return cases


def _unescape_swift_string(raw: str) -> str:
    return (
        raw.replace(r"\\", "\\")
        .replace(r"\"", '"')
        .replace(r"\n", "\n")
        .replace(r"\t", "\t")
    )


def parse_switch_map(block: str, value_kind: str) -> dict[str, str]:
    """Parse `case .a, .b: [return] <value>` entries inside a Swift switch property."""
    cleaned = strip_swift_comments(block)
    mapping: dict[str, str] = {}
    case_prefix = r"case\s+((?:\.[A-Za-z0-9_]+(?:\s*,\s*)?)+)\s*:\s*(?:return\s+)?"
    if value_kind == "string":
        pattern = re.compile(case_prefix + r'"((?:\\.|[^"\\])*)"', re.S)
    elif value_kind == "dot":
        pattern = re.compile(case_prefix + r"(\.[A-Za-z0-9_]+)", re.S)
    elif value_kind == "bool":
        pattern = re.compile(case_prefix + r"\b(true|false)\b", re.S)
    else:
        raise ValueError(value_kind)
    for m in pattern.finditer(cleaned):
        keys = re.findall(r"\.([A-Za-z0-9_]+)", m.group(1))
        val = _unescape_swift_string(m.group(2)) if value_kind == "string" else m.group(2)
        for k in keys:
            mapping[k] = val
    return mapping


def parse_swift_ssot() -> dict:
    src = ICON_SYSTEM_PATH.read_text(encoding="utf-8")
    motion_enum_body = extract_brace_block(src, r"enum\s+JadeIconMotionKind\s*:[^{]+\{")
    motion_kinds = parse_icon_cases(motion_enum_body)
    motion_zh_block = extract_brace_block(motion_enum_body, r"var\s+zhTitle\s*:\s*String\s*\{")
    motion_en_block = extract_brace_block(motion_enum_body, r"var\s+enTitle\s*:\s*String\s*\{")
    motion_returns_block = extract_brace_block(motion_enum_body, r"var\s+returnsToRestAtEnd\s*:\s*Bool\s*\{")
    motion_zh = parse_switch_map(motion_zh_block, "string")
    motion_en = parse_switch_map(motion_en_block, "string")
    motion_returns_to_rest = {
        k: (v == "true") for k, v in parse_switch_map(motion_returns_block, "bool").items()
    }

    enum_body = extract_brace_block(src, r"enum\s+JadeIconName\s*:[^{]+\{")
    cases = parse_icon_cases(enum_body)

    category_block = extract_brace_block(enum_body, r"var\s+category\s*:\s*Category\s*\{")
    display_block = extract_brace_block(enum_body, r"var\s+displayName\s*:\s*String\s*\{")
    motif_block = extract_brace_block(enum_body, r"var\s+artifactMotif\s*:\s*String\s*\{")
    motion_block = extract_brace_block(enum_body, r"var\s+motionKind\s*:\s*JadeIconMotionKind\s*\{")
    material_block = extract_brace_block(enum_body, r"var\s+semanticMaterial\s*:\s*JadeMaterial\?\s*\{")

    categories = {k: v.lstrip(".") for k, v in parse_switch_map(category_block, "dot").items()}
    display_names = parse_switch_map(display_block, "string")
    motifs = parse_switch_map(motif_block, "string")
    icon_motions = {k: v.lstrip(".") for k, v in parse_switch_map(motion_block, "dot").items()}
    materials = parse_switch_map(material_block, "dot")

    # Verify every case has an implementation in the routed JadeIconPaths*.swift file (skip comments/strings)
    case_set = set(cases)
    scene_files_by_case: dict[str, list[str]] = {}
    case_label_re = re.compile(r"\bcase\s+((?:\.[A-Za-z0-9_]+(?:\s*,\s*)?)+)\s*:", re.S)
    for rel_path, _ in PATH_FILES:
        path_src = strip_swift_comments((REPO_ROOT / rel_path).read_text(encoding="utf-8"))
        # Scan only inside `switch icon { ... }` blocks so nested helper switches never collide
        for sw in re.finditer(r"\bswitch\s+icon\s*\{", path_src):
            sw_body = extract_brace_block(path_src[sw.start():], r"switch\s+icon\s*\{")
            fname = pathlib.Path(rel_path).name
            for m in case_label_re.finditer(sw_body):
                for case_name in re.findall(r"\.([A-Za-z0-9_]+)", m.group(1)):
                    if case_name in case_set:
                        files = scene_files_by_case.setdefault(case_name, [])
                        if fname not in files:
                            files.append(fname)

    scene_file_by_case = {k: v[0] for k, v in scene_files_by_case.items()}

    return {
        "cases": cases,
        "categories": categories,
        "display_names": display_names,
        "motifs": motifs,
        "motion_kinds": motion_kinds,
        "motion_zh": motion_zh,
        "motion_en": motion_en,
        "motion_returns_to_rest": motion_returns_to_rest,
        "icon_motions": icon_motions,
        "materials": materials,
        "scene_files": scene_file_by_case,
        "scene_files_all": scene_files_by_case,
    }


def parse_l10n() -> dict[str, tuple[str, str]]:
    data = json.loads(L10N_PATH.read_text(encoding="utf-8"))
    strings = data.get("strings", {})
    out: dict[str, tuple[str, str]] = {}
    prefix = "designSystem.icon."
    for key, entry in strings.items():
        if not key.startswith(prefix):
            continue
        icon_key = key[len(prefix) :]
        locs = entry.get("localizations", {})
        en = locs.get("en", {}).get("stringUnit", {}).get("value", "")
        zh = locs.get("zh-Hans", {}).get("stringUnit", {}).get("value", "")
        out[icon_key] = (en, zh)
    return out


def parse_motion_l10n() -> dict[str, tuple[str, str]]:
    data = json.loads(L10N_PATH.read_text(encoding="utf-8"))
    strings = data.get("strings", {})
    out: dict[str, tuple[str, str]] = {}
    prefix = "designSystem.motionKind."
    for key, entry in strings.items():
        if not key.startswith(prefix):
            continue
        motion_key = key[len(prefix) :]
        locs = entry.get("localizations", {})
        en = locs.get("en", {}).get("stringUnit", {}).get("value", "")
        zh = locs.get("zh-Hans", {}).get("stringUnit", {}).get("value", "")
        out[motion_key] = (en, zh)
    return out


def validate_ssot(
    ssot: dict,
    l10n: dict[str, tuple[str, str]],
    motion_l10n: dict[str, tuple[str, str]] | None = None,
) -> list[str]:
    errors: list[str] = []
    cases: list[str] = ssot["cases"]
    motion_kinds: list[str] = ssot.get("motion_kinds", [])
    icon_motions: dict[str, str] = ssot.get("icon_motions", {})
    valid_motion_kinds = set(motion_kinds)

    motion_zh: dict[str, str] = ssot.get("motion_zh", {})
    motion_en: dict[str, str] = ssot.get("motion_en", {})
    motion_returns: dict[str, bool] = ssot.get("motion_returns_to_rest", {})
    scene_files_all: dict[str, list[str]] = ssot.get("scene_files_all") or {
        k: [v] for k, v in ssot.get("scene_files", {}).items()
    }

    if not cases:
        errors.append("No JadeIconName cases parsed from JadeIconSystem.swift")
        return errors
    if not motion_kinds:
        errors.append("No JadeIconMotionKind cases parsed from JadeIconSystem.swift")
        return errors

    for mk in motion_kinds:
        if not motion_zh.get(mk, "").strip():
            errors.append(f"Missing JadeIconMotionKind.zhTitle mapping for .{mk}")
        if not motion_en.get(mk, "").strip():
            errors.append(f"Missing JadeIconMotionKind.enTitle mapping for .{mk}")
        if mk not in motion_returns:
            errors.append(f"Missing JadeIconMotionKind.returnsToRestAtEnd mapping for .{mk}")

    if motion_l10n is not None:
        for mk in motion_kinds:
            if mk not in motion_l10n:
                errors.append(f"Missing Localizable.xcstrings key: designSystem.motionKind.{mk}")
            else:
                en, zh = motion_l10n[mk]
                if not en.strip():
                    errors.append(f"Empty en localization for designSystem.motionKind.{mk}")
                elif mk in motion_en and motion_en[mk] != en:
                    errors.append(
                        f"motionKind enTitle drift for .{mk}: Swift='{motion_en[mk]}' vs xcstrings en='{en}'"
                    )
                if not zh.strip():
                    errors.append(f"Empty zh-Hans localization for designSystem.motionKind.{mk}")
                elif mk in motion_zh and motion_zh[mk] != zh:
                    errors.append(
                        f"motionKind zhTitle drift for .{mk}: Swift='{motion_zh[mk]}' vs xcstrings zh-Hans='{zh}'"
                    )
        for key in sorted(motion_l10n):
            if key not in valid_motion_kinds:
                errors.append(
                    f"Orphan Localizable.xcstrings key: designSystem.motionKind.{key} (no matching JadeIconMotionKind case)"
                )

    seen: set[str] = set()
    for name in cases:
        if name in seen:
            errors.append(f"Duplicate JadeIconName case: .{name}")
        seen.add(name)
        cat = ssot["categories"].get(name)
        if not cat:
            errors.append(f"Missing category mapping for .{name}")
        elif cat not in CATEGORY_FILE_BY_KEY:
            errors.append(f"Unknown category '.{cat}' for .{name} (not in CATEGORY_META)")
        if name not in ssot["display_names"]:
            errors.append(f"Missing displayName mapping for .{name}")
        if name not in ssot["motifs"]:
            errors.append(f"Missing artifactMotif mapping for .{name}")
        if name not in icon_motions:
            errors.append(f"Missing motionKind mapping for .{name}")
        elif icon_motions[name] not in valid_motion_kinds:
            errors.append(f"Unknown motionKind '.{icon_motions[name]}' for .{name}")

        impl_files = scene_files_all.get(name, [])
        if not impl_files:
            errors.append(f"Missing JadeIconPaths*.swift scene implementation for .{name}")
        else:
            if len(impl_files) > 1:
                errors.append(
                    f"Duplicate JadeIconPaths*.swift scene implementations for .{name}: {', '.join(impl_files)}"
                )
            expected_file = CATEGORY_FILE_BY_KEY.get(cat or "")
            if expected_file and expected_file not in impl_files:
                errors.append(
                    f"Misrouted scene for .{name} (category .{cat}): expected {expected_file}, found {', '.join(impl_files)}"
                )

        if name not in l10n:
            errors.append(f"Missing Localizable.xcstrings key: designSystem.icon.{name}")
        else:
            en, zh = l10n[name]
            if not en.strip():
                errors.append(f"Empty en localization for designSystem.icon.{name}")
            if not zh.strip():
                errors.append(f"Empty zh-Hans localization for designSystem.icon.{name}")
            elif name in ssot["display_names"] and ssot["display_names"][name] != zh:
                errors.append(
                    f"displayName drift for .{name}: Swift='{ssot['display_names'][name]}' vs xcstrings zh-Hans='{zh}'"
                )

    for key in sorted(l10n):
        if key not in seen:
            errors.append(f"Orphan Localizable.xcstrings key: designSystem.icon.{key} (no matching JadeIconName case)")

    return errors


def render_catalog(ssot: dict, l10n: dict[str, tuple[str, str]]) -> str:
    cases: list[str] = ssot["cases"]
    by_cat: dict[str, list[str]] = OrderedDict((cat_key, []) for cat_key, *_ in CATEGORY_META)
    by_motion: dict[str, int] = OrderedDict((mk, 0) for mk in ssot["motion_kinds"])
    for name in cases:
        cat = ssot["categories"][name]
        by_cat[cat].append(name)
        by_motion[ssot["icon_motions"][name]] += 1

    total = len(cases)
    lines: list[str] = [
        f"# WeavePivot Jade Icon Catalog Index ({total} Icons)",
        "",
        "<!-- AUTO-GENERATED by .agents/skills/jade-icons/scripts/sync_jade_catalog.py — DO NOT EDIT MANUALLY. -->",
        "Check this catalog before adding any new icon so duplicate concepts are never created and new icons land in the right `JadeIconPaths*.swift` file. Re-run `python3 .agents/skills/jade-icons/scripts/sync_jade_catalog.py --write` whenever `JadeIconName` or `Localizable.xcstrings` changes.",
        "",
        "## File Routing Map",
        "",
        "| File | Categories | Current Count |",
        "| :--- | :--- | :---: |",
    ]

    for rel_path, cat_keys in PATH_FILES:
        cat_desc = " + ".join(f"`{k}` ({len(by_cat[k])})" for k in cat_keys)
        count = sum(len(by_cat[k]) for k in cat_keys)
        lines.append(f"| `{rel_path}` | {cat_desc} | {count} |")
    lines.append(f"| **Total** | **{len(CATEGORY_META)} Categories** | **{total}** |")
    lines.append("")
    lines.append("## Motion Grammar Distribution (`JadeIconMotionKind`)")
    lines.append("")
    lines.append("| Motion Kind | Chinese | English | Returns To Rest | Count |")
    lines.append("| :--- | :--- | :--- | :---: | :---: |")
    for mk in ssot["motion_kinds"]:
        zh = ssot["motion_zh"].get(mk, mk)
        en = ssot["motion_en"].get(mk, mk)
        returns_to_rest = ssot.get("motion_returns_to_rest", {}).get(mk, False)
        cyclic = "Yes (`u ∈ (0,1)`)" if returns_to_rest else "No (persistent)"
        lines.append(f"| `.{mk}` | {zh} | {en} | {cyclic} | {by_motion[mk]} |")
    lines.append("")
    lines.append("---")

    for cat_key, letter, title, filename in CATEGORY_META:
        cat_cases = by_cat[cat_key]
        lines.append("")
        lines.append(f"## Category {letter} — {title} (`{filename}`, {len(cat_cases)})")
        lines.append("")
        lines.append("| `JadeIconName` | Display | English | Motion | Artifact Motif & Hover Action | Semantic Stone |")
        lines.append("| :--- | :--- | :--- | :--- | :--- | :--- |")
        for name in cat_cases:
            display = ssot["display_names"][name]
            en = l10n.get(name, ("", ""))[0]
            motion = f"`.{ssot['icon_motions'][name]}`"
            motif = ssot["motifs"][name]
            stone = f"`{ssot['materials'][name]}`" if name in ssot["materials"] else "Active accent"
            lines.append(f"| `.{name}` | {display} | {en} | {motion} | {motif} | {stone} |")

    lines.append("")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync or validate WeavePivot Jade icon catalog SSOT.")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--write", action="store_true", help="Regenerate catalog-index.md from Swift SSOT + l10n")
    group.add_argument("--check", action="store_true", help="Validate SSOT, l10n, and catalog-index.md sync")
    args = parser.parse_args()

    ssot = parse_swift_ssot()
    l10n = parse_l10n()
    motion_l10n = parse_motion_l10n()
    errors = validate_ssot(ssot, l10n, motion_l10n)
    if errors:
        print(f"FAIL: {len(errors)} Jade Icon SSOT issue(s) found:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    expected = render_catalog(ssot, l10n)
    if args.write:
        CATALOG_PATH.write_text(expected, encoding="utf-8")
        print(f"OK: Wrote {CATALOG_PATH.relative_to(REPO_ROOT)} ({len(ssot['cases'])} icons, 100% l10n synced).")
        return 0

    if not CATALOG_PATH.exists():
        print(f"FAIL: Missing {CATALOG_PATH.relative_to(REPO_ROOT)}. Run with --write.", file=sys.stderr)
        return 1

    actual = CATALOG_PATH.read_text(encoding="utf-8")
    if actual != expected:
        diff = list(
            difflib.unified_diff(
                actual.splitlines(),
                expected.splitlines(),
                fromfile=str(CATALOG_PATH.relative_to(REPO_ROOT)),
                tofile="generated (SSOT)",
                n=2,
            )
        )
        print("FAIL: catalog-index.md is out of sync with JadeIconSystem.swift / Localizable.xcstrings.", file=sys.stderr)
        for line in diff[:40]:
            print(f"  {line}", file=sys.stderr)
        if len(diff) > 40:
            print(f"  ... ({len(diff) - 40} more diff lines)", file=sys.stderr)
        print("Run: python3 .agents/skills/jade-icons/scripts/sync_jade_catalog.py --write", file=sys.stderr)
        return 1

    print(f"OK: Jade icon catalog SSOT verified ({len(ssot['cases'])} icons, 100% l10n & catalog-index.md in sync).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
