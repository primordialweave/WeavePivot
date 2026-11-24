#!/bin/bash
# Supplementary checks for the 2026-11-25 slice: deployment target 26.0 + Swift 6 language mode.
#
#   bash docs/testing/reports/2026-11-25/m2-shell-swift6/supplementary-checks/run.sh > output.log 2>&1
#
# P = positive check, N = negative control, G = known gap that nothing catches yet. Every planted
# change is made in a throwaway copy under .build/m0/scratch/; the working tree is only read. No
# app is launched: each step stops at compile time or at the baseline gate of verify-m0.py.
# Takes about three minutes.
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

# build <copy> <xcodebuild action> [setting overrides...]: prints the distinct compiler errors, returns xcodebuild's exit code.
build() {
    local name=$1 action=$2; shift 2
    ( cd "$SCRATCH/$name" || exit 2
      xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination "$DEST" \
          -derivedDataPath dd "$@" "$action" > "$action.log" 2>&1; code=$?
      grep -E "^/.*: error: " "$action.log" | sed "s|$ROOT/$SCRATCH/$name/||" | sort -u | cut -c1-240 | sed 's/^/    /'
      exit $code )
}

# expect <pass|fail> <exit code>
expect() {
    steps=$((steps + 1))
    local observed=pass; [ "$2" -ne 0 ] && observed=fail
    if [ "$observed" = "$1" ]; then echo "  -> exit $2, as expected ($1)"
    else echo "  -> exit $2, UNEXPECTED (wanted $1)"; unexpected=$((unexpected + 1)); fi
}

# planted <count> : a plant that did not apply makes the control meaningless.
planted() { if [ "$1" != "1" ]; then echo "  -> PLANT DID NOT APPLY (matched $1 times)"; unexpected=$((unexpected + 1)); fi; }

without_contract_test() {  # leaves the 12 tests that existed before this slice
    python3 - "$SCRATCH/$1/Tests/Unit/ShellStateTests.swift" <<'EOF'
import pathlib, sys
path = pathlib.Path(sys.argv[1]); text = path.read_text()
text = text[:text.index("    /// Swift 6 contract")].rstrip() + "\n}\n"
assert text.count("    func test") == 12, text.count("    func test")
path.write_text(text)
EOF
}
drop_sendable() {
    sed -i '' 's/^public struct ShellState: Equatable, Sendable {$/public struct ShellState: Equatable {/' "$SCRATCH/$1/WeavePivot/App/ShellState.swift"
    planted "$(grep -c '^public struct ShellState: Equatable {$' "$SCRATCH/$1/WeavePivot/App/ShellState.swift")"
}
bind_to_main_actor() {
    sed -i '' 's/^    public mutating func apply(/    @MainActor public mutating func apply(/' "$SCRATCH/$1/WeavePivot/App/ShellState.swift"
    sed -i '' 's/^final class ShellStateTests: XCTestCase {$/@MainActor final class ShellStateTests: XCTestCase {/' "$SCRATCH/$1/Tests/Unit/ShellStateTests.swift"
    planted "$(grep -c '^    @MainActor public mutating func apply(' "$SCRATCH/$1/WeavePivot/App/ShellState.swift")"
    planted "$(grep -c '^@MainActor final class ShellStateTests: XCTestCase {$' "$SCRATCH/$1/Tests/Unit/ShellStateTests.swift")"
}

echo "P1  The Release configuration of the working tree compiles (expected: pass)"
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Release -destination "$DEST" \
    -derivedDataPath "$SCRATCH/release-dd" build > "$SCRATCH/release.log" 2>&1; code=$?
grep -E "^/.*: (error|warning): " "$SCRATCH/release.log" | sed "s|$ROOT/||" | sort -u | cut -c1-240 | sed 's/^/    /'
binary="$SCRATCH/release-dd/Build/Products/Release/WeavePivot.app/Contents/MacOS/WeavePivot"
echo "    compiler flags: $(grep -o -E -- '-swift-version [0-9.]+|-target [a-z0-9_]+-apple-macos[0-9.]+' "$SCRATCH/release.log" | sort -u | tr '\n' ' ')"
echo "    architectures: $(xcrun lipo -archs "$binary" 2>&1)"
echo "    minos per slice: $(xcrun vtool -show-build "$binary" 2>&1 | awk '/minos/ {print $2}' | tr '\n' ' ')"
echo "    compiler warnings: $(grep -c -E "^/.*: warning: " "$SCRATCH/release.log")"
expect pass $code

echo "N1  An unprotected global variable is planted in the app (expected: fail, Swift 6 rejects it)"
copy n1
printf '\nvar plantedSharedCounter = 0\nfunc plantedBump() { plantedSharedCounter += 1 }\n' >> "$SCRATCH/n1/WeavePivot/App/ShellL10n.swift"
build n1 build; expect fail $?
echo "N1' The same planted source with SWIFT_VERSION=5.0 on the command line (expected: pass, Swift 5 does not check it)"
build n1 build SWIFT_VERSION=5.0; expect pass $?

