#!/usr/bin/env python3
"""
WeavePivot Unified Engineering Standards Static Guard.

Enforces the 53 active engineering, architecture, horology, security & integrity rules:
  - JUI-01..15  (docs/design/JADE_UI_STANDARD.md via check-jade-ui-standard.py)
  - BKD-01..07  (docs/engineering/SWIFT_BACKEND_STANDARD.md)
  - BKD-08      (Cross-layer module boundaries: WeaveMediaUI DAG, App 8-file composition root, Plugins x StageHosts)
  - BKD-09      (Non-View @FocusState forbidden in production Swift code)
  - BKD-10      (Bare NSApp. / NSApp!. forbidden in production Swift code; require NSApp?.)
  - BKD-11      (Swift String .contains("\\r") / .contains("\\n") forbidden; use .utf8 / .unicodeScalars)
  - BKD-12      (Production classes/actors holding NSEvent monitors, DispatchSource, or stored POSIX FDs must declare primary deinit / isolated deinit)
  - MOT-01..12  (docs/design/MOTION_STANDARD.md V3.0 — Perceptual Spring single source, A2 Jade floating surfaces, auto-sleeping CADisplayLink allowlist, zero .shadow(.inner), zero Animatable GlassEffectContainer, zero matchedGeometryEffect, zero .easeIn(, zero StageHosts ViewThatFits)
  - HOR-01..04  (docs/design/HOROLOGY_INSTRUMENT_STANDARD.md — Horology SSOT single-shell discipline, zero .clear gradient stops in horological instruments, zero .muttonFatWhite in Control Center / horology decks, zero resurrected deleted legacy Weave* compatibility layer)
  - TST-01..02  (docs/engineering/TESTING_AND_L10N_STANDARD.md)
  - L10N-01..04 (docs/engineering/TESTING_AND_L10N_STANDARD.md & docs/design/TERMINOLOGY_STANDARD.md SSOT)
  - PRJ-01      (Xcode project.pbxproj target membership sync via exact repo-relative POSIX paths)
  - PRJ-02      (Zero bundled third-party .ttf/.otf/.ttc/.woff/.woff2 font files)
  - PRJ-03      (Domain-oriented Swift filenames & XCTestCase classes — zero Phase/Stage/Sprint milestone tokens; .gitignore must not ignore AGENTS.md / Package.swift)
  - SEC-01      (Zero real local /Users/<real-user> paths or embedded private keys/API tokens in Swift/JSON/YAML/scripts/pbxproj/xcstrings)

Usage:
  python3 scripts/check-engineering-standards.py              # Full static scan
  python3 scripts/check-engineering-standards.py --self-test  # Positive & negative detection self-test
  python3 scripts/check-engineering-standards.py --audit-l10n # Non-blocking report of unreferenced Localizable.xcstrings keys
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import pathlib
import posixpath
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass

ROOT = pathlib.Path(__file__).resolve().parent.parent


@dataclass(frozen=True)
class Violation:
    rule: str
    path: str
    line: int
    snippet: str
    hint: str


# Audited cross-plugin coupling ratchet (BKD-03):
# Zeroed in Phase 3; any cross-plugin reference now fails the guard unconditionally.
BKD03_FROZEN_COUPLINGS: set[tuple[str, str, str]] = set()

BKD04_NETWORK_ALLOWLIST: set[str] = {
    # ADR-026: Host-mediated opt-in plugin network broker with domain allowlist, anti-SSRF,
    # redirect re-validation, ephemeral sessions, Mist Shield gating, and redacted audit.
    "WeavePivot/WeaveKernel/Network/PluginNetworkBroker.swift",
    # First-party GitHub updates only. Fixed repository, checked redirects, no credentials.
    "WeavePivot/WeaveServices/AppUpdateService.swift",
}

BKD06_SMAPP_ALLOWLIST: set[str] = {
    # ADR-028: User-explicit opt-in main-app Launch at Login via public SMAppService.mainApp
    # (zero background daemons/agents; isolated behind LaunchAtLoginControlling for tests/smoke).
    "WeavePivot/App/ShellWindowController.swift",
}

BKD07_PRINT_ALLOWLIST: set[str] = {
    # #if DEBUG --smoke machine-readable JSON output harness
    "WeavePivot/App/ShellSmokeHarness.swift",
}

MOT07_DISPLAYLINK_ALLOWLIST: set[str] = {
    # On-demand auto-sleeping 120Hz 2D damped pendulum for Golden Weft (MOTION_STANDARD V2.0)
    "WeavePivot/WeaveKernel/StageHosts/WeftPendulumPhysics.swift",
    # On-demand auto-sleeping 120Hz procedural Wukong gaze & spring driver for Weave Island (ADR-029)
    "WeavePivot/WeaveKernel/StageHosts/IslandWukongStageOverlay.swift",
    # #if DEBUG --motion-bench frame-interval probe (active only during benchmark scenarios)
    "WeavePivot/App/MotionBenchmarkHarness.swift",
}

# Explicit 6-file Stage-2 thin forwarding facade allowlist (HOR-01).
# These thin wrappers must delegate directly to `JadeInstrumentObsidianShell` / `JadeInstrumentCeladonShell` / `JadeInstrumentScrew`;
# any new plugin or file outside `WeavePivot/DesignSystem/Horology/` must call `JadeInstrument*` directly.
HOR01_STAGE2_THIN_FACADE_ALLOWLIST: set[str] = {
    "WeavePivot/DesignSystem/Components/YujianInstrumentControls.swift",
    "WeavePivot/DesignSystem/Components/YujianControlCenterDeckView.swift",
    "WeavePivot/DesignSystem/Components/YuelingInstrumentControls.swift",
    "WeavePivot/DesignSystem/Components/YuelingControlCenterDeckView.swift",
    "WeavePivot/DesignSystem/Components/JadeObsidianLivePulseAtoms.swift",
    "WeavePivot/DesignSystem/Components/LianxingInstrumentAtoms.swift",
}

HOROLOGY_INSTRUMENT_PREFIXES: tuple[str, ...] = (
    "Qingyin",
    "Yujian",
    "Yueling",
    "Zhiwei",
    "Lianxing",
    "Zhiliu",
    "Yishu",
    "Wanxiang",
    "JadeObsidian",
    "JadeControlCenter",
    "JadePluginControlCenter",
    "IslandSystem",
)

HOR01_LOCAL_SHELL_STRUCT_RX = re.compile(
    r"^\s*(?:(?:public|internal|package|private|fileprivate)\s+)?struct\s+"
    r"([A-Za-z_][A-Za-z0-9_]*(?:ObsidianChassis|CeladonGlassSurface|CeladonSurface|CornerScrew))\b"
)
HOR02_GRADIENT_CALL_RX = re.compile(r"\b(?:RadialGradient|LinearGradient|AngularGradient)\s*\(")
HOR02_CLEAR_STOP_RX = re.compile(r"(?<![A-Za-z0-9_])(?:Color\s*\.\s*clear|\.\s*clear)\b")
HOR03_MUTTON_FAT_RX = re.compile(r"\.muttonFatWhite\b")
HOR04_LEGACY_COMPAT_RX = re.compile(
    r"\b("
    r"WeaveGlassSurfaceModifier|weaveGlassSurface|WeaveGlassGroup|WeaveSolidCardModifier|weaveSolidCard|"
    r"WeavePressableButtonStyle|WeaveKeycapBadge|WeaveColorToken|WeaveAppearance|WeaveContrast|"
    r"WeaveSpacing|WeaveRadius|WeaveTypography|WeaveSearchDebouncer|WeaveSearchField|"
    r"BegoniaWindowShape|BegoniaMedallion|JadeCornerFrame|RuyiKnotDivider|CinnabarSealBadge|CeladonAmbientBackdrop|"
    r"IslandActionTile|ClipRowModel|ClipRow|AssetTile|EmptyStateView|"
    r"FilterChipBar|FilterChipItem|BatchActionBar|BatchActionItem|BatchActionMenu"
    r")\b|\bWeaveIcons\s*\.\s*system\s*\("
)


def is_horology_instrument_path(rel_path: str) -> bool:
    if rel_path.startswith("WeavePivot/DesignSystem/Horology/"):
        return True
    basename = posixpath.basename(rel_path)
    if basename.startswith(HOROLOGY_INSTRUMENT_PREFIXES):
        return True
    if "ControlCenter" in basename and (
        rel_path.startswith("WeavePivot/DesignSystem/") or rel_path.startswith("WeavePivot/Plugins/")
    ):
        return True
    return False


def _extract_balanced_block(text: str, open_idx: int, open_ch: str, close_ch: str) -> int:
    depth = 0
    for idx in range(open_idx, len(text)):
        ch = text[idx]
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return idx
    return len(text) - 1


def check_horology_and_legacy_source(rel_path: str, source: str, *, is_test: bool = False) -> list[Violation]:
    """HOR-01..04: Horology SSOT single-shell discipline, zero .clear gradient stops, zero .muttonFatWhite in Control Center/Horology, zero legacy Weave* compatibility resurrection."""
    violations: list[Violation] = []
    raw_lines, _, call_lines = lex_swift_code(source)
    call_text = "\n".join(call_lines)

    # HOR-04: Deleted legacy compatibility layer must never be resurrected in production or tests
    for idx, call_line in enumerate(call_lines, 1):
        if not call_line.strip():
            continue
        snippet = raw_lines[idx - 1].strip() if idx - 1 < len(raw_lines) else call_line.strip()
        for lm in HOR04_LEGACY_COMPAT_RX.finditer(call_line):
            sym = lm.group(1) or "WeaveIcons.system("
            violations.append(
                Violation(
                    "HOR-04",
                    rel_path,
                    idx,
                    snippet,
                    f"Legacy compatibility symbol '{sym}' was deleted; use only the two canonical systems: Jade* (App/Hub) or Horology/ JadeInstrument* (Island/Compartments/Control Center).",
                )
            )

    if is_test:
        return violations

    is_horology_ssot = rel_path.startswith("WeavePivot/DesignSystem/Horology/")
    is_horology_surface = is_horology_instrument_path(rel_path)
    is_control_center = "ControlCenter" in posixpath.basename(rel_path)

    # HOR-01: Forbid private re-declaration of ObsidianChassis / CeladonGlassSurface / CeladonSurface / CornerScrew outside Horology/
    if not is_horology_ssot:
        line_offsets: list[int] = []
        offset = 0
        for line in call_lines:
            line_offsets.append(offset)
            offset += len(line) + 1
        for idx, call_line in enumerate(call_lines, 1):
            sm = HOR01_LOCAL_SHELL_STRUCT_RX.match(call_line)
            if not sm:
                continue
            struct_name = sm.group(1)
            snippet = raw_lines[idx - 1].strip() if idx - 1 < len(raw_lines) else call_line.strip()
            if rel_path not in HOR01_STAGE2_THIN_FACADE_ALLOWLIST:
                violations.append(
                    Violation(
                        "HOR-01",
                        rel_path,
                        idx,
                        snippet,
                        f"Private horological shell/screw '{struct_name}' forbidden outside WeavePivot/DesignSystem/Horology/; use JadeInstrumentObsidianShell / JadeInstrumentCeladonShell / JadeInstrumentScrew directly.",
                    )
                )
            else:
                brace_pos = call_text.find("{", line_offsets[idx - 1])
                if brace_pos != -1:
                    end_pos = _extract_balanced_block(call_text, brace_pos, "{", "}")
                    body = call_text[brace_pos : end_pos + 1]
                    delegates_ssot = any(
                        tok in body
                        for tok in ("JadeInstrumentObsidianShell", "JadeInstrumentCeladonShell", "JadeInstrumentScrew")
                    )
                    draws_local = bool(re.search(r"\b(?:Canvas|LinearGradient|RadialGradient)\b", body))
                    if not delegates_ssot or draws_local:
                        violations.append(
                            Violation(
                                "HOR-01",
                                rel_path,
                                idx,
                                snippet,
                                f"Stage-2 facade '{struct_name}' must delegate strictly to JadeInstrument* SSOT with zero local Canvas/Gradient shell rendering.",
                            )
                        )

    # HOR-02: Zero .clear / Color.clear inside gradients in Horology/ and horological instruments
    if is_horology_surface:
        seen_hor02_lines: set[int] = set()
        for gm in HOR02_GRADIENT_CALL_RX.finditer(call_text):
            paren_pos = gm.end() - 1
            end_pos = _extract_balanced_block(call_text, paren_pos, "(", ")")
            args_text = call_text[paren_pos : end_pos + 1]
            for cm in HOR02_CLEAR_STOP_RX.finditer(args_text):
                abs_pos = paren_pos + cm.start()
                line_no = call_text.count("\n", 0, abs_pos) + 1
                if line_no in seen_hor02_lines:
                    continue
                seen_hor02_lines.add(line_no)
                snippet = raw_lines[line_no - 1].strip() if line_no - 1 < len(raw_lines) else ".clear"
                violations.append(
                    Violation(
                        "HOR-02",
                        rel_path,
                        line_no,
                        snippet,
                        "Never use `.clear` / `Color.clear` inside gradients in Horology instruments; fade to same-hue `.opacity(0.0)` to avoid grey banding on Song Celadon glass.",
                    )
                )

    # HOR-03: Zero legacy .muttonFatWhite in Control Center & Horology decks
    if is_horology_surface or is_control_center:
        for idx, call_line in enumerate(call_lines, 1):
            if HOR03_MUTTON_FAT_RX.search(call_line):
                snippet = raw_lines[idx - 1].strip() if idx - 1 < len(raw_lines) else call_line.strip()
                violations.append(
                    Violation(
                        "HOR-03",
                        rel_path,
                        idx,
                        snippet,
                        "Legacy `.muttonFatWhite` is forbidden in Control Center and Horology decks; use JadeInstrumentCeladonShell / JadeInstrumentObsidianShell.",
                    )
                )

    return violations


# Explicit 8-file App/ composition-root allowlist per docs/architecture/05-module-boundaries.md (BKD-08).
APP_COMPOSITION_ROOT_ALLOWLIST: set[str] = {
    "WeavePivot/App/ApplicationController.swift",
    "WeavePivot/App/ApplicationController+PluginEcosystem.swift",
    "WeavePivot/App/ApplicationController+PluginWiring.swift",
    "WeavePivot/App/ApplicationController+FlowAndStageSync.swift",
    "WeavePivot/App/ApplicationController+SettingsAndPermissions.swift",
    "WeavePivot/App/PluginServiceBrokers.swift",
    "WeavePivot/App/ShellViews.swift",
    "WeavePivot/App/ShellSmokeHarness.swift",
}

L10N03_LANGUAGE_NAMES: set[str] = {"简体中文"}

# Synthetic / placeholder usernames permitted in unit-test redaction fixtures
SAFE_FIXTURE_USERS: set[str] = {
    "alice",
    "bob",
    "charlie",
    "example",
    "fixture",
    "mock",
    "placeholder",
    "redacted",
    "sample",
    "shared",
    "test",
    "tester",
    "user",
}

# Files explicitly excluded from WeavePivotTests target compilation (only @main app entry point)
EXPECTED_APP_ONLY_FILES: set[str] = {"WeavePivot/App/WeavePivotApp.swift"}

CANONICAL_CORE_SPM_PRODUCTS: tuple[str, ...] = (
    "WeavePluginKit",
    "WeaveKernelCore",
    "WeaveServices",
    "WeaveFlowEngine",
    "WeaveDesignSystem",
    "WeaveMediaUI",
)

CANONICAL_PLUGIN_SPM_PRODUCTS: tuple[str, ...] = (
    "WeaveArchiveConvertPlugin",
    "WeaveCalendarPlugin",
    "WeaveCapturePlugin",
    "WeaveClipboardPlugin",
    "WeaveDeskPlugin",
    "WeaveFlowPlugin",
    "WeaveMediaControlPlugin",
    "WeaveMenuBarPlugin",
    "WeaveQuickNotePlugin",
    "WeaveTranslatePlugin",
    "WeaveZhiweiPlugin",
)

CANONICAL_SPM_PRODUCTS: tuple[str, ...] = CANONICAL_CORE_SPM_PRODUCTS + CANONICAL_PLUGIN_SPM_PRODUCTS

CANONICAL_SPM_TARGET_PATHS: dict[str, str] = {
    "WeavePluginKit": "WeavePivot/WeavePluginKit",
    "WeaveKernelCore": "WeavePivot/WeaveKernel",
    "WeaveServices": "WeavePivot/WeaveServices",
    "WeaveFlowEngine": "WeavePivot/WeaveKernel/FlowEngine",
    "WeaveDesignSystem": "WeavePivot/DesignSystem",
    "WeaveMediaUI": "WeavePivot/WeaveMediaUI",
    "WeaveArchiveConvertPlugin": "WeavePivot/Plugins/ArchiveConvertPlugin",
    "WeaveCalendarPlugin": "WeavePivot/Plugins/CalendarPlugin",
    "WeaveCapturePlugin": "WeavePivot/Plugins/CapturePlugin",
    "WeaveClipboardPlugin": "WeavePivot/Plugins/ClipboardPlugin",
    "WeaveDeskPlugin": "WeavePivot/Plugins/DeskPlugin",
    "WeaveFlowPlugin": "WeavePivot/Plugins/FlowPlugin",
    "WeaveMediaControlPlugin": "WeavePivot/Plugins/MediaControlPlugin",
    "WeaveMenuBarPlugin": "WeavePivot/Plugins/MenuBarPlugin",
    "WeaveQuickNotePlugin": "WeavePivot/Plugins/QuickNotePlugin",
    "WeaveTranslatePlugin": "WeavePivot/Plugins/TranslatePlugin",
    "WeaveZhiweiPlugin": "WeavePivot/Plugins/ZhiweiPlugin",
}

_CANONICAL_SPM_PATH_PREFIXES: tuple[str, ...] = tuple(
    p.rstrip("/") + "/" for p in CANONICAL_SPM_TARGET_PATHS.values()
)


def is_spm_owned_swift_path(rel_path: str) -> bool:
    """Return True iff `rel_path` belongs to one of the 14 Package.swift library targets (6 core + 8 isolated plugins)."""
    if rel_path.startswith("WeavePivot/WeaveKernel/StageHosts/"):
        return False
    return rel_path.startswith(_CANONICAL_SPM_PATH_PREFIXES)

TOP_LEVEL_TYPE_DECL_RX = re.compile(
    r"^\s*(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\))?\s+)*"
    r"(?:(?:public|internal|package|open|final|nonisolated|indirect|distributed)\s+)*"
    r"(?:class|struct|enum|actor|protocol|typealias)\s+([A-Z][A-Za-z0-9_]+)\b"
)

TYPE_HEADER_RX = re.compile(
    r"^\s*(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\))?\s+)*"
    r"(?:(?:public|internal|package|open|private|fileprivate|final|nonisolated|indirect|distributed)\s+)*"
    r"(class|struct|enum|actor|extension)\s+(?!(?:var|let|func|subscript|override|final|static)\b)([A-Za-z_][A-Za-z0-9_.]*)"
)


def load_ui_checker():
    ui_script = ROOT / "scripts/check-jade-ui-standard.py"
    spec = importlib.util.spec_from_file_location("check_jade_ui_standard", ui_script)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


_UI_CHECKER_CACHE = None


def get_ui_checker():
    global _UI_CHECKER_CACHE
    if _UI_CHECKER_CACHE is None:
        _UI_CHECKER_CACHE = load_ui_checker()
    return _UI_CHECKER_CACHE


def lex_swift_code(source: str) -> tuple[list[str], list[str], list[str]]:
    """Return (raw_lines, comment_stripped_lines, string_blanked_lines) using the cached single-pass Swift lexer."""
    ui_mod = get_ui_checker()
    raw_lines = source.replace("\r\n", "\n").replace("\r", "\n").splitlines()
    no_comments, blanked = ui_mod.lex_swift_dual(source)
    return raw_lines, no_comments.splitlines(), blanked.splitlines()


def _strip_generic_params_and_where(header: str) -> str:
    """Strip balanced <...> generic parameter lists (skipping `->` arrows) and trailing `where ...` clauses."""
    out: list[str] = []
    angle_depth = 0
    i = 0
    n = len(header)
    while i < n:
        ch = header[i]
        if ch == "-" and i + 1 < n and header[i + 1] == ">":
            if angle_depth == 0:
                out.append("->")
            i += 2
            continue
        if ch == "<":
            angle_depth += 1
        elif ch == ">":
            if angle_depth > 0:
                angle_depth -= 1
        elif angle_depth == 0:
            out.append(ch)
        i += 1
    cleaned = "".join(out)
    cleaned = re.sub(r"\bwhere\b.*$", "", cleaned, flags=re.S)
    return cleaned


def _header_conforms_to_view(header: str) -> bool:
    cleaned = _strip_generic_params_and_where(header)
    if ":" not in cleaned:
        return False
    _, inheritance = cleaned.split(":", 1)
    attr_prefix_rx = re.compile(r"^(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\))?\s+)+")
    for part in inheritance.split(","):
        token = attr_prefix_rx.sub("", part.strip()).strip()
        if token in {"View", "SwiftUI.View"}:
            return True
    return False


def check_non_view_focus_state(
    rel_path: str,
    raw_lines: list[str],
    call_lines: list[str],
) -> list[Violation]:
    """BKD-09: Forbid @FocusState inside non-View types (e.g. ToggleStyle / ButtonStyle)."""
    joined = "\n".join(call_lines)
    if "@FocusState" not in joined:
        return []

    # First pass: collect same-file extensions adding `: View` conformance (e.g. `extension Foo: View`)
    view_extensions: set[str] = set()
    ext_buf: list[str] = []
    in_ext_hdr = False
    for line in call_lines:
        if not in_ext_hdr:
            m = TYPE_HEADER_RX.match(line)
            if m and m.group(1) == "extension":
                ext_buf = [line]
                if "{" in line:
                    hdr = line.split("{", 1)[0]
                    if _header_conforms_to_view(hdr):
                        view_extensions.add(m.group(2).split(".")[-1])
                    ext_buf = []
                else:
                    in_ext_hdr = True
        else:
            ext_buf.append(line)
            if "{" in line:
                full = "\n".join(ext_buf).split("{", 1)[0]
                m = TYPE_HEADER_RX.match(ext_buf[0])
                if m and _header_conforms_to_view(full):
                    view_extensions.add(m.group(2).split(".")[-1])
                ext_buf = []
                in_ext_hdr = False

    violations: list[Violation] = []
    depth = 0
    # Stack entries: (entry_depth, kind, simple_name, is_view)
    type_stack: list[tuple[int, str, str, bool]] = []
    pending_hdr: list[str] | None = None
    pending_kind = ""
    pending_name = ""
    focus_rx = re.compile(r"@FocusState\b")

    for idx, line in enumerate(call_lines, 1):
        if pending_hdr is None:
            m = TYPE_HEADER_RX.match(line)
            if m:
                pending_kind = m.group(1)
                pending_name = m.group(2).split(".")[-1]
                pending_hdr = [line]
        else:
            pending_hdr.append(line)

        events: list[tuple[int, str]] = []
        for pos, ch in enumerate(line):
            if ch == "{":
                events.append((pos, "open"))
            elif ch == "}":
                events.append((pos, "close"))
        for fm in focus_rx.finditer(line):
            events.append((fm.start(), "focus"))
        events.sort(key=lambda item: item[0])

        for pos, ev_kind in events:
            if ev_kind == "open":
                depth += 1
                if pending_hdr is not None:
                    hdr_before_brace = "\n".join(pending_hdr[:-1] + [line[:pos]])
                    is_view = _header_conforms_to_view(hdr_before_brace) or (pending_name in view_extensions)
                    type_stack.append((depth, pending_kind, pending_name, is_view))
                    pending_hdr = None
            elif ev_kind == "close":
                while type_stack and type_stack[-1][0] == depth:
                    type_stack.pop()
                depth = max(0, depth - 1)
            elif ev_kind == "focus":
                enclosing = type_stack[-1] if type_stack else None
                enclosing_is_view = bool(enclosing and (enclosing[3] or enclosing[2] in view_extensions))
                if not enclosing_is_view:
                    snippet = raw_lines[idx - 1].strip() if idx - 1 < len(raw_lines) else line.strip()
                    owner_desc = f"{enclosing[1]} {enclosing[2]}" if enclosing else "top-level/unknown scope"
                    violations.append(
                        Violation(
                            "BKD-09",
                            rel_path,
                            idx,
                            snippet,
                            f"@FocusState is only valid inside a View struct (found in {owner_desc}); extract an inner `struct ...: View`.",
                        )
                    )

    return violations


def check_backend_and_motion_source(rel_path: str, source: str) -> list[Violation]:
    violations: list[Violation] = []
    raw_lines, code_lines, call_lines = lex_swift_code(source)

    is_plugin_kit = rel_path.startswith("WeavePivot/WeavePluginKit/")
    is_non_ui_kernel = rel_path.startswith("WeavePivot/WeaveKernel/") and "/StageHosts/" not in rel_path
    is_business_layer = (
        rel_path.startswith("WeavePivot/App/")
        or rel_path.startswith("WeavePivot/Plugins/")
        or rel_path.startswith("WeavePivot/WeaveKernel/")
        or rel_path.startswith("WeavePivot/WeaveMediaUI/")
    )
    is_app_or_plugin = (
        rel_path.startswith("WeavePivot/App/")
        or rel_path.startswith("WeavePivot/Plugins/")
        or rel_path.startswith("WeavePivot/WeaveMediaUI/")
    )

    ui_import_rx = re.compile(r"^\s*import\s+(SwiftUI|AppKit|Cocoa|WebKit)\b")
    network_rx = re.compile(r"\b(URLSession|NWConnection|NWBrowser|CFHTTP|URLConnection)\b")
    private_rx = re.compile(r"\b(dlopen|dlsym|NSClassFromString|libproc)\b")
    smapp_rx = re.compile(r"\bSMAppService\b")
    raw_print_rx = re.compile(r"(?<!\w)(?:print|debugPrint|NSLog)\s*\(")
    bare_nsapp_rx = re.compile(r"\bNSApp\s*!?\s*\.")
    crlf_lit = r'(?:"(?:\\r|\\n)"|Character\s*\(\s*"(?:\\r|\\n)"\s*\))'
    crlf_contains_direct_rx = re.compile(rf"\.contains\s*\(\s*{crlf_lit}\s*\)", re.S)
    crlf_contains_where_rx = re.compile(
        rf"\.contains\s*(?:\(\s*where\s*:\s*\{{[^{{}}]{{0,240}}?(?:(?:==|!=)\s*{crlf_lit}|{crlf_lit}\s*(?:==|!=))[^{{}}]{{0,240}}?\}}\s*\)|\{{\s*[^{{}}]{{0,240}}?(?:(?:==|!=)\s*{crlf_lit}|{crlf_lit}\s*(?:==|!=))[^{{}}]{{0,240}}?\}})",
        re.S,
    )
    async_canvas_rx = re.compile(r"rendersAsynchronously\s*:\s*true")
    timeline_rx = re.compile(r"\bTimelineView\s*\(")
    timer_rx = re.compile(r"\bTimer\.(?:scheduledTimer|publish)\b")
    repeat_forever_rx = re.compile(r"\.repeatForever\s*\(")
    legacy_spring_rx = re.compile(r"\.spring\s*\(\s*response\s*:")
    ns_anim_ctx_rx = re.compile(r"\bNSAnimationContext\.(?:runAnimationGroup|animate)\b")
    display_link_rx = re.compile(r"\bCADisplayLink\b")
    inner_shadow_rx = re.compile(r"\.shadow\s*\(\s*\.inner\b")
    matched_geometry_rx = re.compile(r"\.matchedGeometryEffect\s*\(")
    ease_in_call_rx = re.compile(r"(?:\bAnimation|(?<!\w))\.easeIn\s*\(")
    view_that_fits_rx = re.compile(r"\bViewThatFits\s*\(")
    glass_container_rx = re.compile(r"\bGlassEffectContainer\b")
    animatable_type_rx = re.compile(r"\b(?:struct|class)\s+[A-Za-z_][A-Za-z0-9_]*[^;{]*:\s*[^;{]*\bAnimatable\b")
    is_jade_design_system = rel_path.startswith("WeavePivot/DesignSystem/Jade/")
    is_stage_host = rel_path.startswith("WeavePivot/WeaveKernel/StageHosts/")
    raw_anim_rx = re.compile(
        r"(?:withAnimation|\.animation)\s*\(\s*\.(?:spring|easeIn|easeOut|easeInOut|linear|bouncy|smooth|snappy)"
    )
    hardcoded_zh_text_rx = re.compile(r'\bText\s*\(\s*"([^"]*[\u4e00-\u9fff][^"]*)"\s*\)')

    code_text = "\n".join(code_lines)
    call_text = "\n".join(call_lines)

    # BKD-10: Whole-file scan on call_text so multiline `NSApp\n.` cannot slip through
    for nm in bare_nsapp_rx.finditer(call_text):
        line_no = call_text.count("\n", 0, nm.start()) + 1
        snippet = raw_lines[line_no - 1].strip() if line_no - 1 < len(raw_lines) else nm.group(0).strip()
        violations.append(
            Violation(
                "BKD-10",
                rel_path,
                line_no,
                snippet,
                "Bare NSApp. / NSApp!. forbidden in production Swift code; use optional chaining NSApp?.",
            )
        )

    # BKD-11: Whole-file scan for multiline `.contains("\n")` / `.contains(where:)` / `.contains { ... }`
    # while exempting `.utf8` / `.unicodeScalars` receivers and same-scope scalar-view aliases.
    def _is_scalar_or_utf8_receiver(prefix: str) -> bool:
        if re.search(r"\.(?:unicodeScalars|utf8)\s*$", prefix):
            return True
        ident_m = re.search(r"(?<!\.)\b([A-Za-z_][A-Za-z0-9_]*)\s*$", prefix)
        if not ident_m:
            return False
        if prefix[: ident_m.start()].rstrip().endswith("."):
            return False
        ident = re.escape(ident_m.group(1))
        scopes: list[tuple[list[str], bool]] = [([], False)]
        for ch in prefix:
            if ch == "{":
                parent_text = "".join(scopes[-1][0])
                is_func_boundary = bool(re.search(r"\b(?:func|init|subscript)\b[^;{}\x01]*$", parent_text))
                last_sep = max(parent_text.rfind("\n"), parent_text.rfind(";"), parent_text.rfind("\x01"))
                header_tail = parent_text[last_sep + 1 :]
                if re.match(r"^\s*(?:if|while)\b", header_tail):
                    scopes[-1] = ([parent_text[: last_sep + 1]], scopes[-1][1])
                    scopes.append(([header_tail], False))
                else:
                    scopes.append(([], is_func_boundary))
            elif ch == "}":
                if len(scopes) > 1:
                    scopes.pop()
                scopes[-1][0].append("\x01")
            else:
                scopes[-1][0].append(ch)
        decl_rx = re.compile(rf"\b(?:let|var)\s+{ident}\b([^;\n,]*)")
        rhs_view_rx = re.compile(r"^(?:\s*:\s*[^=]+)?\s*=\s*.+?\.(?:unicodeScalars|utf8)\s*$")
        for chunks, is_func_boundary in reversed(scopes):
            scope_text = "".join(chunks)
            decl_matches = list(decl_rx.finditer(scope_text))
            if decl_matches:
                last_rhs = re.sub(r"\s+\b(?:else|where)\b.*$", "", decl_matches[-1].group(1))
                return bool(rhs_view_rx.match(last_rhs))
            if is_func_boundary:
                break
        return False

    if code_text.strip():
        seen_bkd11_offsets: set[int] = set()
        for rx in (crlf_contains_direct_rx, crlf_contains_where_rx):
            for cm in rx.finditer(code_text):
                pos = cm.start()
                if pos in seen_bkd11_offsets:
                    continue
                if pos < len(call_text) and call_text[pos] == ".":
                    if not _is_scalar_or_utf8_receiver(call_text[:pos]):
                        seen_bkd11_offsets.add(pos)
                        line_no = code_text.count("\n", 0, pos) + 1
                        snippet = raw_lines[line_no - 1].strip() if line_no - 1 < len(raw_lines) else cm.group(0).strip()
                        violations.append(
                            Violation(
                                "BKD-11",
                                rel_path,
                                line_no,
                                snippet,
                                'Swift String.contains("\\r")/("\\n") fails on CRLF (\\r\\n); scan .utf8 or .unicodeScalars instead.',
                            )
                        )

    animatable_depth_stack: list[int] = []
    animatable_pending = False
    brace_depth = 0

    for idx, call_code in enumerate(call_lines, 1):
        code = code_lines[idx - 1] if idx - 1 < len(code_lines) else call_code
        snippet = raw_lines[idx - 1].strip() if idx - 1 < len(raw_lines) else code.strip()

        if not call_code.strip() and not code.strip():
            continue

        if animatable_type_rx.search(call_code):
            animatable_pending = True

        for ch in call_code:
            if ch == "{":
                brace_depth += 1
                if animatable_pending:
                    animatable_depth_stack.append(brace_depth)
                    animatable_pending = False
            elif ch == "}":
                while animatable_depth_stack and animatable_depth_stack[-1] == brace_depth:
                    animatable_depth_stack.pop()
                brace_depth = max(0, brace_depth - 1)

        if is_plugin_kit and ui_import_rx.search(call_code):
            violations.append(Violation("BKD-01", rel_path, idx, snippet, "WeavePluginKit must remain pure Foundation (zero SwiftUI/AppKit imports)."))

        if is_non_ui_kernel and ui_import_rx.search(call_code):
            violations.append(Violation("BKD-02", rel_path, idx, snippet, "WeaveKernel outside StageHosts must remain UI-free (zero SwiftUI/AppKit imports)."))

        if rel_path not in BKD04_NETWORK_ALLOWLIST and network_rx.search(call_code):
            violations.append(Violation("BKD-04", rel_path, idx, snippet, "Unapproved networking API. Use the audited plugin broker or first-party app update service."))

        if private_rx.search(call_code):
            violations.append(Violation("BKD-05", rel_path, idx, snippet, "Private API / dynamic class/symbol probing forbidden."))

        if rel_path not in BKD06_SMAPP_ALLOWLIST and smapp_rx.search(call_code):
            violations.append(Violation("BKD-06", rel_path, idx, snippet, "Unapproved launch-at-login / SMAppService forbidden without ADR (only ShellWindowController.swift allowed per ADR-028)."))

        if rel_path not in BKD07_PRINT_ALLOWLIST and raw_print_rx.search(call_code):
            violations.append(Violation("BKD-07", rel_path, idx, snippet, "Use os.Logger + LogRedactor.redact(...) instead of print/debugPrint/NSLog."))

        if async_canvas_rx.search(call_code):
            violations.append(Violation("MOT-01", rel_path, idx, snippet, "Canvas(rendersAsynchronously: true) causes SwiftUI DisplayList heap corruption."))

        if timeline_rx.search(call_code):
            violations.append(Violation("MOT-02", rel_path, idx, snippet, "TimelineView forbidden in production UI (zero idle polling budget)."))

        if timer_rx.search(call_code):
            violations.append(Violation("MOT-03", rel_path, idx, snippet, "Use cancellable Swift Task with generation tokens or GPU CAAnimation instead of Timer.scheduledTimer/publish."))

        if is_business_layer and repeat_forever_rx.search(call_code):
            violations.append(Violation("MOT-04", rel_path, idx, snippet, ".repeatForever is forbidden in business layers; use JadeSpinner / JadeSkeleton or GPU CAAnimation."))

        if is_app_or_plugin and raw_anim_rx.search(call_code):
            context_window = "\n".join(call_lines[max(0, idx - 5) : idx])
            if "reduceMotion" not in context_window and "JadeMotion.resolve" not in call_code:
                violations.append(Violation("MOT-05", rel_path, idx, snippet, "Wrap animations in JadeMotion.resolve(..., reduceMotion:) or explicit reduceMotion guard."))

        if legacy_spring_rx.search(call_code):
            violations.append(Violation("MOT-06", rel_path, idx, snippet, "Legacy .spring(response:dampingFraction:) forbidden; use perceptual Spring(duration:bounce:) via JadeMotion / WeaveMotion / IslandMotion."))

        if is_jade_design_system and ns_anim_ctx_rx.search(call_code):
            violations.append(Violation("MOT-07", rel_path, idx, snippet, "NSAnimationContext floating-panel animation loops forbidden in DesignSystem/Jade; use A2 JadeFloatingSurfaceCarrier."))

        if rel_path not in MOT07_DISPLAYLINK_ALLOWLIST and display_link_rx.search(call_code):
            violations.append(Violation("MOT-07", rel_path, idx, snippet, "Unapproved CADisplayLink forbidden outside auto-sleeping physics allowlist (WeftPendulumPhysics.swift)."))

        if inner_shadow_rx.search(call_code):
            violations.append(Violation("MOT-08", rel_path, idx, snippet, ".shadow(.inner) triggers heavy offscreen Gaussian blur on macOS 26; use pure-GPU gradient strokes instead (MOTION_STANDARD V3.0)."))

        if animatable_depth_stack and glass_container_rx.search(call_code):
            violations.append(Violation("MOT-09", rel_path, idx, snippet, "Do not conform GlassEffectContainer host views to : Animatable (causes per-frame glass subtree rebuilds; MOTION_STANDARD V3.0)."))

        if matched_geometry_rx.search(call_code):
            violations.append(Violation("MOT-10", rel_path, idx, snippet, ".matchedGeometryEffect causes 133-172 ms CABackingStoreSynchronize hitches on macOS 26; use GPU .offset or JadeWarmTabDeck (MOTION_STANDARD V3.0)."))

        if ease_in_call_rx.search(call_code):
            violations.append(Violation("MOT-11", rel_path, idx, snippet, "SwiftUI .easeIn(...) starts sluggishly and violates MOTION_STANDARD V3.0; use JadeMotion critically-damped or Tier 3 springs."))

        if is_stage_host and view_that_fits_rx.search(call_code):
            violations.append(Violation("MOT-12", rel_path, idx, snippet, "ViewThatFits double-instantiates heavy subtrees in high-frequency StageHosts; use deterministic width arithmetic (MOTION_STANDARD V3.0)."))

        if is_app_or_plugin:
            for m in hardcoded_zh_text_rx.finditer(code):
                if m.group(1) not in L10N03_LANGUAGE_NAMES:
                    violations.append(Violation("L10N-03", rel_path, idx, snippet, "Avoid hardcoded Chinese Text literals; move copy to Localizable.xcstrings."))

    violations.extend(check_non_view_focus_state(rel_path, raw_lines, call_lines))
    return violations


def _collect_top_level_types(files: list[pathlib.Path], root: pathlib.Path) -> dict[str, str]:
    """Collect non-private top-level (brace-depth 0) type/typealias names mapped to repo-relative path."""
    symbols: dict[str, str] = {}
    for p in sorted(files):
        rel = p.relative_to(root).as_posix()
        _, _, call_lines = lex_swift_code(p.read_text(encoding="utf-8"))
        depth = 0
        for line in call_lines:
            if depth == 0:
                m = TOP_LEVEL_TYPE_DECL_RX.match(line)
                if m:
                    symbols.setdefault(m.group(1), rel)
            depth += line.count("{") - line.count("}")
            if depth < 0:
                depth = 0
    return symbols


def check_cross_plugin_coupling(root: pathlib.Path) -> list[Violation]:
    violations: list[Violation] = []
    plugins_root = root / "WeavePivot/Plugins"
    if not plugins_root.exists():
        return violations

    plugin_dirs = [d for d in sorted(plugins_root.iterdir()) if d.is_dir()]
    plugin_types: dict[str, set[str]] = {}
    for d in plugin_dirs:
        plugin_types[d.name] = set(_collect_top_level_types(list(d.rglob("*.swift")), root).keys())

    for d in plugin_dirs:
        others = {t: owner for owner, ts in plugin_types.items() if owner != d.name for t in ts}
        if not others:
            continue
        sym_rx = re.compile(r"\b(" + "|".join(re.escape(s) for s in sorted(others, key=len, reverse=True)) + r")\b")
        for p in sorted(d.rglob("*.swift")):
            rel_from_plugins = f"{d.name}/{p.name}"
            rel_path = p.relative_to(root).as_posix()
            raw_lines, _, call_lines = lex_swift_code(p.read_text(encoding="utf-8"))
            for line_no, call_line in enumerate(call_lines, 1):
                for m in sym_rx.finditer(call_line):
                    sym = m.group(1)
                    owner = others[sym]
                    if (rel_from_plugins, owner, sym) not in BKD03_FROZEN_COUPLINGS:
                        snippet = raw_lines[line_no - 1].strip() if line_no - 1 < len(raw_lines) else call_line.strip()
                        violations.append(
                            Violation(
                                "BKD-03",
                                rel_path,
                                line_no,
                                snippet,
                                f"New cross-plugin reference {d.name} -> {owner}.{sym} forbidden (communicate via WeaveKernel / App root).",
                            )
                        )
    return violations


def check_cross_layer_boundaries(root: pathlib.Path) -> list[Violation]:
    """BKD-08: Enforce unidirectional 6-module DAG, 8-file App/ composition-root allowlist, and Plugins x StageHosts isolation."""
    violations: list[Violation] = []

    flow_files = list((root / "WeavePivot/WeaveKernel/FlowEngine").rglob("*.swift")) if (root / "WeavePivot/WeaveKernel/FlowEngine").exists() else []
    stage_files = list((root / "WeavePivot/WeaveKernel/StageHosts").rglob("*.swift")) if (root / "WeavePivot/WeaveKernel/StageHosts").exists() else []
    plugin_files = list((root / "WeavePivot/Plugins").rglob("*.swift")) if (root / "WeavePivot/Plugins").exists() else []
    media_files = list((root / "WeavePivot/WeaveMediaUI").rglob("*.swift")) if (root / "WeavePivot/WeaveMediaUI").exists() else []
    app_files = list((root / "WeavePivot/App").rglob("*.swift")) if (root / "WeavePivot/App").exists() else []

    flow_syms = _collect_top_level_types(flow_files, root)
    stage_syms = _collect_top_level_types(stage_files, root)
    plugin_syms = _collect_top_level_types(plugin_files, root)
    media_syms = _collect_top_level_types(media_files, root)
    app_syms = _collect_top_level_types(app_files, root)

    def scan_forbidden(files: list[pathlib.Path], sym_to_owner: dict[str, str], reason_prefix: str, extra_rx: re.Pattern[str] | None = None, allowlist: set[str] | None = None) -> None:
        sym_rx = (
            re.compile(r"\b(" + "|".join(re.escape(s) for s in sorted(sym_to_owner, key=len, reverse=True)) + r")\b")
            if sym_to_owner
            else None
        )
        for p in sorted(files):
            rel = p.relative_to(root).as_posix()
            if allowlist and rel in allowlist:
                continue
            raw_lines, _, call_lines = lex_swift_code(p.read_text(encoding="utf-8"))
            for idx, call_line in enumerate(call_lines, 1):
                if not call_line.strip():
                    continue
                snippet = raw_lines[idx - 1].strip() if idx - 1 < len(raw_lines) else call_line.strip()
                if extra_rx and extra_rx.search(call_line):
                    violations.append(Violation("BKD-08", rel, idx, snippet, f"{reason_prefix}: forbidden module import."))
                if sym_rx:
                    for m in sym_rx.finditer(call_line):
                        sym = m.group(1)
                        violations.append(
                            Violation(
                                "BKD-08",
                                rel,
                                idx,
                                snippet,
                                f"{reason_prefix}: forbidden reference to '{sym}' ({sym_to_owner[sym]}).",
                            )
                        )

    # 1. WeaveMediaUI must never reference WeaveFlowEngine / StageHosts / Plugins/* / App/
    media_forbidden = {
        sym: owner
        for sym, owner in {**flow_syms, **stage_syms, **plugin_syms, **app_syms}.items()
        if sym not in media_syms
    }
    media_forbidden.setdefault("WeaveFlowEngine", "Package.swift:WeaveFlowEngine")
    scan_forbidden(
        media_files,
        media_forbidden,
        "WeaveMediaUI must depend only on WeavePluginKit/WeaveKernelCore/WeaveServices/WeaveDesignSystem",
        extra_rx=re.compile(r"^\s*import\s+WeaveFlowEngine\b"),
    )

    # 2. App/ outside the explicit 8-file composition-root allowlist must never reference Plugins/*
    app_forbidden = {sym: owner for sym, owner in plugin_syms.items() if sym not in app_syms}
    scan_forbidden(
        app_files,
        app_forbidden,
        "Non-composition-root App/ file must not reference Plugins/* symbols directly",
        allowlist=APP_COMPOSITION_ROOT_ALLOWLIST,
    )

    # 3. Plugins/* must never directly reference StageHosts unique symbols
    stage_unique = {sym: owner for sym, owner in stage_syms.items() if sym not in plugin_syms}
    scan_forbidden(
        plugin_files,
        stage_unique,
        "Plugins/* must not reference WeaveKernel/StageHosts/* symbols directly",
    )

    return violations


def check_resource_deinit_coverage(root: pathlib.Path) -> list[Violation]:
    """BKD-12: Production classes/actors holding NSEvent monitors, DispatchSource, or stored POSIX FDs must declare deinit / isolated deinit in their primary type body."""
    weave_dir = root / "WeavePivot"
    if not weave_dir.exists():
        return []

    deinit_rx = re.compile(r"^\s*(?:isolated\s+|nonisolated\s+)?deinit\b")
    monitor_rx = re.compile(r"\b(?:addGlobalMonitorForEvents|addLocalMonitorForEvents)\b")
    dispatch_src_rx = re.compile(
        r"\bDispatchSource(?:FileSystemObject|Read|Write|Timer|Signal|Process|MemoryPressure|MachSend|MachReceive|UserDataAdd|UserDataOr|UserDataReplace|Protocol)?\b"
    )
    fd_ident = r"(?:fd|fileDescriptor|[A-Za-z_][A-Za-z0-9_]*(?:FD|Fd|FileDescriptor))"
    fd_prop_rx = re.compile(
        r"^\s*(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\))?\s+)*"
        r"(?:(?:public|internal|package|open|private|fileprivate|nonisolated)\s+)*"
        rf"(?:let|var)\s+{fd_ident}\s*"
        r"(?::\s*(?:Int32|CInt|FileDescriptor)\??\s*(?:=[^=]|$)|=\s*(?:Darwin\.)?(?:open|openat|kqueue|socket|pipe)\s*\()"
    )
    fd_assign_rx = re.compile(
        rf"^\s*(?:self\.)?{fd_ident}\s*=\s*(?:Darwin\.)?(?:open|openat|kqueue|socket|pipe)\s*\("
    )
    file_scoped_rx = re.compile(r"\b(?:private|fileprivate)\b")

    violations: list[Violation] = []
    # Map primary key (`rel::qn` for private/fileprivate types, `qn` otherwise) -> metadata
    primaries: dict[str, dict[str, object]] = {}
    simple_to_keys: dict[str, list[str]] = {}
    ext_uses: list[tuple[str, str, int, str, str]] = []

    for p in sorted(weave_dir.rglob("*.swift")):
        rel = p.relative_to(root).as_posix()
        raw_lines, _, call_lines = lex_swift_code(p.read_text(encoding="utf-8"))
        depth = 0
        # Stack items: [entry_depth, kind, qual_name, simple_name, start_line, has_deinit, resources, is_file_scoped]
        stack: list[list[object]] = []
        pending_hdr: tuple[str, str, str, int, bool] | None = None

        for idx, line in enumerate(call_lines, 1):
            snippet = raw_lines[idx - 1].strip() if idx - 1 < len(raw_lines) else line.strip()
            if pending_hdr is None:
                m = TYPE_HEADER_RX.match(line)
                if m:
                    kind, raw_name = m.group(1), m.group(2)
                    simple = raw_name.split(".")[-1]
                    header_prefix = line[: m.start(1)]
                    own_file_scoped = bool(file_scoped_rx.search(header_prefix))
                    outer_file_scoped = any(bool(s[7]) for s in stack if s[1] != "extension")
                    is_file_scoped = (kind != "extension") and (own_file_scoped or outer_file_scoped)
                    if kind == "extension":
                        qual = raw_name
                    else:
                        outer = [str(s[3]) for s in stack if s[1] != "extension"]
                        qual = ".".join(outer + [simple])
                    pending_hdr = (kind, qual, simple, idx, is_file_scoped)

            if stack:
                top = stack[-1]
                top_depth = int(top[0])
                top_kind = str(top[1])
                if depth == top_depth and deinit_rx.match(line):
                    if top_kind == "extension":
                        violations.append(
                            Violation(
                                "BKD-12",
                                rel,
                                idx,
                                snippet,
                                f"deinit / isolated deinit for '{top[2]}' must live inside the primary type body, never in an extension.",
                            )
                        )
                    elif top_kind in {"class", "actor"}:
                        top[5] = True

                if depth == top_depth and top_kind in {"class", "actor"} and fd_prop_rx.match(line):
                    res_list = top[6]
                    assert isinstance(res_list, list)
                    res_list.append((rel, idx, "stored POSIX file descriptor", snippet))

                found_kind: str | None = None
                if monitor_rx.search(line):
                    found_kind = "NSEvent monitor"
                elif dispatch_src_rx.search(line):
                    found_kind = "DispatchSource"
                elif fd_assign_rx.match(line):
                    found_kind = "POSIX file descriptor assignment"

                if found_kind is not None:
                    if top_kind == "extension":
                        ext_uses.append((str(top[2]), rel, idx, found_kind, snippet))
                    elif top_kind in {"class", "actor"}:
                        res_list = top[6]
                        assert isinstance(res_list, list)
                        res_list.append((rel, idx, found_kind, snippet))

            for ch in line:
                if ch == "{":
                    depth += 1
                    if pending_hdr is not None:
                        kind, qual, simple, sl, is_fs = pending_hdr
                        stack.append([depth, kind, qual, simple, sl, False, [], is_fs])
                        pending_hdr = None
                elif ch == "}":
                    while stack and int(stack[-1][0]) == depth:
                        popped = stack.pop()
                        if popped[1] in {"class", "actor"}:
                            qn = str(popped[2])
                            sn = str(popped[3])
                            is_fs = bool(popped[7])
                            key = f"{rel}::{qn}" if is_fs else qn
                            info = primaries.setdefault(
                                key,
                                {
                                    "kind": popped[1],
                                    "display_name": qn,
                                    "file": rel,
                                    "line": popped[4],
                                    "has_deinit": False,
                                    "resources": [],
                                    "is_file_scoped": is_fs,
                                },
                            )
                            if popped[5]:
                                info["has_deinit"] = True
                            info_res = info["resources"]
                            assert isinstance(info_res, list)
                            info_res.extend(popped[6])  # type: ignore[arg-type]
                            simple_to_keys.setdefault(sn, [])
                            if key not in simple_to_keys[sn]:
                                simple_to_keys[sn].append(key)
                    depth = max(0, depth - 1)

    for target_name, rel, idx, rkind, snippet in ext_uses:
        matched_keys: list[str] = []
        same_file_key = f"{rel}::{target_name}"
        if same_file_key in primaries:
            matched_keys = [same_file_key]
        elif target_name in primaries:
            matched_keys = [target_name]
        else:
            simple = target_name.split(".")[-1]
            candidates = simple_to_keys.get(simple, [])
            same_file = [k for k in candidates if primaries[k]["file"] == rel]
            if same_file:
                matched_keys = same_file
            else:
                non_file_scoped = [k for k in candidates if not bool(primaries[k]["is_file_scoped"])]
                if len(non_file_scoped) == 1:
                    matched_keys = non_file_scoped
                elif non_file_scoped:
                    same_dir = [
                        k
                        for k in non_file_scoped
                        if pathlib.Path(str(primaries[k]["file"])).parent == pathlib.Path(rel).parent
                    ]
                    matched_keys = same_dir or [non_file_scoped[0]]
        for key in matched_keys:
            info_res = primaries[key]["resources"]
            assert isinstance(info_res, list)
            info_res.append((rel, idx, rkind, snippet))

    for _, info in sorted(primaries.items()):
        resources = info["resources"]
        assert isinstance(resources, list)
        if resources and not info["has_deinit"]:
            first_rel, first_line, first_kind, first_snippet = resources[0]
            violations.append(
                Violation(
                    "BKD-12",
                    str(first_rel),
                    int(first_line),
                    str(first_snippet),
                    f"{info['kind']} '{info['display_name']}' ({info['file']}:{info['line']}) holds {first_kind} without deinit / isolated deinit in its primary body.",
                )
            )

    return violations


def check_test_source(rel_path: str, source: str) -> list[Violation]:
    """TST-01 (no NSPasteboard.general) and TST-02 (full-scope NSWindow/NSPanel .close() safety)."""
    violations: list[Violation] = []
    raw_lines, _, call_lines = lex_swift_code(source)

    general_pb_rx = re.compile(r"\bNSPasteboard\.general\b")
    win_init_rx = re.compile(
        r"\b(?:let|var)\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::\s*(?:NSWindow|NSPanel)\??\s*)?=\s*(NSWindow|NSPanel)\s*\("
    )
    released_false_rx = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)\??\.isReleasedWhenClosed\s*=\s*false\b")
    win_close_rx = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)\??\.close\s*\(\s*\)")
    defer_open_rx = re.compile(r"\bdefer\s*\{")

    # Scope stack entries: {"vars": {name: {"kind": str, "safe": bool}}, "is_defer": bool, "deferred_closes": [(entry, name, line, snippet)]}
    scopes: list[dict[str, object]] = [{"vars": {}, "is_defer": False, "deferred_closes": []}]

    def find_var(name: str) -> dict[str, object] | None:
        for sc in reversed(scopes):
            vars_map = sc["vars"]
            assert isinstance(vars_map, dict)
            if name in vars_map:
                return vars_map[name]  # type: ignore[return-value]
        return None

    def flush_scope(sc: dict[str, object]) -> None:
        dcloses = sc["deferred_closes"]
        assert isinstance(dcloses, list)
        for entry, var_name, close_line, close_snip in dcloses:
            assert isinstance(entry, dict)
            if not entry["safe"]:
                violations.append(
                    Violation(
                        "TST-02",
                        rel_path,
                        int(close_line),
                        str(close_snip),
                        f"Calling {var_name}.close() on raw {entry['kind']} without isReleasedWhenClosed = false triggers ARC double-free crash.",
                    )
                )

    for idx, call_code in enumerate(call_lines, 1):
        if not call_code.strip():
            continue
        snippet = raw_lines[idx - 1].strip() if idx - 1 < len(raw_lines) else call_code.strip()

        if general_pb_rx.search(call_code):
            violations.append(Violation("TST-01", rel_path, idx, snippet, "Tests must use isolated named NSPasteboard, never NSPasteboard.general."))

        # Process braces, win_init, released_false, and .close() calls in left-to-right lexical order
        # on this line so same-line `w.close(); w.isReleasedWhenClosed = false` is caught accurately,
        # single-line `defer { window.close() }` sees `is_defer = True`,
        # and inner `if cond { defer { w.close() } }` flushes when the `if` scope exits.
        defer_brace_positions = {m.end() - 1 for m in defer_open_rx.finditer(call_code)}
        events: list[tuple[int, str, object]] = []
        for pos, ch in enumerate(call_code):
            if ch == "{":
                events.append((pos, "defer_open" if pos in defer_brace_positions else "open", ""))
            elif ch == "}":
                events.append((pos, "close_brace", ""))
        for im in win_init_rx.finditer(call_code):
            events.append((im.start(), "win_init", (im.group(1), im.group(2))))
        for rm in released_false_rx.finditer(call_code):
            events.append((rm.start(), "released_false", rm.group(1)))
        for cm in win_close_rx.finditer(call_code):
            events.append((cm.start(), "win_close", cm.group(1)))
        events.sort(key=lambda item: item[0])

        for _, ev_kind, payload in events:
            if ev_kind == "win_init":
                var_name, cls_name = payload  # type: ignore[misc]
                vars_map = scopes[-1]["vars"]
                assert isinstance(vars_map, dict)
                vars_map[str(var_name)] = {"kind": str(cls_name), "safe": False}
            elif ev_kind == "released_false":
                entry = find_var(str(payload))
                if entry is not None:
                    entry["safe"] = True
            elif ev_kind == "defer_open":
                scopes.append({"vars": {}, "is_defer": True, "deferred_closes": []})
            elif ev_kind == "open":
                scopes.append({"vars": {}, "is_defer": False, "deferred_closes": []})
            elif ev_kind == "close_brace":
                if len(scopes) > 1:
                    flush_scope(scopes.pop())
            elif ev_kind == "win_close":
                var_name = str(payload)
                entry = find_var(var_name)
                if entry is not None:
                    first_defer_idx = next((i for i, sc in enumerate(scopes) if bool(sc["is_defer"])), None)
                    if first_defer_idx is not None:
                        parent_sc = scopes[max(0, first_defer_idx - 1)]
                        dcloses = parent_sc["deferred_closes"]
                        assert isinstance(dcloses, list)
                        dcloses.append((entry, var_name, idx, snippet))
                    elif not entry["safe"]:
                        violations.append(
                            Violation(
                                "TST-02",
                                rel_path,
                                idx,
                                snippet,
                                f"Calling {var_name}.close() on raw {entry['kind']} without isReleasedWhenClosed = false triggers ARC double-free crash.",
                            )
                        )

    while scopes:
        flush_scope(scopes.pop())

    return violations


def _load_resource_xcstrings(root: pathlib.Path) -> tuple[dict[str, dict], list[Violation]]:
    """Load all WeavePivot/Resources/*.xcstrings catalogs and enforce L10N-01 + cross-table uniqueness."""
    violations: list[Violation] = []
    res_dir = root / "WeavePivot/Resources"
    primary = res_dir / "Localizable.xcstrings"
    if not primary.exists():
        violations.append(Violation("L10N-01", "WeavePivot/Resources/Localizable.xcstrings", 1, "", "Missing Localizable.xcstrings."))
        return {}, violations

    merged: dict[str, dict] = {}
    key_owner: dict[str, str] = {}
    for xc_path in sorted(res_dir.glob("*.xcstrings")):
        rel_xc = xc_path.relative_to(root).as_posix()
        data = json.loads(xc_path.read_text(encoding="utf-8"))
        strings = data.get("strings", {})
        for key, entry in sorted(strings.items()):
            if key in key_owner:
                violations.append(
                    Violation(
                        "L10N-01",
                        rel_xc,
                        1,
                        key,
                        f"Duplicate localization key '{key}' also defined in {key_owner[key]}.",
                    )
                )
            else:
                key_owner[key] = rel_xc
                merged[key] = entry
            locs = entry.get("localizations", {})
            zh = locs.get("zh-Hans", {}).get("stringUnit", {}).get("value", "")
            en = locs.get("en", {}).get("stringUnit", {}).get("value", "")
            if not zh.strip() or not en.strip():
                missing = [lang for lang, val in (("zh-Hans", zh), ("en", en)) if not val.strip()]
                violations.append(
                    Violation(
                        "L10N-01",
                        rel_xc,
                        1,
                        key,
                        f"Localization key '{key}' is missing non-empty translation for: {', '.join(missing)}.",
                    )
                )
    return merged, violations


def check_l10n(root: pathlib.Path) -> list[Violation]:
    strings, violations = _load_resource_xcstrings(root)
    if not strings:
        return violations

    # Include descriptor literals: the view usually passes a variable to text() for these.
    key_rx = re.compile(
        r'\b(?:(?:localize|text|resolveText|localizedPluginText)\s*\(|(?:displayNameKey|titleKey|summaryKey)\s*:)'
        r'\s*"([a-zA-Z0-9_.-]+)"(?=\s*[,)]|\s*$)'
    )
    for p in sorted((root / "WeavePivot").rglob("*.swift")):
        rel = p.relative_to(root).as_posix()
        raw_lines, code_lines, _ = lex_swift_code(p.read_text(encoding="utf-8"))
        for idx, code in enumerate(code_lines, 1):
            for m in key_rx.finditer(code):
                key = m.group(1)
                if key not in strings:
                    snippet = raw_lines[idx - 1].strip() if idx - 1 < len(raw_lines) else code.strip()
                    violations.append(
                        Violation(
                            "L10N-02",
                            rel,
                            idx,
                            snippet,
                            f"Localization key '{key}' is not defined in WeavePivot/Resources/*.xcstrings.",
                        )
                    )
    return violations


TERMINOLOGY_DOC_REL = "docs/design/TERMINOLOGY_STANDARD.md"
TERMINOLOGY_BLOCK_START = "<!-- L10N-04-RULES-START -->"
TERMINOLOGY_BLOCK_END = "<!-- L10N-04-RULES-END -->"


def _load_terminology_rules(root: pathlib.Path) -> tuple[list[dict[str, object]], list[Violation]]:
    doc_path = root / TERMINOLOGY_DOC_REL
    if not doc_path.exists():
        return [], [
            Violation(
                "L10N-04",
                TERMINOLOGY_DOC_REL,
                1,
                "",
                "Missing terminology standard SSOT document (docs/design/TERMINOLOGY_STANDARD.md).",
            )
        ]

    raw = doc_path.read_text(encoding="utf-8")
    start_idx = raw.find(TERMINOLOGY_BLOCK_START)
    end_idx = raw.find(TERMINOLOGY_BLOCK_END)
    if start_idx == -1 or end_idx == -1 or end_idx <= start_idx:
        return [], [
            Violation(
                "L10N-04",
                TERMINOLOGY_DOC_REL,
                1,
                "",
                f"Missing {TERMINOLOGY_BLOCK_START} ... {TERMINOLOGY_BLOCK_END} JSON rule block.",
            )
        ]

    block_line = raw[:start_idx].count("\n") + 1
    body = raw[start_idx + len(TERMINOLOGY_BLOCK_START) : end_idx].strip()
    body = re.sub(r"^```(?:json)?\s*", "", body)
    body = re.sub(r"\s*```$", "", body).strip()

    try:
        payload = json.loads(body)
    except json.JSONDecodeError as exc:
        return [], [
            Violation(
                "L10N-04",
                TERMINOLOGY_DOC_REL,
                block_line,
                body.splitlines()[0] if body else "",
                f"Invalid JSON in L10N-04 terminology rule block: {exc}",
            )
        ]

    rules_raw = payload.get("rules") if isinstance(payload, dict) else None
    if not isinstance(rules_raw, list) or not rules_raw:
        return [], [
            Violation(
                "L10N-04",
                TERMINOLOGY_DOC_REL,
                block_line,
                "",
                "L10N-04 terminology rule block must define a non-empty 'rules' array.",
            )
        ]

    compiled: list[dict[str, object]] = []
    violations: list[Violation] = []
    seen_ids: set[str] = set()
    for idx, entry in enumerate(rules_raw):
        if not isinstance(entry, dict):
            violations.append(
                Violation("L10N-04", TERMINOLOGY_DOC_REL, block_line, str(entry), f"Rule #{idx} must be an object.")
            )
            continue
        rule_id = str(entry.get("id", "")).strip()
        lang = str(entry.get("lang", "")).strip()
        pattern = str(entry.get("pattern", ""))
        canonical = str(entry.get("canonical", "")).strip()
        reason = str(entry.get("reason", "")).strip()
        ignore_case = bool(entry.get("ignoreCase", False))
        allow_keys = entry.get("allowKeys", [])
        if not rule_id or lang not in ("zh-Hans", "en") or not pattern or not canonical:
            violations.append(
                Violation(
                    "L10N-04",
                    TERMINOLOGY_DOC_REL,
                    block_line,
                    rule_id or f"rule#{idx}",
                    "Each L10N-04 rule requires non-empty id, lang ('zh-Hans'|'en'), pattern, and canonical.",
                )
            )
            continue
        if rule_id in seen_ids:
            violations.append(
                Violation("L10N-04", TERMINOLOGY_DOC_REL, block_line, rule_id, f"Duplicate L10N-04 rule id '{rule_id}'.")
            )
            continue
        seen_ids.add(rule_id)
        if not isinstance(allow_keys, list) or not all(isinstance(k, str) for k in allow_keys):
            violations.append(
                Violation("L10N-04", TERMINOLOGY_DOC_REL, block_line, rule_id, f"allowKeys in '{rule_id}' must be a string list.")
            )
            continue
        try:
            rx = re.compile(pattern, re.IGNORECASE if ignore_case else 0)
        except re.error as exc:
            violations.append(
                Violation("L10N-04", TERMINOLOGY_DOC_REL, block_line, pattern, f"Invalid regex in rule '{rule_id}': {exc}")
            )
            continue
        compiled.append(
            {
                "id": rule_id,
                "lang": lang,
                "regex": rx,
                "canonical": canonical,
                "reason": reason,
                "allowKeys": set(allow_keys),
            }
        )
    return compiled, violations


def check_terminology(root: pathlib.Path) -> list[Violation]:
    """Enforce L10N-04 terminology consistency across WeavePivot/Resources/*.xcstrings using docs/design/TERMINOLOGY_STANDARD.md."""
    rules, violations = _load_terminology_rules(root)
    if violations or not rules:
        return violations

    res_dir = root / "WeavePivot/Resources"
    xc_paths = sorted(res_dir.glob("*.xcstrings"))
    if not xc_paths:
        return violations

    rules_by_lang: dict[str, list[dict[str, object]]] = {"zh-Hans": [], "en": []}
    for rule in rules:
        rules_by_lang[str(rule["lang"])].append(rule)

    key_decl_rx = re.compile(r'^\s{4}"([^"]+)"\s*:\s*\{')
    for xc_path in xc_paths:
        rel_path = xc_path.relative_to(root).as_posix()
        raw_text = xc_path.read_text(encoding="utf-8")
        key_lines: dict[str, int] = {}
        for line_no, line in enumerate(raw_text.splitlines(), 1):
            km = key_decl_rx.match(line)
            if km:
                key_lines[km.group(1)] = line_no

        try:
            data = json.loads(raw_text)
        except json.JSONDecodeError:
            continue

        strings = data.get("strings", {})
        if not isinstance(strings, dict):
            continue

        for key, entry in strings.items():
            if not isinstance(entry, dict):
                continue
            locs = entry.get("localizations", {})
            if not isinstance(locs, dict):
                continue
            for lang, lang_rules in rules_by_lang.items():
                val = locs.get(lang, {}).get("stringUnit", {}).get("value", "")
                if not isinstance(val, str) or not val:
                    continue
                for rule in lang_rules:
                    if key in rule["allowKeys"]:
                        continue
                    match = rule["regex"].search(val)
                    if match:
                        reason_suffix = f" ({rule['reason']})" if rule["reason"] else ""
                        violations.append(
                            Violation(
                                "L10N-04",
                                rel_path,
                                key_lines.get(key, 1),
                                f"{key} [{lang}] = {val}",
                                f"Terminology drift [{rule['id']}] matched '{match.group(0)}' — use '{rule['canonical']}'{reason_suffix}. See {TERMINOLOGY_DOC_REL}.",
                            )
                        )
    return violations


def audit_unused_l10n_keys(root: pathlib.Path) -> tuple[int, list[str]]:
    """Non-blocking audit returning (total_keys, unreferenced_static_keys)."""
    res_dir = root / "WeavePivot/Resources"
    xc_paths = sorted(res_dir.glob("*.xcstrings"))
    if not xc_paths:
        return 0, []
    all_keys_set: set[str] = set()
    for xc_path in xc_paths:
        if xc_path.name == "InfoPlist.xcstrings":
            continue
        data = json.loads(xc_path.read_text(encoding="utf-8"))
        all_keys_set.update(data.get("strings", {}).keys())
    all_keys = sorted(all_keys_set)
    swift_files = list((root / "WeavePivot").rglob("*.swift")) + list((root / "Tests").rglob("*.swift"))
    combined = "\n".join(p.read_text(encoding="utf-8") for p in swift_files)

    # Also detect dynamic prefix interpolations like `"foo.bar.\(...)`
    dynamic_prefixes = set(re.findall(r'"([A-Za-z0-9_.-]+\.)\\\(', combined))

    unused: list[str] = []
    for k in all_keys:
        if k.startswith(("designSystem.icon.", "designSystem.motionKind.")):
            continue
        if any(k.startswith(pref) for pref in dynamic_prefixes):
            continue
        if f'"{k}"' not in combined:
            unused.append(k)
    return len(all_keys), unused


def parse_openstep_plist(text: str) -> dict[str, object]:
    """Minimal pure-Python parser for OpenStep Xcode project.pbxproj plists."""
    n = len(text)
    i = 0

    def skip_ws_and_comments() -> None:
        nonlocal i
        while i < n:
            ch = text[i]
            if ch in " \t\r\n":
                i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "/":
                i += 2
                while i < n and text[i] != "\n":
                    i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "*":
                i += 2
                while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                    i += 1
                i += 2
            else:
                break

    def parse_string() -> str:
        nonlocal i
        i += 1  # skip opening '"'
        buf: list[str] = []
        while i < n:
            ch = text[i]
            if ch == '"':
                i += 1
                return "".join(buf)
            if ch == "\\" and i + 1 < n:
                esc = text[i + 1]
                i += 2
                if esc == "n":
                    buf.append("\n")
                elif esc == "r":
                    buf.append("\r")
                elif esc == "t":
                    buf.append("\t")
                elif esc == "U" and i + 4 <= n:
                    hex_part = text[i : i + 4]
                    try:
                        buf.append(chr(int(hex_part, 16)))
                        i += 4
                    except ValueError:
                        buf.append(esc)
                else:
                    buf.append(esc)
            else:
                buf.append(ch)
                i += 1
        raise ValueError("Unterminated quoted string in project.pbxproj")

    def parse_value() -> object:
        nonlocal i
        skip_ws_and_comments()
        if i >= n:
            raise ValueError("Unexpected EOF in project.pbxproj")
        ch = text[i]
        if ch == "{":
            i += 1
            obj: dict[str, object] = {}
            while True:
                skip_ws_and_comments()
                if i >= n:
                    raise ValueError("Unterminated dict in project.pbxproj")
                if text[i] == "}":
                    i += 1
                    return obj
                key = parse_atom()
                skip_ws_and_comments()
                if i >= n or text[i] != "=":
                    raise ValueError(f"Expected '=' after key {key!r} at offset {i}")
                i += 1
                val = parse_value()
                skip_ws_and_comments()
                if i < n and text[i] == ";":
                    i += 1
                obj[str(key)] = val
        if ch == "(":
            i += 1
            arr: list[object] = []
            while True:
                skip_ws_and_comments()
                if i >= n:
                    raise ValueError("Unterminated array in project.pbxproj")
                if text[i] == ")":
                    i += 1
                    return arr
                arr.append(parse_value())
                skip_ws_and_comments()
                if i < n and text[i] == ",":
                    i += 1
        if ch == "<":
            end = text.find(">", i + 1)
            if end < 0:
                raise ValueError("Unterminated data literal in project.pbxproj")
            val = text[i : end + 1]
            i = end + 1
            return val
        return parse_atom()

    def parse_atom() -> str:
        nonlocal i
        skip_ws_and_comments()
        if i < n and text[i] == '"':
            return parse_string()
        start = i
        while i < n and text[i] not in " \t\r\n=;{},()\"<>":
            i += 1
        if i == start:
            raise ValueError(f"Unexpected character {text[i:i+1]!r} at offset {i}")
        return text[start:i]

    parsed = parse_value()
    if not isinstance(parsed, dict):
        raise ValueError("Top-level project.pbxproj must be a dictionary")
    return parsed


def check_pbxproj_sync(root: pathlib.Path) -> list[Violation]:
    """PRJ-01: Verify SwiftPM module linkage, plugin DAG isolation, and exact Xcode source sync (supporting PBXFileSystemSynchronizedRootGroup & PBXSourcesBuildPhase)."""
    pbx_path = root / "WeavePivot.xcodeproj/project.pbxproj"
    if not pbx_path.exists():
        return []

    rel_pbx = "WeavePivot.xcodeproj/project.pbxproj"
    violations: list[Violation] = []

    pkg_path = root / "Package.swift"
    spm_helper_dirs: set[str] = set()
    if not pkg_path.exists():
        violations.append(Violation("PRJ-01", "Package.swift", 1, "Package.swift", "Missing Package.swift manifest at repo root."))
    else:
        pkg_text = pkg_path.read_text(encoding="utf-8")
        for hm in re.finditer(r'path:\s*"(WeavePivot/Helpers/[^"]+)"', pkg_text):
            spm_helper_dirs.add(posixpath.normpath(hm.group(1)))
        for prod_name in CANONICAL_SPM_PRODUCTS:
            if not re.search(rf'\.library\s*\(\s*name:\s*"{re.escape(prod_name)}"', pkg_text):
                violations.append(
                    Violation(
                        "PRJ-01",
                        "Package.swift",
                        1,
                        prod_name,
                        f"Package.swift does not declare canonical library product '{prod_name}'.",
                    )
                )
        for target_name, target_rel in CANONICAL_SPM_TARGET_PATHS.items():
            if not (root / target_rel).is_dir():
                violations.append(
                    Violation(
                        "PRJ-01",
                        "Package.swift",
                        1,
                        target_name,
                        f"SwiftPM target directory '{target_rel}' for '{target_name}' does not exist on disk.",
                    )
                )
        # Compile-time BKD-03 guard in Package.swift: no Layer-4 plugin target may depend on a sibling plugin target.
        plugin_set = set(CANONICAL_PLUGIN_SPM_PRODUCTS)
        for plugin_name in CANONICAL_PLUGIN_SPM_PRODUCTS:
            dep_match = re.search(
                rf'\.target\s*\(\s*name:\s*"{re.escape(plugin_name)}"[\s\S]*?dependencies:\s*\[([^\]]*)\]',
                pkg_text,
            )
            if dep_match:
                declared_deps = re.findall(r'"([A-Za-z0-9_]+)"', dep_match.group(1))
                for dep in declared_deps:
                    if dep in plugin_set:
                        violations.append(
                            Violation(
                                "PRJ-01",
                                "Package.swift",
                                1,
                                f"{plugin_name} -> {dep}",
                                f"Plugin target '{plugin_name}' in Package.swift must not depend on sibling plugin target '{dep}' (violates compile-time BKD-03 isolation).",
                            )
                        )

    try:
        plist = parse_openstep_plist(pbx_path.read_text(encoding="utf-8"))
    except ValueError as exc:
        violations.append(Violation("PRJ-01", rel_pbx, 1, "parse_openstep_plist", f"Unable to parse project.pbxproj: {exc}"))
        return violations

    objects = plist.get("objects")
    root_uid = plist.get("rootObject")
    if not isinstance(objects, dict) or not isinstance(root_uid, str) or root_uid not in objects:
        violations.append(Violation("PRJ-01", rel_pbx, 1, "rootObject", "Missing objects/rootObject in project.pbxproj."))
        return violations

    root_proj = objects[root_uid]
    if not isinstance(root_proj, dict) or not isinstance(root_proj.get("mainGroup"), str):
        violations.append(Violation("PRJ-01", rel_pbx, 1, "mainGroup", "Missing mainGroup in project.pbxproj."))
        return violations

    local_pkg_refs: set[str] = set()
    for ref_id in root_proj.get("packageReferences", []):  # type: ignore[union-attr]
        ref_obj = objects.get(str(ref_id))
        if (
            isinstance(ref_obj, dict)
            and ref_obj.get("isa") == "XCLocalSwiftPackageReference"
            and str(ref_obj.get("relativePath", "")).strip() in {"", ".", "./"}
        ):
            local_pkg_refs.add(str(ref_id))
    if not local_pkg_refs:
        violations.append(
            Violation(
                "PRJ-01",
                rel_pbx,
                1,
                "packageReferences",
                "PBXProject.packageReferences must include an XCLocalSwiftPackageReference pointing to '.' or ''.",
            )
        )

    resolved_swift_refs: dict[str, str] = {}
    resolved_sync_roots: dict[str, str] = {}
    sync_root_exceptions: dict[tuple[str, str], set[str]] = {}

    def walk_group(gid: str, prefix: str) -> None:
        grp = objects.get(gid)
        if not isinstance(grp, dict):
            return
        st = grp.get("sourceTree", "<group>")
        gpath = grp.get("path")
        cur = prefix
        if st == "SOURCE_ROOT":
            cur = posixpath.normpath(str(gpath)) if isinstance(gpath, str) and gpath else ""
        elif isinstance(gpath, str) and gpath:
            cur = posixpath.normpath(posixpath.join(cur, gpath)) if cur else posixpath.normpath(gpath)
        children = grp.get("children", [])
        if not isinstance(children, list):
            return
        for cid in children:
            if not isinstance(cid, str):
                continue
            child = objects.get(cid)
            if not isinstance(child, dict):
                continue
            isa = child.get("isa")
            if isa == "PBXGroup":
                walk_group(cid, cur)
            elif isa == "PBXFileSystemSynchronizedRootGroup":
                sp = str(child.get("path", ""))
                sst = child.get("sourceTree", "<group>")
                if sst == "SOURCE_ROOT":
                    rel_sync = posixpath.normpath(sp) if sp else ""
                else:
                    rel_sync = posixpath.normpath(posixpath.join(cur, sp)) if cur and sp else posixpath.normpath(sp or cur)
                resolved_sync_roots[cid] = rel_sync
                exc_ids = child.get("exceptions", [])
                if isinstance(exc_ids, list):
                    for exc_id in exc_ids:
                        exc_obj = objects.get(str(exc_id))
                        if (
                            isinstance(exc_obj, dict)
                            and exc_obj.get("isa") == "PBXFileSystemSynchronizedBuildFileExceptionSet"
                        ):
                            exc_target = str(exc_obj.get("target", ""))
                            members = exc_obj.get("membershipExceptions", [])
                            if isinstance(members, list):
                                excluded = sync_root_exceptions.setdefault((cid, exc_target), set())
                                for m in members:
                                    m_str = str(m)
                                    full_exc = posixpath.normpath(posixpath.join(rel_sync, m_str)) if rel_sync else posixpath.normpath(m_str)
                                    excluded.add(full_exc)
            elif isa == "PBXFileReference":
                fp = str(child.get("path", ""))
                if not (fp.endswith(".swift") or fp.endswith(".xcstrings")):
                    continue
                fst = child.get("sourceTree", "<group>")
                if fst == "SOURCE_ROOT":
                    rel_p = posixpath.normpath(fp)
                else:
                    rel_p = posixpath.normpath(posixpath.join(cur, fp)) if cur else posixpath.normpath(fp)
                if fp.endswith(".swift"):
                    resolved_swift_refs[cid] = rel_p
                else:
                    resolved_xcstrings_refs[cid] = rel_p

    resolved_xcstrings_refs: dict[str, str] = {}
    walk_group(str(root_proj["mainGroup"]), "")

    target_sources: dict[str, set[str]] = {}
    target_xcstrings: dict[str, set[str]] = {}
    target_pkg_deps: dict[str, list[tuple[str, str, str]]] = {}
    target_fw_product_refs: dict[str, set[str]] = {}
    shell_script_inputs: set[str] = set()
    for tid in root_proj.get("targets", []):  # type: ignore[union-attr]
        if not isinstance(tid, str):
            continue
        t_obj = objects.get(tid)
        if not isinstance(t_obj, dict) or t_obj.get("isa") != "PBXNativeTarget":
            continue
        tname = str(t_obj.get("name", ""))

        deps_list: list[tuple[str, str, str]] = []
        for dep_id in t_obj.get("packageProductDependencies", []):  # type: ignore[union-attr]
            dep_obj = objects.get(str(dep_id))
            if isinstance(dep_obj, dict) and dep_obj.get("isa") == "XCSwiftPackageProductDependency":
                deps_list.append(
                    (
                        str(dep_id),
                        str(dep_obj.get("package", "")),
                        str(dep_obj.get("productName", "")),
                    )
                )
            else:
                deps_list.append((str(dep_id), "", f"<invalid:{dep_id}>"))
        target_pkg_deps[tname] = deps_list

        fw_refs: set[str] = set()
        compiled_paths: set[str] | None = None
        xcstrings_paths: set[str] = set()
        for bpid in t_obj.get("buildPhases", []):  # type: ignore[union-attr]
            bp = objects.get(str(bpid))
            if not isinstance(bp, dict):
                continue
            bp_isa = bp.get("isa")
            if bp_isa == "PBXSourcesBuildPhase":
                compiled_paths = set()
                for bfid in bp.get("files", []):  # type: ignore[union-attr]
                    bf = objects.get(str(bfid))
                    if not isinstance(bf, dict):
                        continue
                    fref_id = str(bf.get("fileRef", ""))
                    if fref_id in resolved_swift_refs:
                        compiled_paths.add(resolved_swift_refs[fref_id])
                    else:
                        fref_obj = objects.get(fref_id)
                        if isinstance(fref_obj, dict) and str(fref_obj.get("path", "")).endswith(".swift"):
                            compiled_paths.add(f"<unresolved>:{fref_obj.get('path')}")
            elif bp_isa == "PBXResourcesBuildPhase":
                for bfid in bp.get("files", []):  # type: ignore[union-attr]
                    bf = objects.get(str(bfid))
                    if not isinstance(bf, dict):
                        continue
                    fref_id = str(bf.get("fileRef", ""))
                    if fref_id in resolved_xcstrings_refs:
                        xcstrings_paths.add(resolved_xcstrings_refs[fref_id])
            elif bp_isa == "PBXFrameworksBuildPhase":
                for bfid in bp.get("files", []):  # type: ignore[union-attr]
                    bf = objects.get(str(bfid))
                    if isinstance(bf, dict) and isinstance(bf.get("productRef"), str):
                        fw_refs.add(str(bf["productRef"]))
            elif bp_isa == "PBXShellScriptBuildPhase":
                for inp in bp.get("inputPaths", []):  # type: ignore[union-attr]
                    raw_inp = str(inp).strip()
                    for prefix in ("$(SRCROOT)/", "${SRCROOT}/", "$(PROJECT_DIR)/", "${PROJECT_DIR}/"):
                        if raw_inp.startswith(prefix):
                            raw_inp = raw_inp[len(prefix):]
                            break
                    if raw_inp:
                        shell_script_inputs.add(posixpath.normpath(raw_inp))
        target_fw_product_refs[tname] = fw_refs
        target_xcstrings[tname] = xcstrings_paths

        # Resolve Xcode 16+ PBXFileSystemSynchronizedRootGroup folders attached to this target
        sync_group_ids = t_obj.get("fileSystemSynchronizedGroups", [])
        if isinstance(sync_group_ids, list) and sync_group_ids:
            if compiled_paths is None:
                compiled_paths = set()
            for srid in sync_group_ids:
                srid_str = str(srid)
                sync_rel = resolved_sync_roots.get(srid_str)
                if not sync_rel:
                    violations.append(
                        Violation(
                            "PRJ-01",
                            rel_pbx,
                            1,
                            srid_str,
                            f"Target '{tname}' references unresolved PBXFileSystemSynchronizedRootGroup '{srid_str}'.",
                        )
                    )
                    continue
                sync_dir = root / sync_rel
                if not sync_dir.is_dir():
                    violations.append(
                        Violation(
                            "PRJ-01",
                            rel_pbx,
                            1,
                            sync_rel,
                            f"Target '{tname}' synchronized folder '{sync_rel}' does not exist on disk.",
                        )
                    )
                    continue
                excluded_paths = sync_root_exceptions.get((srid_str, tid), set())
                for exc_path in sorted(excluded_paths):
                    if not (root / exc_path).exists():
                        violations.append(
                            Violation(
                                "PRJ-01",
                                rel_pbx,
                                1,
                                exc_path,
                                f"Target '{tname}' membershipException '{exc_path}' does not exist on disk.",
                            )
                        )
                for swift_file in sorted(sync_dir.rglob("*.swift")):
                    rel_swift = swift_file.relative_to(root).as_posix()
                    if rel_swift not in excluded_paths:
                        compiled_paths.add(rel_swift)

        if compiled_paths is not None:
            target_sources[tname] = compiled_paths

    canonical_set = set(CANONICAL_SPM_PRODUCTS)
    for tname in ("WeavePivot", "WeavePivotTests"):
        deps = target_pkg_deps.get(tname)
        fw_refs = target_fw_product_refs.get(tname, set())
        if deps is None:
            violations.append(Violation("PRJ-01", rel_pbx, 1, tname, f"Missing target '{tname}' in project.pbxproj."))
            continue
        linked_products: set[str] = set()
        for dep_id, pkg_ref, prod_name in deps:
            if pkg_ref not in local_pkg_refs:
                violations.append(
                    Violation(
                        "PRJ-01",
                        rel_pbx,
                        1,
                        prod_name,
                        f"Target '{tname}' package dependency '{prod_name}' ({dep_id}) does not point to local XCLocalSwiftPackageReference.",
                    )
                )
            if dep_id not in fw_refs:
                violations.append(
                    Violation(
                        "PRJ-01",
                        rel_pbx,
                        1,
                        prod_name,
                        f"Target '{tname}' package dependency '{prod_name}' ({dep_id}) is not linked in PBXFrameworksBuildPhase.",
                    )
                )
            linked_products.add(prod_name)
        for missing_prod in sorted(canonical_set - linked_products):
            violations.append(
                Violation(
                    "PRJ-01",
                    rel_pbx,
                    1,
                    missing_prod,
                    f"Target '{tname}' is missing SwiftPM library product dependency '{missing_prod}'.",
                )
            )
        for extra_prod in sorted(linked_products - canonical_set):
            violations.append(
                Violation(
                    "PRJ-01",
                    rel_pbx,
                    1,
                    extra_prod,
                    f"Target '{tname}' links unexpected SwiftPM product '{extra_prod}'.",
                )
            )
        expected_dep_ids = {dep_id for dep_id, _, _ in deps}
        for dangling_fw in sorted(fw_refs - expected_dep_ids):
            violations.append(
                Violation(
                    "PRJ-01",
                    rel_pbx,
                    1,
                    dangling_fw,
                    f"Target '{tname}' PBXFrameworksBuildPhase contains dangling productRef '{dangling_fw}'.",
                )
            )

    worker_deps = target_pkg_deps.get("WeaveJSCWorker", [])
    worker_fw_refs = target_fw_product_refs.get("WeaveJSCWorker", set())
    if worker_deps or worker_fw_refs:
        violations.append(
            Violation(
                "PRJ-01",
                rel_pbx,
                1,
                "WeaveJSCWorker",
                f"Sandboxed target 'WeaveJSCWorker' must remain free of SwiftPM dependencies (found deps={worker_deps}, productRefs={sorted(worker_fw_refs)}).",
            )
        )

    prod_all = {p.relative_to(root).as_posix() for p in (root / "WeavePivot").rglob("*.swift")} if (root / "WeavePivot").exists() else set()
    worker_all = {p.relative_to(root).as_posix() for p in (root / "WeavePivot/WeaveJSCWorker").rglob("*.swift")} if (root / "WeavePivot/WeaveJSCWorker").exists() else set()
    spm_owned = {p for p in prod_all if is_spm_owned_swift_path(p)}
    app_expected = prod_all - worker_all - spm_owned
    worker_expected = worker_all
    test_all = {p.relative_to(root).as_posix() for p in (root / "Tests").rglob("*.swift")} if (root / "Tests").exists() else set()
    tests_expected = (app_expected - EXPECTED_APP_ONLY_FILES) | test_all

    checks = [
        ("WeavePivot", app_expected),
        ("WeaveJSCWorker", worker_expected),
        ("WeavePivotTests", tests_expected),
    ]
    for tname, expected_paths in checks:
        compiled = target_sources.get(tname)
        if compiled is None:
            violations.append(Violation("PRJ-01", rel_pbx, 1, tname, f"Missing PBXSourcesBuildPhase for target '{tname}' in project.pbxproj."))
            continue
        for missing_path in sorted(expected_paths - compiled):
            violations.append(
                Violation(
                    "PRJ-01",
                    missing_path,
                    1,
                    missing_path,
                    f"Swift file '{missing_path}' exists on disk but is missing from Xcode target '{tname}' Sources phase / synchronized groups.",
                )
            )
        for stale_path in sorted(compiled - expected_paths):
            reason = (
                f"SwiftPM-owned file '{stale_path}' must not be compiled directly in Xcode target '{tname}' Sources phase / synchronized groups."
                if is_spm_owned_swift_path(stale_path)
                else f"Target '{tname}' references '{stale_path}' in Sources phase / synchronized groups, which is missing or misplaced on disk."
            )
            violations.append(Violation("PRJ-01", rel_pbx, 1, stale_path, reason))

    # Ensure every WeavePivot/Resources/*.xcstrings String Catalog on disk is bundled in WeavePivot target Resources.
    resources_dir = root / "WeavePivot/Resources"
    if resources_dir.is_dir():
        expected_catalogs = {
            p.relative_to(root).as_posix() for p in sorted(resources_dir.glob("*.xcstrings"))
        }
        bundled_catalogs = target_xcstrings.get("WeavePivot", set())
        for missing_cat in sorted(expected_catalogs - bundled_catalogs):
            violations.append(
                Violation(
                    "PRJ-01",
                    missing_cat,
                    1,
                    missing_cat,
                    f"String Catalog '{missing_cat}' exists on disk but is missing from Xcode target 'WeavePivot' PBXResourcesBuildPhase.",
                )
            )
        for stale_cat in sorted(bundled_catalogs - expected_catalogs):
            violations.append(
                Violation(
                    "PRJ-01",
                    rel_pbx,
                    1,
                    stale_cat,
                    f"Xcode target 'WeavePivot' PBXResourcesBuildPhase references String Catalog '{stale_cat}', which is missing on disk.",
                )
            )

    # Ensure every Objective-C helper under WeavePivot/Helpers/ is owned by SwiftPM or an Xcode
    # PBXShellScriptBuildPhase, and syntax-check shell-script-only .m bridges (which `swift build` skips).
    helpers_dir = root / "WeavePivot/Helpers"
    if helpers_dir.is_dir():
        can_clang = sys.platform == "darwin" and shutil.which("xcrun") is not None
        for m_file in sorted(helpers_dir.rglob("*.m")):
            rel_m = m_file.relative_to(root).as_posix()
            in_spm = any(rel_m.startswith(d + "/") for d in spm_helper_dirs)
            in_shell = rel_m in shell_script_inputs
            if not in_spm and not in_shell:
                violations.append(
                    Violation(
                        "PRJ-01",
                        rel_m,
                        1,
                        rel_m,
                        f"Objective-C helper '{rel_m}' is neither owned by a Package.swift target nor listed in a PBXShellScriptBuildPhase inputPaths.",
                    )
                )
            elif in_shell and not in_spm and can_clang:
                proc = subprocess.run(
                    [
                        "xcrun",
                        "clang",
                        "-fobjc-arc",
                        "-Wall",
                        "-Wextra",
                        "-Werror",
                        "-fsyntax-only",
                        str(m_file),
                    ],
                    capture_output=True,
                    text=True,
                    timeout=20,
                    check=False,
                )
                if proc.returncode != 0:
                    first_err = next((ln.strip() for ln in proc.stderr.splitlines() if ln.strip()), "clang failed")
                    violations.append(
                        Violation(
                            "PRJ-01",
                            rel_m,
                            1,
                            first_err[:140],
                            f"Shell-script-built Objective-C helper '{rel_m}' failed clang syntax/warning check.",
                        )
                    )
    return violations


def check_bundled_fonts_and_privacy(root: pathlib.Path) -> list[Violation]:
    """PRJ-02 & SEC-01: Forbid bundled third-party fonts, personal /Users/<name> paths, and embedded secrets."""
    violations: list[Violation] = []

    # PRJ-02: No third-party font files inside WeavePivot/
    weave_dir = root / "WeavePivot"
    if weave_dir.exists():
        for ext in ("*.ttf", "*.otf", "*.ttc", "*.woff", "*.woff2"):
            for font_file in sorted(weave_dir.rglob(ext)):
                rel = font_file.relative_to(root).as_posix()
                violations.append(
                    Violation(
                        "PRJ-02",
                        rel,
                        1,
                        font_file.name,
                        "Bundling third-party font files is forbidden; use native PingFang SC / SF Pro / SF Mono.",
                    )
                )

    # SEC-01: Scan production code, tests, scripts, CI workflows, Package.swift, project.pbxproj, and Localizable.xcstrings
    user_path_rx = re.compile(r"/Users/([A-Za-z0-9._-]+)")
    pem_block_rx = re.compile(
        r"-----BEGIN (?:RSA |EC |OPENSSH |PGP )?PRIVATE KEY-----\s+[A-Za-z0-9+/=]{40,}",
        re.M,
    )
    pem_header_rx = re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH |PGP )?PRIVATE KEY-----")
    token_rx = re.compile(
        r"\b(sk-ant-[A-Za-z0-9_-]{20,}|sk-(?:proj-)?[A-Za-z0-9]{32,}|ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40,}|AKIA[0-9A-Z]{16})\b"
    )
    synthetic_token_markers = ("EXAMPLE", "1234567890", "abcdefghij", "00000000")

    scan_targets: list[pathlib.Path] = []
    seen_targets: set[pathlib.Path] = set()
    for sub in ("WeavePivot", "Tests", "scripts", ".github", "docs"):
        base = root / sub
        if base.exists():
            for p in sorted(base.rglob("*")):
                if p.is_file() and p.suffix in {".swift", ".py", ".sh", ".yml", ".yaml", ".json", ".plist", ".entitlements", ".xcstrings", ".md"}:
                    rp = p.resolve()
                    if rp not in seen_targets:
                        seen_targets.add(rp)
                        scan_targets.append(p)
    for extra_rel in (
        "Package.swift",
        "CHANGELOG.md",
        "HANDOFF.MD",
        "WeavePivot.xcodeproj/project.pbxproj",
        "WeavePivot/Resources/Localizable.xcstrings",
    ):
        ep = root / extra_rel
        if ep.is_file():
            rp = ep.resolve()
            if rp not in seen_targets:
                seen_targets.add(rp)
                scan_targets.append(ep)

    for p in scan_targets:
        rel = p.relative_to(root).as_posix()
        is_test_file = rel.startswith("Tests/")
        allows_synthetic_pem_header = is_test_file or rel.startswith("docs/")
        try:
            text = p.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue

        if allows_synthetic_pem_header:
            pm = pem_block_rx.search(text)
            if pm:
                ln = text[: pm.start()].count("\n") + 1
                violations.append(Violation("SEC-01", rel, ln, "<redacted PEM block>", "Real multi-line PEM private key forbidden even in tests."))
        else:
            for idx, line in enumerate(text.splitlines(), 1):
                if pem_header_rx.search(line):
                    violations.append(Violation("SEC-01", rel, idx, "<redacted PEM header>", "Embedded PEM private key forbidden in repository."))

        for idx, line in enumerate(text.splitlines(), 1):
            for um in user_path_rx.finditer(line):
                uname = um.group(1)
                if uname.lower() not in SAFE_FIXTURE_USERS:
                    violations.append(
                        Violation(
                            "SEC-01",
                            rel,
                            idx,
                            line.strip()[:160],
                            f"Personal local path '/Users/{uname}' forbidden; use relative paths, temporary directories, or synthetic user 'alice'/'example'.",
                        )
                    )
            for tm in token_rx.finditer(line):
                tok = tm.group(1)
                if is_test_file and any(marker in tok for marker in synthetic_token_markers):
                    continue
                violations.append(
                    Violation("SEC-01", rel, idx, "<redacted secret match>", "Hardcoded API token / cloud credential forbidden in repository.")
                )

    return violations


def load_jade_catalog_checker(root: pathlib.Path):
    script_path = root / ".agents/skills/jade-icons/scripts/sync_jade_catalog.py"
    if not script_path.exists():
        return None
    spec = importlib.util.spec_from_file_location("sync_jade_catalog", script_path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    return mod


def check_jade_icon_catalog(root: pathlib.Path) -> list[Violation]:
    violations: list[Violation] = []
    mod = load_jade_catalog_checker(root)
    if mod is None:
        return violations
    ssot = mod.parse_swift_ssot()
    l10n = mod.parse_l10n()
    motion_l10n = mod.parse_motion_l10n() if hasattr(mod, "parse_motion_l10n") else None
    for err in mod.validate_ssot(ssot, l10n, motion_l10n):
        if err.startswith("Empty ") and "localization for " in err:
            rule = "L10N-01"
            target = "WeavePivot/Resources/Localizable.xcstrings"
        elif "Localizable.xcstrings" in err or "displayName drift" in err or "motionKind " in err:
            rule = "L10N-02"
            target = "WeavePivot/Resources/Localizable.xcstrings"
        else:
            rule = "JUI-15"
            target = "WeavePivot/DesignSystem/Jade/JadeIconSystem.swift"
        violations.append(Violation(rule, target, 1, err, "Run `python3 .agents/skills/jade-icons/scripts/sync_jade_catalog.py --check` to inspect Jade icon SSOT drift."))

    catalog_path = root / ".agents/skills/jade-icons/references/catalog-index.md"
    if not violations:
        expected = mod.render_catalog(ssot, l10n)
        if not catalog_path.exists() or catalog_path.read_text(encoding="utf-8") != expected:
            violations.append(
                Violation(
                    "JUI-15",
                    ".agents/skills/jade-icons/references/catalog-index.md",
                    1,
                    "catalog-index.md out of sync with JadeIconSystem.swift / Localizable.xcstrings",
                    "Run `python3 .agents/skills/jade-icons/scripts/sync_jade_catalog.py --write` to regenerate catalog-index.md.",
                )
            )
    return violations


MILESTONE_TOKEN_RE = re.compile(r"(?:Phase|Stage|Sprint)\d+", re.IGNORECASE)
XCTESTCASE_CLASS_RE = re.compile(r"\bclass\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*[^\{]*\bXCTestCase\b")
PROTECTED_GOVERNANCE_FILES = {"agents.md", "changelog.md", "package.swift"}


def check_naming_and_repo_hygiene(root: pathlib.Path) -> list[Violation]:
    """PRJ-03: Enforce domain-oriented Swift filenames / XCTestCase classes and .gitignore governance hygiene."""
    violations: list[Violation] = []

    for sub in ("WeavePivot", "Tests"):
        base = root / sub
        if not base.exists():
            continue
        for p in sorted(base.rglob("*.swift")):
            rel = p.relative_to(root).as_posix()
            if MILESTONE_TOKEN_RE.search(p.stem):
                violations.append(
                    Violation(
                        "PRJ-03",
                        rel,
                        1,
                        p.name,
                        "Swift filenames must be domain-oriented — avoid milestone tokens like Phase2/Stage3 (see SWIFT_BACKEND_STANDARD.md §7.1).",
                    )
                )
            if sub == "Tests":
                raw = p.read_text(encoding="utf-8", errors="ignore")
                raw_lines, _, blanked_lines = lex_swift_code(raw)
                for idx, line in enumerate(blanked_lines, start=1):
                    m = XCTESTCASE_CLASS_RE.search(line)
                    if m and MILESTONE_TOKEN_RE.search(m.group(1)):
                        violations.append(
                            Violation(
                                "PRJ-03",
                                rel,
                                idx,
                                raw_lines[idx - 1].strip() if idx <= len(raw_lines) else m.group(0),
                                f"XCTestCase class '{m.group(1)}' uses a milestone token — rename after the domain under test (TESTING_AND_L10N_STANDARD.md §2.7).",
                            )
                        )

    gitignore = root / ".gitignore"
    if gitignore.is_file():
        for idx, raw_line in enumerate(gitignore.read_text(encoding="utf-8", errors="ignore").splitlines(), start=1):
            stripped = raw_line.strip()
            if not stripped or stripped.startswith("#") or stripped.startswith("!"):
                continue
            normalized = stripped.lstrip("./").lstrip("/").rstrip("/").lower()
            basename = normalized.split("/")[-1]
            if normalized in PROTECTED_GOVERNANCE_FILES or (
                stripped.startswith("**/") and basename in PROTECTED_GOVERNANCE_FILES
            ):
                violations.append(
                    Violation(
                        "PRJ-03",
                        ".gitignore",
                        idx,
                        raw_line.strip(),
                        "Tracked governance files (AGENTS.md, CHANGELOG.md, Package.swift) must never be ignored in .gitignore.",
                    )
                )

    return violations


