#!/usr/bin/env bash
set -euo pipefail

# Deterministic verification runner for WeavePivot's Liquid-Glass Jade Dynamic Icon System.
# 1. Fail-fast static gate: Jade catalog SSOT + l10n sync + full engineering standards gate.
# 2. Native XCTest suite: geometry/centering/8-keyframe headroom, catalog-wide 64×64 @2x CGContext
#    pixel optical & structural audit, monotonic cyclic / retreat / pulse / active luminescence,
#    knockout / combinator / geometry helpers, Dark/Light/flat contrast, real-time motion math,
#    plugin & legacy zero-fallback bridge, file-extension mapping, and optional @2x PNG proof sheets.
# 3. Targeted review mode (--only <csv> | --changed [--with <csv>]): fast-renders a focused
#    multi-size + dark/active + keylines + 5-frame motion board
#    (prod-icon-targeted-review.png, or paginated prod-icon-targeted-review-p*.png when > 36 icons).

PROOF_DIR=""
CLEAN_DD=0
KEEP_DD=1
ONLY_ICONS=""
WITH_ICONS=""
CHANGED_MODE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --proof-dir)
      if [[ $# -lt 2 || -z "$2" || "$2" == -* ]]; then
        echo "Error: --proof-dir requires a directory path" >&2
        exit 2
      fi
      PROOF_DIR="$2"
      shift 2
      ;;
    --only)
      if [[ $# -lt 2 || -z "$2" || "$2" == -* ]]; then
        echo "Error: --only requires a comma-separated list of JadeIconName rawValues" >&2
        exit 2
      fi
      ONLY_ICONS="$2"
      shift 2
      ;;
    --with)
      if [[ $# -lt 2 || -z "$2" || "$2" == -* ]]; then
        echo "Error: --with requires a comma-separated list of neighbor JadeIconName rawValues" >&2
        exit 2
      fi
      WITH_ICONS="$2"
      shift 2
      ;;
    --changed)
      CHANGED_MODE=1
      shift
      ;;
    --clean)
      CLEAN_DD=1
      shift
      ;;
    --keep-derived-data)
      KEEP_DD=1
      shift
      ;;
    --discard-derived-data)
      KEEP_DD=0
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [--proof-dir <dir>] [--only <csv>] [--with <csv>] [--changed] [--clean] [--discard-derived-data]"
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../.." && pwd)"
TMP_BASE="${TMPDIR:-/tmp}"
TMP_BASE="${TMP_BASE%/}"
REPO_HASH="$(printf '%s' "${REPO_ROOT}" | shasum -a 256 | cut -c1-12)"
DD_DIR="${TMP_BASE}/weavepivot-jade-icons-dd-${REPO_HASH}"
LOG_FILE="${TMP_BASE}/weavepivot-jade-icons-verify-$$.log"

if [[ -n "${PROOF_DIR}" ]]; then
  mkdir -p "${PROOF_DIR}"
  PROOF_DIR="$(cd "${PROOF_DIR}" && pwd)"
fi

cleanup() {
  rm -f "${LOG_FILE}"
  if [[ "${KEEP_DD}" -eq 0 ]]; then
    rm -rf "${DD_DIR}"
  fi
}
trap cleanup EXIT

cd "${REPO_ROOT}"

if [[ "${CLEAN_DD}" -eq 1 ]]; then
  echo "==> Cleaning cached DerivedData at ${DD_DIR}..."
  rm -rf "${DD_DIR}"
fi

# Resolve targeted icon list if --only or --changed was specified
TARGET_ICONS=""
if [[ "${CHANGED_MODE}" -eq 1 ]]; then
  CHANGED_ICONS="$(python3 - <<'PY'
