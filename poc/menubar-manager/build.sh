#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT_DIR="${1:-/tmp/weave-menubar-poc}"
SIGN_ID="${SIGN_ID:--}"
BUNDLE_ID="${BUNDLE_ID:-com.primordialweave.menubar-poc}"
APP_DIR="$OUT_DIR/MenuBarPoC.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"

cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>MenuBarPoC</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleName</key>
    <string>MenuBarPoC</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
EOF

clang -fobjc-arc -c "$SCRIPT_DIR/AssessmentBridge.m" -o "$OUT_DIR/AssessmentBridge.o"
swiftc \
    -import-objc-header "$SCRIPT_DIR/AssessmentBridge.h" \
    "$SCRIPT_DIR/MenuBarPoC.swift" \
    "$OUT_DIR/AssessmentBridge.o" \
    -framework AppKit \
    -framework ApplicationServices \
    -framework CoreGraphics \
    -o "$APP_DIR/Contents/MacOS/MenuBarPoC"

codesign --force --sign "$SIGN_ID" "$APP_DIR" >/dev/null 2>&1
echo "Built & signed ($SIGN_ID): $APP_DIR"