echo "N2  ShellState loses Sendable; all 13 unit tests (expected: fail, the contract test stops compiling)"
copy n2; drop_sendable n2
build n2 build-for-testing; expect fail $?
echo "N2' The same planted change; only the 12 older tests (expected: pass, they do not notice)"
copy n2x; drop_sendable n2x; without_contract_test n2x
build n2x build-for-testing; expect pass $?

echo "N3  apply() bound to the main actor and the test class marked @MainActor; all 13 unit tests (expected: fail)"
copy n3; bind_to_main_actor n3
build n3 build-for-testing; expect fail $?
echo "N3' The same planted change; only the 12 older tests (expected: pass, they do not notice)"
copy n3x; without_contract_test n3x; bind_to_main_actor n3x
build n3x build-for-testing; expect pass $?

echo "N4  SWIFT_DEFAULT_ACTOR_ISOLATION=MainActor on the command line; only the 12 older tests (expected: fail)"
copy n4; without_contract_test n4
build n4 build-for-testing SWIFT_DEFAULT_ACTOR_ISOLATION=MainActor; expect fail $?

echo "G1  Known gap: default main-actor isolation set on the app target only; all 13 unit tests (expected: pass, nothing notices)"
copy g1
python3 - "$SCRATCH/g1/WeavePivot.xcodeproj/project.pbxproj" <<'EOF'
import pathlib, sys
path = pathlib.Path(sys.argv[1]); text = path.read_text(); needle = 'CODE_SIGN_IDENTITY = "-";'
at = text.index(needle, text.index("C00000000000000000000003 /* Debug */ = {"))
path.write_text(text[:at] + needle + "\n\t\t\t\tSWIFT_DEFAULT_ACTOR_ISOLATION = MainActor;" + text[at + len(needle):])
EOF
build g1 build-for-testing; code=$?
echo "    modules compiled with -default-isolation: $(grep -E -- '-default-isolation' "$SCRATCH/g1/build-for-testing.log" | grep -o -E -- '-module-name [A-Za-z]+' | sort -u | tr '\n' ' ')"
expect pass $code

echo "N5  verify-m0.py with the Release deployment target put back to 14.4 (expected: fail before any build)"
copy n5
python3 - "$SCRATCH/n5/WeavePivot.xcodeproj/project.pbxproj" <<'EOF'
import pathlib, sys
path = pathlib.Path(sys.argv[1]); text = path.read_text(); needle = "MACOSX_DEPLOYMENT_TARGET = 26.0;"
assert text.count(needle) == 2
second = text.index(needle, text.index(needle) + 1)
path.write_text(text[:second] + "MACOSX_DEPLOYMENT_TARGET = 14.4;" + text[second + len(needle):])
EOF
( cd "$SCRATCH/n5" && python3 verify-m0.py --evidence-dir evidence 2>&1 | sed 's/^/    /'; exit "${PIPESTATUS[0]}" ); expect fail $?
echo "    build log written: $([ -f "$SCRATCH/n5/evidence/build.log" ] && echo yes || echo no)"

echo "N6  verify-m0.py with OTHER_SWIFT_FLAGS = -swift-version 5 slipped into Debug (expected: fail after the build)"
copy n6
python3 - "$SCRATCH/n6/WeavePivot.xcodeproj/project.pbxproj" <<'EOF'
import pathlib, sys
path = pathlib.Path(sys.argv[1]); text = path.read_text(); needle = "ONLY_ACTIVE_ARCH = YES;"
assert text.count(needle) == 1
path.write_text(text.replace(needle, needle + '\n\t\t\t\tOTHER_SWIFT_FLAGS = "-swift-version 5";'))
EOF
( cd "$SCRATCH/n6" && python3 verify-m0.py --evidence-dir evidence 2>&1 | sed 's/^/    /'; exit "${PIPESTATUS[0]}" ); expect fail $?

echo "N7  verify-m0.py with a dylib built for 14.4 planted inside the built app (expected: fail at the binary check)"
copy n7
( cd "$SCRATCH/n7" || exit 2
  xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination "$DEST" \
      -derivedDataPath .build/m0/AppDerivedData build > prebuild.log 2>&1 || { echo "    prebuild failed"; exit 0; }
  echo 'int planted(void) { return 0; }' | xcrun clang -x c - -dynamiclib -mmacosx-version-min=14.4 \
      -o .build/m0/AppDerivedData/Build/Products/Debug/WeavePivot.app/Contents/MacOS/planted.dylib || { echo "    plant failed"; exit 0; }
  python3 verify-m0.py --evidence-dir evidence 2>&1 | sed 's/^/    /'; exit "${PIPESTATUS[0]}" ); expect fail $?

after=$(fingerprint)
echo "working tree sources unchanged by this script: $([ "$before" = "$after" ] && echo yes || echo NO)"
echo "leftover WeavePivot processes: $(pgrep -x WeavePivot | wc -l | tr -d ' ')"
echo "steps: $steps, unexpected: $unexpected"
rm -rf "$SCRATCH"
[ "$unexpected" -eq 0 ] && [ "$before" = "$after" ]
