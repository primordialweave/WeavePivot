# POC-CAP hardware/manual matrix

Statuses are planned unless the [report](../../docs/testing/reports/2026-11-17/POC-CAP.md) has actual evidence. No automatic desktop capture, TCC modification or screenshot upload is authorized by this checklist alone.

| Case | Steps / expected outcome | Current scope |
|---|---|---|
| CAP-01 desktop region | Manually Select region, drag, Return/Enter; preview dimensions/content correct; Copy/Save | Not run; own-window screenshot/crop/named Copy/temp Save separately passed |
| CAP-01 cancel | Esc during selection; Cancel during capture; retry; no retained image/file/clipboard output from cancelled request | Pure/native injected state checks passed; physical cancellation and delayed framework callback Not run |
| CAP-02 not authorized | Start without permission; show explanation and Request/Settings/Retry; no success/blank misleading image | Synthetic false-preflight state passed; actual false state Not run on this machine |
| CAP-02 denied | User denies the explicit system prompt; recovery remains usable; no repeated automatic request | Not run; no automatic request or setting change |
| CAP-02 grant/revoke | User grants through OS controls, retry/relaunch as OS requires; later revoke while app runs | Not run; initial preflight true only observed |
| CAP-03 mixed-DPI | Test each real screen and scale, nonzero/negative origins, cross-screen/edge selections, attach/detach | Not run on hardware; one internal2× display, synthetic multi-origin/scale tests passed |
| A11Y keyboard | Tab controls → Select → arrow/Shift-arrow/Option → Return/Esc → Copy/Save | Implemented, physical flow Not run |
| A11Y VoiceOver/contrast | Labels/order, image preview, high contrast, Reduce Motion/Transparency and both themes | Not run; native/localized controls are not acceptance evidence |
| SYS | Fullscreen, Spaces, menu auto-hide, Stage Manager, sleep/wake and screen removal during selection | Not run |
| DATA/SEC | Logs have no image/real paths/titles; Cancel drops image; Save is atomic/user-chosen; Copy currentHostOnly | Automatic synthetic path/source reviewed; manual outputs/user/crash artifact audit Not run |
| PERF | Three+ real capture latency trials, large regions/CPU/RSS/energy/frame stability, thresholds reviewed | Small own-window latency measured; full performance/energy gate Not run |
| DIST | Channel sandbox/entitlements, signing/notarization, installation/relaunch/older versions | Ad-hoc local bundle only; production/older OS Not run |

Do not replace Screen Recording denial with private APIs or assert a false preflight reason. SDK self-process capability does not mean desktop permission was granted. Do not infer ScreenCaptureKit point sizes from screenshots or use one scale across displays. OCR/CAP-04 remains optional and unimplemented.
