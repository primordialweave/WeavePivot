# M0 native development baseline

The root Xcode project now builds a minimal SwiftUI/AppKit shell: native menu-bar entry, one reusable Hub window, Settings window and Quit. It imports no PoC or feature/data/permission service. M1 acceptance and M2 promotion remain separate.

From repository root:

```bash
xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/m0/AppDerivedData build
open .build/m0/AppDerivedData/Build/Products/Debug/WeavePivot.app
python3 verify-m0.py
```

The application starts with only its SF Symbol menu-bar entry. Open WeavePivot or Settings from that entry. Cmd+O, Cmd+, and Cmd+Q are **app-local** menu equivalents, not a registered global shortcut. Closing either window keeps the menu-bar process running; Quit closes the shell windows/removes the status item and exits.

Settings selects system/English/Simplified Chinese for the running shell. Window/menu titles update live. Selection is currently memory-only for M0; no product preference persistence, clipboard retention or user/system setting is written. The Hub is a basic shell, not Desk/Island or a fake material list. No logo/app-icon artwork is approved; the menu glyph is a standard SF Symbol.

Development configuration facts: provisional macOS14.4 common baseline (not the shell's technical minimum or ADR-007 release target), Swift5 language mode, local.weavepivot.development, ad-hoc signing/no team, unsandboxed, Debug get-task-allow=true. Release configuration also carries the local identity but **Release/distribution is not approved or tested**. ADR-007/008/009 stay unresolved.

`verify-m0.py --evidence-dir <directory>` chooses a report destination; default is ignored `.build/m0/evidence/`. It builds an ordinary Debug app in AppDerivedData, runs unhosted XCTest separately in TestDerivedData and keeps the raw xcresult locally. Xcode may inject testing entitlements into test products; the runner never uses those products as the ordinary app, and rejects unexpected ordinary-app entitlement keys. On this toolchain codesign requires `--xml` for machine-readable entitlements.

Automatic smoke is Debug-only and disables physical controls; injected native selectors check menu wiring, reuse, language, close and Quit. The owner records results before stopping its run loop, and an intentional failure control must exit1. These are not VoiceOver, physical keyboard/menu-click or M1 hardware acceptance. Three independent Debug launches provide short resource samples, not accepted performance budgets. [Report](../testing/reports/2026-11-17/M0-NATIVE-SHELL.md).

No third-party dependency/service, CI upload, login item, background installation, telemetry, clipboard/capture/file access or permission request was introduced. Build/test scripts read only repository/build metadata and filtered hardware fields. Manually launched app contains no private-data feature. No screenshot was captured/uploaded. Rollback is a focused commit revert; ignored build/xcresult artifacts may be removed independently.
