#!/bin/bash
# Negative controls for the 2026-11-25 design-token slice. Unit tests only: no app is launched.
#   bash docs/testing/reports/2026-11-25/m2-design-tokens/supplementary-checks/run.sh
# Every planted change is made in a throwaway copy under .build/m0/scratch/.
set -u
ROOT=$(git -C "$(dirname "$0")" rev-parse --show-toplevel) || exit 2
cd "$ROOT" || exit 2
SCRATCH=.build/m0/scratch/supplementary; rm -rf "$SCRATCH"; mkdir -p "$SCRATCH"
steps=0; unexpected=0
fingerprint() { cat WeavePivot/DesignSystem/Tokens/*.swift Tests/Unit/*.swift WeavePivot.xcodeproj/project.pbxproj | shasum -a 256 | cut -d' ' -f1; }
before=$(fingerprint)
copy() { mkdir -p "$SCRATCH/$1"; cp -R WeavePivot WeavePivot.xcodeproj Tests "$SCRATCH/$1"/; }
# plant <copy> <file> <old> <new>: exact, single replacement or the step is void.
plant() { python3 - "$SCRATCH/$1/$2" "$3" "$4" <<'PY' || { echo "  -> PLANT DID NOT APPLY"; unexpected=$((unexpected + 1)); }
import pathlib, sys
path = pathlib.Path(sys.argv[1]); text = path.read_text()
assert text.count(sys.argv[2]) == 1, text.count(sys.argv[2])
path.write_text(text.replace(sys.argv[2], sys.argv[3]))
PY
}
# tests <copy> <expected failing test names, space separated; empty = all pass>
tests() {
    steps=$((steps + 1))
    ( cd "$SCRATCH/$1" && xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath dd test > test.log 2>&1 )
    local summary failed
    summary=$(grep -E "Executed [0-9]+ tests" "$SCRATCH/$1/test.log" | tail -1 | sed -E 's/^[[:space:]]*//; s/ in [0-9.]+ .*//')
    failed=$(grep -o -E "Test Case '-\[WeavePivotTests\.[A-Za-z]+ [A-Za-z0-9]+\]' failed" "$SCRATCH/$1/test.log" | sed -E "s/.* ([A-Za-z0-9]+)\]' failed/\1/" | sort -u | tr '\n' ' ' | sed 's/ $//')
    echo "    $summary"; echo "    failing tests: ${failed:-none}"
    if [ "$failed" = "$2" ] && [ -n "$summary" ]; then echo "  -> as expected"; else echo "  -> UNEXPECTED (wanted: ${2:-none})"; unexpected=$((unexpected + 1)); fi
}
echo "P1  The working tree as it is (expected: all pass)"
copy p1; tests p1 ""
echo "N1  Bridge: dark detection inverted"
copy n1; plant n1 WeavePivot/DesignSystem/Tokens/WeaveTokenBridge.swift "== .darkAqua" "== .aqua"; tests n1 "testDynamicBridgedColorFollowsTheDrawingAppearance"
echo "N2  Bridge: fixed colour ignores the contrast setting"
copy n2; plant n2 WeavePivot/DesignSystem/Tokens/WeaveTokenBridge.swift "let value = value(appearance, contrast: contrast)" "let value = value(appearance, contrast: .standard)"; tests n2 "testFixedBridgedColorsEqualTheTokenValues"
echo "N3  Notch surface made dark grey in dark mode (ADR-015)"
copy n3; plant n3 WeavePivot/DesignSystem/Tokens/WeaveColorTokens.swift "case .surfaceNotchPure: (0x000000, 0x000000," "case .surfaceNotchPure: (0x000000, 0x0B1714,"; tests n3 "testNotchSurfaceIsOpaqueBlackInEveryAppearance"
echo "N4  Secondary text lightened in light mode (a new AA shortfall, on the card surface)"
copy n4; plant n4 WeavePivot/DesignSystem/Tokens/WeaveColorTokens.swift "case .textSecondary: (0x607B78," "case .textSecondary: (0x6F8A87,"; tests n4 "testTextTokensMeetAAOnEverySurfaceExceptTheKnownShortfalls"
echo "N5  Secondary text darkened in light mode (a known shortfall disappears; the pinned list must be updated)"
copy n5; plant n5 WeavePivot/DesignSystem/Tokens/WeaveColorTokens.swift "case .textSecondary: (0x607B78," "case .textSecondary: (0x4F6966,"; tests n5 "testTextTokensMeetAAOnEverySurfaceExceptTheKnownShortfalls"
echo "N6  Collapse duration changed to 200 ms (ADR-012 says 180)"
copy n6; plant n6 WeavePivot/DesignSystem/Tokens/WeaveMetricTokens.swift "        case .collapse: 180" "        case .collapse: 200"; tests n6 "testMotionDurationsMatchADR012"
echo "N7  The retired neon green used as the hover colour"
copy n7; plant n7 WeavePivot/DesignSystem/Tokens/WeaveColorTokens.swift "case .jadeHover: (0x4FB08E," "case .jadeHover: (0x27E684,"; tests n7 "testNoTokenUsesTheRetiredNeonGreen"
after=$(fingerprint)
echo "working tree sources unchanged by this script: $([ "$before" = "$after" ] && echo yes || echo NO)"
echo "steps: $steps, unexpected: $unexpected"
rm -rf "$SCRATCH"
[ "$unexpected" -eq 0 ] && [ "$before" = "$after" ]
