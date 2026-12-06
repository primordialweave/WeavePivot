#!/usr/bin/env bash
set -euo pipefail

# WeavePivot Local Release Builder with Stable Code Signing & LaunchServices Hygiene.
#
# Solves two macOS TCC / System Settings pitfalls during local development:
#   1. Duplicate `.app` copies across DerivedData / `.build/*` cause LaunchServices to resolve
#      `com.willxue.pw.weavepivot` to an outdated bundle when System Settings clicks "Quit & Reopen".
#   2. Ad-hoc signing (`-`) rotates the binary CDHash on every build, invalidating Screen Recording
#      and Accessibility TCC grants on every rebuild.
#
# Never hardcodes personal identities, emails, certificates, or Team IDs.
# Signing identity lookup order:
#   1. $WEAVE_SIGN_IDENTITY (explicit override, e.g. SHA-1 hash or certificate common name)
#   2. First valid "Developer ID Application:" identity in login Keychain
#   3. First valid "Apple Development:" identity in login Keychain
#   4. Fallback to "-" (ad-hoc, with warning)
#
# Usage:
#   scripts/build-local-app.sh                # Build Universal Release (+WEAVE_DEV_UI), stable-sign, swap .build/WeavePivot.app, clean LS
#   WEAVE_DEV_UI=0 scripts/build-local-app.sh # Pure Release without WEAVE_DEV_UI
#   scripts/build-local-app.sh --register-only # Only clean stale LaunchServices entries & register .build/WeavePivot.app

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_APP="$ROOT_DIR/.build/WeavePivot.app"
TARGET_DSYM="$ROOT_DIR/.build/WeavePivot.app.dSYM"
BUNDLE_ID="com.willxue.pw.weavepivot"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
WEAVE_DEV_UI="${WEAVE_DEV_UI:-1}"
REGISTER_ONLY=0

for arg in "$@"; do
  case "$arg" in
    --register-only|--cleanup-ls)
      REGISTER_ONLY=1
      ;;
    -h|--help)
      sed -n '4,24p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      exit 1
      ;;
  esac
done

