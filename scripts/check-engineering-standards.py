#!/usr/bin/env python3
"""
WeavePivot Unified Engineering Standards Static Guard.

Enforces the 32 core engineering rules plus repository/privacy integrity guards:
  - JUI-01..15  (docs/design/JADE_UI_STANDARD.md via check-jade-ui-standard.py)
  - BKD-01..07  (docs/engineering/SWIFT_BACKEND_STANDARD.md)
  - MOT-01..05  (docs/design/MOTION_STANDARD.md)
  - TST-01..02  (docs/engineering/TESTING_AND_L10N_STANDARD.md)
  - L10N-01..03 (docs/engineering/TESTING_AND_L10N_STANDARD.md)
  - PRJ-01      (Xcode project.pbxproj target membership sync across WeavePivot / WeavePivotTests / WeaveJSCWorker)
  - PRJ-02      (Zero bundled third-party .ttf/.otf/.ttc/.woff/.woff2 font files)
  - SEC-01      (Zero real local /Users/<real-user> paths or embedded private keys/API tokens in Swift/JSON/YAML/scripts)

Usage:
  python3 scripts/check-engineering-standards.py              # Full static scan
  python3 scripts/check-engineering-standards.py --self-test  # Negative detection self-test
  python3 scripts/check-engineering-standards.py --audit-l10n # Non-blocking report of unreferenced Localizable.xcstrings keys
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import pathlib
import re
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
    # ADR-026: Single host-mediated opt-in network broker with domain allowlist, anti-SSRF,
    # redirect re-validation, ephemeral sessions, Mist Shield gating, and redacted audit.
    "WeavePivot/WeaveKernel/Network/PluginNetworkBroker.swift",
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
EXPECTED_APP_ONLY_FILES: set[str] = {"WeavePivotApp.swift"}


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
    """Return (raw_lines, comment_stripped_lines, string_blanked_lines) using the full Swift lexer."""
    ui_mod = get_ui_checker()
    raw_lines = source.replace("\r\n", "\n").replace("\r", "\n").splitlines()
    no_comments = ui_mod.strip_comments(source)
    blanked = ui_mod.blank_string_literals(no_comments)
    return raw_lines, no_comments.splitlines(), blanked.splitlines()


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
    async_canvas_rx = re.compile(r"rendersAsynchronously\s*:\s*true")
    timeline_rx = re.compile(r"\bTimelineView\s*\(")
    timer_rx = re.compile(r"\bTimer\.(?:scheduledTimer|publish)\b")
    repeat_forever_rx = re.compile(r"\.repeatForever\s*\(")
    raw_anim_rx = re.compile(
        r"(?:withAnimation|\.animation)\s*\(\s*\.(?:spring|easeIn|easeOut|easeInOut|linear|bouncy|smooth|snappy)"
    )
    hardcoded_zh_text_rx = re.compile(r'\bText\s*\(\s*"([^"]*[一-鿿][^"]*)"\s*\)')

    for idx, call_code in enumerate(call_lines, 1):
        code = code_lines[idx - 1] if idx - 1 < len(code_lines) else call_code
        snippet = raw_lines[idx - 1].strip() if idx - 1 < len(raw_lines) else code.strip()
        if not call_code.strip() and not code.strip():
            continue

        if is_plugin_kit and ui_import_rx.search(call_code):
            violations.append(Violation("BKD-01", rel_path, idx, snippet, "WeavePluginKit must remain pure Foundation (zero SwiftUI/AppKit imports)."))

        if is_non_ui_kernel and ui_import_rx.search(call_code):
            violations.append(Violation("BKD-02", rel_path, idx, snippet, "WeaveKernel outside StageHosts must remain UI-free (zero SwiftUI/AppKit imports)."))

        if rel_path not in BKD04_NETWORK_ALLOWLIST and network_rx.search(call_code):
            violations.append(Violation("BKD-04", rel_path, idx, snippet, "Unapproved networking API forbidden by ADR-006/ADR-026 (only PluginNetworkBroker.swift allowed)."))

        if private_rx.search(call_code):
            violations.append(Violation("BKD-05", rel_path, idx, snippet, "Private API / dynamic class/symbol probing forbidden."))

        if rel_path not in BKD06_SMAPP_ALLOWLIST and smapp_rx.search(call_code):
            violations.append(Violation("BKD-06", rel_path, idx, snippet, "Unapproved launch-at-login / SMAppService forbidden without ADR (only ShellWindowController.swift allowed per ADR-027)."))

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

        if is_app_or_plugin:
            for m in hardcoded_zh_text_rx.finditer(code):
                if m.group(1) not in L10N03_LANGUAGE_NAMES:
                    violations.append(Violation("L10N-03", rel_path, idx, snippet, "Avoid hardcoded Chinese Text literals; move copy to Localizable.xcstrings."))

    return violations


def check_cross_plugin_coupling(root: pathlib.Path) -> list[Violation]:
    violations: list[Violation] = []
    plugins_root = root / "WeavePivot/Plugins"
    if not plugins_root.exists():
        return violations

    plugin_dirs = [d for d in sorted(plugins_root.iterdir()) if d.is_dir()]
    decl_rx = re.compile(r"^\s*(?:public|internal)?\s*(?:final\s+)?(?:class|struct|enum|actor|protocol)\s+([A-Z][A-Za-z0-9_]+)\b", re.M)
    plugin_types: dict[str, set[str]] = {}
    for d in plugin_dirs:
        types: set[str] = set()
        for p in d.rglob("*.swift"):
            _, _, call_lines = lex_swift_code(p.read_text(encoding="utf-8"))
            for m in decl_rx.finditer("\n".join(call_lines)):
                types.add(m.group(1))
        plugin_types[d.name] = types

    for d in plugin_dirs:
        others = {t: owner for owner, ts in plugin_types.items() if owner != d.name for t in ts}
        for p in sorted(d.rglob("*.swift")):
            rel_from_plugins = f"{d.name}/{p.name}"
            rel_path = p.relative_to(root).as_posix()
            raw_lines, _, call_lines = lex_swift_code(p.read_text(encoding="utf-8"))
            joined = "\n".join(call_lines)
            for sym, owner in sorted(others.items()):
                if re.search(rf"\b{re.escape(sym)}\b", joined):
                    if (rel_from_plugins, owner, sym) not in BKD03_FROZEN_COUPLINGS:
                        line_no = next((i for i, l in enumerate(call_lines, 1) if re.search(rf"\b{re.escape(sym)}\b", l)), 1)
                        snippet = raw_lines[line_no - 1].strip() if line_no - 1 < len(raw_lines) else ""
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


def check_test_source(rel_path: str, source: str) -> list[Violation]:
    violations: list[Violation] = []
    raw_lines, _, call_lines = lex_swift_code(source)

    general_pb_rx = re.compile(r"\bNSPasteboard\.general\b")
    win_close_rx = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)\.close\s*\(\s*\)")

    for idx, call_code in enumerate(call_lines, 1):
        if not call_code.strip():
            continue
        snippet = raw_lines[idx - 1].strip() if idx - 1 < len(raw_lines) else call_code.strip()
        if general_pb_rx.search(call_code):
            violations.append(Violation("TST-01", rel_path, idx, snippet, "Tests must use isolated named NSPasteboard, never NSPasteboard.general."))

        # TST-02: If a raw NSWindow(...) is created in the same function/window and .close() is called without isReleasedWhenClosed = false
        close_match = win_close_rx.search(call_code)
        if close_match:
            var_name = close_match.group(1)
            lookback = "\n".join(call_lines[max(0, idx - 40) : idx])
            if re.search(rf"\b(?:let|var)\s+{re.escape(var_name)}\s*=\s*NSWindow\s*\(", lookback):
                if not re.search(rf"\b{re.escape(var_name)}\.isReleasedWhenClosed\s*=\s*false\b", lookback):
                    violations.append(
                        Violation(
                            "TST-02",
                            rel_path,
                            idx,
                            snippet,
                            f"Calling {var_name}.close() on raw NSWindow without isReleasedWhenClosed = false triggers ARC double-free crash.",
                        )
                    )
    return violations


def check_l10n(root: pathlib.Path) -> list[Violation]:
    violations: list[Violation] = []
    xc_path = root / "WeavePivot/Resources/Localizable.xcstrings"
    if not xc_path.exists():
        violations.append(Violation("L10N-01", "WeavePivot/Resources/Localizable.xcstrings", 1, "", "Missing Localizable.xcstrings."))
        return violations

    data = json.loads(xc_path.read_text(encoding="utf-8"))
    strings = data.get("strings", {})
    for key, entry in sorted(strings.items()):
        locs = entry.get("localizations", {})
        zh = locs.get("zh-Hans", {}).get("stringUnit", {}).get("value", "")
        en = locs.get("en", {}).get("stringUnit", {}).get("value", "")
        if not zh.strip() or not en.strip():
            missing = [lang for lang, val in (("zh-Hans", zh), ("en", en)) if not val.strip()]
            violations.append(
                Violation(
                    "L10N-01",
                    "WeavePivot/Resources/Localizable.xcstrings",
                    1,
                    key,
                    f"Localization key '{key}' is missing non-empty translation for: {', '.join(missing)}.",
                )
            )

    key_rx = re.compile(r'\b(?:controller\.text|host\.text|localize|text)\s*\(\s*"([a-zA-Z0-9_.-]+)"\s*\)')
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
                            f"Localization key '{key}' is not defined in Localizable.xcstrings.",
                        )
                    )
    return violations


def audit_unused_l10n_keys(root: pathlib.Path) -> tuple[int, list[str]]:
    """Non-blocking audit returning (total_keys, unreferenced_static_keys)."""
    xc_path = root / "WeavePivot/Resources/Localizable.xcstrings"
    if not xc_path.exists():
        return 0, []
    data = json.loads(xc_path.read_text(encoding="utf-8"))
    all_keys = sorted(data.get("strings", {}).keys())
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


def check_pbxproj_sync(root: pathlib.Path) -> list[Violation]:
    """PRJ-01: Verify every Swift file on disk is compiled in the expected Xcode target(s) and no dead refs exist."""
    pbx_path = root / "WeavePivot.xcodeproj/project.pbxproj"
    if not pbx_path.exists():
        return []

    pbx = pbx_path.read_text(encoding="utf-8")
    file_refs: dict[str, str] = {}
    for m in re.finditer(r'([A-Za-z0-9_]+)\s*(?:/\*[^*]*\*/\s*)?=\s*\{\s*isa = PBXFileReference;[^}]*path = (?:"([^"]+)"|([^;]+));', pbx, re.S):
        uid, qpath, upath = m.groups()
        path_val = (qpath or upath).strip()
        if path_val.endswith(".swift"):
            file_refs[uid] = pathlib.Path(path_val).name

    build_files: dict[str, str] = {}
    for m in re.finditer(r'([A-Za-z0-9_]+)\s*(?:/\*[^*]*\*/\s*)?=\s*\{\s*isa = PBXBuildFile;\s*fileRef = ([A-Za-z0-9_]+)', pbx, re.S):
        build_files[m.group(1)] = m.group(2)

    phases: dict[str, set[str]] = {}
    for m in re.finditer(r'([A-Za-z0-9_]+)\s*(?:/\*[^*]*\*/\s*)?=\s*\{\s*isa = PBXSourcesBuildPhase;[^}]*files = \(([^)]*)\);', pbx, re.S):
        clean_body = re.sub(r"/\*.*?\*/", "", m.group(2), flags=re.S)
        uids = re.findall(r"\b([A-Za-z0-9_]{8,})\b", clean_body)
        phases[m.group(1)] = {file_refs[build_files[u]] for u in uids if u in build_files and build_files[u] in file_refs}

    target_sources: dict[str, set[str]] = {}
    for m in re.finditer(r'isa = PBXNativeTarget;[^}]*buildPhases = \(([^)]*)\);[^}]*name = (?:"([^"]+)"|([^;]+));', pbx, re.S):
        bphases, qname, uname = m.groups()
        tname = (qname or uname).strip()
        clean_bphases = re.sub(r"/\*.*?\*/", "", bphases, flags=re.S)
        for puid in re.findall(r"\b([A-Za-z0-9_]{8,})\b", clean_bphases):
            if puid in phases:
                target_sources[tname] = phases[puid]

    violations: list[Violation] = []
    rel_pbx = "WeavePivot.xcodeproj/project.pbxproj"

    prod_all = {p.name: p.relative_to(root).as_posix() for p in (root / "WeavePivot").rglob("*.swift")}
    worker_all = {p.name: p.relative_to(root).as_posix() for p in (root / "WeavePivot/WeaveJSCWorker").rglob("*.swift")}
    app_expected = set(prod_all.keys()) - set(worker_all.keys())
    worker_expected = set(worker_all.keys())
    test_all = {p.name: p.relative_to(root).as_posix() for p in (root / "Tests").rglob("*.swift")}
    tests_expected = (app_expected - EXPECTED_APP_ONLY_FILES) | set(test_all.keys())

    checks = [
        ("WeavePivot", app_expected, {**prod_all}),
        ("WeaveJSCWorker", worker_expected, {**worker_all}),
        ("WeavePivotTests", tests_expected, {**prod_all, **test_all}),
    ]
    for tname, expected_names, path_lookup in checks:
        compiled = target_sources.get(tname)
        if compiled is None:
            violations.append(Violation("PRJ-01", rel_pbx, 1, tname, f"Missing PBXSourcesBuildPhase for target '{tname}' in project.pbxproj."))
            continue
        for missing_name in sorted(expected_names - compiled):
            violations.append(
                Violation(
                    "PRJ-01",
                    path_lookup.get(missing_name, rel_pbx),
                    1,
                    missing_name,
                    f"Swift file '{missing_name}' exists on disk but is missing from Xcode target '{tname}' Sources phase.",
                )
            )
        for stale_name in sorted(compiled - expected_names):
            violations.append(
                Violation(
                    "PRJ-01",
                    rel_pbx,
                    1,
                    stale_name,
                    f"Target '{tname}' references '{stale_name}' in PBXSourcesBuildPhase, which is missing or misplaced on disk.",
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

    # SEC-01: Scan production code, tests, scripts, and CI workflows for real user paths or secrets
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
    for sub in ("WeavePivot", "Tests", "scripts", ".github"):
        base = root / sub
        if base.exists():
            for p in sorted(base.rglob("*")):
                if p.is_file() and p.suffix in {".swift", ".py", ".sh", ".yml", ".yaml", ".json", ".plist", ".entitlements"}:
                    scan_targets.append(p)

    for p in scan_targets:
        rel = p.relative_to(root).as_posix()
        is_test_file = rel.startswith("Tests/")
        try:
            text = p.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue

        if is_test_file:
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
        violations.extend(check_backend_and_motion_source(rel, p.read_text(encoding="utf-8")))

    violations.extend(check_cross_plugin_coupling(root))

    test_files = 0
    for p in sorted((root / "Tests").rglob("*.swift")):
        test_files += 1
        rel = p.relative_to(root).as_posix()
        violations.extend(check_test_source(rel, p.read_text(encoding="utf-8")))

    violations.extend(check_l10n(root))
    violations.extend(check_jade_icon_catalog(root))
    violations.extend(check_pbxproj_sync(root))
    violations.extend(check_bundled_fonts_and_privacy(root))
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
        (tmp_root / "WeavePivot/Resources").mkdir(parents=True)
        (tmp_root / "WeavePivot/App").mkdir(parents=True)
        (tmp_root / "WeavePivot.xcodeproj").mkdir(parents=True)
        (tmp_root / "WeavePivot/Plugins/PluginA/AlphaStore.swift").write_text(
            "final class AlphaStore {}\n", encoding="utf-8"
        )
        (tmp_root / "WeavePivot/Plugins/PluginB/BetaView.swift").write_text(
            "let ref: AlphaStore? = nil\n", encoding="utf-8"
        )
        (tmp_root / "WeavePivot/Resources/BadFont.ttf").write_bytes(b"font")
        pem_header = "-----BEGIN " + "PRIVATE KEY-----"
        leaked_user_path = "/Users/" + "realperson/Desktop/a.png"
        (tmp_root / "WeavePivot/App/SampleView.swift").write_text(
            f'let s = text("demo.missingKey")\nlet leak = "{leaked_user_path}"\n// {pem_header}\n',
            encoding="utf-8",
        )
        (tmp_root / "WeavePivot.xcodeproj/project.pbxproj").write_text(
            "/* minimal pbxproj missing targets */\n",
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
                                "zh-Hans": {"stringUnit": {"value": "示例"}},
                            }
                        }
                    },
                }
            ),
            encoding="utf-8",
        )
        fixture_hits = (
            check_cross_plugin_coupling(tmp_root)
            + check_l10n(tmp_root)
            + check_pbxproj_sync(tmp_root)
            + check_bundled_fonts_and_privacy(tmp_root)
        )
        fixture_rules = {v.rule for v in fixture_hits}
        missing_fixture = sorted({"BKD-03", "L10N-01", "L10N-02", "PRJ-01", "PRJ-02", "SEC-01"} - fixture_rules)
        if missing_fixture:
            print(f"SELF-TEST FAILED: temp fixture missed rules {missing_fixture}: {fixture_hits}", file=sys.stderr)
            return 1

    # Verify block comments and string literals do not false-positive in backend/motion checks
    clean_backend = check_backend_and_motion_source(
        "WeavePivot/WeaveKernel/Storage/Clean.swift",
        '/* import SwiftUI\n URLSession.shared */\nlet doc = "print(\\"ok\\") URLSession.shared"\n',
    )
    if clean_backend:
        print(f"SELF-TEST FAILED: false positive on block comments / string literals: {clean_backend}", file=sys.stderr)
        return 1

    hits: list[Violation] = []
    hits.extend(check_backend_and_motion_source("WeavePivot/WeavePluginKit/Bad.swift", "import SwiftUI\n"))
    hits.extend(check_backend_and_motion_source("WeavePivot/WeaveKernel/Storage/Bad.swift", "import AppKit\n"))
    hits.extend(
        check_backend_and_motion_source(
            "WeavePivot/App/BadView.swift",
            """
            let _ = URLSession.shared
            let _ = dlopen(nil, 0)
            let _ = SMAppService.mainApp
            print("leak")
            Canvas(rendersAsynchronously: true) { _, _ in }
            TimelineView(.animation) { _ in EmptyView() }
            let _ = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in }
            let _ = Animation.linear.repeatForever()
            withAnimation(.spring(duration: 0.2)) { flag.toggle() }
            Text("硬编码中文")
            """,
        )
    )
    hits.extend(
        check_test_source(
            "Tests/Unit/BadTests.swift",
            """
            func testBad() {
                let pb = NSPasteboard.general
                let w = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
                w.close()
            }
            """,
        )
    )

    rules_hit = {v.rule for v in hits}
    expected = {
        "BKD-01", "BKD-02", "BKD-04", "BKD-05", "BKD-06", "BKD-07",
        "MOT-01", "MOT-02", "MOT-03", "MOT-04", "MOT-05",
        "TST-01", "TST-02",
        "L10N-03",
    }
    missing = sorted(expected - rules_hit)
    if missing:
        print(f"SELF-TEST FAILED: missed rules {missing}", file=sys.stderr)
        return 1
    print(
        f"SELF-TEST PASSED: all 15 UI + {len(expected)} inline backend/motion/test/l10n rules + "
        f"BKD-03/L10N-01/L10N-02/PRJ-01/PRJ-02/SEC-01 verified (35 active rules)."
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
        f"project.pbxproj & Localizable.xcstrings; 35 rules active: 32 core + PRJ-01/02 + SEC-01)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
