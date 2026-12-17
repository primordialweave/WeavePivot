#!/usr/bin/env python3
"""Deterministic verification runner for WeavePivot's Liquid-Glass Jade Dynamic Icon System.

1. Fail-fast static gate: Jade catalog SSOT + l10n sync + full engineering standards gate.
2. Native XCTest suite: geometry/centering/8-keyframe headroom, catalog-wide 64x64 @2x CGContext
   pixel optical & structural audit, monotonic cyclic / retreat / pulse / active luminescence,
   knockout / combinator / geometry helpers, Dark/Light/flat contrast, real-time motion math,
   plugin & legacy zero-fallback bridge, file-extension mapping, and optional @2x PNG proof sheets.
3. Targeted review mode (--only <csv> | --changed [--with <csv>]): fast-renders a focused
   multi-size + dark/active + keylines + 5-frame motion board
   (prod-icon-targeted-review.png, or paginated prod-icon-targeted-review-p*.png when > 36 icons).
"""

from __future__ import annotations

from pathlib import Path
import argparse
import hashlib
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[3]

ICON_PATH_FILES = (
    "WeavePivot/DesignSystem/Jade/JadeIconPathsCore.swift",
    "WeavePivot/DesignSystem/Jade/JadeIconPathsActions.swift",
    "WeavePivot/DesignSystem/Jade/JadeIconPathsContent.swift",
    "WeavePivot/DesignSystem/Jade/JadeIconPathsTools.swift",
)

TARGETED_TESTS = (
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconCatalogPixelOpticalAndStructuralAudit",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconMotionGrammarAndHeadlessMotionMetricsAcrossAllIcons",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconTargetedReviewBoard",
)

FULL_TESTS = (
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconSystemCoversAllCatalogIconsWithCenteredGeometryKeyframesAndAtlas",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconCyclicWrapPulseAndActiveSubsurfaceLuminance",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconKnockoutLayerCombinatorsAndGeometryHelpers",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconCatalogPixelOpticalAndStructuralAudit",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconTargetedReviewBoard",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconMotionMathRealTimeUneaseAndZeroTerminalSlope",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconMotionGrammarAndHeadlessMotionMetricsAcrossAllIcons",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconInspectorFilterSnippetAndRenderingProofs",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconDarkModeAndFlatContrastAcrossAllMaterials",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconLocalizationAndPluginDescriptorsHaveZeroSilentFallbacks",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testLegacySystemAndFeatureIconsBridgeCleanlyToJadeIcons",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testFileExtensionJadeIconResolutionCoversCommonFormats",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testAllFeatureIconMappingsHaveUniqueDedicatedIcons",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testTextTransformKindIconsResolveToUniqueValidJadeIcons",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testIslandShellContextMenuEntriesUseNativeSelectionAndUniqueSemanticIcons",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testFlowOperatorCatalogHasZeroDuplicateIconsWithinEveryCategory",
    "-only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeMaterialSpectrumAndAccentPersistenceRoundTrip",
)

FULL_PROOFS = (
    "prod-icon-system-atlas.png",
    "prod-icon-system-atlas-dark.png",
    "prod-icon-motion-frames.png",
    "prod-icon-inspector-proof.png",
)

SWIFT_WARNING_RE = re.compile(r"\.swift:[0-9]+:[0-9]+: warning:")
OUTPUT_FILTER_RE = re.compile(r"Test Case|Executed|TEST SUCCEEDED|TEST FAILED|error:")


def dedupe_csv(raw: str) -> list[str]:
    seen: set[str] = set()
    out: list[str] = []
    for token in raw.split(","):
        cleaned = token.strip()
        if cleaned and cleaned not in seen:
            seen.add(cleaned)
            out.append(cleaned)
    return out


def expected_targeted_proofs(icon_count: int) -> list[str]:
    if icon_count <= 36:
        return ["prod-icon-targeted-review.png"]
    page_count = math.ceil(icon_count / 36)
    return [f"prod-icon-targeted-review-p{p}.png" for p in range(1, page_count + 1)]


