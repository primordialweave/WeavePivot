#!/usr/bin/env python3
"""
Zero-dependency CLI search & call-site fallback auditor for WeavePivot's
Liquid-Glass Jade Dynamic Icon catalog (`JadeIconName`).

Usage:
  python3 .agents/skills/jade-icons/scripts/lookup_jade_icon.py <query> [--category ...] [--motion ...] [--material ...] [--limit N] [--json]
  python3 .agents/skills/jade-icons/scripts/lookup_jade_icon.py --audit-fallbacks
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
# Reuse sync_jade_catalog.py parsers so SSOT logic is never duplicated.
sys.path.insert(0, str(SCRIPT_DIR))
import sync_jade_catalog  # type: ignore

REPO_ROOT = sync_jade_catalog.REPO_ROOT
ICON_SYSTEM_PATH = sync_jade_catalog.ICON_SYSTEM_PATH
XCSTRINGS_PATH = sync_jade_catalog.L10N_PATH


def parse_legacy_aliases(source: str) -> dict[str, list[str]]:
    """Return mapping: jadeIconRawValue -> list of legacy SF Symbol aliases."""
    try:
        block = sync_jade_catalog.extract_brace_block(
            source,
            r"(?:public\s+)?static\s+func\s+fromLegacySymbolOptional\s*\(_\s+symbol:\s*String\)\s*->\s*JadeIconName\?\s*\{",
        )
    except ValueError:
        return {}
    aliases: dict[str, list[str]] = {}
    case_re = re.compile(r"\bcase\s+([^:]+):\s*(?:return\s+)?\.([A-Za-z0-9_]+)", re.S)
    str_re = re.compile(r'"([^"]+)"')
    for cm in case_re.finditer(block):
        target = cm.group(2)
        syms = str_re.findall(cm.group(1))
        aliases.setdefault(target, []).extend(syms)
    return aliases


def load_catalog() -> list[dict[str, Any]]:
    source = ICON_SYSTEM_PATH.read_text(encoding="utf-8")
    ssot = sync_jade_catalog.parse_swift_ssot()
    l10n = sync_jade_catalog.parse_l10n()
    aliases = parse_legacy_aliases(source)

    entries: list[dict[str, Any]] = []
    for name in ssot["cases"]:
        en_name, zh_l10n = l10n.get(name, ("", ""))
        zh_name = zh_l10n or ssot["display_names"].get(name, "")
        mat = ssot["materials"].get(name, "accent").lstrip(".")
        entries.append(
            {
                "name": name,
                "category": ssot["categories"].get(name, ""),
                "zh": zh_name,
                "en": en_name,
                "motif": ssot["motifs"].get(name, ""),
                "motion": ssot["icon_motions"].get(name, ""),
                "material": mat,
                "aliases": aliases.get(name, []),
            }
        )
    return entries


def score_entry(entry: dict[str, Any], terms: list[str]) -> int:
    if not terms:
        return 1
    name_l = entry["name"].lower()
    en_l = entry["en"].lower()
    zh_l = entry["zh"].lower()
    motif_l = entry["motif"].lower()
    cat_l = entry["category"].lower()
    mot_l = entry["motion"].lower()
    mat_l = entry["material"].lower()
    alias_l = [a.lower() for a in entry["aliases"]]

    total = 0
    for term in terms:
        term_score = 0
        if term == name_l:
            term_score = 120
        elif name_l.startswith(term):
            term_score = 90
        elif term in name_l:
            term_score = 70
        if term == en_l:
            term_score = max(term_score, 110)
        elif term in en_l:
            term_score = max(term_score, 65)
        if term in zh_l:
            term_score = max(term_score, 85 if term == zh_l else 65)
        if term in motif_l:
            term_score = max(term_score, 50)
        if any(term == a for a in alias_l):
            term_score = max(term_score, 100)
        elif any(term in a for a in alias_l):
            term_score = max(term_score, 55)
        if term == cat_l or term == mot_l or term == mat_l:
            term_score = max(term_score, 40)
        if term_score == 0:
            return 0
        total += term_score
    return total


def audit_fallbacks(valid_names: set[str], valid_aliases: set[str]) -> int:
    """Scan production SwiftUI surfaces for legacy icon calls or unknown resolve() literals."""
    sys.path.insert(0, str(REPO_ROOT / "scripts"))
    import importlib.util

    spec = importlib.util.spec_from_file_location(
        "check_jade_ui_standard", REPO_ROOT / "scripts/check-jade-ui-standard.py"
    )
    assert spec and spec.loader
    jui_mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = jui_mod
    spec.loader.exec_module(jui_mod)

    scan_dirs = [
        REPO_ROOT / "WeavePivot/App",
        REPO_ROOT / "WeavePivot/Plugins",
        REPO_ROOT / "WeavePivot/WeaveKernel/StageHosts",
        REPO_ROOT / "WeavePivot/DesignSystem/Components",
    ]

    recognized_literals = valid_names | valid_aliases
    resolve_re = re.compile(r'\bJadeIconName\.resolve\s*\(\s*"((?:[^"\\\n]|\\.)*)"\s*[,)]')
    jui07_violations: list[str] = []
    unknown_literals: list[str] = []
    resolve_calls = 0
    files_scanned = 0

    for scan_dir in scan_dirs:
        if not scan_dir.exists():
            continue
        for swift_file in sorted(scan_dir.rglob("*.swift")):
            files_scanned += 1
            rel = str(swift_file.relative_to(REPO_ROOT))
            src = swift_file.read_text(encoding="utf-8")
            for v in jui_mod.check_source(rel, src, rules_only={"JUI-07"}):
                jui07_violations.append(f"{v.path}:{v.line} [{v.rule}] {v.snippet}")
            stripped = jui_mod.strip_comments(src)
            for m in resolve_re.finditer(stripped):
                literal = m.group(1)
                if r"\(" in literal:
                    continue
                resolve_calls += 1
                if literal not in recognized_literals:
                    line_no = stripped.count("\n", 0, m.start()) + 1
                    unknown_literals.append(f"{rel}:{line_no} unknown JadeIconName.resolve(\"{literal}\")")

    print(
        f"Jade Icon Fallback Audit: scanned {files_scanned} Swift files "
        f"({resolve_calls} static JadeIconName.resolve literals, {len(valid_names)} catalog icons)."
    )
    if jui07_violations:
        print(f"FAIL: {len(jui07_violations)} JUI-07 legacy icon call(s):", file=sys.stderr)
        for item in jui07_violations:
            print(f"  - {item}", file=sys.stderr)
    if unknown_literals:
        print(f"FAIL: {len(unknown_literals)} unknown JadeIconName.resolve literal(s):", file=sys.stderr)
        for item in unknown_literals:
            print(f"  - {item}", file=sys.stderr)

    if jui07_violations or unknown_literals:
        return 1
    print("PASS: 0 legacy SF Symbol / WeaveIcons leaks and 0 unknown static resolve() literals.")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        description="Search WeavePivot's JadeIconName catalog or audit legacy icon fallbacks."
    )
    parser.add_argument("query", nargs="*", help="Search keywords (rawValue, English/Chinese name, motif, SF Symbol alias)")
    parser.add_argument("--category", default="", help="Filter by category (modules/actions/content/tools/settings/editor)")
    parser.add_argument("--motion", default="", help="Filter by motionKind (unfold/revolve/translate/converge/sweep/oscillate/ripple)")
    parser.add_argument("--material", default="", help="Filter by semanticMaterial (e.g. blueWater, amberHoney, accent)")
    parser.add_argument("--limit", type=int, default=20, help="Max results to print (default: 20)")
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit JSON output")
    parser.add_argument("--audit-fallbacks", action="store_true", help="Audit production SwiftUI views for legacy icon leaks")
    args = parser.parse_args(argv)

    catalog = load_catalog()
    if args.audit_fallbacks:
        valid_names = {e["name"] for e in catalog}
        valid_aliases = {a for e in catalog for a in e["aliases"]}
        return audit_fallbacks(valid_names, valid_aliases)

    terms = [t.strip().lower() for t in args.query if t.strip()]
    cat_f = args.category.strip().lower()
    mot_f = args.motion.strip().lower()
    mat_f = args.material.strip().lower()

    scored: list[tuple[int, dict[str, Any]]] = []
    for entry in catalog:
        if cat_f and entry["category"].lower() != cat_f:
            continue
        if mot_f and entry["motion"].lower() != mot_f:
            continue
        if mat_f and entry["material"].lower() != mat_f:
            continue
        sc = score_entry(entry, terms)
        if sc > 0:
            scored.append((sc, entry))

    scored.sort(key=lambda pair: (-pair[0], pair[1]["name"]))
    results = [e for _, e in scored[: max(1, args.limit)]]

    if args.as_json:
        print(json.dumps(results, ensure_ascii=False, indent=2))
        return 0

    if not results:
        print(f"No JadeIconName matches for query={args.query!r} (total catalog: {len(catalog)}).")
        print("Per JUI-15, author a dedicated icon via .agents/skills/jade-icons if no semantic match exists.")
        return 0

    print(f"Found {len(scored)} match(es) (showing {len(results)} / {len(catalog)} total):")
    for e in results:
        alias_str = f"  aliases=[{', '.join(e['aliases'][:4])}]" if e["aliases"] else ""
        print(
            f"  .{e['name']:<20} [{e['category']:<8} | {e['motion']:<9} | {e['material']:<14}] "
            f"{e['zh']} / {e['en']} — {e['motif']}{alias_str}"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
