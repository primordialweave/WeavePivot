#!/usr/bin/env bash
set -euo pipefail

# WeavePivot Release Build, Verification & Notarization Helper (DIST-01 / ADR-008).
# Never embeds secrets or signing identities in the repository; pass signing/notary
# options strictly via environment variables or keychain profiles when distributing.

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED_DATA="${DERIVED_DATA:-$ROOT_DIR/.build/m0/ReleaseDerivedData}"
APP_PATH="$DERIVED_DATA/Build/Products/Release/WeavePivot.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
INCREMENTAL="${INCREMENTAL:-0}"
DISTRIBUTION="${DISTRIBUTION:-0}"
if [[ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]]; then
  DISTRIBUTION=1
fi
if [[ "$DISTRIBUTION" == "1" ]]; then
  if [[ "${CREATE_ZIP:-0}" != "1" || -z "${DEVELOPER_ID_SIGNING_IDENTITY:-}" || -z "${NOTARY_KEYCHAIN_PROFILE:-}" ]]; then
    echo "Production packaging requires CREATE_ZIP=1, DEVELOPER_ID_SIGNING_IDENTITY and NOTARY_KEYCHAIN_PROFILE" >&2
    exit 1
  fi
  ZIP_PATH="${ZIP_PATH:-$ROOT_DIR/.build/m0/WeavePivot-Release.zip}"
else
  ZIP_PATH="${ZIP_PATH:-$ROOT_DIR/.build/m0/WeavePivot-Local.zip}"
fi

echo "[1/4] Building Release Universal Binary (arm64 + x86_64, macOS 26.0+)..."
if [[ "$INCREMENTAL" == "1" ]]; then
  echo "Note: INCREMENTAL=1 enabled; reusing DerivedData (full Swift compiler warning audit skipped for unchanged files)." >&2
  BUILD_ACTIONS=(build)
