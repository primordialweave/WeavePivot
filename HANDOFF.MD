# WeavePivot handoff

## 2026-11-17 — first isolated POC-NOTCH slice

Read this file before the next task, then follow AGENTS.md's document order. This handoff did not exist when the first PoC started. All experimental code remains in `poc/notch-window/`; no production modules or root Xcode project have been created.

- Run/build instructions: `poc/notch-window/README.md`.
- Actual results and limits: `docs/testing/reports/POC-NOTCH-2026-11-17.md`.
- Physical/manual coverage: `poc/notch-window/TEST_CHECKLIST.md`. Automated injected events are not real pointer/VoiceOver/Spaces tests.
- ADR-007 minimum OS, ADR-008 distribution/sandbox and ADR-009 retention are unresolved. Experimental macOS 12.0 floor and local ad-hoc bundle ID do not decide production settings.
- POC-CLIP and POC-CAP have not started. M2 requires M1 findings review and annotated Island states; no promotion is authorized by compilation alone.

## Pitfalls to preserve

1. **Coordinates are points.** Actual internal display reports 1512×982pt, 2× backing scale; `visibleFrame.maxY` is 949 while the notch lower edge is 950. Never multiply panel frames by scale or infer notch pixels from a screenshot. Verify both auxiliary top areas; an inset alone is insufficient. Dormant black strip may touch only the measured central gap. Interactive content stays below both menu/safe bounds.
2. **Foundation alone did not expose all CGRect helpers with this SDK.** Geometry source/tests explicitly import public CoreGraphics for `maxY`, `intersection`, etc. Reject nonfinite origin/size and overflowed `maxX/maxY`; do not order an invalid `.zero` panel front.
3. **Timer adapters need their own stale defense.** Apply event and display changes before synchronizing timers against final generation. Re-arm pending hover after task/focus changes; preserve valid timers on no-op events; include child/pointer/focus/drag guards. Reject queued stale callbacks before clearing adapter bookkeeping. Pure state-machine tests cannot catch adapter cancellation errors.
4. **44pt compact/result windows require single-row layout.** Use 28pt controls and 8pt vertical padding. Success state is a single row; expanded/error have scroll content. Do not place three content rows in a 44pt panel or claim geometry tests certify visual layout.
5. **NSStatusItem has a system window.** Counting every visible `NSApp.windows` entry as a feature panel causes a false failure. Count visible `IslandPanel` instances and retain total-window diagnostics separately. The initial failed smoke log is retained rather than rewritten as a pass.
6. **Native exit status alone was insufficient.** `NSApplication.terminate` exits before the harness's main return and can produce process exit 0 despite failed checks. Smoke mode now stops/wakes its run loop and returns the check exit status. `verify.py` additionally requires one nonempty summary with passed=total, failed=0, skipped=0.
7. **SwiftPM resources belong in app Resources.** This Xcode/SwiftPM resource accessor searches `Bundle.main.resourceURL`; putting a `.bundle` in `Contents/MacOS` caused ad-hoc signing to reject an unsigned nested component. Inspect the actual generated accessor when toolchain behavior changes. Bundle resources now use `Contents/Resources`, validated by strict codesign.
8. **No private-data fixtures.** This spike never reads clipboard, captures a screen, loads incoming provider contents or changes TCC/accessibility/system settings. Diagnostics exclude hardware serial/UUID and the other app's identity. Keep that boundary when starting clipboard/capture PoCs; use controlled synthetic data and point-of-use consent.
9. **Live desktop input and injected events must be separated.** A repeat run recorded 49/51 checks, missing the first injected hover and an original-frontmost comparison made several seconds later. Real tracking/clicks were active during injection, so causality was ambiguous; do not label it a platform focus bug or rewrite the failure. Smoke now ignores real mouse input/monitors and compares frontmost immediately around passive completion. Manual mode is unchanged and still requires physical testing. The earlier failing run remains in `native-smoke-interference.jsonl`.

## Next work

Complete the manual notch/notch-free and system-state matrix, retaining unavailable tests as Not run. If optical integration fails, ask the maintainer to accept an ADR fallback before production promotion. Independently begin M1b only within the documented isolated clipboard/privacy scope; its retention experiments must not invent ADR-009 product defaults. Maintain local, sanitized evidence and exact test counts.
