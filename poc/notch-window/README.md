# POC-NOTCH — isolated native window experiment

M1a, linked requirements **ISL-01, ISL-02, A11Y-01**, plus the limited menu-entry portion of CORE-01 and diagnostic privacy SEC-01. This SwiftPM project is separate from the shipping app. M0's production Xcode project, global shortcut registration and clipboard/capture/Desk are outside this slice.

## Objective and limits

Test a public-API, nonactivating `NSPanel` hosting SwiftUI at the top of an actual display. Keep task execution separate from visible presentation. Use the measured auxiliary top areas to establish a camera gap; no private notch API, screenshot-based geometry or physical-notch modification.

On verified gap geometry, dormant/awake use an 8pt black strip directly below the gap. The width comes from `NSScreen.auxiliaryTopLeftArea` / `auxiliaryTopRightArea`. All compact/expanded/result/error controls are below both menu/safe-area boundaries with an 8pt margin. Unknown geometry uses an experimental detached capsule; invalid geometry draws no panel. `notchAdjacent` is a placement label, **not optical-fusion acceptance**. Forced capsule mode on the internal screen is not a notch-free hardware test.

Provisional experiment deployment floor: **macOS 12.0** because the safe-area/auxiliary-area APIs are available there. Only the OS listed in the report has been tested. ADR-007 remains unresolved. Swift tools 5.9 manifest, Swift 5 language mode, Apple frameworks only; no third-party dependencies.

## Run

From the repository root:

```bash
swift test --package-path poc/notch-window
bash poc/notch-window/build.sh
open poc/notch-window/output/NotchWindowPoC.app
```

The menu-bar SF Symbol opens compact/expanded, toggles the experimental capsule, or quits. Click the black strip to open, use Expand for task/drag fixtures, and Esc to dismiss. Synthetic tasks finish after two seconds and have a separate Cancel action. Only explicit invocation makes the panel key. A local/global mouse-down monitor attempts outside-click dismissal; actual mouse behavior still needs the manual checklist.

Drag the synthetic "Test material" label. The target checks plain-text UTType only; it never calls provider content-loading APIs, imports data or retains incoming contents. File/image types are unsupported. This validates a presentation experiment, not Desk import/export.

For reproducible local evidence:

```bash
python3 poc/notch-window/verify.py
```

By default logs go to ignored `output/evidence/`. `--evidence-dir <directory>` chooses a reviewed report location. The runner executes XCTest, release build, strict ad-hoc signature validation and three independent native smoke launches. Each launch has three three-second idle intervals. It rejects nonzero exit codes, missing/zero-count summaries, failed or skipped checks. Generated application files remain in ignored `output/`.

Smoke mode ignores real mouse input and omits real mouse monitors so injected events cannot race desktop activity. The manual application enables normal tracking/monitors. The smoke's frontmost comparison brackets the passive completion event; it cannot prove focus behavior throughout an unrelated multi-second desktop session.

## Public APIs, permissions and data

- AppKit: NSApplication, NSStatusBar/NSStatusItem/NSMenu, NSPanel, NSHostingView, NSTrackingArea, NSEvent mouse monitors and injected window key events, NSAnimationContext.
- Display: NSScreen frame/visibleFrame/safeAreaInsets/backingScaleFactor/auxiliary top areas, coordinate conversion; NSApplication screen notification, NSWorkspace active-Space/wake/accessibility notifications.
- SwiftUI: native Button/Label/ScrollView/FocusState, system semantic material/colors, localized English and Simplified Chinese labels, UTType/NSItemProvider for synthetic/type-only drag experiments.
- Measurement: public Darwin `getrusage` and Mach `task_info` for process CPU/resident memory.
- No Screen Recording, Accessibility, Input Monitoring, file access or network permission is requested. No screen capture, clipboard read, user-file read, telemetry, login item or background agent. Mouse monitor availability and no-prompt behavior require target-OS testing; no permission bypass is attempted.
- Local ad-hoc bundle ID `local.weavepivot.poc.notch-window`, no team, no entitlements, no sandbox. This identity is experimental, not a product signing choice or MAS claim. Diagnostic JSON stores only geometry, settings booleans, check results and resource numbers. Hardware serial/UUID and frontmost app identity are excluded.
- State/task history lives in process memory and disappears on exit. No product retention default is selected.

## Evidence and remaining risks

[Dated report](../../docs/testing/reports/POC-NOTCH-2026-11-17.md) records **implemented / compiled / automatically tested / hardware verified** separately. [Manual checklist](TEST_CHECKLIST.md) covers interaction and missing hardware. No screenshot has been captured or uploaded. A native window smoke check with injected events cannot certify hover boundaries, optical fusion, VoiceOver, Spaces or fullscreen behavior.

No code is promoted into production. Approved annotated geometry/prototypes, real notch-free hardware and the untested system-state matrix remain prerequisites for M2. The global shortcut experiment is deferred; the menu-bar entry is the present alternative. No accepted ADR is rewritten by this PoC.

Rollback: quit the PoC via its menu; remove only its ignored build/output artifacts if desired. Revert the focused PoC commit to remove source/docs. No user/system preferences or retained user data need restoring.