else
  if [[ -d "$APP_PATH" && -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -u "$APP_PATH" >/dev/null 2>&1 || true
  fi
  if [[ -n "$DERIVED_DATA" && "$DERIVED_DATA" != "/" && "$DERIVED_DATA" != "$ROOT_DIR" ]]; then
    rm -rf -- "$DERIVED_DATA"
  fi
  BUILD_ACTIONS=(clean build)
fi
mkdir -p "$DERIVED_DATA"
BUILD_LOG="$DERIVED_DATA/package-release-build.log"
set +e
xcodebuild \
  -project "$ROOT_DIR/WeavePivot.xcodeproj" \
  -scheme WeavePivot \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=YES \
  "${BUILD_ACTIONS[@]}" 2>&1 | tee "$BUILD_LOG"
BUILD_STATUS=${PIPESTATUS[0]}
set -e
if [[ "$BUILD_STATUS" -ne 0 ]]; then
  exit "$BUILD_STATUS"
fi
SWIFT_WARNINGS="$(grep -E '\.swift:[0-9]+:[0-9]+: warning:' "$BUILD_LOG" || true)"
if [[ -n "$SWIFT_WARNINGS" && "${ALLOW_SWIFT_WARNINGS:-0}" != "1" ]]; then
  echo "Error: Swift compiler warnings detected in Release build:" >&2
  echo "$SWIFT_WARNINGS" >&2
  exit 1
fi
if [[ "$INCREMENTAL" != "1" ]]; then
  SWIFT_VERSION_FLAGS="$(grep -oE -- '-swift-version [^[:space:]]+' "$BUILD_LOG" | sort -u || true)"
  if [[ -z "$SWIFT_VERSION_FLAGS" ]] || ! grep -qx -- '-swift-version 6' <<< "$SWIFT_VERSION_FLAGS"; then
    echo "Error: Release build log missing required '-swift-version 6' Swift 6 compiler invocation." >&2
    exit 1
  fi
  NON_SWIFT6_FLAGS="$(grep -vx -- '-swift-version 6' <<< "$SWIFT_VERSION_FLAGS" || true)"
  if [[ -n "$NON_SWIFT6_FLAGS" ]]; then
    echo "Error: Release build log contains non-Swift-6 language mode flag(s): $NON_SWIFT6_FLAGS" >&2
    exit 1
  fi
fi

echo "[2/4] Verifying Universal architectures, Version, Hardened Runtime & minimum OS..."
APP_BINARY="$APP_PATH/Contents/MacOS/WeavePivot"
WORKER_BINARY="$APP_PATH/Contents/MacOS/WeaveJSCWorker"
if [[ ! -f "$WORKER_BINARY" ]]; then
  echo "Error: missing embedded helper binary at $WORKER_BINARY" >&2
  exit 1
fi
for binary in "$APP_BINARY" "$WORKER_BINARY"; do
  architectures="$(lipo -archs "$binary")"
  if [[ " $architectures " != *" arm64 "* || " $architectures " != *" x86_64 "* ]]; then
    echo "Error: expected arm64 and x86_64 slices for $(basename "$binary"), found $architectures" >&2
    exit 1
  fi
  for arch in arm64 x86_64; do
    minos="$(xcrun vtool -arch "$arch" -show-build "$binary" | awk '$1 == "minos" { print $2 }')"
    if [[ "$minos" != "26.0" ]]; then
      echo "Error: unexpected minimum macOS version $minos for $(basename "$binary") ($arch)" >&2
      exit 1
    fi
  done
done
APP_VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP_PATH/Contents/Info.plist")"
APP_LSUI="$(plutil -extract LSUIElement raw "$APP_PATH/Contents/Info.plist")"
EXPECTED_VERSION="${EXPECTED_VERSION:-$APP_VERSION}"
if [[ ! "$APP_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || "$APP_VERSION" != "$EXPECTED_VERSION" || "$APP_LSUI" != "true" ]]; then
  echo "Error: Unexpected Info.plist version=$APP_VERSION expected=$EXPECTED_VERSION LSUIElement=$APP_LSUI" >&2
  exit 1
fi

if [[ -n "${DEVELOPER_ID_SIGNING_IDENTITY:-}" ]]; then
  echo "[3/4] Re-signing inside-out with Developer ID + Hardened Runtime..."
  for nested_dir in "$APP_PATH/Contents/Frameworks" "$APP_PATH/Contents/PlugIns" "$APP_PATH/Contents/XPCServices"; do
    if [[ -d "$nested_dir" ]]; then
      while IFS= read -r -d '' nested_item; do
        codesign --force --options runtime --timestamp \
          --sign "$DEVELOPER_ID_SIGNING_IDENTITY" "$nested_item"
      done < <(find "$nested_dir" -depth \( -name "*.dylib" -o -name "*.framework" -o -name "*.xpc" -o -name "*.appex" \) -print0)
    fi
  done
  WORKER_BINARY="$APP_PATH/Contents/MacOS/WeaveJSCWorker"
  WORKER_ENTS="$ROOT_DIR/WeavePivot/WeaveJSCWorker/WeaveJSCWorker.entitlements"
  if [[ -f "$WORKER_BINARY" ]]; then
    codesign --force --options runtime --timestamp \
      --identifier "com.willxue.pw.weavepivot.jscworker" \
      --entitlements "$WORKER_ENTS" \
      --sign "$DEVELOPER_ID_SIGNING_IDENTITY" "$WORKER_BINARY"
  fi
  codesign --force --options runtime --timestamp \
    --sign "$DEVELOPER_ID_SIGNING_IDENTITY" "$APP_PATH"
fi

codesign --verify --deep --strict --verbose=2 "$APP_PATH"
CODESIGN_INFO="$(codesign -dv --verbose=4 "$APP_PATH" 2>&1)"
if ! grep -qE 'flags=0x[0-9a-fA-F]+\(([^)]*,)?runtime(,[^)]*)?\)' <<< "$CODESIGN_INFO"; then
  echo "Error: Release bundle does not enable Hardened Runtime" >&2
  exit 1
fi
if [[ "$DISTRIBUTION" == "1" ]] &&
   { ! grep -qE '^Authority=Developer ID Application: ' <<< "$CODESIGN_INFO" ||
     ! grep -qE '^TeamIdentifier=[A-Z0-9]{10}$' <<< "$CODESIGN_INFO"; }; then
  echo "Error: production packaging requires a Developer ID Application signature and team" >&2
  exit 1
fi
RELEASE_ENTS="$(codesign -d --entitlements - --xml "$APP_PATH" 2>/dev/null)"
if grep -q "com.apple.security.get-task-allow" <<< "$RELEASE_ENTS"; then
  echo "Error: Release bundle unexpectedly contains get-task-allow entitlement" >&2
  exit 1
fi

WORKER_CODESIGN_INFO="$(codesign -dv --verbose=4 "$WORKER_BINARY" 2>&1)"
if ! grep -qE 'flags=0x[0-9a-fA-F]+\(([^)]*,)?runtime(,[^)]*)?\)' <<< "$WORKER_CODESIGN_INFO"; then
  echo "Error: WeaveJSCWorker does not enable Hardened Runtime" >&2
  exit 1
fi
WORKER_RELEASE_ENTS="$(codesign -d --entitlements - --xml "$WORKER_BINARY" 2>/dev/null)"
WORKER_SANDBOX="$(plutil -extract 'com\.apple\.security\.app-sandbox' raw -o - - <<< "$WORKER_RELEASE_ENTS" 2>/dev/null || true)"
if [[ "$WORKER_SANDBOX" != "true" ]]; then
  echo "Error: WeaveJSCWorker com.apple.security.app-sandbox entitlement must be true (got: ${WORKER_SANDBOX:-missing})" >&2
  exit 1
fi
if grep -q "com.apple.security.get-task-allow" <<< "$WORKER_RELEASE_ENTS"; then
  echo "Error: WeaveJSCWorker unexpectedly contains get-task-allow entitlement" >&2
  exit 1
fi

if [[ "${CREATE_ZIP:-0}" == "1" ]]; then
  echo "[4/4] Packaging archive..."
  zip_directory="$(dirname "$ZIP_PATH")"
  mkdir -p "$zip_directory"
  staging="$(mktemp -d "$zip_directory/.weavepivot-package.XXXXXXXX")"
  trap 'rm -rf -- "$staging"' EXIT

  if [[ "$DISTRIBUTION" == "1" ]]; then
    submission="$staging/submission.zip"
    ditto -c -k --keepParent "$APP_PATH" "$submission"
    notary_result="$(xcrun notarytool submit "$submission" --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" --wait --output-format json)"
    notary_status="$(printf '%s' "$notary_result" | plutil -extract status raw -o - -)"
    if [[ "$notary_status" != "Accepted" ]]; then
      echo "Error: notarization status $notary_status" >&2
      exit 1
    fi
    xcrun stapler staple "$APP_PATH"
  fi

  ditto -c -k --keepParent "$APP_PATH" "$staging/final.zip"
  ditto -x -k "$staging/final.zip" "$staging/extracted"
  packaged_app="$staging/extracted/WeavePivot.app"
  codesign --verify --deep --strict --verbose=2 "$packaged_app"
  if [[ "$DISTRIBUTION" == "1" ]]; then
    xcrun stapler validate "$packaged_app"
    spctl --assess --type execute --verbose=2 "$packaged_app"
  fi
  checksum="$(shasum -a 256 < "$staging/final.zip" | awk '{ print $1 }')"
  printf '%s  %s\n' "$checksum" "$(basename "$ZIP_PATH")" > "$staging/final.zip.sha256"
  mv -f -- "$staging/final.zip" "$ZIP_PATH"
  mv -f -- "$staging/final.zip.sha256" "$ZIP_PATH.sha256"
  echo "Created: $ZIP_PATH (SHA-256 recorded at $ZIP_PATH.sha256)"
fi

echo "Release verification complete: $APP_PATH"
