#!/bin/bash
# Negative controls for the 2026-11-25 slice: formal bundle identifier + Observation migration.
#
#   bash docs/testing/reports/2026-11-25/m2-bundle-observable/supplementary-checks/run.sh
#
# Every planted change is made in a throwaway copy under .build/m0/scratch/; the working tree is
# only read. N1 and P1 launch the copy's app once each with --smoke (shell windows appear briefly).
set -u
ROOT=$(git -C "$(dirname "$0")" rev-parse --show-toplevel) || exit 2
cd "$ROOT" || exit 2
SCRATCH=.build/m0/scratch/supplementary
rm -rf "$SCRATCH"; mkdir -p "$SCRATCH"
DEST='platform=macOS,arch=arm64'
steps=0; unexpected=0

fingerprint() { cat WeavePivot/App/*.swift Tests/Unit/*.swift WeavePivot.xcodeproj/project.pbxproj verify-m0.py | shasum -a 256 | cut -d' ' -f1; }
before=$(fingerprint)
copy() { mkdir -p "$SCRATCH/$1"; cp -R WeavePivot WeavePivot.xcodeproj Tests verify-m0.py "$SCRATCH/$1"/; }
expect() {
    steps=$((steps + 1))
    local observed=pass; [ "$2" -ne 0 ] && observed=fail
    if [ "$observed" = "$1" ]; then echo "  -> exit $2, as expected ($1)"
    else echo "  -> exit $2, UNEXPECTED (wanted $1)"; unexpected=$((unexpected + 1)); fi
}
# smoke <copy>: builds the copy and runs its smoke once; prints the failed checks and the result line.
smoke() {
    ( cd "$SCRATCH/$1" || exit 2
      xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination "$DEST" \
          -derivedDataPath dd build > build.log 2>&1 || { grep -E "^/.*: error: " build.log | sort -u | cut -c1-200 | sed 's/^/    /'; exit 65; }
      dd/Build/Products/Debug/WeavePivot.app/Contents/MacOS/WeavePivot --smoke > smoke.jsonl 2>&1; code=$?
      grep -E '"status":"fail"|"rendering"|"total"' smoke.jsonl | cut -c1-150 | sed 's/^/    /'
      exit $code )
}

echo "P1  The migrated shell as it is in the working tree (expected: pass, 27 of 27)"
copy p1; smoke p1; expect pass $?

echo "N1  Observation broken: the observed 'state' property marked @ObservationIgnored (expected: fail, only the two view checks)"
copy n1
sed -i '' 's/^    private(set) var state = ShellState()$/    @ObservationIgnored private(set) var state = ShellState()/' "$SCRATCH/n1/WeavePivot/App/ApplicationController.swift"
[ "$(grep -c '@ObservationIgnored private(set) var state' "$SCRATCH/n1/WeavePivot/App/ApplicationController.swift")" = 1 ] || { echo "  -> PLANT DID NOT APPLY"; unexpected=$((unexpected + 1)); }
smoke n1; expect fail $?

echo "N2  verify-m0.py with the Debug app identifier put back to the M0 one (expected: fail before any build)"
copy n2
python3 - "$SCRATCH/n2/WeavePivot.xcodeproj/project.pbxproj" <<'EOF'
import pathlib, sys
path = pathlib.Path(sys.argv[1]); text = path.read_text(); needle = "PRODUCT_BUNDLE_IDENTIFIER = com.willxue.pw.weavepivot;"
assert text.count(needle) == 2
path.write_text(text.replace(needle, "PRODUCT_BUNDLE_IDENTIFIER = local.weavepivot.development;", 1))
EOF
( cd "$SCRATCH/n2" && python3 verify-m0.py --evidence-dir evidence 2>&1 | sed 's/^/    /'; exit "${PIPESTATUS[0]}" ); expect fail $?
echo "    build log written: $([ -f "$SCRATCH/n2/evidence/build.log" ] && echo yes || echo no)"

echo "N3  verify-m0.py with the tests identifier changed in Release only (expected: fail before any build)"
copy n3
python3 - "$SCRATCH/n3/WeavePivot.xcodeproj/project.pbxproj" <<'EOF'
import pathlib, sys
path = pathlib.Path(sys.argv[1]); text = path.read_text(); needle = "PRODUCT_BUNDLE_IDENTIFIER = com.willxue.pw.weavepivot.tests;"
assert text.count(needle) == 2
second = text.index(needle, text.index(needle) + 1)
path.write_text(text[:second] + "PRODUCT_BUNDLE_IDENTIFIER = com.example.tests;" + text[second + len(needle):])
EOF
( cd "$SCRATCH/n3" && python3 verify-m0.py --evidence-dir evidence 2>&1 | sed 's/^/    /'; exit "${PIPESTATUS[0]}" ); expect fail $?

after=$(fingerprint)
echo "working tree sources unchanged by this script: $([ "$before" = "$after" ] && echo yes || echo NO)"
echo "leftover WeavePivot processes: $(pgrep -x WeavePivot | wc -l | tr -d ' ')"
echo "steps: $steps, unexpected: $unexpected"
rm -rf "$SCRATCH"
[ "$unexpected" -eq 0 ] && [ "$before" = "$after" ]