def run_all_checks(root: pathlib.Path) -> tuple[int, list[Violation]]:
    ui_mod = get_ui_checker()
    _, ui_violations = ui_mod.run_repo_scan(root)
    violations: list[Violation] = [
        Violation(v.rule, v.path, v.line, v.snippet, v.hint) for v in ui_violations
    ]

    prod_files = 0
    for p in sorted((root / "WeavePivot").rglob("*.swift")):
        prod_files += 1
        rel = p.relative_to(root).as_posix()
        src = p.read_text(encoding="utf-8")
        violations.extend(check_backend_and_motion_source(rel, src))
        violations.extend(check_horology_and_legacy_source(rel, src, is_test=False))

    violations.extend(check_cross_plugin_coupling(root))
    violations.extend(check_cross_layer_boundaries(root))
    violations.extend(check_resource_deinit_coverage(root))

    test_files = 0
    for p in sorted((root / "Tests").rglob("*.swift")):
        test_files += 1
        rel = p.relative_to(root).as_posix()
        src = p.read_text(encoding="utf-8")
        violations.extend(check_test_source(rel, src))
        violations.extend(check_horology_and_legacy_source(rel, src, is_test=True))

    violations.extend(check_l10n(root))
    violations.extend(check_terminology(root))
    violations.extend(check_jade_icon_catalog(root))
    violations.extend(check_pbxproj_sync(root))
    violations.extend(check_bundled_fonts_and_privacy(root))
    violations.extend(check_naming_and_repo_hygiene(root))
    return prod_files + test_files, violations


