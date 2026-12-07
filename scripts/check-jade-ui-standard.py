#!/usr/bin/env python3
"""
WeavePivot Jade UI Engineering Standard Static Guard (docs/design/JADE_UI_STANDARD.md).

Scans production SwiftUI views under:
  - WeavePivot/App/
  - WeavePivot/Plugins/
  - WeavePivot/WeaveKernel/StageHosts/
  - WeavePivot/WeaveMediaUI/

Exits 0 when fully compliant, or 1 with exact file:line, rule ID, and remediation hint.
Run `python3 scripts/check-jade-ui-standard.py --self-test` to verify negative-case detection.
"""

from __future__ import annotations

import argparse
import functools
import pathlib
import re
import sys
from dataclasses import dataclass

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCAN_DIRS = [
    "WeavePivot/App",
    "WeavePivot/Plugins",
    "WeavePivot/WeaveKernel/StageHosts",
    "WeavePivot/WeaveMediaUI",
]
ICON_ONLY_SCAN_DIRS = [
    "WeavePivot/DesignSystem/Components",
]

# Audited, explicitly justified exceptions (see docs/design/JADE_UI_STANDARD.md §7)
ALLOWLIST: dict[str, set[str]] = {
    "JUI-09": {
        # Intentional catalog specimen demonstrating .hairline divider variant
        "WeavePivot/App/GalleryFoundationNavigation.swift",
        # 18 pt vertical toolbar micro-divider (too short to carve filigree knot)
        "WeavePivot/App/GalleryComponentLibrary.swift",
    },
    "JUI-10": {
        # Floating Golden Weft search capsule & inline editor require external @FocusState + hit-rect reporting
        "WeavePivot/WeaveKernel/StageHosts/WeaveWeftView.swift",
        # Inspector focus-restoration specimen requires external @FocusState binding
        "WeavePivot/App/GalleryFoundationNavigation.swift",
    },
    "JUI-15": {
        # `.plugin` child detail route intentionally shares parent `.plugins` sidebar icon
        "WeavePivot/App/Settings/SettingsShellView.swift",
    },
}


@dataclass(frozen=True)
class Violation:
    rule: str
    path: str
    line: int
    snippet: str
    hint: str


_BLOCK_COMMENT_RX = re.compile(r"/\*|\*/|\n")
_STRING_SPECIAL_RX = re.compile(r'[\\"\n]')
_CODE_TOP_RX = re.compile(r'//|/\*|[#"]')
_CODE_INTERP_RX = re.compile(r'//|/\*|[#"()]')


