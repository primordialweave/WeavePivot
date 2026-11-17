#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
binary_dir=$(swift build -c release --show-bin-path)
app_dir="$PWD/output/NotchWindowPoC.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$binary_dir/NotchWindowPoC" "$app_dir/Contents/MacOS/NotchWindowPoC"
# The current SwiftPM accessor searches Bundle.main.resourceURL for app bundles.
resource_bundle="WeavePivotNotchPoC_NotchWindowPoC.bundle"
if [ -d "$app_dir/Contents/MacOS/$resource_bundle" ]; then
    # Remove only the known generated output from the earlier packing experiment.
    rm -rf "$app_dir/Contents/MacOS/$resource_bundle"
fi
ditto "$binary_dir/$resource_bundle" "$app_dir/Contents/Resources/$resource_bundle"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>NotchWindowPoC</string>
<key>CFBundleIdentifier</key><string>local.weavepivot.poc.notch-window</string>
<key>CFBundleName</key><string>NotchWindowPoC</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Isolated local experiment, no developer team or release identity.
codesign --force --sign - "$app_dir"
printf '%s\n' "$app_dir"
