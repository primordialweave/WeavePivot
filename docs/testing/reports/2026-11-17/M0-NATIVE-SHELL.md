# M0 — native Xcode shell execution

2026-11-17. **Development build/launch-quit gate: Pass.** Root native shell is implemented/compiled/automatically tested and launched/quit on a real Mac. This does not complete release configuration, CI, global shortcut, full CORE-01 accessibility or M1/M2 acceptance.

Requirements: limited **CORE-01** lifecycle/menu entry; app-local command equivalents and localizable controls. Input: AGENTS, Vision/PRD/FEATURE_MATRIX, DESIGN_SYSTEM/INTERACTION_SPEC, ASSET_INVENTORY, ARCHITECTURE, REPOSITORY_STRUCTURE, EXECUTION_CHECKLIST/DEVELOPMENT_PLAN, ADR-001/007/008/011 and HANDOFF. No approved Island annotations or M1 approval existed, so no Island/PoC code was promoted.

## Actual environment / development configuration

MacBook Pro Mac16,8, M4 Pro/12 cores/24GB; macOS27.0.1 build26A434, Xcode27.2 build27B52, Swift6.4.2 compiler in Swift5 mode. Tested architecture arm64. [Environment](m0-shell/environment.json) omits hardware serial/UUID. [Source hashes](m0-shell/source-sha256.json) identify final code on base354bf88; the base alone is not this implementation.

Two Xcode targets only: WeavePivot app and unhosted WeavePivotTests. Tests compile the same pure ShellState source, with no TEST_HOST/App launch dependency. Root layout follows the canonical M0 creation policy; AppKit owns lifecycle/status/window operations and SwiftUI hosts basic shell/Settings controls.

Temporary14.4 deployment floor is a shared local development baseline, **not the shell's technical API minimum or approved product minimum**. Bundle local.weavepivot.development; generated Info.plist/LSUIElement=true; ad-hoc/no team; no sandbox;0.0.1/1. Ordinary Debug app has only **com.apple.security.get-task-allow=true**. These are measured development facts, not final bundle/channel/team/entitlement choices. Release/older OS/MAS/notarization Not run; ADR-007/008/009 remain unresolved.

## Commands and evidence

Final command from repository root:

```bash
python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-17/m0-shell
```

Completed **exit0**. Exact build command:

```bash
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/m0/AppDerivedData build
```

Test command uses the same project/scheme/Debug/destination, but **.build/m0/TestDerivedData** and a unique local `-resultBundlePath` recorded in environment.json. The raw xcresult stays ignored/local; `xcrun xcresulttool get test-results summary --path <that bundle>` supplies filtered actual counts.

| Check / command | Actual result | Evidence |
|---|---|---|
| Xcode Debug build | exit0, ordinary native app compiled | [build.log](m0-shell/build.log) |
| Xcode unhosted test | **12/12 passed,0 failed,0 skipped,0 expected failures**, result Passed | [tests.log](m0-shell/tests.log), [xcresult summary](m0-shell/test-summary.json) |
| `codesign --verify --strict --verbose=2 <ordinary app>` | exit0 | [signature](m0-shell/signature.log) |
| `codesign -d --entitlements - --xml <ordinary app>` | exit0; only Debug get-task-allow | [entitlements](m0-shell/entitlements.log), [parsed keys](m0-shell/entitlements-summary.json) |
| `<ordinary app>/Contents/MacOS/WeavePivot --smoke` ×3 processes | Each **25/25 passed,0 failed/skipped,exit0** | [run1](m0-shell/native-run-1.jsonl), [run2](m0-shell/native-run-2.jsonl), [run3](m0-shell/native-run-3.jsonl) |
| same executable `--negative-control` | Expected intentional total1/failed1 and **exit1**, runner accepted the control | [negative control](m0-shell/negative-control.jsonl) |
| `pgrep -x WeavePivot` afterward | exit1,zero matching processes (expected) | [cleanup](m0-shell/process-cleanup.log) |

Source hashes/script syntax also checked. App-local build/physical execution uses the app path documented in [M0_NATIVE_BASELINE.md](../../../engineering/M0_NATIVE_BASELINE.md). No CI or external test service was started.25 repeated assertions are not75 unique acceptance cases. Preliminary initial-native-smoke log is an earlier run, not final source-snapshot evidence.