import re, subprocess
files = [
    "WeavePivot/DesignSystem/Jade/JadeIconPathsCore.swift",
    "WeavePivot/DesignSystem/Jade/JadeIconPathsContent.swift",
    "WeavePivot/DesignSystem/Jade/JadeIconPathsTools.swift",
]
changed = []
seen = set()
case_re = re.compile(r"^\s*case\s+((?:\.[A-Za-z0-9_]+\s*,\s*)*\.[A-Za-z0-9_]+)\s*:")
default_re = re.compile(r"^\s*default\s*:")
hunk_re = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@")
has_head = subprocess.run(["git", "rev-parse", "--verify", "HEAD"], capture_output=True, check=False).returncode == 0
for path in files:
    cmd = ["git", "diff", "HEAD", "--unified=0", "--", path] if has_head else ["git", "diff", "--cached", "--unified=0", "--", path]
    diff = subprocess.run(cmd, capture_output=True, text=True, check=False).stdout
    lines_changed = []
    for line in diff.splitlines():
        m = hunk_re.match(line)
        if m:
            start = int(m.group(1))
            count = int(m.group(2)) if m.group(2) is not None else 1
            lines_changed.append((start, max(start, start + count - 1)))
    if not lines_changed:
        continue
    try:
        src_lines = open(path, encoding="utf-8").read().splitlines()
    except OSError:
        continue
    case_starts = []
    for idx, src_line in enumerate(src_lines, start=1):
        cm = case_re.match(src_line)
        if cm:
            names = re.findall(r"\.([A-Za-z0-9_]+)", cm.group(1))
            case_starts.append((idx, names))
        elif default_re.match(src_line):
            case_starts.append((idx, None))
    for h_start, h_end in lines_changed:
        for line_no in range(h_start, h_end + 1):
            owners = None
            for c_line, c_names in case_starts:
                if c_line <= line_no:
                    owners = c_names
                else:
                    break
            for owner in owners or ():
                if owner not in seen:
                    seen.add(owner)
                    changed.append(owner)
print(",".join(changed))
PY
)"
  if [[ -z "${CHANGED_ICONS}" ]]; then
    echo "==> --changed found no modified JadeIconPaths*.swift icon cases in working tree or index."
    if [[ -z "${ONLY_ICONS}" && -z "${WITH_ICONS}" ]]; then
      echo "==> Nothing targeted; pass --only <csv> or run without --changed for full verification."
      exit 0
    fi
  else
    TARGET_ICONS="${CHANGED_ICONS}"
  fi
fi

if [[ -n "${ONLY_ICONS}" ]]; then
  if [[ -n "${TARGET_ICONS}" ]]; then
    TARGET_ICONS="${TARGET_ICONS},${ONLY_ICONS}"
  else
    TARGET_ICONS="${ONLY_ICONS}"
  fi
fi

if [[ -n "${WITH_ICONS}" ]]; then
  if [[ "${CHANGED_MODE}" -eq 0 && -z "${ONLY_ICONS}" ]]; then
    echo "Error: --with must be combined with --only or --changed" >&2
    exit 2
  fi
  if [[ -n "${TARGET_ICONS}" ]]; then
    TARGET_ICONS="${TARGET_ICONS},${WITH_ICONS}"
  else
    TARGET_ICONS="${WITH_ICONS}"
  fi
fi

# Deduplicate CSV while preserving order
if [[ -n "${TARGET_ICONS}" ]]; then
  TARGET_ICONS="$(python3 -c '
import sys
seen, out = set(), []
for tok in sys.argv[1].split(","):
    t = tok.strip()
    if t and t not in seen:
        seen.add(t); out.append(t)
print(",".join(out))
' "${TARGET_ICONS}")"
  if [[ -z "${TARGET_ICONS}" ]]; then
    echo "Error: targeted icon list is empty after normalization; pass at least one JadeIconName rawValue" >&2
    exit 2
  fi
fi

echo "==> [1/3] Checking Jade Icon SSOT, Localization & Catalog Sync..."
python3 "${SCRIPT_DIR}/sync_jade_catalog.py" --check

echo "==> [2/3] Checking Engineering Standards Gate..."
python3 "${REPO_ROOT}/scripts/check-engineering-standards.py"

TEST_ARGS=()
EXPECTED_PROOFS=()

if [[ -n "${TARGET_ICONS}" ]]; then
  echo "==> Targeted Review Mode: ${TARGET_ICONS}"
  export JADE_TARGETED_ICONS="${TARGET_ICONS}"
  export TEST_RUNNER_JADE_TARGETED_ICONS="${TARGET_ICONS}"
  TARGET_ICON_COUNT="$(python3 -c 'import sys; print(len([t for t in sys.argv[1].split(",") if t.strip()]))' "${TARGET_ICONS}")"
  if [[ "${TARGET_ICON_COUNT}" -le 36 ]]; then
    EXPECTED_PROOFS=("prod-icon-targeted-review.png")
  else
    PAGE_COUNT=$(( (TARGET_ICON_COUNT + 35) / 36 ))
    EXPECTED_PROOFS=()
    for ((p = 1; p <= PAGE_COUNT; p++)); do
      EXPECTED_PROOFS+=("prod-icon-targeted-review-p${p}.png")
    done
  fi
  TEST_ARGS=(
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconCatalogPixelOpticalAndStructuralAudit
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconMotionGrammarAndHeadlessMotionMetricsAcrossAllIcons
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconTargetedReviewBoard
  )
