#!/bin/sh
set -eu

evidence=$(CDPATH= cd "$(dirname "$0")" && pwd)
repo=$(git -C "$evidence" rev-parse --show-toplevel)
prior="$repo/docs/testing/reports/2026-11-28/clipboard-manual/component-evidence/native"
run=$(mktemp -d /tmp/weavepivot-clipboard-replay.XXXXXXXX)
printf 'Scratch and logs: %s\n' "$run"
cd "$repo"
cp "$prior/compile.sh" "$prior/run-feedback.sh" "$prior/Feedback.swift" "$evidence/OCRTiming.swift" "$run"
for name in Native Burn Transforms Restarts; do cp "$prior/$name.swift" "$run"; done
# The current store requires the explicit screenshot-watcher opt-in from MT-25.
python3 - "$prior/Supplement.swift" "$run/SupplementEnabled.swift" <<'PY'
from pathlib import Path
import sys
source, target = map(Path, sys.argv[1:])
marker = '                let watchDir = root.appendingPathComponent'
text = source.read_text()
assert text.count(marker) == 1
target.write_text(text.replace(marker, '                settings.watchSystemScreenshotsEnabled = true\n                await store.applySettings(settings)\n' + marker))
PY
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$run/DerivedData" \
    ENABLE_TESTABILITY=YES ENABLE_DEBUG_DYLIB=YES CODE_SIGNING_ALLOWED=NO build > "$run/build.log" 2>&1
for name in Burn OCRTiming Native SupplementEnabled Transforms Restarts; do
    /bin/sh "$run/compile.sh" "$name" > "$run/compile-$name.log" 2>&1
done
mkdir "$run/burn-data" "$run/ocr-launch" "$run/ocr-prewarmed" "$run/data" "$run/more-enabled" "$run/restart-data"
"$run/Burn" "$run/burn-data" > "$run/burn.log" 2>&1 &
burn_pid=$!
failed=0
record() {
    log=$1
    shift
    if "$@" > "$run/$log" 2>&1; then code=0; else code=$?; failed=1; fi
    printf '%s exit=%s\n' "$log" "$code"
}
record timing-launch.log "$run/OCRTiming" launch "$run/ocr-launch"
record timing-prewarmed.log "$run/OCRTiming" prewarmed "$run/ocr-prewarmed"
record native.log "$run/Native" "$run/data"
record supplement.log "$run/SupplementEnabled" "$run/more-enabled" "$prior/OCR-synthetic.png"
resources="$run/DerivedData/Build/Products/Debug/WeavePivot.app/Contents/Resources"
record transforms.log "$run/Transforms" "$resources"
record feedback.log /bin/sh "$run/run-feedback.sh" "$repo"
for phase in write restart recheck; do
    if ! "$run/Restarts" "$run/restart-data" "$phase" >> "$run/restarts.log" 2>&1; then failed=1; break; fi
done
if ! wait "$burn_pid"; then failed=1; fi
exit "$failed"