## Observed native behavior and limits

Status item/SF Symbol created, no shell window on passive launch. Native target/action Open creates one visible Hub and repeated Open reuses it. Settings target/action similarly reuses its window. Cmd+,/Cmd+Q equivalents preserved; English and Chinese native menu/window titles update without restarting. Close hides a window without terminating the menu process; reopening uses the same instance. Native injected Quit stops state, removes status item, closes visible ShellWindow instances, then the smoke owner records exit status and stops/wakes the run loop. Process exits afterward; NSApp.mainMenu may live until process end, so no claim that every object deallocates inside Quit.

TestLevel boundaries:

- CORE-01 native construction/launch/close/quit components executed. Physical status-menu mouse clicks and app-focused key dispatch **Not run**; sendAction injection is not a physical click. Global shortcut registration/conflict/remap CORE-02 **Not run**.
- Language is in-memory M0 state only, not finalized preference persistence. No fake feature tiles/counts, Desk assets or Island geometry.
- Native/localized labels and menu equivalents exist; VoiceOver tree/order, high contrast/scaling, both appearances and keyboard-only visual review **Not run**.
- No screenshot or uploaded visual evidence. Final artwork/prototype comparison **Not run**.
- M1 privacy/system/hardware matrices remain Not verified; M2 approved findings/annotations still absent. No automatic permission, user-data collection or feature promotion.

## Short resource baseline

3 independent Debug launches,3 idle intervals each after opening/closing shell windows:9 samples, actual3.001–3.200s. getrusage CPU deltas plus Mach resident memory; [summary](m0-shell/resource-summary.json):

| Metric | Minimum | Median | Maximum |
|---|---:|---:|---:|
| Process CPU | 0.0058% | 0.0503% | 1.4571% |
| Resident memory | 91.03MiB | 91.25MiB | 91.38MiB |

Debug SwiftUI initialization/cache remains part of these short measurements. No acceptable-budget, leak-free, p95 or Release claim. Wakeups/GPU/energy/Instruments/long-run/startup latency Not run. Numeric release budgets still need review.

## Environment notices and corrected validation pitfalls

Xcode emitted **CoreSimulator1171.7.0 older than1174.21.0**, simulator support disabled; macOS build/tests still exited0 with12 passed. Also IDELaunchSession diagnostics completion warning and AppIntents metadata extraction skipped (no AppIntents dependency). These notices are retained; this is not an iOS simulator acceptance or a claim of warning-free toolchain. No system framework/Xcode repair was attempted.

Xcode tests temporarily injected read-root/mach-lookup testing entitlements into testing products. Ordinary app and tests now have separate DerivedData; only the ordinary app is smoked/signed-checked, and unexpected entitlement keys fail verification. On this macOS, codesign display default is human-readable; `--xml` is required for plist parsing. The initial parser failure was corrected before final full runner success.

Quit's automatic process stop is deferred until the harness result reaches the owner; this avoids zero exits before a failed async result is stored. Negative control verifies failure status. Automatic UI/menu items are disabled while target/actions are injected, preventing real desktop input from racing smoke. Unhosted tests avoid asserting a hosted SwiftUI scene/window launch from XCTest.

## Changes, privacy, review and rollback

Created root WeavePivot.xcodeproj/shared scheme, WeavePivot/App nine sources, Localizable.xcstrings, Tests/Unit/ShellStateTests.swift, root .gitignore/verify-m0.py, this report/evidence and M0 run guide. App includes pure lifecycle state, native menu/window adapters, localizer and Debug-only smoke/metrics. No PoC/Features/Core data module/dependency, clipboard/capture/file/permission/network service, telemetry/login item/background installation was introduced. Source reads only own bundle resources; script reads source/build metadata and filtered hardware fields. No user/system preference persistence or private content upload.

Development configuration facts are recorded separately in DECISIONS without accepting ADR-007/008/009. No production signing/retention or interaction semantics changed. Maintainer/visual/accessibility approval pending; local M0 gate Pass does not authorize M2 or release. CI is not wired in this local slice; selecting an external service/runner remains a separate task requiring documented data/cost scope.

Rollback: revert the focused M0 commit; ignored build/test artifacts may be removed independently. No user document store, credential or system/TCC configuration was changed. Manually opened shell contains only local language state and no data feature.