def detect_changed_icons(repo_root: Path = REPO_ROOT) -> list[str]:
    case_re = re.compile(r"^\s*case\s+((?:\.[A-Za-z0-9_]+\s*,\s*)*\.[A-Za-z0-9_]+)\s*:")
    default_re = re.compile(r"^\s*default\s*:")
    hunk_re = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@")

    has_head = (
        subprocess.run(
            ["git", "-C", str(repo_root), "rev-parse", "--verify", "HEAD"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        ).returncode
        == 0
    )

    changed: list[str] = []
    seen: set[str] = set()
    for rel_path in ICON_PATH_FILES:
        cmd = (
            ["git", "-C", str(repo_root), "diff", "HEAD", "--unified=0", "--", rel_path]
            if has_head
            else ["git", "-C", str(repo_root), "diff", "--cached", "--unified=0", "--", rel_path]
        )
        diff = subprocess.run(cmd, capture_output=True, text=True, check=False).stdout
        lines_changed: list[tuple[int, int]] = []
        for line in diff.splitlines():
            m = hunk_re.match(line)
            if m:
                start = int(m.group(1))
                count = int(m.group(2)) if m.group(2) is not None else 1
                lines_changed.append((start, max(start, start + count - 1)))
        if not lines_changed:
            continue
        try:
            src_lines = (repo_root / rel_path).read_text(encoding="utf-8").splitlines()
        except OSError:
            continue
        case_starts: list[tuple[int, list[str] | None]] = []
        for idx, src_line in enumerate(src_lines, start=1):
            cm = case_re.match(src_line)
            if cm:
                names = re.findall(r"\.([A-Za-z0-9_]+)", cm.group(1))
                case_starts.append((idx, names))
            elif default_re.match(src_line):
                case_starts.append((idx, None))
        for h_start, h_end in lines_changed:
            for line_no in range(h_start, h_end + 1):
                owners: list[str] | None = None
                for c_line, c_names in case_starts:
                    if c_line <= line_no:
                        owners = c_names
                    else:
                        break
                for owner in owners or ():
                    if owner not in seen:
                        seen.add(owner)
                        changed.append(owner)
    return changed


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--proof-dir", type=Path, help="Output directory for @2x PNG proof sheets.")
    parser.add_argument("--only", default="", help="Comma-separated list of JadeIconName rawValues to review.")
    parser.add_argument("--with", dest="with_icons", default="", help="Comma-separated neighbor icons to include.")
    parser.add_argument("--changed", action="store_true", help="Auto-detect modified JadeIconPaths*.swift cases.")
    parser.add_argument("--clean", action="store_true", help="Remove cached DerivedData before testing.")
    parser.add_argument("--keep-derived-data", action="store_true", default=True, help="Keep DerivedData cache (default).")
    parser.add_argument("--discard-derived-data", action="store_true", help="Delete DerivedData cache after run.")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    keep_dd = not args.discard_derived_data

    if args.with_icons and not (args.changed or args.only):
        print("Error: --with must be combined with --only or --changed", file=sys.stderr)
        return 2

    target_tokens: list[str] = []
    if args.changed:
        changed_icons = detect_changed_icons(REPO_ROOT)
        if not changed_icons:
            print("==> --changed found no modified JadeIconPaths*.swift icon cases in working tree or index.")
            if not args.only and not args.with_icons:
                print("==> Nothing targeted; pass --only <csv> or run without --changed for full verification.")
                return 0
        else:
            target_tokens.extend(changed_icons)

    if args.only:
        target_tokens.extend(dedupe_csv(args.only))
    if args.with_icons:
        target_tokens.extend(dedupe_csv(args.with_icons))

    target_list = dedupe_csv(",".join(target_tokens)) if target_tokens else []
    if (args.only or args.with_icons) and not target_list:
        print(
            "Error: targeted icon list is empty after normalization; pass at least one JadeIconName rawValue",
            file=sys.stderr,
        )
        return 2

    target_icons = ",".join(target_list)

    tmp_base = Path(os.environ.get("TMPDIR", tempfile.gettempdir())).resolve()
    repo_hash = hashlib.sha256(str(REPO_ROOT).encode("utf-8")).hexdigest()[:12]
    dd_dir = tmp_base / f"weavepivot-jade-icons-dd-{repo_hash}"

    proof_dir: Path | None = None
    if args.proof_dir is not None:
        args.proof_dir.mkdir(parents=True, exist_ok=True)
        proof_dir = args.proof_dir.resolve()

    try:
        if args.clean and dd_dir.exists():
            print(f"==> Cleaning cached DerivedData at {dd_dir}...", flush=True)
            shutil.rmtree(dd_dir)

        print("==> [1/3] Checking Jade Icon SSOT, Localization & Catalog Sync...", flush=True)
        subprocess.run(
            [sys.executable, str(SCRIPT_DIR / "sync_jade_catalog.py"), "--check"],
            cwd=REPO_ROOT,
            check=True,
        )

        print("==> [2/3] Checking Engineering Standards Gate...", flush=True)
        subprocess.run(
            [sys.executable, str(REPO_ROOT / "scripts/check-engineering-standards.py")],
            cwd=REPO_ROOT,
            check=True,
        )

        env = os.environ.copy()
        if target_icons:
            print(f"==> Targeted Review Mode: {target_icons}", flush=True)
            env["JADE_TARGETED_ICONS"] = target_icons
            env["TEST_RUNNER_JADE_TARGETED_ICONS"] = target_icons
            expected_proofs = expected_targeted_proofs(len(target_list))
            test_args = list(TARGETED_TESTS)
        else:
            expected_proofs = list(FULL_PROOFS)
            test_args = list(FULL_TESTS)

        if proof_dir is not None:
            if target_icons:
                for stale in [proof_dir / "prod-icon-targeted-review.png", *proof_dir.glob("prod-icon-targeted-review-p*.png")]:
                    stale.unlink(missing_ok=True)
            for png in expected_proofs:
                (proof_dir / png).unlink(missing_ok=True)
            env["JADE_RENDER_PROOF_DIR"] = str(proof_dir)
            env["TEST_RUNNER_JADE_RENDER_PROOF_DIR"] = str(proof_dir)

        print("==> [3/3] Running Jade Icon XCTest Suite...", flush=True)
        cmd = [
            "xcodebuild",
            "test",
            "-project",
            "WeavePivot.xcodeproj",
            "-scheme",
            "WeavePivot",
            "-destination",
            "platform=macOS",
            "-derivedDataPath",
            str(dd_dir),
            *test_args,
        ]
        proc = subprocess.Popen(
            cmd,
            cwd=REPO_ROOT,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            errors="replace",
        )
        log_lines: list[str] = []
        assert proc.stdout is not None
        for line in proc.stdout:
            log_lines.append(line)
            if OUTPUT_FILTER_RE.search(line):
                sys.stdout.write(line)
                sys.stdout.flush()
        status = proc.wait()

        if status != 0:
            print(f"==> Jade Icon Verification FAILED (exit {status}); last 40 log lines:", file=sys.stderr)
            sys.stderr.write("".join(log_lines[-40:]))
            return status

        swift_warnings = [line.rstrip() for line in log_lines if SWIFT_WARNING_RE.search(line)]
        if swift_warnings:
            print("==> Swift Compiler Warnings Detected:", file=sys.stderr)
            for w in swift_warnings:
                print(w, file=sys.stderr)
            return 1

        print("==> Zero Swift compiler warnings.", flush=True)
        if proof_dir is not None:
            proof_paths: list[Path] = []
            for png in expected_proofs:
                target = proof_dir / png
                if not target.is_file() or target.stat().st_size == 0:
                    print(f"==> Missing or empty proof PNG: {target}", file=sys.stderr)
                    return 1
                proof_paths.append(target)
            print("==> Rendered @2x Proof Sheets:", flush=True)
            for p in proof_paths:
                size_kb = p.stat().st_size / 1024.0
                print(f"  {p} ({size_kb:.1f} KB)", flush=True)

        print("==> Jade Icon Verification PASSED.", flush=True)
        return 0
    except subprocess.CalledProcessError as exc:
        return exc.returncode or 1
    finally:
        if not keep_dd and dd_dir.exists():
            shutil.rmtree(dd_dir, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