@functools.lru_cache(maxsize=1024)
def lex_swift_dual(source: str) -> tuple[str, str]:
    """Single-pass Swift lexer returning (comment_stripped, string_blanked).

    Strips // and nested /* ... */ comments while handling raw strings
    (#"..."#, #\"\"\"...\"\"\"#), escaped triple quotes, and nested string
    interpolations (\\(...)), preserving exact line numbers and column offsets.
    """
    src = source.replace("\r\n", "\n").replace("\r", "\n")
    out_code: list[str] = []
    out_blank: list[str] = []
    n = len(src)
    i = 0
    block_depth = 0
    # Stack of active string frames: [is_triple, raw_hashes, interp_paren_depth]
    frames: list[list[int]] = []

    while i < n:
        if block_depth > 0:
            m = _BLOCK_COMMENT_RX.search(src, i)
            if m is None:
                spaces = " " * (n - i)
                out_code.append(spaces)
                out_blank.append(spaces)
                break
            if m.start() > i:
                spaces = " " * (m.start() - i)
                out_code.append(spaces)
                out_blank.append(spaces)
            tok = m.group(0)
            if tok == "/*":
                block_depth += 1
                out_code.append("  ")
                out_blank.append("  ")
            elif tok == "*/":
                block_depth -= 1
                out_code.append("  ")
                out_blank.append("  ")
            else:
                out_code.append("\n")
                out_blank.append("\n")
            i = m.end()
            continue

        # Inside a string literal interior (top frame has interp_paren_depth == 0)
        if frames and frames[-1][2] == 0:
            is_triple, raw_hashes, _ = frames[-1]
            m = _STRING_SPECIAL_RX.search(src, i)
            if m is None:
                tail = src[i:]
                out_code.append(tail)
                out_blank.append(" " * len(tail))
                break
            if m.start() > i:
                seg = src[i : m.start()]
                out_code.append(seg)
                out_blank.append(" " * len(seg))
            i = m.start()
            ch = src[i]

            # Check Swift escape or interpolation: '\' + raw_hashes * '#'
            if ch == "\\":
                hash_end = i + 1 + raw_hashes
                if hash_end <= n and (raw_hashes == 0 or src[i + 1 : hash_end] == "#" * raw_hashes):
                    if hash_end < n and src[hash_end] == "(":
                        frames[-1][2] = 1
                        out_code.append(src[i : hash_end + 1])
                        out_blank.append(" " * (1 + raw_hashes) + "(")
                        i = hash_end + 1
                        continue
                    if hash_end < n:
                        esc_ch = src[hash_end]
                        out_code.append(src[i : hash_end + 1])
                        out_blank.append(" " * (1 + raw_hashes) + ("\n" if esc_ch == "\n" else " "))
                        i = hash_end + 1
                        continue

            # Check closing delimiter
            if is_triple:
                close_end = i + 3 + raw_hashes
                if close_end <= n and src[i : i + 3] == '"""' and (
                    raw_hashes == 0 or src[i + 3 : close_end] == "#" * raw_hashes
                ):
                    frames.pop()
                    out_code.append('"""' + "#" * raw_hashes)
                    out_blank.append('"""' + " " * raw_hashes)
                    i = close_end
                    continue
            else:
                close_end = i + 1 + raw_hashes
                if ch == '"' and close_end <= n and (
                    raw_hashes == 0 or src[i + 1 : close_end] == "#" * raw_hashes
                ):
                    frames.pop()
                    out_code.append('"' + "#" * raw_hashes)
                    out_blank.append('"' + " " * raw_hashes)
                    i = close_end
                    continue
                if ch == "\n":
                    frames.pop()
                    out_code.append("\n")
                    out_blank.append("\n")
                    i += 1
                    continue

            out_code.append(ch)
            out_blank.append("\n" if ch == "\n" else " ")
            i += 1
            continue

        # Normal Swift code mode (top-level or inside interpolation)
        in_interp = bool(frames)
        rx = _CODE_INTERP_RX if in_interp else _CODE_TOP_RX
        m = rx.search(src, i)
        if m is None:
            tail = src[i:]
            out_code.append(tail)
            out_blank.append(tail)
            break
        if m.start() > i:
            seg = src[i : m.start()]
            out_code.append(seg)
            out_blank.append(seg)
        i = m.start()
        tok = m.group(0)

        if tok == "//":
            nl = src.find("\n", i)
            end = nl if nl != -1 else n
            spaces = " " * (end - i)
            out_code.append(spaces)
            out_blank.append(spaces)
            i = end
            continue

        if tok == "/*":
            block_depth = 1
            out_code.append("  ")
            out_blank.append("  ")
            i += 2
            continue

        if in_interp and tok == "(":
            frames[-1][2] += 1
            out_code.append("(")
            out_blank.append("(")
            i += 1
            continue

        if in_interp and tok == ")":
            frames[-1][2] -= 1
            out_code.append(")")
            out_blank.append(")")
            i += 1
            continue

        # Check raw or standard string opener: k >= 0 '#' followed by '"""' or '"'
        k = 0
        while i + k < n and src[i + k] == "#":
            k += 1
        if i + k + 2 < n and src[i + k : i + k + 3] == '"""':
            frames.append([1, k, 0])
            out_code.append("#" * k + '"""')
            out_blank.append(" " * k + '"""')
            i += k + 3
            continue
        if i + k < n and src[i + k] == '"':
            frames.append([0, k, 0])
            out_code.append("#" * k + '"')
            out_blank.append(" " * k + '"')
            i += k + 1
            continue

        # Standalone '#' sequence not opening a raw string
        hashes = "#" * k
        out_code.append(hashes)
        out_blank.append(hashes)
        i += k

    return "".join(out_code), "".join(out_blank)


