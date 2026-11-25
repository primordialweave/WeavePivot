#!/usr/bin/env bash
set -euo pipefail

# WeavePivot Release Build, Verification & Notarization Helper (DIST-01 / ADR-008).
# Never embeds secrets or signing identities in the repository; pass signing/notary
# options strictly via environment variables or keychain profiles when distributing.

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED_DATA="${DERIVED_DATA:-$ROOT_DIR/.build/m0/ReleaseDerivedData}"
APP_PATH="$DERIVED_DATA/Build/Products/Release/WeavePivot.app"
ZIP_PATH="${ZIP_PATH:-$ROOT_DIR/.build/m0/WeavePivot-Release.zip}"

echo "[1/4] Building Release Universal Binary (arm64 + x86_64, macOS 26.0+)..."
xcodebuild \
  -project "$ROOT_DIR/WeavePivot.xcodeproj" \
  -scheme WeavePivot \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=YES \
  build

echo "[2/4] Verifying Universal architectures and minimum OS version..."
lipo -info "$APP_PATH/Contents/MacOS/WeavePivot"
otool -l "$APP_PATH/Contents/MacOS/WeavePivot" | grep -E "cmd LC_BUILD_VERSION|minos" | head -n 6

if [[ -n "${DEVELOPER_ID_SIGNING_IDENTITY:-}" ]]; then
  echo "[3/4] Re-signing with Developer ID + Hardened Runtime..."
  codesign --force --deep --options runtime --timestamp \
    --sign "$DEVELOPER_ID_SIGNING_IDENTITY" "$APP_PATH"
fi

codesign --verify --deep --strict --verbose=2 "$APP_PATH"

if [[ "${CREATE_ZIP:-0}" == "1" ]]; then
  echo "[4/4] Packaging distribution archive..."
  rm -f "$ZIP_PATH"
  ditto -c -k --keepParent "$APP_PATH" "$ZIP_PATH"
  echo "Created: $ZIP_PATH"

  if [[ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]]; then
    echo "Submitting to Apple Notary Service with profile '$NOTARY_KEYCHAIN_PROFILE'..."
    xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" --wait
    xcrun stapler staple "$APP_PATH"
    spctl --assess --type execute --verbose=2 "$APP_PATH"
  fi
fi

echo "Release verification complete: $APP_PATH"
