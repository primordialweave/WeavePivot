# WeavePivot handoff

## 2026-11-17 — first isolated POC-NOTCH slice

Read this file before the next task, then follow AGENTS.md's document order. This handoff did not exist when the first PoC started. At the end of that first slice, only `poc/notch-window/` existed; later progress and the M0 root development shell are recorded below.

- Run/build instructions: `poc/notch-window/README.md`.
- Actual results and limits: `docs/testing/reports/POC-NOTCH-2026-11-17.md`.
- Physical/manual coverage: `poc/notch-window/TEST_CHECKLIST.md`. Automated injected events are not real pointer/VoiceOver/Spaces tests.
- ADR-007 minimum OS, ADR-008 distribution/sandbox and ADR-009 retention are unresolved. Experimental macOS 12.0 floor and local ad-hoc bundle ID do not decide production settings.
- At the end of the first slice, POC-CLIP and POC-CAP had not started. See later progress below. M2 requires M1 findings review and annotated Island states; no promotion is authorized by compilation alone.

## Pitfalls to preserve

1. **Coordinates are points.** Actual internal display reports 1512×982pt, 2× backing scale; `visibleFrame.maxY` is 949 while the notch lower edge is 950. Never multiply panel frames by scale or infer notch pixels from a screenshot. Verify both auxiliary top areas; an inset alone is insufficient. Dormant black strip may touch only the measured central gap. Interactive content stays below both menu/safe bounds.
2. **Foundation alone did not expose all CGRect helpers with this SDK.** Geometry source/tests explicitly import public CoreGraphics for `maxY`, `intersection`, etc. Reject nonfinite origin/size and overflowed `maxX/maxY`; do not order an invalid `.zero` panel front.
3. **Timer adapters need their own stale defense.** Apply event and display changes before synchronizing timers against final generation. Re-arm pending hover after task/focus changes; preserve valid timers on no-op events; include child/pointer/focus/drag guards. Reject queued stale callbacks before clearing adapter bookkeeping. Pure state-machine tests cannot catch adapter cancellation errors.
4. **44pt compact/result windows require single-row layout.** Use 28pt controls and 8pt vertical padding. Success state is a single row; expanded/error have scroll content. Do not place three content rows in a 44pt panel or claim geometry tests certify visual layout.
5. **NSStatusItem has a system window.** Counting every visible `NSApp.windows` entry as a feature panel causes a false failure. Count visible `IslandPanel` instances and retain total-window diagnostics separately. The initial failed smoke log is retained rather than rewritten as a pass.
6. **Native exit status alone was insufficient.** `NSApplication.terminate` exits before the harness's main return and can produce process exit 0 despite failed checks. Smoke mode now stops/wakes its run loop and returns the check exit status. `verify.py` additionally requires one nonempty summary with passed=total, failed=0, skipped=0.
7. **SwiftPM resources belong in app Resources.** This Xcode/SwiftPM resource accessor searches `Bundle.main.resourceURL`; putting a `.bundle` in `Contents/MacOS` caused ad-hoc signing to reject an unsigned nested component. Inspect the actual generated accessor when toolchain behavior changes. Bundle resources now use `Contents/Resources`, validated by strict codesign.
8. **No private-data fixtures.** The notch spike did not read clipboard/screens or change system settings. Later clipboard/capture validation must exclude private content, use local synthetic fixtures and public point-of-use consent. Diagnostics exclude hardware serial/UUID and other apps' identity. A self-process synthetic screenshot is not a reason to upload images or collect desktop contents.
9. **Live desktop input and injected events must be separated.** A repeat run recorded 49/51 checks, missing the first injected hover and an original-frontmost comparison made several seconds later. Real tracking/clicks were active during injection, so causality was ambiguous; do not label it a platform focus bug or rewrite the failure. Smoke now ignores real mouse input/monitors and compares frontmost immediately around passive completion. Manual mode is unchanged and still requires physical testing. The earlier failing run remains in `native-smoke-interference.jsonl`.

## Next work

Complete the manual notch/notch-free and system-state matrix, retaining unavailable tests as Not run. If optical integration fails, ask the maintainer to accept an ADR fallback before production promotion. Continue M1c in its isolated capture/privacy scope after the M1b evidence below; retention experiments must not invent ADR-009 product defaults. Maintain local, sanitized evidence and exact test counts.