def _lex_swift(source: str, *, blank_strings: bool) -> str:
    """Backward-compatible wrapper around single-pass lex_swift_dual."""
    code_text, blank_text = lex_swift_dual(source)
    return blank_text if blank_strings else code_text


def strip_comments(source: str) -> str:
    """Strip Swift // and nested /* ... */ comments while preserving exact line numbers."""
    return lex_swift_dual(source)[0]


def blank_string_literals(code_without_comments: str) -> str:
    """Blank string literal interiors while preserving newlines, quote delimiters, and balanced interpolations."""
    return lex_swift_dual(code_without_comments)[1]


def extract_balanced_call(text: str, open_paren_index: int) -> str:
    """Extract substring from '(' to its matching ')' (skipping strings)."""
    depth = 0
    in_str = False
    escaped = False
    for idx in range(open_paren_index, len(text)):
        ch = text[idx]
        if escaped:
            escaped = False
            continue
        if ch == "\\" and in_str:
            escaped = True
            continue
        if ch == '"':
            in_str = not in_str
            continue
        if in_str:
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return text[open_paren_index : idx + 1]
    return text[open_paren_index : min(len(text), open_paren_index + 600)]


def has_top_level_argument(call_body: str, arg_name: str) -> bool:
    """Check whether a balanced '(...)' call contains a top-level labeled argument `arg_name:`."""
    # `call_body` is expected to come from comment- and string-blanked text.
    paren_depth = 0
    brace_depth = 0
    bracket_depth = 0
    top_chars: list[str] = []
    for ch in call_body:
        if ch == "(":
            paren_depth += 1
            if paren_depth == 1:
                continue
            top_chars.append(" ")
            continue
        if ch == ")":
            paren_depth -= 1
            if paren_depth == 0:
                break
            top_chars.append(" ")
            continue
        if ch == "{":
            brace_depth += 1
            top_chars.append(" ")
            continue
        if ch == "}":
            brace_depth = max(0, brace_depth - 1)
            top_chars.append(" ")
            continue
        if ch == "[":
            bracket_depth += 1
            top_chars.append(" ")
            continue
        if ch == "]":
            bracket_depth = max(0, bracket_depth - 1)
            top_chars.append(" ")
            continue
        if paren_depth == 1 and brace_depth == 0 and bracket_depth == 0:
            top_chars.append(ch)
        else:
            top_chars.append(" ")
    top_level = "".join(top_chars)
    return re.search(rf"\b{re.escape(arg_name)}\s*:", top_level) is not None


def check_jui07(rel_path: str, raw_lines: list[str], call_text: str) -> list[Violation]:
    """Enforce JUI-07: no raw SF Symbols or frozen WeaveIcons bridges in SwiftUI UI code."""
    if rel_path in ALLOWLIST.get("JUI-07", set()):
        return []
    violations: list[Violation] = []

    def line_of(offset: int) -> int:
        return call_text[:offset].count("\n") + 1

    def snippet_of(line_no: int) -> str:
        return raw_lines[line_no - 1].strip() if 1 <= line_no <= len(raw_lines) else ""

    for m in re.finditer(r"\bImage\s*\(\s*systemName\s*:", call_text):
        ln = line_of(m.start())
        violations.append(
            Violation(
                "JUI-07",
                rel_path,
                ln,
                snippet_of(ln),
                "Use JadeIcon(name:style:) instead of raw Image(systemName:).",
            )
        )

    for m in re.finditer(r"\bLabel\s*\(", call_text):
        call_body = extract_balanced_call(call_text, m.end() - 1)
        if has_top_level_argument(call_body, "systemImage"):
            ln = line_of(m.start())
            violations.append(
                Violation(
                    "JUI-07",
                    rel_path,
                    ln,
                    snippet_of(ln),
                    "Use HStack { JadeIcon(...); Text(...) } instead of Label(..., systemImage:).",
                )
            )

    for m in re.finditer(r"\bWeaveIcons\.system\s*\(", call_text):
        ln = line_of(m.start())
        violations.append(
            Violation(
                "JUI-07",
                rel_path,
                ln,
                snippet_of(ln),
                "WeaveIcons.system(...) is a frozen legacy bridge; use JadeIcon(name:...) directly.",
            )
        )

    for m in re.finditer(r"\bWeaveIcons\.feature\s*\(", call_text):
        ln = line_of(m.start())
        violations.append(
            Violation(
                "JUI-07",
                rel_path,
                ln,
                snippet_of(ln),
                "WeaveIcons.feature(...) has been removed; use JadeIcon(name:...) directly.",
            )
        )

    return violations