sync_launch_services() {
  local canonical_app="$1"
  if [[ ! -d "$canonical_app" ]]; then
    echo "Error: canonical app not found at $canonical_app" >&2
    exit 1
  fi
  echo "[LS] Pruning stale LaunchServices registrations for $BUNDLE_ID..."
  python3 - "$LSREGISTER" "$BUNDLE_ID" "$canonical_app" <<'PY'
import os, re, subprocess, sys

lsreg, bundle_id, canonical = sys.argv[1], sys.argv[2], os.path.realpath(sys.argv[3])
dump = subprocess.check_output([lsreg, "-dump"], text=True, errors="ignore")
stale = set()
for block in dump.split("--------------------------------------------------------------------------------"):
    if bundle_id in block:
        for m in re.finditer(r'^path:\s+(.+?)\s+\(0x[0-9a-f]+\)\s*$', block, re.M):
            p = m.group(1)
            real = os.path.realpath(p) if os.path.exists(p) else p
            if real != canonical and p != sys.argv[3]:
                stale.add(p)

for p in sorted(stale):
    subprocess.run([lsreg, "-u", p], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

subprocess.run([lsreg, "-f", sys.argv[3]], check=True)
print(f"    Unregistered {len(stale)} stale entry(s); registered {sys.argv[3]}")
PY

  local resolved
  resolved="$(swift -e 'import AppKit; let ws = NSWorkspace.shared; let p = ws.urlForApplication(withBundleIdentifier: "'"$BUNDLE_ID"'")?.path ?? "nil"; let c = ws.urlsForApplications(withBundleIdentifier: "'"$BUNDLE_ID"'").count; print("\(c)|\(p)")')"
  local count="${resolved%%|*}"
  local primary="${resolved#*|}"
  echo "[LS] Active registrations: $count | Primary: $primary"
  if [[ "$primary" != "$canonical_app" ]]; then
    echo "Warning: LaunchServices primary path ($primary) differs from $canonical_app." >&2
    echo "         Another copy of WeavePivot.app may still exist outside .build (e.g. Xcode DerivedData or /Applications)." >&2
  fi
}

if [[ "$REGISTER_ONLY" == "1" ]]; then
  sync_launch_services "$TARGET_APP"
  exit 0
fi

discover_signing_identity() {
  if [[ -n "${WEAVE_SIGN_IDENTITY:-}" ]]; then
    printf '%s\n' "$WEAVE_SIGN_IDENTITY"
    return 0
  fi
  local identities
  identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  local dev_id
  dev_id="$(awk '/"Developer ID Application:/ { print $2; exit }' <<< "$identities")"
  if [[ -n "$dev_id" ]]; then
    printf '%s\n' "$dev_id"
    return 0
  fi
  local apple_dev
  apple_dev="$(awk '/"Apple Development:/ { print $2; exit }' <<< "$identities")"
  if [[ -n "$apple_dev" ]]; then
    printf '%s\n' "$apple_dev"
    return 0
  fi
  printf '%s\n' "-"
}

SIGN_ID="$(discover_signing_identity)"
SIGN_KIND="adhoc"
if [[ "$SIGN_ID" != "-" ]]; then
  SIGN_LINE="$(security find-identity -v -p codesigning 2>/dev/null | grep -F "$SIGN_ID" | head -n 1 || true)"
  if [[ "$SIGN_LINE" == *"Developer ID Application:"* ]]; then
    SIGN_KIND="developer-id"
  else
    SIGN_KIND="apple-development"
  fi
fi

mkdir -p "$ROOT_DIR/.build"
TEMP_DD="$(mktemp -d "${TMPDIR:-/tmp}/weavepivot-local-build.XXXXXXXX")"
STAGING_APP=""
PREV_APP=""

cleanup() {
  local temp_app="$TEMP_DD/Build/Products/Release/WeavePivot.app"
  if [[ -d "$temp_app" ]]; then
    "$LSREGISTER" -u "$temp_app" >/dev/null 2>&1 || true
  fi
  rm -rf -- "$TEMP_DD"
  if [[ -n "$STAGING_APP" && -e "$STAGING_APP" ]]; then
    "$LSREGISTER" -u "$STAGING_APP" >/dev/null 2>&1 || true
    rm -rf -- "$STAGING_APP"
  fi
  if [[ -n "$PREV_APP" && -e "$PREV_APP" ]]; then
    "$LSREGISTER" -u "$PREV_APP" >/dev/null 2>&1 || true
    rm -rf -- "$PREV_APP"
  fi
}
trap cleanup EXIT

SWIFT_FLAGS='$(inherited)'
if [[ "$WEAVE_DEV_UI" == "1" ]]; then
  SWIFT_FLAGS='$(inherited) -DWEAVE_DEV_UI'
fi

echo "[1/5] Building Universal Release (arm64 + x86_64, WEAVE_DEV_UI=$WEAVE_DEV_UI)..."
BUILD_LOG="$TEMP_DD/xcodebuild-release.log"
set +e
xcodebuild \
  -project "$ROOT_DIR/WeavePivot.xcodeproj" \
  -scheme WeavePivot \
  -configuration Release \
  -derivedDataPath "$TEMP_DD" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=YES \
  OTHER_SWIFT_FLAGS="$SWIFT_FLAGS" \
  build 2>&1 | tee "$BUILD_LOG"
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

BUILT_APP="$TEMP_DD/Build/Products/Release/WeavePivot.app"
BUILT_DSYM="$TEMP_DD/Build/Products/Release/WeavePivot.app.dSYM"

# Unregister temporary DerivedData copy immediately so LaunchServices never favors it.
"$LSREGISTER" -u "$BUILT_APP" >/dev/null 2>&1 || true

echo "[2/5] Signing bundle (mode: $SIGN_KIND)..."
if [[ "$SIGN_ID" == "-" ]]; then
  echo "Warning: No Apple Development / Developer ID signing identity found in Keychain." >&2
  echo "         Falling back to ad-hoc signing ('-'); macOS TCC permissions will reset on each rebuild." >&2
else
  TIMESTAMP_FLAG="--timestamp=none"
  if [[ "$SIGN_KIND" == "developer-id" ]]; then
    TIMESTAMP_FLAG="--timestamp"
  fi
  for nested_dir in "$BUILT_APP/Contents/Frameworks" "$BUILT_APP/Contents/PlugIns" "$BUILT_APP/Contents/XPCServices"; do
    if [[ -d "$nested_dir" ]]; then
      while IFS= read -r -d '' nested_item; do
        codesign --force --options runtime "$TIMESTAMP_FLAG" --sign "$SIGN_ID" "$nested_item"
      done < <(find "$nested_dir" -depth \( -name "*.dylib" -o -name "*.framework" -o -name "*.xpc" -o -name "*.appex" \) -print0)
    fi
  done
  WORKER_BINARY="$BUILT_APP/Contents/MacOS/WeaveJSCWorker"
  WORKER_ENTS="$ROOT_DIR/WeavePivot/WeaveJSCWorker/WeaveJSCWorker.entitlements"
  if [[ -f "$WORKER_BINARY" ]]; then
    codesign --force --options runtime "$TIMESTAMP_FLAG" \
      --identifier "com.willxue.pw.weavepivot.jscworker" \
      --entitlements "$WORKER_ENTS" \
      --sign "$SIGN_ID" "$WORKER_BINARY"
  fi
  codesign --force --options runtime "$TIMESTAMP_FLAG" --sign "$SIGN_ID" "$BUILT_APP"
fi

echo "[3/5] Verifying architectures, minos 26.0, Hardened Runtime, Worker sandbox & Designated Requirement..."
APP_BINARY="$BUILT_APP/Contents/MacOS/WeavePivot"
WORKER_BINARY="$BUILT_APP/Contents/MacOS/WeaveJSCWorker"
if [[ ! -f "$WORKER_BINARY" ]]; then
  echo "Error: missing embedded helper binary at $WORKER_BINARY" >&2
  exit 1
fi
for binary in "$APP_BINARY" "$WORKER_BINARY"; do
  ARCHS_FOUND="$(lipo -archs "$binary")"
  if [[ " $ARCHS_FOUND " != *" arm64 "* || " $ARCHS_FOUND " != *" x86_64 "* ]]; then
    echo "Error: expected arm64 and x86_64 slices for $(basename "$binary"), found: $ARCHS_FOUND" >&2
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
codesign --verify --deep --strict --verbose=2 "$BUILT_APP"
CODESIGN_INFO="$(codesign -dvvv --requirements - "$BUILT_APP" 2>&1)"
if ! grep -qE 'flags=0x[0-9a-fA-F]+\(([^)]*,)?runtime(,[^)]*)?\)' <<< "$CODESIGN_INFO"; then
  echo "Error: Hardened Runtime flag not enabled on signed bundle" >&2
  exit 1
fi
APP_ENTS="$(codesign -d --entitlements - --xml "$BUILT_APP" 2>/dev/null || true)"
if grep -q "com.apple.security.get-task-allow" <<< "$APP_ENTS"; then
  echo "Error: Release bundle unexpectedly contains get-task-allow entitlement" >&2
  exit 1
fi
WORKER_INFO="$(codesign -dv --verbose=4 "$WORKER_BINARY" 2>&1)"
if ! grep -qE 'flags=0x[0-9a-fA-F]+\(([^)]*,)?runtime(,[^)]*)?\)' <<< "$WORKER_INFO"; then
  echo "Error: WeaveJSCWorker does not enable Hardened Runtime" >&2
  exit 1
fi
WORKER_ENTS_SIGNED="$(codesign -d --entitlements - --xml "$WORKER_BINARY" 2>/dev/null || true)"
WORKER_SANDBOX="$(plutil -extract 'com\.apple\.security\.app-sandbox' raw -o - - <<< "$WORKER_ENTS_SIGNED" 2>/dev/null || true)"
if [[ "$WORKER_SANDBOX" != "true" ]]; then
  echo "Error: WeaveJSCWorker com.apple.security.app-sandbox entitlement must be true (got: ${WORKER_SANDBOX:-missing})" >&2
  exit 1
fi
if grep -q "com.apple.security.get-task-allow" <<< "$WORKER_ENTS_SIGNED"; then
  echo "Error: WeaveJSCWorker unexpectedly contains get-task-allow entitlement" >&2
  exit 1
fi
if [[ "$SIGN_ID" != "-" ]]; then
  if grep -qE '^Signature=adhoc' <<< "$CODESIGN_INFO"; then
    echo "Error: expected non-adhoc signature when signing with local certificate" >&2
    exit 1
  fi
  if grep -qE '^# designated => .*cdhash' <<< "$CODESIGN_INFO"; then
    echo "Error: designated requirement is still pinned to volatile cdhash" >&2
    exit 1
  fi
  TEAM_ID="$(awk -F= '/^TeamIdentifier=/ { print $2; exit }' <<< "$CODESIGN_INFO")"
  AUTH_LINE="$(awk -F= '/^Authority=/ { print $2; exit }' <<< "$CODESIGN_INFO")"
  echo "    Signed with: $AUTH_LINE (TeamIdentifier=$TEAM_ID, stable non-cdhash DR)"
fi

echo "[4/5] Atomically installing into $TARGET_APP..."
STAGING_APP="$ROOT_DIR/.build/.WeavePivot.app.staging.$$"
PREV_APP="$ROOT_DIR/.build/.WeavePivot.app.prev.$$"
ditto "$BUILT_APP" "$STAGING_APP"
if [[ -e "$TARGET_APP" ]]; then
  mv "$TARGET_APP" "$PREV_APP"
fi
mv "$STAGING_APP" "$TARGET_APP"
STAGING_APP=""

if [[ -e "$PREV_APP" ]]; then
  "$LSREGISTER" -u "$PREV_APP" >/dev/null 2>&1 || true
  rm -rf -- "$PREV_APP"
  PREV_APP=""
fi

if [[ -d "$BUILT_DSYM" ]]; then
  rm -rf -- "$TARGET_DSYM"
  ditto "$BUILT_DSYM" "$TARGET_DSYM"
fi

echo "[5/5] Syncing LaunchServices database..."
sync_launch_services "$TARGET_APP"

SHA256="$(shasum -a 256 "$TARGET_APP/Contents/MacOS/WeavePivot" | awk '{ print $1 }')"
echo "Done: $TARGET_APP"
echo "Binary SHA-256: $SHA256"

RUNNING_PIDS="$(pgrep -f "$TARGET_APP/Contents/MacOS/WeavePivot" || true)"
if [[ -n "$RUNNING_PIDS" ]]; then
  echo ""
  echo "Notice: A previous WeavePivot process is still running (PID: $(tr '\n' ' ' <<< "$RUNNING_PIDS" | sed 's/ $//'))."
  echo "        Please quit it (⌘Q / menu bar Quit) and relaunch $TARGET_APP so macOS loads the newly signed binary."
fi
