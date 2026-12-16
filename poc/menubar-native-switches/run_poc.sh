#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT_DIR="/private/tmp/weavepivot-native-switch-poc"
APP_DIR="$OUT_DIR/NativeSwitchPoC.app"
OUT_LOG="$OUT_DIR/output.log"
BUNDLE_ID="${BUNDLE_ID:-com.primordialweave.native-switch-poc}"
SIGN_ID="${SIGN_ID:--}"

cleanup() {
  rm -rf "$OUT_DIR"
}
trap cleanup EXIT

rm -rf "$OUT_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"

cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>NativeSwitchPoC</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleName</key>
    <string>NativeSwitchPoC</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "== Compiling isolated PoC to $APP_DIR =="
swiftc -O \
  -framework AppKit \
  -framework CoreFoundation \
  "$SCRIPT_DIR/probe.swift" \
  -o "$APP_DIR/Contents/MacOS/NativeSwitchPoC"

codesign --force --sign "$SIGN_ID" "$APP_DIR" >/dev/null 2>&1

if [[ $# -eq 0 ]]; then
  set -- --baseline
fi

IS_INTERACTIVE=0
for arg in "$@"; do
  if [[ "$arg" == "--interactive" || "$arg" == "--toggle" || "$arg" == "--toggle-auto" ]]; then
    IS_INTERACTIVE=1
  fi
done

echo "== Running NativeSwitchPoC ($*) =="
if [[ "$IS_INTERACTIVE" -eq 1 ]]; then
  rm -f "$OUT_LOG"
  open -W -n "$APP_DIR" --stdout "$OUT_LOG" --stderr "$OUT_LOG" --args "$@"
  if [[ -f "$OUT_LOG" ]]; then
    cat "$OUT_LOG"
  fi
else
  "$APP_DIR/Contents/MacOS/NativeSwitchPoC" "$@"
fi
