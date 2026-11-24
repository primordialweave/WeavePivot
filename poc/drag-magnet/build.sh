#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
binary_dir=$(swift build -c release --show-bin-path)
app_dir="$PWD/output/DragMagnetPoC.app"
mkdir -p "$app_dir/Contents/MacOS"
cp "$binary_dir/DragMagnetPoC" "$app_dir/Contents/MacOS/DragMagnetPoC"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DragMagnetPoC</string>
<key>CFBundleIdentifier</key><string>local.weavepivot.poc.drag-magnet</string>
<key>CFBundleName</key><string>DragMagnetPoC</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Isolated local experiment, no developer team or release identity.
codesign --force --sign - "$app_dir"
printf '%s\n' "$app_dir"
