# POC-NOTCH manual acceptance checklist

These are **planned checks**, not passes. Use the dated report for executed automated evidence. Record exact device/OS, screen frame/scale, starting state, numbered steps, actual outcome, sanitized evidence, defect and retest. Do not use incoming user data or upload desktop screenshots.

| Case / linked requirement | Preconditions and executable steps | Expected | Manual status |
|---|---|---|---|
| CORE-01 / CORE-01 | Launch with `open`, open the actual status menu, invoke both sizes, quit using menu | Native entry, no orphan Island panel/process | Not run |
| CORE-02 / CORE-01 | Global shortcut register/conflict/remap | Conflict has alternative | Not run; no global shortcut in this slice |
| ISL-01 / ISL-01 | Real notched internal display; inspect dormant/awake, menu items and both themes at available resolutions | Black fusion without obscuring critical system controls | Not run; geometry/window checks alone are supplemental |
| ISL-02 / ISL-02 | Physical hover enter/leave 10 times; click to compact, Expand, Esc; click another app | Debounce, no missed hit region/activation, reversible state | Not run; injected 10-cycle checks are separate |
| ISL-03 / ISL-01 | Real notch-free display; repeat entry/state path | Safe accessible capsule | Not run; only one notched display available |
| ISL-04 / ISL-01/02 | Attach/detach external screen while each state is visible; change resolution/scale and pointer target | Safe reposition, no crash or stale UI | Not run; synthetic unit geometry is separate |
| ISL-05 / ISL-01/02 | Enter/leave another app's fullscreen, switch Spaces, show Mission Control; test auto-hide menu bar | Placement/visibility explicit, menus usable, no focus theft | Not run |
| ISL-SYS-01 / ISL-01/02 | Toggle Stage Manager; sleep/wake with panel/task active | Recoverable positioning and task/UI state | Not run |
| ISL-06 / ISL-02 | Start synthetic task; Esc; type in another app until task completes; repeat while visible | Closing preserves task; hidden completion never expands or steals focus | Not run as physical interaction; native/injected checks separate |
| ISL-DRAG-01 / ISL-02 | Drag the built-in synthetic label into panel; move outside/cancel; repeat while task completes; attempt unsupported synthetic type | Valid highlight, no collapse during drag, invalid type refused; no provider contents loaded | Not run |
| ISL-ERR-01 / ISL-02 | Simulate failure; view Details; Esc twice | Error persists in in-memory history; child-first dismissal | Not run as physical interaction |
| A11Y-01 / A11Y-01 | Invoke from keyboard-accessible menu, Tab/Shift-Tab, activate buttons, Esc | Every implemented action reachable; visible focus; key returned | Not run; injected window key route is supplemental |
| A11Y-02 / A11Y-01 | Enable VoiceOver and repeat entry/task/dismissal; inspect labels/order | Native names/order and concise state feedback | Not run; label inspection is not VoiceOver acceptance |
| A11Y-MOTION / A11Y-01 | With actual Reduce Motion on, invoke/expand/collapse during transitions | Immediate non-looping transitions; no animation while dragging | Not run; function branch only tested |
| A11Y-VISUAL / A11Y-01 | Actual Reduce Transparency/increased contrast; light/dark; long English/Chinese labels and small safe viewport | Opaque fallback, readable controls and reachable scroll content | Not run |
| SEC-01 / DATA-01 diagnostic scope | Review evidence/resources and quit; verify no clipboard/user-file/screenshot/network API usage | Only synthetic/local diagnostics, no retained incoming content or preference change | Source reviewed; user-data feature absent |
| PERF-01 | Three independent launch/idle trials; then Instruments Time Profiler/Allocations/Energy Log/frame stability | Record sample count, median, GPU/wakeups/energy; budgets after review | CPU/RSS sampling executed in report; Instruments Not run |
| DIST-POC / ADR-008 | Local ad-hoc launch; separately test sandbox, signed/notarized install on intended channel | Explicit entitlements/TCC/channel limits | Local bundle check only; sandbox/notarization Not run |

An unavailable configuration is **Not run**, not a pass. If real notch integration fails, record a defect and request the maintainer's ADR fallback decision before M2 production promotion. Switching the PoC's "Test detached capsule" control is not approval of that production downgrade.
