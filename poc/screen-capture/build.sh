#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
binary_dir=$(swift build -c release --show-bin-path)
app_dir="$PWD/output/ScreenCapturePoC.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$binary_dir/ScreenCapturePoC" "$app_dir/Contents/MacOS/ScreenCapturePoC"
ditto "$binary_dir/WeavePivotCapturePoC_ScreenCapturePoC.bundle" "$app_dir/Contents/Resources/WeavePivotCapturePoC_ScreenCapturePoC.bundle"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ScreenCapturePoC</string>
<key>CFBundleIdentifier</key><string>local.weavepivot.poc.screen-capture</string>
<key>CFBundleName</key><string>ScreenCapturePoC</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.4</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app_dir"
printf '%s\n' "$app_dir"
