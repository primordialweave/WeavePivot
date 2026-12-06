#!/usr/bin/env bash
set -euo pipefail

# WeavePivot Unified Tiered Verification Runner.
#
# Tiers:
#   --quick    (default) Static engineering standards + negative self-tests + Plugin CLI self-test + SwiftPM 6-module DAG build (0 warnings).
#   --full     --quick + isolated Debug build, full XCTest suite, codesign/entitlements, --smoke & --negative-control (scripts/verify-app.py).
#   --release  --full + Universal (arm64 + x86_64) Hardened Release & WeaveJSCWorker sandbox verification (scripts/package-release.sh).
#
# Options:
#   --smoke-trials <N>  Number of --smoke launches in --full/--release (default: 1 for fast local loop; pass 3 for milestone archive).
#   --icons             Also run Jade dynamic icon verification (.agents/skills/jade-icons/scripts/verify_jade_icons.sh --changed).
#   -h, --help          Print this usage guide.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="quick"
SMOKE_TRIALS=1
RUN_ICONS=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --quick)
      MODE="quick"
      shift
      ;;
    --full)
      MODE="full"
      shift
      ;;
    --release)
      MODE="release"
      shift
      ;;
    --smoke-trials)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "Error: --smoke-trials requires an integer >= 1" >&2
        exit 2
      fi
      SMOKE_TRIALS="$2"
      shift 2
      ;;
    --icons)
      RUN_ICONS=1
      shift
      ;;
    -h|--help)
      sed -n '3,16p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "Unknown option: $1 (run with --help for usage)" >&2
      exit 2
      ;;
  esac
done

cd "$ROOT_DIR"
mkdir -p "$ROOT_DIR/.build/verify-all"

echo "==> [Stage 1] Unified Engineering Standards Gate & Negative Self-Tests..."
python3 "$ROOT_DIR/scripts/check-engineering-standards.py"
python3 "$ROOT_DIR/scripts/check-engineering-standards.py" --self-test
python3 "$ROOT_DIR/scripts/weave-plugin.py" --self-test

echo "==> [Stage 2] SwiftPM 6-Module Architectural DAG Clean Debug & Release (0 Swift Warnings)..."
SPM_SCRATCH="$ROOT_DIR/.build/verify-all/spm-scratch"
rm -rf "$SPM_SCRATCH"
SPM_LOG="$ROOT_DIR/.build/verify-all/spm-debug.log"
swift build --scratch-path "$SPM_SCRATCH" 2>&1 | tee "$SPM_LOG"
if grep -E '\.swift:[0-9]+:[0-9]+: warning:' "$SPM_LOG"; then
  echo "Error: Swift compiler warnings detected in SwiftPM Debug build" >&2
  exit 1
fi

SPM_RELEASE_LOG="$ROOT_DIR/.build/verify-all/spm-release.log"
swift build -c release --scratch-path "$SPM_SCRATCH" 2>&1 | tee "$SPM_RELEASE_LOG"
if grep -E '\.swift:[0-9]+:[0-9]+: warning:' "$SPM_RELEASE_LOG"; then
  echo "Error: Swift compiler warnings detected in SwiftPM Release build" >&2
  exit 1
fi

if [[ "$RUN_ICONS" -eq 1 ]]; then
  echo "==> [Icons] Verifying Changed Jade Dynamic Icons..."
  bash "$ROOT_DIR/.agents/skills/jade-icons/scripts/verify_jade_icons.sh" --changed
fi

if [[ "$MODE" == "full" || "$MODE" == "release" ]]; then
  echo "==> [Stage 3] Native Xcode Baseline, Isolated XCTest, Entitlements & Smoke (trials=$SMOKE_TRIALS)..."
  python3 "$ROOT_DIR/scripts/verify-app.py" --smoke-trials "$SMOKE_TRIALS"
fi

if [[ "$MODE" == "release" ]]; then
  echo "==> [Stage 4] Universal Release Build, Hardened Runtime & Worker Sandbox Gate..."
  CREATE_ZIP=0 bash "$ROOT_DIR/scripts/package-release.sh"
fi

echo "==> WeavePivot verification ($MODE) PASSED."
