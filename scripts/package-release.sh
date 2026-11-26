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

echo "[2/4] Verifying Universal architectures, Version, Hardened Runtime & minimum OS..."
lipo -info "$APP_PATH/Contents/MacOS/WeavePivot"
otool -l "$APP_PATH/Contents/MacOS/WeavePivot" | grep -E "cmd LC_BUILD_VERSION|minos" | head -n 6
APP_VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP_PATH/Contents/Info.plist")"
APP_LSUI="$(plutil -extract LSUIElement raw "$APP_PATH/Contents/Info.plist")"
if [[ "$APP_VERSION" != "1.0.0" || "$APP_LSUI" != "true" ]]; then
  echo "Error: Unexpected Info.plist version=$APP_VERSION LSUIElement=$APP_LSUI" >&2
  exit 1
fi

if [[ -n "${DEVELOPER_ID_SIGNING_IDENTITY:-}" ]]; then
  echo "[3/4] Re-signing with Developer ID + Hardened Runtime..."
  codesign --force --deep --options runtime --timestamp \
    --sign "$DEVELOPER_ID_SIGNING_IDENTITY" "$APP_PATH"
fi

codesign --verify --deep --strict --verbose=2 "$APP_PATH"
CODESIGN_INFO="$(codesign -dv --verbose=4 "$APP_PATH" 2>&1)"
if ! grep -qE "flags=0x1000[02]\([^)]*runtime" <<< "$CODESIGN_INFO"; then
  echo "Error: Release bundle does not enable Hardened Runtime" >&2
  exit 1
fi
RELEASE_ENTS="$(codesign -d --entitlements - --xml "$APP_PATH" 2>/dev/null || true)"
if grep -q "com.apple.security.get-task-allow" <<< "$RELEASE_ENTS"; then
  echo "Error: Release bundle unexpectedly contains get-task-allow entitlement" >&2
  exit 1
fi

if [[ "${CREATE_ZIP:-0}" == "1" ]]; then
  echo "[4/4] Packaging distribution archive..."
  rm -f "$ZIP_PATH" "$ZIP_PATH.sha256"
  ditto -c -k --keepParent "$APP_PATH" "$ZIP_PATH"
  shasum -a 256 "$ZIP_PATH" > "$ZIP_PATH.sha256"
  echo "Created: $ZIP_PATH (SHA-256 recorded at $ZIP_PATH.sha256)"

  if [[ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]]; then
    echo "Submitting to Apple Notary Service with profile '$NOTARY_KEYCHAIN_PROFILE'..."
    xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" --wait
    xcrun stapler staple "$APP_PATH"
    spctl --assess --type execute --verbose=2 "$APP_PATH"
  fi
fi

echo "Release verification complete: $APP_PATH"