def run_self_test() -> int:
    ui_mod = get_ui_checker()
    if ui_mod.run_self_test() != 0:
        return 1

    cat_mod = load_jade_catalog_checker(ROOT)
    if cat_mod is not None:
        fake_ssot = {
            "cases": ["alpha", "beta"],
            "categories": {"alpha": "modules", "beta": "modules"},
            "display_names": {"alpha": "甲", "beta": "乙"},
            "motifs": {"alpha": "甲玉", "beta": "乙玉"},
            "motion_kinds": ["unfold"],
            "motion_zh": {"unfold": "启合展卷"},
            "motion_en": {"unfold": "Unfold"},
            "motion_returns_to_rest": {"unfold": False},
            "icon_motions": {"alpha": "unfold"},
            "materials": {},
            "scene_files": {"alpha": "JadeIconPathsCore.swift", "beta": "JadeIconPathsContent.swift"},
            "scene_files_all": {
                "alpha": ["JadeIconPathsCore.swift"],
                "beta": ["JadeIconPathsContent.swift"],
            },
        }
        fake_l10n = {"alpha": ("Alpha", "漂移")}
        fake_motion_l10n = {"ghost": ("Ghost", "幽灵")}
        cat_errs = cat_mod.validate_ssot(fake_ssot, fake_l10n, fake_motion_l10n)
        if (
            not any("Missing Localizable.xcstrings key: designSystem.icon.beta" in e for e in cat_errs)
            or not any("displayName drift for .alpha" in e for e in cat_errs)
            or not any("Missing motionKind mapping for .beta" in e for e in cat_errs)
            or not any("Misrouted scene for .beta" in e for e in cat_errs)
            or not any("Orphan Localizable.xcstrings key: designSystem.motionKind.ghost" in e for e in cat_errs)
        ):
            print(f"SELF-TEST FAILED: jade catalog SSOT checker missed injected defects: {cat_errs}", file=sys.stderr)
            return 1

    with tempfile.TemporaryDirectory(prefix="weavepivot-std-selftest-") as tmp:
        tmp_root = pathlib.Path(tmp)
        (tmp_root / "WeavePivot/Plugins/PluginA").mkdir(parents=True)
        (tmp_root / "WeavePivot/Plugins/PluginB").mkdir(parents=True)
        (tmp_root / "WeavePivot/WeavePluginKit").mkdir(parents=True)
        (tmp_root / "WeavePivot/WeaveKernel/FlowEngine").mkdir(parents=True)
        (tmp_root / "WeavePivot/WeaveKernel/StageHosts").mkdir(parents=True)
        (tmp_root / "WeavePivot/DesignSystem").mkdir(parents=True)
        (tmp_root / "WeavePivot/WeaveMediaUI").mkdir(parents=True)
        (tmp_root / "WeavePivot/WeaveServices").mkdir(parents=True)
        (tmp_root / "WeavePivot/WeaveJSCWorker").mkdir(parents=True)
        (tmp_root / "WeavePivot/Resources").mkdir(parents=True)
        (tmp_root / "WeavePivot/App").mkdir(parents=True)
        (tmp_root / "Tests/Unit").mkdir(parents=True)
        (tmp_root / "WeavePivot.xcodeproj").mkdir(parents=True)

        # BKD-03: @MainActor public final class + public typealias cross-plugin leak
        (tmp_root / "WeavePivot/Plugins/PluginA/AlphaStore.swift").write_text(
            "@MainActor public final class AlphaStore {}\npublic typealias AlphaAlias = Int\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/Plugins/PluginB/BetaView.swift").write_text(
            "let ref: AlphaStore? = nil\nlet aliasVal: AlphaAlias = 1\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/Plugins/PluginB/BetaStageLeak.swift").write_text(
            "let stageRef: HostOnlyPanel? = nil\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/WeaveKernel/FlowEngine/FlowItem.swift").write_text(
            "public struct FlowOnlyItem {}\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/WeaveKernel/StageHosts/HostOnlyPanel.swift").write_text(
            "public final class HostOnlyPanel {}\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/WeaveMediaUI/MediaBad.swift").write_text(
            "import WeaveFlowEngine\nlet x: FlowOnlyItem? = nil\n",
            encoding="utf-8",
        )
        # BKD-08 App/ non-root vs 8-file composition root positive/negative
        (tmp_root / "WeavePivot/App/RegularAppFile.swift").write_text(
            "let badPluginRef: AlphaStore? = nil\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/App/ApplicationController.swift").write_text(
            "let okPluginRef: AlphaStore? = nil\n",
            encoding="utf-8",
        )

        # BKD-12: missing deinit (monitor / extension monitor / DispatchSource / stored FD) & deinit in extension vs valid primary deinit & ephemeral open()
        (tmp_root / "WeavePivot/WeaveServices/BadMonitor.swift").write_text(
            "final class BadMonitor {\n    func start() { _ = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { _ in } }\n}\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/WeaveServices/BadExtOwner.swift").write_text(
            "final class BadExtOwner {}\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/WeaveServices/BadExtOwner+Monitors.swift").write_text(
            "extension BadExtOwner {\n    func hook() { _ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { $0 } }\n}\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/WeaveServices/BadExtDeinit.swift").write_text(
            "final class BadExtDeinit {\n    private var fd: Int32 = -1\n}\nextension BadExtDeinit {\n    isolated deinit {}\n}\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/WeaveServices/BadDispatch.swift").write_text(
            "final class BadDispatch {\n    var src: DispatchSourceFileSystemObject? = nil\n}\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/WeaveServices/PrivateHelperA.swift").write_text(
            "private final class Helper {\n    isolated deinit {}\n}\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/WeaveServices/PrivateHelperB.swift").write_text(
            "private final class Helper {\n    private var fileDescriptor: Int32 = -1\n}\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/WeaveServices/InferredFD.swift").write_text(
            "final class InferredFD {\n    private var dirFD = open(\"/tmp/x\", O_RDONLY)\n}\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/WeaveServices/GoodResourceOwners.swift").write_text(
            """
            @MainActor final class GoodMonitor {
                private var m: Any?
                func start() { m = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { $0 } }
                isolated deinit {}
            }
            final class EphemeralOpenHelper {
                func probe(path: String) {
                    let fd = open(path, O_RDONLY)
                    if fd >= 0 { close(fd) }
                }
            }
            """,
            encoding="utf-8",
        )

        (tmp_root / "WeavePivot/Resources/BadFont.ttf").write_bytes(b"font")
        pem_header = "-----BEGIN " + "PRIVATE KEY-----"
        leaked_user_path = "/Users/" + "realperson/Desktop/a.png"
        (tmp_root / "WeavePivot/App/SampleView.swift").write_text(
            'let s = text("demo.missingKey")\n'
            'let widget = Widget(displayNameKey: "demo.widget", titleKey: "demo.command")\n'
            f'let leak = "{leaked_user_path}"\n// {pem_header}\n',
            encoding="utf-8",
        )
        # SEC-01 extra paths: Package.swift, project.pbxproj, Localizable.xcstrings
        (tmp_root / "Package.swift").write_text(
            "".join(f'.library(name: "{p}", targets: ["{p}"])\n' for p in CANONICAL_SPM_PRODUCTS)
            + '.target(name: "WeaveDeskPlugin", dependencies: ["WeaveClipboardPlugin"])\n'
            + f'// "{leaked_user_path}"\n',
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/Resources/Localizable.xcstrings").write_text(
            json.dumps(
                {
                    "sourceLanguage": "en",
                    "strings": {
                        "demo.blank": {
                            "localizations": {
                                "en": {"stringUnit": {"value": "   "}},
                                "zh-Hans": {"stringUnit": {"value": f"示例 {leaked_user_path}"}},
                            }
                        }
                    },
                }
            ),
            encoding="utf-8",
        )

        # PRJ-01:
        # - Two Xcode-only files with same basename `SameName.swift` (App/ registered, StageHosts/ missing)
        # - One SwiftPM file `WeaveServices/SameName.swift` accidentally duplicated in SP_APP
        # - Target missing WeaveMediaUI & plugin deps, Test target missing WeaveDesignSystem FW link, Worker having forbidden dep
        # - Package.swift sibling plugin dependency WeaveDeskPlugin -> WeaveClipboardPlugin
        (tmp_root / "WeavePivot/App/SameName.swift").write_text("struct AppSameName {}\n", encoding="utf-8")
        (tmp_root / "WeavePivot/WeaveKernel/StageHosts/SameName.swift").write_text("struct StageSameName {}\n", encoding="utf-8")
        (tmp_root / "WeavePivot/WeaveServices/SameName.swift").write_text("struct SvcSameName {}\n", encoding="utf-8")
        (tmp_root / "WeavePivot/WeaveJSCWorker/WorkerMain.swift").write_text("struct WorkerMain {}\n", encoding="utf-8")
        (tmp_root / "WeavePivot/Helpers/OrphanBridge/OrphanBridge.m").parent.mkdir(parents=True, exist_ok=True)
        (tmp_root / "WeavePivot/Helpers/OrphanBridge/OrphanBridge.m").write_text("int ok_fn(void) { return 0; }\n", encoding="utf-8")
        (tmp_root / "WeavePivot/Helpers/BrokenBridge/BrokenBridge.m").parent.mkdir(parents=True, exist_ok=True)
        (tmp_root / "WeavePivot/Helpers/BrokenBridge/BrokenBridge.m").write_text("int broken_fn(void) { return missing_symbol; }\n", encoding="utf-8")
        (tmp_root / "Tests/Unit/DummyTests.swift").write_text("struct DummyTests {}\n", encoding="utf-8")
        (tmp_root / "WeavePivot.xcodeproj/project.pbxproj").write_text(
            f"""// !$*UTF8*$!
{{
    rootObject = PROJ0001;
    objects = {{
        PROJ0001 = {{ isa = PBXProject; mainGroup = GRP_ROOT; packageReferences = (PKG_LOCAL); targets = (TGT_APP, TGT_WORKER, TGT_TESTS); }};
        PKG_LOCAL = {{ isa = XCLocalSwiftPackageReference; relativePath = .; }};
        GRP_ROOT = {{ isa = PBXGroup; children = (GRP_WEAVE, GRP_TESTS); sourceTree = "<group>"; }};
        GRP_WEAVE = {{ isa = PBXGroup; path = WeavePivot; children = (GRP_APP, GRP_SVC, GRP_WRK); sourceTree = "<group>"; }};
        GRP_APP = {{ isa = PBXGroup; path = App; children = (REF_APP_SAME); sourceTree = "<group>"; }};
        GRP_SVC = {{ isa = PBXGroup; path = WeaveServices; children = (REF_SVC_SAME); sourceTree = "<group>"; }};
        GRP_WRK = {{ isa = PBXGroup; path = WeaveJSCWorker; children = (REF_WRK); sourceTree = "<group>"; }};
        GRP_TESTS = {{ isa = PBXGroup; path = Tests; children = (GRP_UNIT); sourceTree = "<group>"; }};
        GRP_UNIT = {{ isa = PBXGroup; path = Unit; children = (REF_TST); sourceTree = "<group>"; }};
        REF_APP_SAME = {{ isa = PBXFileReference; path = SameName.swift; sourceTree = "<group>"; }};
        REF_SVC_SAME = {{ isa = PBXFileReference; path = SameName.swift; sourceTree = "<group>"; }};
        REF_WRK = {{ isa = PBXFileReference; path = WorkerMain.swift; sourceTree = "<group>"; }};
        REF_TST = {{ isa = PBXFileReference; path = DummyTests.swift; sourceTree = "<group>"; }};
        BF_APP = {{ isa = PBXBuildFile; fileRef = REF_APP_SAME; }};
        BF_APP_DUP = {{ isa = PBXBuildFile; fileRef = REF_SVC_SAME; }};
        BF_WRK = {{ isa = PBXBuildFile; fileRef = REF_WRK; }};
        BF_TST_1 = {{ isa = PBXBuildFile; fileRef = REF_APP_SAME; }};
        BF_TST_2 = {{ isa = PBXBuildFile; fileRef = REF_TST; }};
        DEP_A1 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeavePluginKit; }};
        DEP_A2 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeaveKernelCore; }};
        DEP_A3 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeaveServices; }};
        DEP_A4 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeaveFlowEngine; }};
        DEP_A5 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeaveDesignSystem; }};
        DEP_T1 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeavePluginKit; }};
        DEP_T2 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeaveKernelCore; }};
        DEP_T3 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeaveServices; }};
        DEP_T4 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeaveFlowEngine; }};
        DEP_T5 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeaveDesignSystem; }};
        DEP_T6 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeaveMediaUI; }};
        DEP_W1 = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = WeavePluginKit; }};
        FW_A1 = {{ isa = PBXBuildFile; productRef = DEP_A1; }};
        FW_A2 = {{ isa = PBXBuildFile; productRef = DEP_A2; }};
        FW_A3 = {{ isa = PBXBuildFile; productRef = DEP_A3; }};
        FW_A4 = {{ isa = PBXBuildFile; productRef = DEP_A4; }};
        FW_A5 = {{ isa = PBXBuildFile; productRef = DEP_A5; }};
        FW_T1 = {{ isa = PBXBuildFile; productRef = DEP_T1; }};
        FW_T2 = {{ isa = PBXBuildFile; productRef = DEP_T2; }};
        FW_T3 = {{ isa = PBXBuildFile; productRef = DEP_T3; }};
        FW_T4 = {{ isa = PBXBuildFile; productRef = DEP_T4; }};
        FW_T6 = {{ isa = PBXBuildFile; productRef = DEP_T6; }};
        SP_APP = {{ isa = PBXSourcesBuildPhase; files = (BF_APP, BF_APP_DUP); }};
        SP_WRK = {{ isa = PBXSourcesBuildPhase; files = (BF_WRK); }};
        SP_TST = {{ isa = PBXSourcesBuildPhase; files = (BF_TST_1, BF_TST_2); }};
        FP_APP = {{ isa = PBXFrameworksBuildPhase; files = (FW_A1, FW_A2, FW_A3, FW_A4, FW_A5); }};
        FP_WRK = {{ isa = PBXFrameworksBuildPhase; files = (); }};
        FP_TST = {{ isa = PBXFrameworksBuildPhase; files = (FW_T1, FW_T2, FW_T3, FW_T4, FW_T6); }};
        SH_BRG = {{ isa = PBXShellScriptBuildPhase; inputPaths = ("$(SRCROOT)/WeavePivot/Helpers/BrokenBridge/BrokenBridge.m"); }};
        TGT_APP = {{ isa = PBXNativeTarget; name = WeavePivot; packageProductDependencies = (DEP_A1, DEP_A2, DEP_A3, DEP_A4, DEP_A5); buildPhases = (SP_APP, FP_APP, SH_BRG); }};
        TGT_WORKER = {{ isa = PBXNativeTarget; name = WeaveJSCWorker; packageProductDependencies = (DEP_W1); buildPhases = (SP_WRK, FP_WRK); }};
        TGT_TESTS = {{ isa = PBXNativeTarget; name = WeavePivotTests; packageProductDependencies = (DEP_T1, DEP_T2, DEP_T3, DEP_T4, DEP_T5, DEP_T6); buildPhases = (SP_TST, FP_TST); }};
    }};
}}
// {leaked_user_path}
""",
            encoding="utf-8",
        )

        bkd03_hits = check_cross_plugin_coupling(tmp_root)
        bkd08_hits = check_cross_layer_boundaries(tmp_root)
        bkd12_hits = check_resource_deinit_coverage(tmp_root)
        prj_hits = check_pbxproj_sync(tmp_root)
        sec_hits = check_bundled_fonts_and_privacy(tmp_root)

        if not any("AlphaStore" in v.hint for v in bkd03_hits) or not any("AlphaAlias" in v.hint for v in bkd03_hits):
            print(f"SELF-TEST FAILED: BKD-03 missed @MainActor class or typealias: {bkd03_hits}", file=sys.stderr)
            return 1
        if (
            len([v for v in bkd08_hits if "MediaBad.swift" in v.path]) < 2
            or not any("RegularAppFile.swift" in v.path for v in bkd08_hits)
            or any("ApplicationController.swift" in v.path for v in bkd08_hits)
            or not any("BetaStageLeak.swift" in v.path for v in bkd08_hits)
        ):
            print(f"SELF-TEST FAILED: BKD-08 cross-layer boundary check inaccurate: {bkd08_hits}", file=sys.stderr)
            return 1
        bkd12_paths = {v.path for v in bkd12_hits}
        if (
            "WeavePivot/WeaveServices/BadMonitor.swift" not in bkd12_paths
            or "WeavePivot/WeaveServices/BadExtOwner+Monitors.swift" not in bkd12_paths
            or "WeavePivot/WeaveServices/BadExtDeinit.swift" not in bkd12_paths
            or "WeavePivot/WeaveServices/BadDispatch.swift" not in bkd12_paths
            or "WeavePivot/WeaveServices/PrivateHelperB.swift" not in bkd12_paths
            or "WeavePivot/WeaveServices/InferredFD.swift" not in bkd12_paths
            or "WeavePivot/WeaveServices/PrivateHelperA.swift" in bkd12_paths
            or "WeavePivot/WeaveServices/GoodResourceOwners.swift" in bkd12_paths
        ):
            print(f"SELF-TEST FAILED: BKD-12 resource deinit check inaccurate: {bkd12_hits}", file=sys.stderr)
            return 1
        if (
            not any(v.path == "WeavePivot/WeaveKernel/StageHosts/SameName.swift" for v in prj_hits)
            or not any("WeavePivot/WeaveServices/SameName.swift" in v.hint for v in prj_hits)
            or not any("WeaveMediaUI" in v.hint for v in prj_hits)
            or not any("WeaveDeskPlugin" in v.hint and "WeaveClipboardPlugin" in v.hint for v in prj_hits)
            or not any("WeaveDesignSystem" in v.hint and "PBXFrameworksBuildPhase" in v.hint for v in prj_hits)
            or not any("WeaveJSCWorker" in v.hint and "SwiftPM" in v.hint for v in prj_hits)
            or not any(v.path == "WeavePivot/Helpers/OrphanBridge/OrphanBridge.m" for v in prj_hits)
            or (
                sys.platform == "darwin"
                and shutil.which("xcrun") is not None
                and not any(v.path == "WeavePivot/Helpers/BrokenBridge/BrokenBridge.m" for v in prj_hits)
            )
        ):
            print(f"SELF-TEST FAILED: PRJ-01 missed same-basename/duplicate-SPM/product-link/sibling-plugin/helper-bridge checks: {prj_hits}", file=sys.stderr)
            return 1

        sec_paths = {v.path for v in sec_hits}
        if not {"Package.swift", "WeavePivot.xcodeproj/project.pbxproj", "WeavePivot/Resources/Localizable.xcstrings"} <= sec_paths:
            print(f"SELF-TEST FAILED: SEC-01 missed Package.swift/pbxproj/xcstrings: {sec_paths}", file=sys.stderr)
            return 1

        l10n_hits = check_l10n(tmp_root)
        for key in ("demo.missingKey", "demo.widget", "demo.command"):
            if not any(v.rule == "L10N-02" and f"'{key}'" in v.hint for v in l10n_hits):
                print(f"SELF-TEST FAILED: L10N-02 missed {key}", file=sys.stderr)
                return 1

        # Verify L10N-04: missing SSOT doc, malformed JSON, zh/en drift detection, and allowKeys exemption
        missing_term_hits = check_terminology(tmp_root)
        if not any(v.rule == "L10N-04" and "Missing terminology standard" in v.hint for v in missing_term_hits):
            print(f"SELF-TEST FAILED: L10N-04 missed absent TERMINOLOGY_STANDARD.md: {missing_term_hits}", file=sys.stderr)
            return 1

        term_doc = tmp_root / TERMINOLOGY_DOC_REL
        term_doc.parent.mkdir(parents=True, exist_ok=True)
        term_doc.write_text(
            f"{TERMINOLOGY_BLOCK_START}\n```json\n{{broken json\n```\n{TERMINOLOGY_BLOCK_END}\n",
            encoding="utf-8",
        )
        malformed_term_hits = check_terminology(tmp_root)
        if not any(v.rule == "L10N-04" and "Invalid JSON" in v.hint for v in malformed_term_hits):
            print(f"SELF-TEST FAILED: L10N-04 missed malformed JSON block: {malformed_term_hits}", file=sys.stderr)
            return 1

        term_doc.write_text(
            f"{TERMINOLOGY_BLOCK_START}\n```json\n"
            + json.dumps(
                {
                    "version": 1,
                    "rules": [
                        {
                            "id": "zh-workflow-drift",
                            "lang": "zh-Hans",
                            "pattern": "工作流",
                            "canonical": "织流",
                            "reason": "统一为织流",
                        },
                        {
                            "id": "en-pasteboard-drift",
                            "lang": "en",
                            "pattern": r"\bpasteboard\b",
                            "ignoreCase": True,
                            "canonical": "clipboard",
                            "reason": "use clipboard",
                            "allowKeys": ["demo.allowed"],
                        },
                    ],
                },
                ensure_ascii=False,
            )
            + f"\n```\n{TERMINOLOGY_BLOCK_END}\n",
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot/Resources/TerminologyFixture.xcstrings").write_text(
            json.dumps(
                {
                    "sourceLanguage": "en",
                    "version": "1.0",
                    "strings": {
                        "demo.badZh": {
                            "localizations": {
                                "zh-Hans": {"stringUnit": {"state": "translated", "value": "新建工作流"}},
                                "en": {"stringUnit": {"state": "translated", "value": "New Flow"}},
                            }
                        },
                        "demo.badEn": {
                            "localizations": {
                                "zh-Hans": {"stringUnit": {"state": "translated", "value": "清空剪贴板"}},
                                "en": {"stringUnit": {"state": "translated", "value": "Clear Pasteboard"}},
                            }
                        },
                        "demo.allowed": {
                            "localizations": {
                                "zh-Hans": {"stringUnit": {"state": "translated", "value": "允许豁免"}},
                                "en": {"stringUnit": {"state": "translated", "value": "Legacy pasteboard note"}},
                            }
                        },
                        "demo.clean": {
                            "localizations": {
                                "zh-Hans": {"stringUnit": {"state": "translated", "value": "新建织流"}},
                                "en": {"stringUnit": {"state": "translated", "value": "New Flow"}},
                            }
                        },
                    },
                },
                ensure_ascii=False,
                indent=2,
            ),
            encoding="utf-8",
        )
        l10n04_hits = check_terminology(tmp_root)
        if (
            len(l10n04_hits) != 2
            or not any("zh-workflow-drift" in v.hint and "demo.badZh" in v.snippet for v in l10n04_hits)
            or not any("en-pasteboard-drift" in v.hint and "demo.badEn" in v.snippet for v in l10n04_hits)
            or any("demo.allowed" in v.snippet or "demo.clean" in v.snippet for v in l10n04_hits)
        ):
            print(f"SELF-TEST FAILED: L10N-04 terminology drift detection inaccurate: {l10n04_hits}", file=sys.stderr)
            return 1

        # PRJ-03 negative fixture: milestone filenames, milestone XCTestCase class, and ignored governance file
        (tmp_root / "WeavePivot/App/Phase2DemoProvider.swift").write_text("struct Demo {}\n", encoding="utf-8")
        (tmp_root / "Tests/Unit/Stage3DemoTests.swift").write_text(
            "import XCTest\nfinal class Stage3DemoTests: XCTestCase {}\n",
            encoding="utf-8",
        )
        (tmp_root / ".gitignore").write_text(".build/\nAGENTS.md\n", encoding="utf-8")
        prj03_hits = check_naming_and_repo_hygiene(tmp_root)
        if len(prj03_hits) != 4:
            print(f"SELF-TEST FAILED: expected 4 PRJ-03 hits (2 filenames + 1 XCTestCase + 1 .gitignore), got {prj03_hits}", file=sys.stderr)
            return 1

        fixture_hits = bkd03_hits + bkd08_hits + bkd12_hits + l10n_hits + l10n04_hits + prj_hits + prj03_hits + sec_hits
        fixture_rules = {v.rule for v in fixture_hits}
        missing_fixture = sorted({"BKD-03", "BKD-08", "BKD-12", "L10N-01", "L10N-02", "L10N-04", "PRJ-01", "PRJ-02", "PRJ-03", "SEC-01"} - fixture_rules)
        if missing_fixture:
            print(f"SELF-TEST FAILED: temp fixture missed rules {missing_fixture}: {fixture_hits}", file=sys.stderr)
            return 1

    with tempfile.TemporaryDirectory(prefix="weavepivot-prj-clean-") as clean_tmp:
        clean_root = pathlib.Path(clean_tmp)
        for rel_d in list(CANONICAL_SPM_TARGET_PATHS.values()) + [
            "WeavePivot/App",
            "WeavePivot/WeaveKernel/StageHosts",
            "WeavePivot/WeaveJSCWorker",
            "Tests/Core",
            "Tests/Unit",
            "WeavePivot.xcodeproj",
        ]:
            (clean_root / rel_d).mkdir(parents=True, exist_ok=True)
        (clean_root / "Package.swift").write_text(
            "".join(f'.library(name: "{p}", targets: ["{p}"])\n' for p in CANONICAL_SPM_PRODUCTS)
            + '.target(name: "WeaveDeskPlugin", dependencies: ["WeavePluginKit"])\n',
            encoding="utf-8",
        )
        (clean_root / "WeavePivot/App/WeavePivotApp.swift").write_text("struct AppMain {}\n", encoding="utf-8")
        (clean_root / "WeavePivot/App/Controller.swift").write_text("struct Controller {}\n", encoding="utf-8")
        (clean_root / "WeavePivot/Plugins/DeskPlugin/Desk.swift").write_text("public struct Desk {}\n", encoding="utf-8")
        (clean_root / "WeavePivot/WeaveKernel/StageHosts/Stage.swift").write_text("struct Stage {}\n", encoding="utf-8")
        (clean_root / "WeavePivot/WeaveServices/Svc.swift").write_text("struct Svc {}\n", encoding="utf-8")
        (clean_root / "WeavePivot/WeaveJSCWorker/WorkerMain.swift").write_text("struct Worker {}\n", encoding="utf-8")
        (clean_root / "Tests/Core/CoreTests.swift").write_text("struct CoreTests {}\n", encoding="utf-8")
        (clean_root / "Tests/Unit/DummyTests.swift").write_text("struct DummyTests {}\n", encoding="utf-8")
        dep_defs = "\n".join(
            f'        DEP_A{i} = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = {p}; }};\n'
            f'        DEP_T{i} = {{ isa = XCSwiftPackageProductDependency; package = PKG_LOCAL; productName = {p}; }};\n'
            f'        FW_A{i} = {{ isa = PBXBuildFile; productRef = DEP_A{i}; }};\n'
            f'        FW_T{i} = {{ isa = PBXBuildFile; productRef = DEP_T{i}; }};'
            for i, p in enumerate(CANONICAL_SPM_PRODUCTS, 1)
        )
        dep_a_list = ", ".join(f"DEP_A{i}" for i in range(1, len(CANONICAL_SPM_PRODUCTS) + 1))
        dep_t_list = ", ".join(f"DEP_T{i}" for i in range(1, len(CANONICAL_SPM_PRODUCTS) + 1))
        fw_a_list = ", ".join(f"FW_A{i}" for i in range(1, len(CANONICAL_SPM_PRODUCTS) + 1))
        fw_t_list = ", ".join(f"FW_T{i}" for i in range(1, len(CANONICAL_SPM_PRODUCTS) + 1))
        (clean_root / "WeavePivot.xcodeproj/project.pbxproj").write_text(
            f"""// !$*UTF8*$!
{{
    objectVersion = 77;
    rootObject = PROJ0001;
    objects = {{
        PROJ0001 = {{ isa = PBXProject; mainGroup = GRP_ROOT; packageReferences = (PKG_LOCAL); targets = (TGT_APP, TGT_WORKER, TGT_TESTS); }};
        PKG_LOCAL = {{ isa = XCLocalSwiftPackageReference; relativePath = ""; }};
        GRP_ROOT = {{ isa = PBXGroup; children = (SYNC_APP, SYNC_STAGE, SYNC_WRK, SYNC_TESTS); sourceTree = "<group>"; }};
        SYNC_APP = {{ isa = PBXFileSystemSynchronizedRootGroup; exceptions = (EXC_APP_TESTS); path = WeavePivot/App; sourceTree = SOURCE_ROOT; }};
        SYNC_STAGE = {{ isa = PBXFileSystemSynchronizedRootGroup; path = WeavePivot/WeaveKernel/StageHosts; sourceTree = SOURCE_ROOT; }};
        SYNC_WRK = {{ isa = PBXFileSystemSynchronizedRootGroup; path = WeavePivot/WeaveJSCWorker; sourceTree = SOURCE_ROOT; }};
        SYNC_TESTS = {{ isa = PBXFileSystemSynchronizedRootGroup; path = Tests; sourceTree = SOURCE_ROOT; }};
        EXC_APP_TESTS = {{ isa = PBXFileSystemSynchronizedBuildFileExceptionSet; membershipExceptions = (WeavePivotApp.swift); target = TGT_TESTS; }};
{dep_defs}
        SP_APP = {{ isa = PBXSourcesBuildPhase; files = (); }};
        SP_WRK = {{ isa = PBXSourcesBuildPhase; files = (); }};
        SP_TST = {{ isa = PBXSourcesBuildPhase; files = (); }};
        FP_APP = {{ isa = PBXFrameworksBuildPhase; files = ({fw_a_list}); }};
        FP_WRK = {{ isa = PBXFrameworksBuildPhase; files = (); }};
        FP_TST = {{ isa = PBXFrameworksBuildPhase; files = ({fw_t_list}); }};
        TGT_APP = {{ isa = PBXNativeTarget; name = WeavePivot; fileSystemSynchronizedGroups = (SYNC_APP, SYNC_STAGE); packageProductDependencies = ({dep_a_list}); buildPhases = (SP_APP, FP_APP); }};
        TGT_WORKER = {{ isa = PBXNativeTarget; name = WeaveJSCWorker; fileSystemSynchronizedGroups = (SYNC_WRK); packageProductDependencies = (); buildPhases = (SP_WRK, FP_WRK); }};
        TGT_TESTS = {{ isa = PBXNativeTarget; name = WeavePivotTests; fileSystemSynchronizedGroups = (SYNC_APP, SYNC_STAGE, SYNC_TESTS); packageProductDependencies = ({dep_t_list}); buildPhases = (SP_TST, FP_TST); }};
    }};
}}
""",
            encoding="utf-8",
        )
        clean_prj_hits = check_pbxproj_sync(clean_root)
        if clean_prj_hits:
            print(f"SELF-TEST FAILED: clean PRJ-01 fixture reported unexpected hits: {clean_prj_hits}", file=sys.stderr)
            return 1
        (clean_root / ".gitignore").write_text("HANDOFF.MD\npoc/\n!AGENTS.md\n.build/\n", encoding="utf-8")
        clean_prj03_hits = check_naming_and_repo_hygiene(clean_root)
        if clean_prj03_hits:
            print(f"SELF-TEST FAILED: clean PRJ-03 fixture reported unexpected hits: {clean_prj03_hits}", file=sys.stderr)
            return 1

    # Verify comments, string literals, and positive cases do not false-positive in backend/motion checks
    clean_backend = check_backend_and_motion_source(
        "WeavePivot/WeaveKernel/Storage/Clean.swift",
        """
        /* import SwiftUI
           URLSession.shared
           NSApp.activate()
           text.contains("\\n")
        */
        // NSApp.shared text.contains("\\r")
        let doc = "print(\\"ok\\") URLSession.shared NSApp.activate() .contains(\\"\\\\n\\") .contains(\\"\\\\r\\")"
        let okApp = NSApp?.keyWindow
        let okAppCls = NSApplication.shared
        let okLF = doc.utf8.contains(0x0A)
        let okScalar = doc.unicodeScalars.contains("\\n")
        let scalars = doc.unicodeScalars
        let okVarScalar = scalars.contains("\\n")
        struct SameLineView: @MainActor View { @FocusState var isFocused: Bool; var body: some View { EmptyView() } }
        struct NestedFocusStyle: ToggleStyle {
            func makeBody(configuration: Configuration) -> some View { Body() }
            struct Body: View {
                @FocusState private var isFocused: Bool
                var body: some View { EmptyView() }
            }
        }
        func validSameScopeScalarAlias(raw: String) -> Bool {
            let scalars = raw.unicodeScalars
            return scalars.contains("\\n")
        }
        """,
    )
    if clean_backend:
        print(f"SELF-TEST FAILED: false positive on clean backend/motion/focus/NSApp/CRLF code: {clean_backend}", file=sys.stderr)
        return 1

    hits: list[Violation] = []
    hits.extend(check_backend_and_motion_source("WeavePivot/WeavePluginKit/Bad.swift", "import SwiftUI\n"))
    hits.extend(check_backend_and_motion_source("WeavePivot/WeaveKernel/Storage/Bad.swift", "import AppKit\n"))
    bad_app_hits = check_backend_and_motion_source(
        "WeavePivot/App/BadView.swift",
        """
        let _ = URLSession.shared
        let _ = dlopen(nil, 0)
        let _ = SMAppService.mainApp
        print("leak")
        _ = NSApp.windows
        _ = NSApp!.keyWindow
        _ = NSApp
            .keyWindow
        _ = "a\\r\\nb".contains("\\r")
        _ = "a\\r\\nb".contains(
            "\\n"
        )
        _ = "a\\r\\nb".contains(where: { $0 == "\\n" })
        func badMemberAccess(obj: AnyObject, raw: String) -> Bool {
            let scalars = raw.unicodeScalars
            _ = scalars
            return obj.scalars.contains("\\n")
        }
        func badNonViewSuffix(raw: String) -> Bool {
            let s = raw.utf8.description
            return s.contains("\\n")
        }
        func siblingScalarProducer(raw: String) {
            let bytes = raw.utf8
            _ = bytes
        }
        func siblingScalarConsumer(bytes: String) -> Bool {
            return bytes.contains("\\n")
        }
        func innerBlockLeak(bytes: String, raw: String) -> Bool {
            if true {
                let bytes = raw.utf8
                _ = bytes
            }
            return bytes.contains("\\n")
        }
        struct BadFocusStyle<T: View>: ButtonStyle where T: View {
            @FocusState private var badFocus: Bool
            func makeBody(configuration: Configuration) -> some View { EmptyView() }
        }
        struct BadArrowStyle<F: () -> Int, G: View>: ButtonStyle {
            @FocusState private var arrowFocus: Bool
            func makeBody(configuration: Configuration) -> some View { EmptyView() }
        }
        struct BadSameLineStyle: ButtonStyle { @FocusState var sameLineBad: Bool }
        Canvas(rendersAsynchronously: true) { _, _ in }
        TimelineView(.animation) { _ in EmptyView() }
        let _ = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in }
        let _ = Animation.linear.repeatForever()
        withAnimation(.spring(duration: 0.2)) { flag.toggle() }
        let _ = Animation.spring(response: 0.34, dampingFraction: 0.82)
        var badLink: CADisplayLink?
        let _ = Color.black.shadow(.inner(radius: 4))
        struct BadGlassHost: View, Animatable {
            var body: some View { GlassEffectContainer { EmptyView() } }
        }
        let _ = EmptyView().matchedGeometryEffect(id: "x", in: ns)
        let _ = Animation.easeIn(duration: 0.2)
        Text("硬编码中文")
        """,
    )
    hits.extend(bad_app_hits)
    hits.extend(
        check_backend_and_motion_source(
            "WeavePivot/WeaveKernel/StageHosts/BadStageHost.swift",
            "let _ = ViewThatFits(in: .horizontal) { EmptyView() }\n",
        )
    )
    good_mot_hits = check_backend_and_motion_source(
        "WeavePivot/DesignSystem/Components/GoodGlassHost.swift",
        """
        struct GoodGlassHost: View {
            var body: some View { GlassEffectContainer { EmptyView() } }
        }
        struct GoodShape: Shape, Animatable {
            var animatableData: CGFloat
            func path(in rect: CGRect) -> Path { Path(rect) }
        }
        let _ = CAMediaTimingFunction(name: .easeIn)
        """,
    )
    if good_mot_hits:
        print(f"SELF-TEST FAILED: false-positive MOT-08..12 hits on valid code: {good_mot_hits}", file=sys.stderr)
        return 1
    hits.extend(
        check_backend_and_motion_source(
            "WeavePivot/DesignSystem/Jade/BadPopup.swift",
            "NSAnimationContext.runAnimationGroup { _ in }\n",
        )
    )
    if (
        len([v for v in bad_app_hits if v.rule == "BKD-09"]) != 3
        or len([v for v in bad_app_hits if v.rule == "BKD-10"]) != 3
        or len([v for v in bad_app_hits if v.rule == "BKD-11"]) != 7
    ):
        print(f"SELF-TEST FAILED: expected 3 BKD-09, 3 BKD-10, 7 BKD-11 hits, got {bad_app_hits}", file=sys.stderr)
        return 1

    # Verify BKD-06 hint accurately references ADR-028 (blindspot 5)
    bkd06_hits = [v for v in bad_app_hits if v.rule == "BKD-06"]
    if not bkd06_hits or any("ADR-028" not in v.hint for v in bkd06_hits):
        print(f"SELF-TEST FAILED: BKD-06 hint must cite ADR-028: {bkd06_hits}", file=sys.stderr)
        return 1

    # Verify TST-02 across >60 lines, inner if-defer premature close, optional chaining `w?.close()`,
    # same-line close before isReleasedWhenClosed = false, plus safe positive cases
    filler = "\n".join(f"    let line{k} = {k}" for k in range(65))
    test_hits = check_test_source(
        "Tests/Unit/BadTests.swift",
        f"""
        func testBadLongSpan() {{
            let pb = NSPasteboard.general
            let w = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        {filler}
            w.close()
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
            defer {{ p.close() }}
            let innerW = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
            if true {{
                defer {{ innerW.close() }}
            }}
            innerW.isReleasedWhenClosed = false
            let optW: NSWindow? = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
            optW?.close()
            let sameLineBad = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
            sameLineBad.close(); sameLineBad.isReleasedWhenClosed = false
        }}
        func testGoodLongSpan() {{
            let safeWin = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
            safeWin.isReleasedWhenClosed = false
        {filler}
            safeWin.close()
            let safePanel = NSPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
            safePanel.isReleasedWhenClosed = false
            defer {{ safePanel.close() }}
            let safeOpt: NSPanel? = NSPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
            safeOpt?.isReleasedWhenClosed = false
            defer {{ safeOpt?.close() }}
            let sameLineSafe = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
            sameLineSafe.isReleasedWhenClosed = false; sameLineSafe.close()
        }}
        """,
    )
    tst02_hits = [v for v in test_hits if v.rule == "TST-02"]
    if len(tst02_hits) != 5:
        print(f"SELF-TEST FAILED: expected 5 TST-02 hits (long-span NSWindow + deferred NSPanel + inner if-defer + optional close + same-line bad close), got {tst02_hits}", file=sys.stderr)
        return 1
    hits.extend(test_hits)

    # Verify HOR-01..04 positive & negative cases
    clean_horology = check_horology_and_legacy_source(
        "WeavePivot/DesignSystem/Components/WanxiangTestInstrument.swift",
        """
        // zero .clear, zero .muttonFatWhite, zero WeaveColorToken, zero AssetTile
        struct WanxiangCleanDeck: View {
            var body: some View {
                let model = AssetTileModel(id: UUID(), kind: .text, title: "ok", summary: "ok", metadataText: "ok")
                _ = model
                return RadialGradient(
                    colors: [Color.orange.opacity(0.4), Color.orange.opacity(0.0)],
                    center: .center,
                    startRadius: 2,
                    endRadius: 24
                )
            }
        }
        """,
    )
    if clean_horology:
        print(f"SELF-TEST FAILED: false positive on clean horology code: {clean_horology}", file=sys.stderr)
        return 1

    bad_horology_hits = check_horology_and_legacy_source(
        "WeavePivot/DesignSystem/Components/WanxiangBadControlCenter.swift",
        """
        struct BadPluginObsidianChassis: View { var body: some View { EmptyView() } }
        let g1 = RadialGradient(colors: [Color.yellow.opacity(0.3), .clear], center: .center, startRadius: 1, endRadius: 12)
        let g2 = LinearGradient(colors: [Color.clear, Color.black], startPoint: .top, endPoint: .bottom)
        let mat: JadeMaterial = .muttonFatWhite
        let oldToken = WeaveColorToken.surfaceCard
        let oldBadge = WeaveKeycapBadge("⌘K")
        let oldIcon = WeaveIcons.system(.clipboardCopy)
        """,
    )
    bad_horology_rules = {v.rule for v in bad_horology_hits}
    if (
        bad_horology_rules != {"HOR-01", "HOR-02", "HOR-03", "HOR-04"}
        or len([v for v in bad_horology_hits if v.rule == "HOR-02"]) != 2
        or len([v for v in bad_horology_hits if v.rule == "HOR-04"]) != 3
    ):
        print(f"SELF-TEST FAILED: HOR-01..04 detection inaccurate: {bad_horology_hits}", file=sys.stderr)
        return 1
    bad_stage2_facade = check_horology_and_legacy_source(
        "WeavePivot/DesignSystem/Components/YujianInstrumentControls.swift",
        "struct YujianObsidianChassis: View { var body: some View { LinearGradient(colors: [.black], startPoint: .top, endPoint: .bottom) } }\n",
    )
    if not any(v.rule == "HOR-01" for v in bad_stage2_facade):
        print(f"SELF-TEST FAILED: HOR-01 missed non-delegating Stage-2 facade: {bad_stage2_facade}", file=sys.stderr)
        return 1
    hits.extend(bad_horology_hits)

    rules_hit = {v.rule for v in hits}
    expected = {
        "BKD-01", "BKD-02", "BKD-04", "BKD-05", "BKD-06", "BKD-07",
        "BKD-09", "BKD-10", "BKD-11",
        "MOT-01", "MOT-02", "MOT-03", "MOT-04", "MOT-05", "MOT-06", "MOT-07",
        "MOT-08", "MOT-09", "MOT-10", "MOT-11", "MOT-12",
        "HOR-01", "HOR-02", "HOR-03", "HOR-04",
        "TST-01", "TST-02",
        "L10N-03",
    }
    missing = sorted(expected - rules_hit)
    if missing:
        print(f"SELF-TEST FAILED: missed rules {missing}", file=sys.stderr)
        return 1
    print(
        f"SELF-TEST PASSED: all 15 UI + {len(expected)} inline backend/motion/horology/test/l10n rules + "
        f"BKD-03/BKD-08/BKD-12/L10N-01/L10N-02/L10N-04/PRJ-01/PRJ-02/PRJ-03/SEC-01 verified (53 active rules)."
    )
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Run all WeavePivot engineering standard checks.")
    parser.add_argument("--self-test", action="store_true", help="Verify negative rule detection.")
    parser.add_argument("--audit-l10n", action="store_true", help="Print non-blocking audit of unreferenced Localizable.xcstrings keys.")
    args = parser.parse_args()

    if args.self_test:
        return run_self_test()

    if args.audit_l10n:
        total_keys, unused = audit_unused_l10n_keys(ROOT)
        print(f"Localization key audit: {len(unused)} potentially unreferenced key(s) out of {total_keys} total.")
        for k in unused:
            print(f"  - {k}")
        return 0

    total_files, violations = run_all_checks(ROOT)
    if violations:
        print(f"Engineering Standards check FAILED ({len(violations)} violations across {total_files} Swift files):", file=sys.stderr)
        for v in violations:
            print(f"  [{v.rule}] {v.path}:{v.line} — {v.hint}\n      > {v.snippet}", file=sys.stderr)
        return 1

    print(
        f"Engineering Standards check PASSED (0 violations across {total_files} Swift files, "
        f"project.pbxproj & *.xcstrings; 53 rules active: 15 UI + 12 BKD + 12 MOT + 4 HOR + 2 TST + 4 L10N + 3 PRJ + 1 SEC)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