_SIMPLE_RULES: list[tuple[str, re.Pattern[str], str]] = [
    ("JUI-01", re.compile(r"\bDivider\s*\("), "Use JadeDivider() instead of raw SwiftUI Divider()."),
    ("JUI-02", re.compile(r"\bProgressView\s*\("), "Use JadeSpinner / JadeLoadingPlaceholder / TaskProgressRow instead of ProgressView()."),
    ("JUI-03", re.compile(r"\bDisclosureGroup\s*\("), "Use JadeFoundationDisclosure instead of raw DisclosureGroup."),
    ("JUI-04", re.compile(r"\b(?:Picker|Slider)\s*\("), "Use JadeDropdown / JadeChoicePicker / JadeSegmentedControl / JadeSlider instead of raw Picker/Slider."),
    ("JUI-05", re.compile(r"\.(?:alert|confirmationDialog)\s*\("), "Use JadeAlertDialog / ConfirmSheet instead of native .alert/.confirmationDialog."),
    ("JUI-06", re.compile(r"\.help\s*\("), "Use .jadeTooltip(...) instead of native .help(...)."),
    ("JUI-09", re.compile(r"\bJadeDivider\s*\([^)]*\.hairline"), "Use default filigree JadeDivider() in production/settings views (.hairline is reserved for <40pt toolbar micro-separators or catalog demos)."),
    ("JUI-10", re.compile(r"\b(?:TextField|TextEditor)\s*\("), "Use JadeTextField / JadeTextArea / WeaveSearchField / ShellWorkspaceSearchField."),
    ("JUI-13", re.compile(r"\.glassEffect\s*\("), "Do not call raw .glassEffect() in business views; use .jadeSurface(.floatingGlass) / JadeFloatingBar / JadeIconGroup (ADR-015)."),
]
_ANY_LINE_CHECK_RX = re.compile(
    r"\b(?:Divider|ProgressView|DisclosureGroup|Picker|Slider|JadeDivider|TextField|TextEditor|Toggle)\s*\("
    r"|\.(?:alert|confirmationDialog|help|glassEffect|jadeSurface)\s*\("
)
_NEON_GREEN_RX = re.compile(r"27[Ee]684")
_TOGGLE_CALL_RX = re.compile(r"\bToggle\s*\(")
_TOGGLE_SWITCH_RX = re.compile(r"\.toggleStyle\s*\(\s*\.switch\s*\)")
_TOGGLE_JADE_RX = re.compile(r"\.toggleStyle\s*\(\s*\.(?:jadeSwitch|jadeCheckbox)\s*\)")
_SHELL_RADIUS_RX = re.compile(r"\.jadeSurface\s*\(\s*\.shell\s*,\s*radius\s*:\s*([0-9]+(?:\.[0-9]+)?)")
_JUI11_CTRL_RX = re.compile(r"\b(JadeDropdown|JadeSegmentedControl)\s*\(")


