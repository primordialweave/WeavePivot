# POC-CAP — M1c native verification

Date:2026-11-17. **Overall Not verified.** Native self-process screenshot/region crop/PNG copy/save is implemented and executed on a real Mac. Manual desktop region selection, true permission denied/revoked flows, mixed-DPI hardware and accessibility acceptance remain Not run. No shipping feature, OCR, Desk integration, production promotion or release-target decision.

Requirement **CAP-01** maps to TEST_PLAN **CAP-01..03**. Inputs: PRD/FEATURE_MATRIX, TECHNICAL_FEASIBILITY, TEST_PLAN, EXECUTION_CHECKLIST, REPOSITORY_STRUCTURE, ARCHITECTURE/DECISIONS, DESIGN_SYSTEM/INTERACTION_SPEC, ASSET_INVENTORY and HANDOFF. PROTO-CAP-01 remains unapproved; no screenshot-based UI-fidelity claim or generated poster.

## Environment / identity

MacBook Pro Mac16,8/M4 Pro/24GB, macOS27.0.1 build26A434, Xcode27.2 build27B52, Swift6.4.2 compiler/Swift5 mode/tools5.9. One internal1512×982pt notched2× display. Experimental app bundle `local.weavepivot.poc.screen-capture`, ad-hoc local signature, no team/entitlements/sandbox, macOS14.4 provisional floor for currentProcess API; older runtime/channel compatibility Not run. [environment.json](poc-capture/environment.json) excludes hardware serial/UUID.

Exact source is identified by [source-sha256.json](poc-capture/source-sha256.json) on base commit `0fc4d8e`; the base alone is not this new code. Source manifest was checked against tested final files.

## Public API and privacy boundary

Current SDK exposes SCScreenshotManager.captureImage at14.0 and SCShareableContent.currentProcess at14.4. The latter returns redacted content available to the current process under the documented self-process boundary. The automatic target must match **exact fixture windowID and own PID**, with UInt32 validation; no first-window/display fallback. Its opaque borderless128×96pt content is hardcoded white/black/red/blue quadrants. Cursor/audio are off and single-window shadows ignored. No other app titles, images or file paths are read into reports.

Preflight was **true** in all automatic runs. No CGRequestScreenCaptureAccess was called and no TCC setting changed. Use of the documented currentProcess route here does **not empirically prove operation under false/denied preflight** or desktop permission recovery.

Only manual, explicit Select/Request/Copy/Save enables desktop operations. Select uses CGPreflightScreenCaptureAccess; false maps to generic permissionNeeded, not an invented notDetermined/denied reason. Request calls the public CGRequest API on user action; System Settings opens the app via NSWorkspace, without changing settings. Desktop filter/ROI uses public selected-display IDs, point sourceRect and output pixel dimensions. Cancellation is checked before/after enumeration and before capture; returned stale results are discarded before asset retention/export. Already-started SCScreenshotManager work has no public stop method, so no guarantee that Cancel stops its internal work.

Manual Copy writes PNG to general only on user action and with currentHostOnly, avoiding opting into Universal Clipboard. Manual Save is an atomic write through NSSavePanel's user-chosen destination. Preview is in-memory; no default cache/cloud store or uploaded screenshot. Automatic controls disable all manual actions and use only named pasteboard + own temporary file, cleared afterward. No screenshot/PNG is committed or displayed through a remote tool.

## Commands and actual results

From repository root:

```bash
python3 poc/screen-capture/verify.py --evidence-dir docs/testing/reports/2026-11-17/poc-capture
```

Completed **exit0**. Internally in `poc/screen-capture/`:

| Actual command / check | Result | Evidence |
|---|---|---|
| `swift test` | **30 XCTest,30 passed,0 failed,0 skipped**: geometry17/session13 | [tests.log](poc-capture/tests.log), [summary](poc-capture/test-summary.json) |
| `bash build.sh`, including `swift build -c release` | exit0; native `.app` produced | [build](poc-capture/release-build.log) |
| `codesign --verify --strict --verbose=2 output/ScreenCapturePoC.app` | exit0 | [signature](poc-capture/signature.log) |
| `output/ScreenCapturePoC.app/Contents/MacOS/ScreenCapturePoC --self-test` ×3 independent launches | Each **20/20 passed,0 failed/skipped,exit0** | [run1](poc-capture/native-run-1.jsonl), [run2](poc-capture/native-run-2.jsonl), [run3](poc-capture/native-run-3.jsonl) |
| same executable `--negative-control` | **Expected exit1**, intentional total1/passed0/failed1; no image captured | [negative control](poc-capture/harness-negative-control.jsonl) |
| `pgrep -x ScreenCapturePoC` after runs | exit1,zero matching processes (expected no-process result) | [cleanup](poc-capture/process-cleanup.log) |

Also executed: `bash -n poc/screen-capture/build.sh` exit0, Python ast.parse passed, source hashes matched. Final test/build logs contain no compiler warning/error. XCTest30 is the executed suite; trailing Swift Testing zero-test message is a separate unused framework. No xcresult or production UI screenshot approval is asserted.