else
  EXPECTED_PROOFS=(
    "prod-icon-system-atlas.png"
    "prod-icon-system-atlas-dark.png"
    "prod-icon-motion-frames.png"
    "prod-icon-inspector-proof.png"
  )
  TEST_ARGS=(
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconSystemCoversAllCatalogIconsWithCenteredGeometryKeyframesAndAtlas
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconCyclicWrapPulseAndActiveSubsurfaceLuminance
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconKnockoutLayerCombinatorsAndGeometryHelpers
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconCatalogPixelOpticalAndStructuralAudit
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconTargetedReviewBoard
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconMotionMathRealTimeUneaseAndZeroTerminalSlope
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconMotionGrammarAndHeadlessMotionMetricsAcrossAllIcons
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconInspectorFilterSnippetAndRenderingProofs
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconDarkModeAndFlatContrastAcrossAllMaterials
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconLocalizationAndPluginDescriptorsHaveZeroSilentFallbacks
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testLegacySystemAndFeatureIconsBridgeCleanlyToJadeIcons
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testFileExtensionJadeIconResolutionCoversCommonFormats
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testAllFeatureIconMappingsHaveUniqueDedicatedIcons
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testTextTransformKindIconsResolveToUniqueValidJadeIcons
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testIslandShellContextMenuEntriesUseNativeSelectionAndUniqueSemanticIcons
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testFlowOperatorCatalogHasZeroDuplicateIconsWithinEveryCategory
    -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeMaterialSpectrumAndAccentPersistenceRoundTrip
  )
fi

if [[ -n "${PROOF_DIR}" ]]; then
  if [[ -n "${TARGET_ICONS}" ]]; then
    rm -f "${PROOF_DIR}/prod-icon-targeted-review.png" "${PROOF_DIR}"/prod-icon-targeted-review-p*.png
  fi
  for png in "${EXPECTED_PROOFS[@]}"; do
    rm -f "${PROOF_DIR}/${png}"
  done
  export JADE_RENDER_PROOF_DIR="${PROOF_DIR}"
  export TEST_RUNNER_JADE_RENDER_PROOF_DIR="${PROOF_DIR}"
fi

echo "==> [3/3] Running Jade Icon XCTest Suite..."
set +e
xcodebuild test \
  -project WeavePivot.xcodeproj \
  -scheme WeavePivot \
  -destination 'platform=macOS' \
  -derivedDataPath "${DD_DIR}" \
  "${TEST_ARGS[@]}" \
  2>&1 | tee "${LOG_FILE}" | grep -E "Test Case|Executed|TEST SUCCEEDED|TEST FAILED|error:"
STATUS=${PIPESTATUS[0]}
set -e

if [[ "${STATUS}" -ne 0 ]]; then
  echo "==> Jade Icon Verification FAILED (exit ${STATUS}); last 40 log lines:" >&2
  tail -n 40 "${LOG_FILE}" >&2 || true
  exit "${STATUS}"
fi

SWIFT_WARNINGS="$(grep -E "\.swift:[0-9]+:[0-9]+: warning:" "${LOG_FILE}" || true)"
if [[ -n "${SWIFT_WARNINGS}" ]]; then
  echo "==> Swift Compiler Warnings Detected:"
  echo "${SWIFT_WARNINGS}"
  exit 1
fi

echo "==> Zero Swift compiler warnings."
if [[ -n "${PROOF_DIR}" ]]; then
  PROOF_PATHS=()
  for png in "${EXPECTED_PROOFS[@]}"; do
    target="${PROOF_DIR}/${png}"
    if [[ ! -s "${target}" ]]; then
      echo "==> Missing or empty proof PNG: ${target}" >&2
      exit 1
    fi
    PROOF_PATHS+=("${target}")
  done
  echo "==> Rendered @2x Proof Sheets:"
  ls -lh "${PROOF_PATHS[@]}"
fi
echo "==> Jade Icon Verification PASSED."