## 2026-11-17 — POC-CLIP continuation

`poc/clipboard/README.md` and `docs/testing/reports/2026-11-17/POC-CLIP.md` describe the second experiment. Final M1b XCTest:61/61; three independent named-board self-tests:38/38 each; separate cache write/clear/empty processes each pass. Overall M1b **Not verified**: no general access, real privacy prompt, cross-app source exclusion or accepted resource budget. Named board success is not a general permission result. Actual source attribution stays unknown; no system clipboard or preferences changed.

Pitfalls from M1b:

- RTF can advertise synthesized UTF-8/UTF-16 plain-text types whose conversion data is nil. Prefer original opaque RTF/HTML bytes; don't invoke HTML/RTF renderers or claim all providers are supported. Targeted initial failure remains in evidence.
- Bound both per-item and accepted batch payloads; history limits only apply after platform reads. NSPasteboard's initial data/metadata allocation can precede the guard, so this is not a hard pre-read memory cap.
- A Task's `while let self` retains its owner through sleep. Use weak lookup around each suspension and cancel on deinit; released-observer regression now verifies no retained polling loop.
- Pause must precede payload read. Resume and Clear must rebase changeCount, skipping paused/current unchanged contents. Unknown-source policy must come from the same history configuration used for admission.
- `swift build --show-bin-path` must run with cwd at the PoC Package.swift. Capturing subprocess output without the cwd caused path-discovery failure despite successful build.
- Cache reload in a new actor is not a process restart. verify.py now runs distinct write/clear/empty processes in its own temporary fixture directory. Atomic rename/blob fsync is not power-loss durability or multiwriter transaction proof.
- Cache owns UUID blobs/index only. Do not delete unknown/symlink/hardlink files to force a zero result. load checks blob digest, then domain restore checks fingerprint/policy. Existing UUID payload bytes remain immutable until index commit.

M1c's completed isolated evidence is recorded below. No M2/M3 promotion is approved.

## 2026-11-17 — POC-CAP continuation and geometry regression

`poc/screen-capture/README.md` and `docs/testing/reports/2026-11-17/POC-CAP.md` record M1c. Final30 XCTest passed; native current-process runs20/20 each of3 launches; negative control correctly returned exit1 (expected). Actual capture128×96pt→256×192px at2×, four quadrant crops validated, white32×24pt crop→64×48px PNG named-copy/temp-save passed. Preflight was true; no permission was requested or changed. Desktop selection, false/denied/revoked permission, real mixed DPI/VoiceOver remain **Not run**, overall **Not verified**.

Public `SCShareableContent.currentProcess` is14.4+ and redacted for self-process content. Automatic validation matches exact windowID and owning PID, never falls back to desktop/another app. Preflight true here does not prove the SDK capability works under false/denied preflight. Full fixture capture followed by CGImage crop avoids guessing independent-window sourceRect coordinates; desktop sourceRect code still needs real crop tests.

Additional pitfalls:

- CGRect convenience `.width/.height` can normalize negative raw sizes; display validation must inspect `size.width/size.height`. This also affected M1a: corrected and added negative raw frame/visibleFrame regression; **34/34 XCTest passed**. New logs/hashes live in `docs/testing/reports/2026-11-17/poc-notch-geometry-regression/`; original33-test/native51 evidence stays archived and refers to its earlier source snapshot.
- Explicit `CGFloat.infinity/nan` avoids overloaded CGRect initializer ambiguity. Likewise convert pixel Int width/height to CGFloat when constructing a rectangle with CGFloat origins.
- SCK sourceRect/contentRect are points, width/height/destinationRect are pixels; use filter.pointPixelScale and preserve global negative origins. Don't substitute SCDisplay point sizes for physical pixels.
- A single-shot screenshot has no public stop API. Check cancellation before/after content enumeration and before invoking capture, then gate late results before retention/export. Pure session cancellation is not a live model/SDK race test.
- Automatic last-window close must not call NSApplication.terminate before main returns harness status. Negative control now checks actual exit1; missing/failing summaries are rejected independently.
- Manual Copy uses currentHostOnly; do not opt screenshot payloads into Universal Clipboard. Auto copy uses a unique named board, Save uses only own temporary fixture, and no PNG/image is uploaded/committed.
- Force-kill/power-loss/temp-residual recovery, large-image/energy measurements and full visual/accessibility QA have not run. Do not promote this PoC or count product release gates passed.

