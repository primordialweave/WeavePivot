"""Long-term scale & repository size governance audit (stdlib-only).

Audits:
1. Production Swift source line counts (WeavePivot/**/*.swift)
2. Test Swift source line counts (Tests/**/*.swift)
3. Xcode String Catalog table balance (WeavePivot/Resources/*.xcstrings)
4. Asset Catalog source footprint & opaque backdrop HEIC hygiene (Assets.xcassets)
5. PoC build cache bloat (poc/*/.build, poc/*/output) & testing report footprint
"""

from __future__ import annotations

from dataclasses import asdict, dataclass
import json
from pathlib import Path
from typing import Any

from . import ROOT

PROD_MAX_LINES = 1500
ALLOWLISTED_PROD_MAX_LINES = 2200
TEST_MAX_LINES = 2000
XCSTRINGS_MAX_LINES = 12000
ASSETS_MAX_BYTES = 5 * 1024 * 1024  # 5 MiB
BG_PNG_MAX_BYTES = 250 * 1024  # 250 KiB (opaque backdrops should be HEIC)
POC_CACHE_WARN_BYTES = 50 * 1024 * 1024  # 50 MiB
REPORTS_WARN_BYTES = 25 * 1024 * 1024  # 25 MiB

# Architecture-allowlisted production files that intentionally consolidate a single boundary:
# - BKD-04: sole networking broker allowlist
# - BKD-08: frozen App/ composition-root smoke harness
# - JUI-15: jade-icons skill-managed vector path registries & engine
ALLOWLISTED_PROD_FILES: frozenset[str] = frozenset(
    {
        "WeavePivot/WeaveKernel/Network/PluginNetworkBroker.swift",
        "WeavePivot/App/ShellSmokeHarness.swift",
        "WeavePivot/DesignSystem/Jade/JadeIconPathsTools.swift",
        "WeavePivot/DesignSystem/Jade/JadeIconPathsCore.swift",
        "WeavePivot/DesignSystem/Jade/JadeIconPathsActions.swift",
        "WeavePivot/DesignSystem/Jade/JadeIconEngine.swift",
        "WeavePivot/DesignSystem/Jade/JadeIconSystem.swift",
        "WeavePivot/DesignSystem/Jade/JadeIconPathsContent.swift",
    }
)


@dataclass(frozen=True)
class AuditFinding:
    category: str
    severity: str  # "error" | "warn"
    path: str
    message: str


def _dir_size_bytes(path: Path) -> int:
    if not path.exists():
        return 0
    if path.is_file():
        return path.stat().st_size
    total = 0
    for child in path.rglob("*"):
        if child.is_file() and not child.is_symlink():
            total += child.stat().st_size
    return total


def _count_lines(path: Path) -> int:
    with path.open("rb") as fh:
        return sum(1 for _ in fh)


def _format_bytes(num_bytes: int) -> str:
    value = float(num_bytes)
    for unit in ("B", "KiB", "MiB", "GiB"):
        if value < 1024.0 or unit == "GiB":
            return f"{value:.2f} {unit}" if unit != "B" else f"{int(value)} B"
        value /= 1024.0
    return f"{num_bytes} B"


