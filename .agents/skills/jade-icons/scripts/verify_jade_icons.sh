#!/usr/bin/env bash
set -euo pipefail

# Deterministic verification runner for WeavePivot's Liquid-Glass Jade Dynamic Icon System.
# Runs geometry/centering/5-keyframe/atlas/storyboard + legacy bridge unit tests and optionally
# renders @2x PNG proof sheets for visual inspection.

PROOF_DIR=""
KEEP_DD=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --proof-dir)
      PROOF_DIR="${2:-}"
      shift 2
      ;;
    --keep-derived-data)
      KEEP_DD=1
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [--proof-dir <dir>] [--keep-derived-data]"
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
DD_DIR="/tmp/weavepivot-jade-icons-verify-$$"
LOG_FILE="/tmp/weavepivot-jade-icons-verify-$$.log"

cleanup() {
  if [[ "${KEEP_DD}" -eq 0 ]]; then
    rm -rf "${DD_DIR}" "${LOG_FILE}"
  fi
}
trap cleanup EXIT

cd "${REPO_ROOT}"

if [[ -n "${PROOF_DIR}" ]]; then
  mkdir -p "${PROOF_DIR}"
  export JADE_RENDER_PROOF_DIR="${PROOF_DIR}"
  export TEST_RUNNER_JADE_RENDER_PROOF_DIR="${PROOF_DIR}"
fi

echo "==> Running Jade Icon Geometry, Centering, 5-Keyframe, Atlas & Legacy Bridge Tests..."
set +e
xcodebuild test \
  -project WeavePivot.xcodeproj \
  -scheme WeavePivot \
  -destination 'platform=macOS' \
  -derivedDataPath "${DD_DIR}" \
  -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeIconSystemCoversAllNinetyOneIconsWithCenteredGeometryKeyframesAndAtlas \
  -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testLegacySystemAndFeatureIconsBridgeCleanlyToJadeIcons \
  -only-testing:WeavePivotTests/JadeDesignSystemAndIconsTests/testJadeMaterialSpectrumAndAccentPersistenceRoundTrip \
  2>&1 | tee "${LOG_FILE}" | grep -E "Test Case|Executed|TEST SUCCEEDED|TEST FAILED|error:"
STATUS=${PIPESTATUS[0]}
set -e

SWIFT_WARNINGS="$(grep -E "\.swift:[0-9]+:[0-9]+: warning:" "${LOG_FILE}" || true)"
if [[ -n "${SWIFT_WARNINGS}" ]]; then
  echo "==> Swift Compiler Warnings Detected:"
  echo "${SWIFT_WARNINGS}"
  exit 1
fi

if [[ "${STATUS}" -ne 0 ]]; then
  echo "==> Jade Icon Verification FAILED (exit ${STATUS})" >&2
  exit "${STATUS}"
fi

echo "==> Zero Swift compiler warnings."
if [[ -n "${PROOF_DIR}" ]]; then
  echo "==> Rendered @2x Proof Sheets:"
  ls -lh "${PROOF_DIR}/prod-icon-system-atlas.png" "${PROOF_DIR}/prod-icon-motion-frames.png"
fi
echo "==> Jade Icon Verification PASSED."