Next: review/manual M1a notch/system matrix, M1b general/privacy/source behavior, M1c desktop/permissions/mixed-DPI. ADR-007/008/009 remain unresolved. Use runnable PoCs and preserve user/system state; no M2 production promotion without the required evidence/review.

## 2026-11-17 — M0 root Xcode development shell

Root `WeavePivot.xcodeproj`, `WeavePivot/App/`, string catalog and `Tests/Unit/` now exist. See `docs/engineering/M0_NATIVE_BASELINE.md` and `docs/testing/reports/2026-11-17/M0-NATIVE-SHELL.md`. Final Xcode Debug build/test passed; unhosted xcresult12/12, native25/25 each of3 launches, expected negative-control exit1, zero remaining process. Local M0 build/launch-quit gate Pass; no release/CI/M1/M2 acceptance follows from it.

Temporary config:14.4 common dev floor (not shell API minimum/product target), local.weavepivot.development/ad-hoc/no team/no sandbox, Debug get-task-allow=true. ADR-007/008/009 unchanged. App contains lifecycle/menu/basic Hub+Settings only, no PoC/Features/data/permission service. Language changes are memory-only and native titles update live; default follows system. App-local Cmd+O/Cmd+,/Cmd+Q are not a global shortcut.

Pitfalls:

- Xcode test steps can inject broad **testing-only** entitlements into their app copy. Never smoke/distribute that copy as the ordinary development app. `verify-m0.py` builds AppDerivedData and TestDerivedData separately and rejects unexpected ordinary-app entitlement keys.
- On this toolchain codesign entitlement output defaults to a human tree. Use `--xml` before parsing with plistlib; the initial parsing failure was corrected.
- Stop the smoke run loop only after the async harness result reaches its owner. The Quit selector cleans state/windows/status first; owner sets exitCode then finishAutomation. Do not infer a pass from launch/exit alone.
- Pure ShellState is compiled directly into an unhosted test target. No TEST_HOST/app dependency; xctest success is not a hosted SwiftUI launch result.
- Xcode emitted CoreSimulator1171.7.0 vs1174.21.0 and IDE diagnostics/AppIntents notices. All12 macOS XCTest cases passed; no simulator/toolchain repair, macOS12 runtime or warning-free environment claim. Keep notices in the report.
- `NSApp.mainMenu` and ordinary closed-window caches may survive until process shutdown. Report visible windows/status removed and final process exit; do not claim every object deallocated inside Quit.

Next remains approved M1/manual matrices and annotated Island input before M2. Final release identity/target/channel, CI service choice and product preference/data policies remain open. No automatic user-content upload or production promotion.

## 2026-11-17 — Remaining PoC issue review

Read-only source/report review found and reproduced an **unfixed multi-representation fallback gap** in `poc/clipboard/Sources/ClipboardPlatform/PasteboardReader.swift`: it selects the first advertised candidate and rejects the whole item when that representation is empty/unreadable/invalid, without trying another valid representation.

Actual probe: isolated temporary SwiftPM executable using current reader/history source, `NSPasteboard.withUniqueName()`, a zero-byte PNG representation plus a valid synthetic2×2 TIFF (226 bytes). Process exit0; PNG bytes0, TIFF bytes226; reader result `skipped(unreadableData)`. No general pasteboard, real image, user document or system setting was accessed. Temporary probe directory/board were cleaned. This is an observed compatibility gap, not a new passing XCTest or a real cross-app acceptance result. Implementation was not changed by this review.

Before promoting clipboard code, add valid-representation fallback while preserving sensitive/source/byte-budget gates, and a regression that accepts the valid TIFF instead of dropping the item. Existing RTF-priority fix is not a generic fallback solution. Other remaining gates still include physical notch/system behavior, general clipboard privacy/source/rapid-copy limitations, desktop screenshot permission/mixed-DPI/cancel flow, crash durability and long-run/accessibility/distribution coverage; Not run is not a proven bug.