def run_size_audit(
    root: Path = ROOT,
    *,
    prod_max_lines: int = PROD_MAX_LINES,
    allowlisted_prod_max_lines: int = ALLOWLISTED_PROD_MAX_LINES,
    test_max_lines: int = TEST_MAX_LINES,
    xcstrings_max_lines: int = XCSTRINGS_MAX_LINES,
    assets_max_bytes: int = ASSETS_MAX_BYTES,
) -> dict[str, Any]:
    findings: list[AuditFinding] = []

    # 1. Production Swift files
    prod_stats: list[tuple[int, str]] = []
    prod_dir = root / "WeavePivot"
    if prod_dir.is_dir():
        for swift_file in sorted(prod_dir.rglob("*.swift")):
            rel = swift_file.relative_to(root).as_posix()
            lines = _count_lines(swift_file)
            prod_stats.append((lines, rel))
            limit = allowlisted_prod_max_lines if rel in ALLOWLISTED_PROD_FILES else prod_max_lines
            if lines > limit:
                findings.append(
                    AuditFinding(
                        category="swift-prod",
                        severity="error",
                        path=rel,
                        message=f"{lines} lines exceeds limit ({limit}); split along domain boundaries.",
                    )
                )
    prod_stats.sort(reverse=True)

    # 2. Test Swift files
    test_stats: list[tuple[int, str]] = []
    tests_dir = root / "Tests"
    if tests_dir.is_dir():
        for swift_file in sorted(tests_dir.rglob("*.swift")):
            rel = swift_file.relative_to(root).as_posix()
            lines = _count_lines(swift_file)
            test_stats.append((lines, rel))
            if lines > test_max_lines:
                findings.append(
                    AuditFinding(
                        category="swift-test",
                        severity="error",
                        path=rel,
                        message=f"{lines} lines exceeds limit ({test_max_lines}); split via XCTestCase extension files.",
                    )
                )
    test_stats.sort(reverse=True)

    # 3. String Catalogs (*.xcstrings)
    catalog_stats: list[dict[str, Any]] = []
    resources_dir = root / "WeavePivot/Resources"
    total_l10n_keys = 0
    if resources_dir.is_dir():
        for cat in sorted(resources_dir.glob("*.xcstrings")):
            rel = cat.relative_to(root).as_posix()
            lines = _count_lines(cat)
            size_b = cat.stat().st_size
            key_count = 0
            try:
                data = json.loads(cat.read_text(encoding="utf-8"))
                key_count = len(data.get("strings", {}))
            except Exception:
                key_count = -1
            if key_count >= 0:
                total_l10n_keys += key_count
            catalog_stats.append(
                {
                    "path": rel,
                    "lines": lines,
                    "keys": key_count,
                    "sizeBytes": size_b,
                }
            )
            if lines > xcstrings_max_lines:
                findings.append(
                    AuditFinding(
                        category="xcstrings",
                        severity="error",
                        path=rel,
                        message=f"{lines} lines exceeds limit ({xcstrings_max_lines}); rebalance domain String Catalogs.",
                    )
                )

    # 4. Asset Catalog footprint & HEIC backdrop hygiene
    assets_dir = root / "WeavePivot/Resources/Assets.xcassets"
    assets_bytes = _dir_size_bytes(assets_dir)
    if assets_dir.is_dir():
        if assets_bytes > assets_max_bytes:
            findings.append(
                AuditFinding(
                    category="assets",
                    severity="error",
                    path="WeavePivot/Resources/Assets.xcassets",
                    message=(
                        f"{_format_bytes(assets_bytes)} exceeds budget "
                        f"({_format_bytes(assets_max_bytes)})."
                    ),
                )
            )
        for bg_png in sorted(assets_dir.glob("bg-*.imageset/*.png")):
            size_b = bg_png.stat().st_size
            if size_b > BG_PNG_MAX_BYTES:
                rel = bg_png.relative_to(root).as_posix()
                findings.append(
                    AuditFinding(
                        category="assets",
                        severity="error",
                        path=rel,
                        message=(
                            f"Large backdrop PNG ({_format_bytes(size_b)}); "
                            "encode opaque backdrops as HEIC (q=90) via sips."
                        ),
                    )
                )

    # 5. PoC build cache & testing reports footprint (advisory warnings, never block strict CI)
    poc_dir = root / "poc"
    poc_cache_bytes = 0
    if poc_dir.is_dir():
        for child in sorted(poc_dir.iterdir()):
            if not child.is_dir():
                continue
            for cache_name in (".build", "output"):
                poc_cache_bytes += _dir_size_bytes(child / cache_name)
        if poc_cache_bytes > POC_CACHE_WARN_BYTES:
            findings.append(
                AuditFinding(
                    category="poc-cache",
                    severity="warn",
                    path="poc",
                    message=(
                        f"{_format_bytes(poc_cache_bytes)} of untracked PoC .build/output artifacts; "
                        "run `python3 scripts/wp.py clean --poc-only` to reclaim."
                    ),
                )
            )

    reports_dir = root / "docs/testing/reports"
    reports_bytes = _dir_size_bytes(reports_dir)
    if reports_bytes > REPORTS_WARN_BYTES:
        findings.append(
            AuditFinding(
                category="reports",
                severity="warn",
                path="docs/testing/reports",
                message=(
                    f"{_format_bytes(reports_bytes)} exceeds advisory budget "
                    f"({_format_bytes(REPORTS_WARN_BYTES)}); prune or compress historical report images."
                ),
            )
        )

    errors = [f for f in findings if f.severity == "error"]
    warnings = [f for f in findings if f.severity == "warn"]

    return {
        "passed": len(errors) == 0,
        "summary": {
            "prodSwiftFiles": len(prod_stats),
            "prodMaxLines": prod_stats[0][0] if prod_stats else 0,
            "prodLargestFile": prod_stats[0][1] if prod_stats else None,
            "testSwiftFiles": len(test_stats),
            "testMaxLines": test_stats[0][0] if test_stats else 0,
            "testLargestFile": test_stats[0][1] if test_stats else None,
            "stringCatalogCount": len(catalog_stats),
            "totalL10nKeys": total_l10n_keys,
            "assetsCatalogBytes": assets_bytes,
            "pocReclaimableBytes": poc_cache_bytes,
            "testingReportsBytes": reports_bytes,
            "errorCount": len(errors),
            "warningCount": len(warnings),
        },
        "catalogs": catalog_stats,
        "topProdFiles": [{"lines": n, "path": p} for n, p in prod_stats[:10]],
        "topTestFiles": [{"lines": n, "path": p} for n, p in test_stats[:5]],
        "findings": [asdict(f) for f in findings],
    }


def format_size_audit_report(report: dict[str, Any]) -> str:
    s = report["summary"]
    lines = [
        "WeavePivot Scale & Size Governance Audit",
        f"  Production Swift : {s['prodSwiftFiles']} files (max {s['prodMaxLines']} lines: {s['prodLargestFile']})",
        f"  Test Swift       : {s['testSwiftFiles']} files (max {s['testMaxLines']} lines: {s['testLargestFile']})",
        f"  String Catalogs  : {s['stringCatalogCount']} tables ({s['totalL10nKeys']} total keys)",
    ]
    for cat in report["catalogs"]:
        lines.append(
            f"    - {cat['path']}: {cat['keys']} keys, {cat['lines']} lines ({_format_bytes(cat['sizeBytes'])})"
        )
    lines.extend(
        [
            f"  Assets.xcassets  : {_format_bytes(s['assetsCatalogBytes'])} (budget <= {_format_bytes(ASSETS_MAX_BYTES)})",
            f"  PoC .build/output: {_format_bytes(s['pocReclaimableBytes'])} reclaimable",
            f"  Testing reports  : {_format_bytes(s['testingReportsBytes'])}",
        ]
    )
    findings = report["findings"]
    if findings:
        lines.append("  Findings:")
        for item in findings:
            tag = "ERROR" if item["severity"] == "error" else "WARN "
            lines.append(f"    [{tag}] ({item['category']}) {item['path']}: {item['message']}")
    status = "PASSED" if report["passed"] else "FAILED"
    lines.append(
        f"Size audit {status} ({s['errorCount']} error(s), {s['warningCount']} advisory warning(s))."
    )
    return "\n".join(lines)