def check_source(rel_path: str, source: str, rules_only: set[str] | None = None) -> list[Violation]:
    violations: list[Violation] = []
    raw_lines = source.replace("\r\n", "\n").replace("\r", "\n").splitlines()
    code_text, call_text = lex_swift_dual(source)
    code_lines = code_text.splitlines()
    call_lines = call_text.splitlines()

    if rules_only is None or "JUI-07" in rules_only:
        violations.extend(check_jui07(rel_path, raw_lines, call_text))

    if rules_only == {"JUI-07"}:
        return violations

    simple_rules = _SIMPLE_RULES
    neon_green_rx = _NEON_GREEN_RX

    for line_no, code in enumerate(code_lines, 1):
        call_code = call_lines[line_no - 1] if line_no - 1 < len(call_lines) else code
        raw_snippet = raw_lines[line_no - 1].strip() if line_no - 1 < len(raw_lines) else code.strip()

        if (
            (rules_only is None or "JUI-12" in rules_only)
            and rel_path not in ALLOWLIST.get("JUI-12", set())
            and code.strip()
            and neon_green_rx.search(code)
        ):
            violations.append(Violation("JUI-12", rel_path, line_no, raw_snippet, "Forbidden deprecated neon green #27E684; use JadePalette / JadeMaterial tokens."))

        if not call_code.strip() or not _ANY_LINE_CHECK_RX.search(call_code):
            continue

        for rule_id, pattern, hint in simple_rules:
            if rules_only is not None and rule_id not in rules_only:
                continue
            if rel_path in ALLOWLIST.get(rule_id, set()):
                continue
            if pattern.search(call_code):
                violations.append(Violation(rule_id, rel_path, line_no, raw_snippet, hint))

        # JUI-08: Every Toggle(...) must use .toggleStyle(.jadeSwitch) or .toggleStyle(.jadeCheckbox)
        if (rules_only is None or "JUI-08" in rules_only) and _TOGGLE_CALL_RX.search(call_code):
            window = "\n".join(call_lines[line_no - 1 : min(len(call_lines), line_no + 15)])
            if _TOGGLE_SWITCH_RX.search(window):
                violations.append(
                    Violation(
                        "JUI-08",
                        rel_path,
                        line_no,
                        raw_snippet,
                        "Replace .toggleStyle(.switch) with .toggleStyle(.jadeSwitch).",
                    )
                )
            elif not _TOGGLE_JADE_RX.search(window):
                violations.append(
                    Violation(
                        "JUI-08",
                        rel_path,
                        line_no,
                        raw_snippet,
                        "Attach .toggleStyle(.jadeSwitch) or .toggleStyle(.jadeCheckbox) to Toggle.",
                    )
                )

        # JUI-14: .jadeSurface(.shell, radius: N) must stay in canonical 20..22 pt band (recommended 21 pt)
        if rules_only is None or "JUI-14" in rules_only:
            shell_match = _SHELL_RADIUS_RX.search(call_code)
            if shell_match:
                radius_val = float(shell_match.group(1))
                if not (20.0 <= radius_val <= 22.0):
                    violations.append(
                        Violation(
                            "JUI-14",
                            rel_path,
                            line_no,
                            raw_snippet,
                            f"Canonical .shell corner radius is 20–22 pt (recommended 21 pt; found {shell_match.group(1)} pt).",
                        )
                    )

    # JUI-11: JadeDropdown / JadeSegmentedControl in Settings must declare fixedWidth: or maxWidth:
    if (rules_only is None or "JUI-11" in rules_only) and rel_path.startswith("WeavePivot/App/Settings/"):
        for match in _JUI11_CTRL_RX.finditer(call_text):
            call_body = extract_balanced_call(call_text, match.end() - 1)
            if not re.search(r"\b(?:fixedWidth|maxWidth)\s*:", call_body):
                line_no = call_text[: match.start()].count("\n") + 1
                violations.append(
                    Violation(
                        "JUI-11",
                        rel_path,
                        line_no,
                        raw_lines[line_no - 1].strip() if 1 <= line_no <= len(raw_lines) else code_lines[line_no - 1].strip(),
                        f"{match.group(1)} in Settings must specify fixedWidth: or maxWidth: to prevent over-stretching.",
                    )
                )

    # JUI-15: Missing icons MUST be authored via `.agents/skills/jade-icons` — never duplicate icons inside
    # the same feature enum/tool palette or borrow semantically unrelated fallback icons.
    if (rules_only is None or "JUI-15" in rules_only) and rel_path not in ALLOWLIST.get("JUI-15", set()):
        # (a) Duplicate JadeIconName values across distinct cases inside an enum/mapping switch returning JadeIconName
        for m in re.finditer(
            r"(?:var|func)\s+\w*[Ii]con\w*(?:\([^)]*\))?\s*(?:->|:)\s*JadeIconName\s*\{([^}]+(?:\{[^}]*\}[^}]*)*)\}",
            call_text,
        ):
            body = m.group(1)
            seen_icons: dict[str, str] = {}
            for cm in re.finditer(r"case\s+([^:]+):\s*(?:return\s+)?(\.[a-zA-Z0-9_]+)", body):
                case_label = cm.group(1).strip()
                icon_name = cm.group(2)
                if icon_name in seen_icons:
                    abs_pos = m.start(1) + cm.start()
                    line_no = call_text[:abs_pos].count("\n") + 1
                    violations.append(
                        Violation(
                            "JUI-15",
                            rel_path,
                            line_no,
                            raw_lines[line_no - 1].strip() if 1 <= line_no <= len(raw_lines) else code_lines[line_no - 1].strip(),
                            f"Duplicate icon '{icon_name}' reused by '{case_label}' and '{seen_icons[icon_name]}'; author a dedicated icon via .agents/skills/jade-icons.",
                        )
                    )
                else:
                    seen_icons[icon_name] = case_label

        # (b) Duplicate JadeIconName entries inside a toolbar/tool-palette tuple array
        for m in re.finditer(r"\[[^\]]*JadeIconName[^\]]*\]\s*(?:=|\{)\s*\[([^\]]+)\]", call_text, re.S):
            arr_body = m.group(1)
            seen_arr: set[str] = set()
            for tm in re.finditer(r"\(\s*[^,]+,\s*(\.[a-zA-Z0-9_]+)\s*,", arr_body):
                icon_name = tm.group(1)
                if icon_name in seen_arr:
                    abs_pos = m.start(1) + tm.start()
                    line_no = call_text[:abs_pos].count("\n") + 1
                    violations.append(
                        Violation(
                            "JUI-15",
                            rel_path,
                            line_no,
                            raw_lines[line_no - 1].strip() if 1 <= line_no <= len(raw_lines) else code_lines[line_no - 1].strip(),
                            f"Duplicate toolbar icon '{icon_name}' in tool palette; author a dedicated icon via .agents/skills/jade-icons.",
                        )
                    )
                else:
                    seen_arr.add(icon_name)

        # (c) Semantic mis-borrowing guard for known dedicated icons
        semantic_forbidden: list[tuple[re.Pattern[str], str]] = [
            (re.compile(r'rotate90[^)\n]*\.refresh|\.refresh[^)\n]*rotate90'), "Use dedicated .rotateClockwise instead of .refresh for 90° rotation."),
            (re.compile(r'capture\.tool\.blur[^)\n]*\.mistVeil|\.mistVeil[^)\n]*capture\.tool\.blur'), "Use dedicated .gaussianBlur instead of .mistVeil for Blur."),
            (re.compile(r'capture\.tool\.spotlight[^)\n]*\.lightbulbHint|\.lightbulbHint[^)\n]*capture\.tool\.spotlight'), "Use dedicated .spotlight instead of .lightbulbHint for Spotlight."),
            (re.compile(r'capture\.tool\.magnifier[^)\n]*\.search|\.search[^)\n]*capture\.tool\.magnifier'), "Use dedicated .loupeMagnifier instead of .search for Magnifier."),
            (re.compile(r'capture\.tool\.line[^)\n]*\.minus|\.minus[^)\n]*capture\.tool\.line'), "Use dedicated .lineStroke instead of .minus for Line tool."),
            (re.compile(r'pixelRuler[^)\n]*\.crop|\.crop[^)\n]*pixelRuler'), "Use dedicated .pixelRuler instead of .crop for Pixel Ruler."),
            (re.compile(r'(?:qrBarcode|qr\.decode)[^)\n]*\.grid|\.grid[^)\n]*(?:qrBarcode|qr\.decode)'), "Use dedicated .qrCode instead of .grid for QR/Barcode."),
            (re.compile(r'(?:aiCutout|cutout\.(?:run|dropHint))[^)\n]*\.(?:crop|sketchGem)|\.(?:crop|sketchGem)[^)\n]*(?:aiCutout|cutout\.(?:run|dropHint))'), "Use dedicated .subjectCutout instead of .crop/.sketchGem for AI Cutout."),
            (re.compile(r'toolbox\.data\.minify[^)\n]*\.compressImage|\.compressImage[^)\n]*toolbox\.data\.minify'), "Use dedicated .minifyCode instead of .compressImage for code minification."),
        ]
        for line_no, code in enumerate(code_lines, 1):
            for pat, hint in semantic_forbidden:
                if pat.search(code):
                    violations.append(Violation("JUI-15", rel_path, line_no, code.strip(), f"{hint} (Missing icons must be generated via .agents/skills/jade-icons.)"))

    return violations