20 assertions repeated three times are not60 unique acceptance cases. Window-title comparison is not an AX tree/VoiceOver test. The late-completion check is a pure CaptureSession simulation, not a physical Cancel or real model/SDK callback-race test.

## Real image/crop/export observation

ScreenCaptureKit captured the exact synthetic window at **256×192 pixels**, filter.pointPixelScale=2, corresponding to128×96pt. Full own-window capture first avoids assuming independent-window sourceRect reference coordinates. Four top-left pixel crops derived from AppKit point selections passed size and dominant-color checks for white/black/red/blue, verifying vertical orientation and2× conversion on this configuration.

The verified white region is32×24pt (**64×48px**); its cropped image was encoded to PNG, dimensions checked, copied/read back through a new named pasteboard and atomically saved/read back from a self-created temporary file, then removed. This closes the **synthetic own-window region→PNG export** slice, not desktop region→production preview→general/Finder acceptance.

Actual captured images never leave the machine. Logs retain only booleans, type/counts, dimensions, timing and generic error domain/code. Fixture PNG/temp directory and windows are cleaned; force-kill/crash residual recovery is Not run.

## TEST_PLAN / manual status

| Case | Executed evidence / remaining gap |
|---|---|
| CAP-01 | Pure cancel/stale generation and real own-window crop/PNG export Pass. Physical desktop selector/Esc/model delayed SDK cancel, real general Copy/Finder Save: Not run |
| CAP-02 | Synthetic false authorization state and automatic no-request guard Pass. Initial preflight true observed only; real not-authorized/denied/grant/revoke/relaunch recovery: Not run |
| CAP-03 | Synthetic positive/negative origins, reverse/fractional drags, overflow/pixel budgets Pass; own fixture2× crop Pass. Actual mixed DPI, external attach/detach, wrong-display/edge cropping: Not run |
| A11Y-01/02 | Keyboard selector and native localized controls implemented. Physical keyboard-only/VoiceOver/order/contrast/Reduce Motion/Transparency: Not run |
| SYS/DIST | Fullscreen/Spaces/Stage Manager/sleep-wake, sandbox/notarized/channel/older macOS: Not run |
| SEC/DATA | Only synthetic current-process images/named copy/temp save in automated evidence; no privacy content upload or system changes. User-data/crash retention audit: Not run |

[Manual checklist](../../../../poc/screen-capture/TEST_CHECKLIST.md) includes executable steps. Product tokens/annotated geometry were not approved or rewritten by this experiment. The selector is user-invoked only; no idle full-screen overlay or system Dock replacement.

## Timing and limitations

[Capture metrics](poc-capture/capture-summary.json):3 independent actual API captures, latency0.10038–0.10444s, median**0.10290s**. Timer covers current-process content query + configuration + full fixture screenshot return, excluding later crop/PNG/file work. Three small images do not establish p95, desktop latency, large-image performance, CPU/RSS/idle wakeup/energy or an accepted budget. Instruments/long-run profiling: Not run.

Geometry uses point sourceRect and filter point/pixel scale; min pixel floors/max pixel ceils. NaN/infinity/zero/outside/overflow and >64M pixels are rejected.64M is an experiment guard, not release budget. SCDisplay point dimensions are not treated as physical pixels. Manual desktop sourceRect still needs hardware crop tests.

Source review led to cancellation checkpoints, exact nonnegative window IDs, local-only clipboard Copy and automatic termination guards. Closing the final self-test window cannot call terminate and swallow failure; negative control proves expected failed exit1. Earlier construction issues (CGRect initializer mixing Int/CGFloat; typed infinity/NaN; negative raw CGRect extents) were corrected before final proof. Raw `.width/.height` can standardize a negative stored size; display validation now checks raw size. See HANDOFF and the M1a follow-up regression.

## Files, review and rollback

Created `poc/screen-capture/` Package/build/verify/.gitignore/README/checklist; CaptureDomain geometry/session and two XCTest files; native AppKit+SwiftUI model/view/selector/service/native fixture harness/app bootstrap; English/Chinese strings. Added this report and sanitized evidence. Updated engineering tracker/README/HANDOFF. Also corrected raw negative display extents in isolated M1a with a separate34-test log; original evidence is preserved.

Public frameworks only: AppKit, SwiftUI, CoreGraphics, ScreenCaptureKit, UniformTypeIdentifiers and NSBitmapImageRep. No dependency/service/telemetry/login item/permanent background capture. No secrets or production data retention/default/channel changes. Reviewer/maintainer acceptance pending; R4 remains open for desktop/permissions/mixed-DPI. M1a/M1b gates remain Not verified; M2/M3 promotion not authorized.

Rollback: quit the PoC and revert the focused source/docs commit. Ignored build/output may be removed. No automatic user clipboard, TCC/accessibility settings or original files need restoring. Manually saved outputs are user-owned and must be preserved.
