#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BIN_PATH="/tmp/weavepivot-menubar-spacing-probe"

# Capture initial state so restoration is strictly lossless.
ORIG_SPACING_SET=0
ORIG_SPACING_VAL=""
if ORIG_SPACING_VAL="$(defaults read -g NSStatusItemSpacing 2>/dev/null)"; then
  ORIG_SPACING_SET=1
fi

ORIG_PADDING_SET=0
ORIG_PADDING_VAL=""
if ORIG_PADDING_VAL="$(defaults read -g NSStatusItemSelectionPadding 2>/dev/null)"; then
  ORIG_PADDING_SET=1
fi

restore_defaults() {
  if [[ "$ORIG_SPACING_SET" -eq 1 ]]; then
    defaults write -g NSStatusItemSpacing -int "$ORIG_SPACING_VAL"
  else
    defaults delete -g NSStatusItemSpacing >/dev/null 2>&1 || true
  fi

  if [[ "$ORIG_PADDING_SET" -eq 1 ]]; then
    defaults write -g NSStatusItemSelectionPadding -int "$ORIG_PADDING_VAL"
  else
    defaults delete -g NSStatusItemSelectionPadding >/dev/null 2>&1 || true
  fi
}
trap restore_defaults EXIT

echo "== Compiling isolated probe to $BIN_PATH =="
swiftc -O -framework AppKit "$SCRIPT_DIR/probe.swift" -o "$BIN_PATH"

echo "== [1/3] Baseline (current system defaults) =="
"$BIN_PATH"

echo "== [2/3] Compact test (NSStatusItemSpacing=6, NSStatusItemSelectionPadding=4) =="
defaults write -g NSStatusItemSpacing -int 6
defaults write -g NSStatusItemSelectionPadding -int 4
echo "Readback spacing=$(defaults read -g NSStatusItemSpacing) padding=$(defaults read -g NSStatusItemSelectionPadding)"
"$BIN_PATH"

echo "== [3/3] Restoring defaults via defaults delete -g =="
restore_defaults
if defaults read -g NSStatusItemSpacing >/dev/null 2>&1; then
  echo "WARNING: NSStatusItemSpacing still present"
else
  echo "Verified: NSStatusItemSpacing absent"
fi
if defaults read -g NSStatusItemSelectionPadding >/dev/null 2>&1; then
  echo "WARNING: NSStatusItemSelectionPadding still present"
else
  echo "Verified: NSStatusItemSelectionPadding absent"
fi
"$BIN_PATH"
rm -f "$BIN_PATH"