def run_repo_scan(root: pathlib.Path) -> tuple[int, list[Violation]]:
    files_checked = 0
    all_violations: list[Violation] = []
    for scan_dir in SCAN_DIRS:
        base = root / scan_dir
        if not base.exists():
            continue
        for swift_file in sorted(base.rglob("*.swift")):
            files_checked += 1
            rel = swift_file.relative_to(root).as_posix()
            all_violations.extend(check_source(rel, swift_file.read_text(encoding="utf-8")))
    for scan_dir in ICON_ONLY_SCAN_DIRS:
        base = root / scan_dir
        if not base.exists():
            continue
        for swift_file in sorted(base.rglob("*.swift")):
            files_checked += 1
            rel = swift_file.relative_to(root).as_posix()
            all_violations.extend(check_source(rel, swift_file.read_text(encoding="utf-8"), rules_only={"JUI-07"}))
    return files_checked, all_violations


def run_self_test() -> int:
    bad_sample = """
    struct BadSettingsView: View {
        var body: some View {
            VStack {
                Divider()
                ProgressView()
                DisclosureGroup("Adv") { EmptyView() }
                Picker("X", selection: $x) { Text("A") }
                Text("Hi").help("native")
                Image(systemName: "gear")
                Label(host.text("ok"),
                      systemImage: "checkmark")
                WeaveIcons.system(.copy)
                WeaveIcons.feature(.desk)
                Toggle("Flag", isOn: $b).toggleStyle(.switch)
                JadeDivider(style: .hairline)
                TextField("Name", text: $t)
                JadeDropdown(label: "L", value: $v, options: ["A"])
                JadeSegmentedControl(titles: ["A", "B"], selection: $s)
                Color.clear.jadeSurface(.shell, radius: 14)
                Text("#27E684").glassEffect()
            }
            .alert("Title", isPresented: $show) { }
        }
        var sampleIcon: JadeIconName {
            switch mode {
            case .first: .grid
            case .second: .grid
            }
        }
    }
    """
    hits = check_source("WeavePivot/App/Settings/BadSettingsView.swift", bad_sample)
    rules_hit = {v.rule for v in hits}
    expected = {f"JUI-{i:02d}" for i in range(1, 16)}
    missing = sorted(expected - rules_hit)
    if missing:
        print(f"SELF-TEST FAILED: missed rules {missing}", file=sys.stderr)
        return 1
    jui07_hits = [v for v in hits if v.rule == "JUI-07"]
    if len(jui07_hits) != 4:
        print(f"SELF-TEST FAILED: expected 4 JUI-07 hits (Image, Label, WeaveIcons.system, WeaveIcons.feature), got {len(jui07_hits)}", file=sys.stderr)
        return 1

    # Verify DesignSystemIconsView.swift has zero JUI-07 exemptions
    gallery_sample = """
    struct Preview: View {
        var body: some View {
            VStack {
                WeaveIcons.feature(.desk)
                WeaveIcons.system(.copy)
                Image(systemName: "star")
            }
        }
    }
    """
    gallery_hits = [v for v in check_source("WeavePivot/App/DesignSystemIconsView.swift", gallery_sample) if v.rule == "JUI-07"]
    if len(gallery_hits) != 3:
        print(f"SELF-TEST FAILED: expected 3 JUI-07 hits in DesignSystemIconsView.swift (zero exemptions), got {len(gallery_hits)}", file=sys.stderr)
        return 1

    # Verify comments, raw strings, escaped triple quotes, interpolations & closures do not false-positive
    clean_sample = r'''
    struct CleanView: View {
        // Image(systemName: "gear") WeaveIcons.system(.copy) #27E684
        /* Nested /* Image(systemName: "star") #27E684 */
           Label("X", systemImage: "checkmark")
           WeaveIcons.feature(.desk)
        */
        let doc = "Image(systemName: \"gear\") Label(\"x\", systemImage: \"y\") WeaveIcons.system(.copy)"
        let uiLiteral = "Divider() ProgressView() DisclosureGroup() Picker() Slider() .alert() .help() JadeDivider(style: .hairline) TextField() .glassEffect() Toggle(\"Flag\", isOn: $b) .jadeSurface(.shell, radius: 4)"
        let rawDoc = #"Use "Image(systemName: "gear")" and "Divider() .glassEffect()" only in docs"#
        let rawMulti = #"""
            Image(systemName: "star")
            WeaveIcons.system(.copy)
            Divider()
            ProgressView()
            .alert("Title", isPresented: $show) {}
        """#
        var body: some View {
            Label(
                title: {
                    let map = [systemImage: "val"]
                    Text(map[systemImage] ?? "")
                },
                icon: { JadeIcon(name: .desk, size: 18) }
            )
        }
    }
    '''
    clean_hits = check_source("WeavePivot/App/CleanView.swift", clean_sample)
    if clean_hits:
        print(f"SELF-TEST FAILED: false positive on comments/strings/closures: {clean_hits}", file=sys.stderr)
        return 1

    # Verify lexer bypass regressions (raw strings, escaped triple quotes, nested interpolations)
    bypass_sample = (
        'struct BypassView: View {\n'
        '    let p = #"foo " /* bar"#\n'
        '    let r = #"\\"#\n'
        '    let m = """\n'
        '        \\""" still inside triple string\n'
        '    """\n'
        '    let interpComment = "prefix \\(flag ? "/*" : "x") suffix"\n'
        '    var body: some View {\n'
        '        VStack {\n'
        '            Image(systemName: "gear")\n'
        '            Label("Open \\(url ?? "https://example.com")", systemImage: "link")\n'
        '            Label("\\(flag ? "(" : "x")", systemImage: "star")\n'
        '        }\n'
        '    }\n'
        '}\n'
    )
    bypass_hits = [v for v in check_source("WeavePivot/App/BypassView.swift", bypass_sample) if v.rule == "JUI-07"]
    if len(bypass_hits) != 3:
        print(f"SELF-TEST FAILED: expected 3 JUI-07 hits after raw/triple/interpolation strings, got {len(bypass_hits)}: {bypass_hits}", file=sys.stderr)
        return 1

    print(f"SELF-TEST PASSED: all {len(expected)} Jade UI standard rules + JUI-07 hardened & lexer checks verified ({len(hits)} sample violations).")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Check WeavePivot SwiftUI views against JADE_UI_STANDARD.md.")
    parser.add_argument("--self-test", action="store_true", help="Run built-in negative detection self-test.")
    args = parser.parse_args()

    if args.self_test:
        return run_self_test()

    files_checked, violations = run_repo_scan(ROOT)
    if violations:
        print(f"Jade UI Standard check FAILED ({len(violations)} violations across {files_checked} files):", file=sys.stderr)
        for v in violations:
            print(f"  [{v.rule}] {v.path}:{v.line} — {v.hint}\n      > {v.snippet}", file=sys.stderr)
        return 1

    print(f"Jade UI Standard check PASSED (0 violations across {files_checked} Swift files).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
