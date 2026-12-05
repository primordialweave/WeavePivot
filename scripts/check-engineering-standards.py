#!/usr/bin/env python3
"""
WeavePivot Unified Engineering Standards Static Guard (32 Rules).

Enforces:
  - JUI-01..15  (docs/design/JADE_UI_STANDARD.md via check-jade-ui-standard.py)
  - BKD-01..07  (docs/engineering/SWIFT_BACKEND_STANDARD.md)
  - MOT-01..05  (docs/design/MOTION_STANDARD.md)
  - TST-01..02  (docs/engineering/TESTING_AND_L10N_STANDARD.md)
  - L10N-01..03 (docs/engineering/TESTING_AND_L10N_STANDARD.md)

Usage:
  python3 scripts/check-engineering-standards.py              # Full 32-rule scan
  python3 scripts/check-engineering-standards.py --self-test  # Negative detection self-test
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


def strip_line_comment(line: str) -> str:
    in_str = False
    escaped = False
    for idx in range(len(line)):
        ch = line[idx]
        if escaped:
            escaped = False
            continue
        if ch == "\\" and in_str:
            escaped = True
            continue
        if ch == '"':
            in_str = not in_str
            continue
        if not in_str and ch == "/" and idx + 1 < len(line) and line[idx + 1] == "/":
            return line[:idx]
    return line


def load_ui_checker():
    ui_script = ROOT / "scripts/check-jade-ui-standard.py"
    spec = importlib.util.spec_from_file_location("check_jade_ui_standard", ui_script)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def check_backend_and_motion_source(rel_path: str, source: str) -> list[Violation]:
    violations: list[Violation] = []
    code_lines = [strip_line_comment(l) for l in source.splitlines()]

    is_plugin_kit = rel_path.startswith("WeavePivot/WeavePluginKit/")
    is_non_ui_kernel = rel_path.startswith("WeavePivot/WeaveKernel/") and "/StageHosts/" not in rel_path
    is_business_layer = (
        rel_path.startswith("WeavePivot/App/")
        or rel_path.startswith("WeavePivot/Plugins/")
        or rel_path.startswith("WeavePivot/WeaveKernel/")
    )
    is_app_or_plugin = rel_path.startswith("WeavePivot/App/") or rel_path.startswith("WeavePivot/Plugins/")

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
    hardcoded_zh_text_rx = re.compile(r'\bText\s*\(\s*"([^"]*[\u4e00-\u9fff][^"]*)"\s*\)')

    for idx, code in enumerate(code_lines, 1):
        stripped = code.strip()
        if not stripped:
            continue

        if is_plugin_kit and ui_import_rx.search(code):
            violations.append(Violation("BKD-01", rel_path, idx, stripped, "WeavePluginKit must remain pure Foundation (zero SwiftUI/AppKit imports)."))

        if is_non_ui_kernel and ui_import_rx.search(code):
            violations.append(Violation("BKD-02", rel_path, idx, stripped, "WeaveKernel outside StageHosts must remain UI-free (zero SwiftUI/AppKit imports)."))

        if rel_path not in BKD04_NETWORK_ALLOWLIST and network_rx.search(code):
            violations.append(Violation("BKD-04", rel_path, idx, stripped, "Unapproved networking API forbidden by ADR-006/ADR-026 (only PluginNetworkBroker.swift allowed)."))

        if private_rx.search(code):
            violations.append(Violation("BKD-05", rel_path, idx, stripped, "Private API / dynamic class/symbol probing forbidden."))

        if rel_path not in BKD06_SMAPP_ALLOWLIST and smapp_rx.search(code):
            violations.append(Violation("BKD-06", rel_path, idx, stripped, "Unapproved launch-at-login / SMAppService forbidden without ADR (only ShellWindowController.swift allowed per ADR-027)."))

        if rel_path not in BKD07_PRINT_ALLOWLIST and raw_print_rx.search(code):
            violations.append(Violation("BKD-07", rel_path, idx, stripped, "Use os.Logger + LogRedactor.redact(...) instead of print/debugPrint/NSLog."))

        if async_canvas_rx.search(code):
            violations.append(Violation("MOT-01", rel_path, idx, stripped, "Canvas(rendersAsynchronously: true) causes SwiftUI DisplayList heap corruption."))

        if timeline_rx.search(code):
            violations.append(Violation("MOT-02", rel_path, idx, stripped, "TimelineView forbidden in production UI (zero idle polling budget)."))

        if timer_rx.search(code):
            violations.append(Violation("MOT-03", rel_path, idx, stripped, "Use cancellable Swift Task with generation tokens or GPU CAAnimation instead of Timer.scheduledTimer/publish."))

        if is_business_layer and repeat_forever_rx.search(code):
            violations.append(Violation("MOT-04", rel_path, idx, stripped, ".repeatForever is forbidden in business layers; use JadeSpinner / JadeSkeleton or GPU CAAnimation."))

        if is_app_or_plugin and raw_anim_rx.search(code):
            context_window = "\n".join(code_lines[max(0, idx - 5) : idx])
            if "reduceMotion" not in context_window and "JadeMotion.resolve" not in code:
                violations.append(Violation("MOT-05", rel_path, idx, stripped, "Wrap animations in JadeMotion.resolve(..., reduceMotion:) or explicit reduceMotion guard."))

        if is_app_or_plugin:
            for m in hardcoded_zh_text_rx.finditer(code):
                if m.group(1) not in L10N03_LANGUAGE_NAMES:
                    violations.append(Violation("L10N-03", rel_path, idx, stripped, "Avoid hardcoded Chinese Text literals; move copy to Localizable.xcstrings."))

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
            for m in decl_rx.finditer(p.read_text(encoding="utf-8")):
                types.add(m.group(1))
        plugin_types[d.name] = types

    for d in plugin_dirs:
        others = {t: owner for owner, ts in plugin_types.items() if owner != d.name for t in ts}
        for p in sorted(d.rglob("*.swift")):
            rel_from_plugins = f"{d.name}/{p.name}"
            rel_path = p.relative_to(root).as_posix()
            code_lines = [strip_line_comment(l) for l in p.read_text(encoding="utf-8").splitlines()]
            joined = "\n".join(code_lines)
            for sym, owner in sorted(others.items()):
                if re.search(rf"\b{re.escape(sym)}\b", joined):
                    if (rel_from_plugins, owner, sym) not in BKD03_FROZEN_COUPLINGS:
                        line_no = next((i for i, l in enumerate(code_lines, 1) if re.search(rf"\b{re.escape(sym)}\b", l)), 1)
                        violations.append(
                            Violation(
                                "BKD-03",
                                rel_path,
                                line_no,
                                code_lines[line_no - 1].strip(),
                                f"New cross-plugin reference {d.name} -> {owner}.{sym} forbidden (communicate via WeaveKernel / App root).",
                            )
                        )
    return violations


def check_test_source(rel_path: str, source: str) -> list[Violation]:
    violations: list[Violation] = []
    code_lines = [strip_line_comment(l) for l in source.splitlines()]

    general_pb_rx = re.compile(r"\bNSPasteboard\.general\b")
    win_close_rx = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)\.close\s*\(\s*\)")

    for idx, code in enumerate(code_lines, 1):
        stripped = code.strip()
        if not stripped:
            continue
        if general_pb_rx.search(code):
            violations.append(Violation("TST-01", rel_path, idx, stripped, "Tests must use isolated named NSPasteboard, never NSPasteboard.general."))

        # TST-02: If a raw NSWindow(...) is created in the same function/window and .close() is called without isReleasedWhenClosed = false
        close_match = win_close_rx.search(code)
        if close_match:
            var_name = close_match.group(1)
            lookback = "\n".join(code_lines[max(0, idx - 40) : idx])
            if re.search(rf"\b(?:let|var)\s+{re.escape(var_name)}\s*=\s*NSWindow\s*\(", lookback):
                if f"{var_name}.isReleasedWhenClosed = false" not in lookback:
                    violations.append(
                        Violation(
                            "TST-02",
                            rel_path,
                            idx,
                            stripped,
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
        for idx, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            code = strip_line_comment(line)
            for m in key_rx.finditer(code):
                key = m.group(1)
                if key not in strings:
                    violations.append(
                        Violation(
                            "L10N-02",
                            rel,
                            idx,
                            code.strip(),
                            f"Localization key '{key}' is not defined in Localizable.xcstrings.",
                        )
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
    ui_mod = load_ui_checker()
    ui_files, ui_violations = ui_mod.run_repo_scan(root)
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
    return prod_files + test_files, violations


def run_self_test() -> int:
    ui_mod = load_ui_checker()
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
        (tmp_root / "WeavePivot/Plugins/PluginA/AlphaStore.swift").write_text(
            "final class AlphaStore {}\n", encoding="utf-8"
        )
        (tmp_root / "WeavePivot/Plugins/PluginB/BetaView.swift").write_text(
            "let ref: AlphaStore? = nil\n", encoding="utf-8"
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
        (tmp_root / "WeavePivot/App/SampleView.swift").write_text(
            'let s = text("demo.missingKey")\n', encoding="utf-8"
        )
        fixture_hits = check_cross_plugin_coupling(tmp_root) + check_l10n(tmp_root)
        fixture_rules = {v.rule for v in fixture_hits}
        missing_fixture = sorted({"BKD-03", "L10N-01", "L10N-02"} - fixture_rules)
        if missing_fixture:
            print(f"SELF-TEST FAILED: temp fixture missed rules {missing_fixture}: {fixture_hits}", file=sys.stderr)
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
    print(f"SELF-TEST PASSED: all 15 UI + {len(expected)} inline backend/motion/test/l10n rules + BKD-03/L10N-01/L10N-02 verified.")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Run all WeavePivot engineering standard checks.")
    parser.add_argument("--self-test", action="store_true", help="Verify negative rule detection.")
    args = parser.parse_args()

    if args.self_test:
        return run_self_test()

    total_files, violations = run_all_checks(ROOT)
    if violations:
        print(f"Engineering Standards check FAILED ({len(violations)} violations across {total_files} Swift files):", file=sys.stderr)
        for v in violations:
            print(f"  [{v.rule}] {v.path}:{v.line} — {v.hint}\n      > {v.snippet}", file=sys.stderr)
        return 1

    print(f"Engineering Standards check PASSED (0 violations across {total_files} Swift files + Localizable.xcstrings; 32 rules active).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
