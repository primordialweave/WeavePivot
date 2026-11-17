# POC-CAP — native capture experiment

M1c, requirement CAP-01 / TEST_PLAN CAP-01..03. **Overall Not verified**: native self-process screenshot/crop/copy/save and pure logic are tested; actual desktop selection, allowed/denied/revoked permission, mixed-DPI hardware and product UI acceptance remain open. No OCR, Desk integration, production promotion or ADR-007/008 configuration freeze.

From repository root:

```bash
swift test --package-path poc/screen-capture
bash poc/screen-capture/build.sh
open poc/screen-capture/output/ScreenCapturePoC.app
python3 poc/screen-capture/verify.py
```

`verify.py` writes ignored `output/evidence/` unless `--evidence-dir` is provided. It performs unit tests, release build/signature validation, three independent self-process screenshot runs and an intentional negative-control run to confirm failed checks exit1. The negative control captures no image.

## Manual demonstration

Select region checks preflight first. If not authorized, use the labeled permission request or System Settings action and Retry; false preflight is not assumed to mean "never requested" or "user denied". Only explicit Request calls CGRequestScreenCaptureAccess. The app never changes TCC/settings automatically.

The user-invoked single-screen selector supports mouse drag, arrows to move, Shift-arrows to resize, Option for1pt steps, Return to confirm and Esc to cancel. Default region provides a keyboard path. Capture goes to in-memory preview; Copy writes PNG to general **only on explicit manual Copy**, with currentHostOnly so the app does not opt into Universal Clipboard. Save uses NSSavePanel and atomic PNG data write to the user-chosen URL. Cancel closes selection/cancels the Task and drops preview; no automatic save/copy.

These actions are implemented, **not physically accepted**. The app uses native SwiftUI/AppKit controls, localized English/Chinese labels, logical focus and instant selection feedback. No decorative assets, frozen-token change or annotated-prototype approval. Keyboard/VoiceOver, contrast, fullscreen/Spaces and permissions matrix still need the [checklist](TEST_CHECKLIST.md).

## Automatic boundary

`--self-test` disables manual region/request/copy/save actions. It renders a hardcoded opaque128×96pt borderless four-quadrant window and uses public `SCShareableContent.currentProcess`. The target must match both its exact NSWindow.windowNumber and own process PID; missing ownership never falls back to another window/display. This is SDK-documented redacted current-process content. Preflight is only queried; no permission request or setting change. This machine's preflight was true, so operation with false preflight is **not empirically verified**.

`SCScreenshotManager.captureImage(contentFilter:configuration:)` captures the entire desktop-independent fixture window, cursor/audio off and shadows ignored. Crop is then applied to the real CGImage in top-left pixel coordinates and checked with four quadrant colors/sizes. The verified white-region crop is encoded to PNG, its pixel dimensions checked, copied to a unique named pasteboard and saved to a unique temporary file, verified and deleted. No image is uploaded, emitted in logs or committed; no other-app title/payload/path is logged.

For manual desktop capture only, public `.current` shareable content and the selected display filter are used after explicit permission/selection. The selected display ID must match; no wrong-display fallback. SourceRect stays display-local points; output width/height are pixels using filter.pointPixelScale. Cancellation is checked before/after enumeration and before capture. There is no public stop API for an already-started screenshot; generation/cancellation guards prevent late results becoming retained/exported assets.

## Geometry, availability and limits

AppKit global bottom-left points convert via `x=minX-display.minX`, `y=display.maxY-maxY`; negative screen origins and reverse drags are supported. Pixel extents floor min/ceil max; NaN/infinity, zero/outside/overflow and >64M pixel allocation are rejected. These are PoC guards, not release budgets. Pure mixed-scale tests are not mixed-DPI hardware acceptance. The self-process crop does not prove the manual desktop sourceRect is correct on all displays.

Public frameworks: AppKit/SwiftUI/CoreGraphics/ScreenCaptureKit/ImageIO via NSBitmapImageRep/UniformTypeIdentifiers. SCScreenshotManager requires14.0, currentProcess14.4; provisional experiment floor14.4 only. Tested OS/Xcode are in the [report](../../docs/testing/reports/2026-11-17/POC-CAP.md). Local ad-hoc bundle `local.weavepivot.poc.screen-capture`, no team/entitlements/sandbox, no release-channel claim.

No third-party dependencies, account/network, telemetry, login item, continuous background capture or default retained store. Real screenshots live only in the manual preview until explicit Copy/Save. Rollback: quit, revert the focused PoC commit, and optionally remove ignored build/output. No user/system state was changed by automatic validation; manually saved outputs are user-owned and should not be deleted by rollback.
