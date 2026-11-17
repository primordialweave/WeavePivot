# POC-CLIP — isolated clipboard validation

M1b experiment for CLIP-01/02, optional CLIP-03 and the limited owned-cache portion of DATA-01. **Overall acceptance: Not verified** until general-pasteboard privacy, cross-app behavior and resource budgets are reviewed. This is a developer CLI experiment, not the Clipboard product UI or an ADR-009 retention decision.

Run from repository root:

```bash
swift test --package-path poc/clipboard
python3 poc/clipboard/verify.py
```

`verify.py` saves local logs in ignored `output/evidence/` by default. Use `--evidence-dir <directory>` to choose a dated report location. It builds, verifies the local executable signature, runs three independent `--self-test` processes and three independent synthetic cache phases. It checks exit codes and nonempty test summaries; a successful launch alone is not a pass. [Dated report](../../docs/testing/reports/2026-11-17/POC-CLIP.md) contains exact results and remaining tests.

## Scope and APIs

Every automated clipboard operation uses `NSPasteboard.withUniqueName()` and fixed synthetic fixtures. No `NSPasteboard.general` instance is obtained, read or overwritten; malformed CLI arguments cannot enable system observation. The self-test uses actual AppKit named-board writes/reads and the adaptive observer, then releases its boards.

Public APIs: NSPasteboard/NSPasteboardItem/changeCount/data/writeObjects/accessBehavior, ImageIO image metadata, CryptoKit SHA256, Swift concurrency, FileManager plus POSIX `openat/O_NOFOLLOW/renameat/unlinkat`, and Darwin getrusage/Mach task_info metrics. Apple frameworks only. No network, telemetry, background installation, login item, user-file access or TCC setting change. Runtime tested OS is in the report; provisional macOS 12 floor does not freeze ADR-007. `accessBehavior` is guarded at macOS 15.4.

Current SDK explicitly gives named boards a different default access policy from general. Named-board success is not evidence that general/privacy prompts, actual app exclusion or cross-app paste works. Actual reader provenance is always `.unknown`; synthetic verified-source tests exercise a supplied policy only. No frontmost app is falsely attributed as the copy source.

## Behavior and bounds

- Representation priority: file reference, PNG/TIFF image, URL, original RTF/HTML, plain UTF-8 text. Rich bytes are never rendered or imported. Links/file references are never followed; no original file is read or deleted. Image validation uses metadata, not a screenshot or OCR.
- AppKit can advertise synthesized plain-text RTF conversion that returns nil; original rich bytes have priority. General multi-representation interoperability remains untested.
- Pause cancels polling before payload read. Resume rebases changeCount and skips the paused interval. Clear rebases too, preventing recollection of unchanged content. Queued polls check paused/running/cancellation; releasing the observer cancels its weak Task.
- Typed-byte dedup preserves record ID and updates the latest supplied provenance/date. It does not claim semantic image deduplication. Count/byte admission and optional strict unknown-source filtering are pure/testable.
- Experiment history: 100 items, 4 MiB/payload, 16 MiB total. Reader: at most 16 items /16 MiB accepted in one batch. These are explicit PoC controls, not product retention defaults. A data(forType:) allocation happens before length is known; even these guards do not prevent that initial large/provider allocation or metadata-array allocation.
- Adaptive timer: 0.1–1.6 seconds, doubles when idle and resets on change. Only the latest content at poll time can be collected. changeCount jumps are observations, not exact lost-copy counts; no lossless-history guarantee.
- Concealed/Transient marker conventions skip payload reads when present. They are not an Apple password detector or absolute sensitive-data protection.

## Temporary cache experiment

OwnedClipCache stores UUID blobs plus metadata-only index in an explicit temporary directory. Per-cache experiment limits: 8 MiB/blob, 32 MiB total, 1024 records. Directory fd and no-follow/single-link guards prevent external-path traversal. Clear removes only proven owned regular files; unknown/symlink/hardlink entries survive with an explicit error, rather than a false zero-data claim.

Blob bytes under an existing UUID are immutable until the index commit; metadata can change. load verifies blob digest, then ClipHistory.restoreEntries validates domain fingerprint and policy. Normal reload and independent process restart/clear are tested; power-loss, concurrent writers, migrations and product crash recovery are **Not run**.

Internal fixture flags `--fixture-cache-write/clear/empty <owned-cache-dir>` are used only by verify.py in its own temporary directory. The clear phase checks exact synthetic payloads before deleting; it cannot clear arbitrary content as a successful fixture test. Source references are URL bytes only, and the native test verifies an outside-cache synthetic sentinel survives Clear before cleaning its own fixture parent.

No real content is persisted or uploaded. Logs contain only check status, type, counts, sizes and resource numbers; no payload/hash, hardware serial/UUID or source identity. Synthetic caches are cleared/deleted and processes exit. There is no product UI/VoiceOver claim; [manual checklist](TEST_CHECKLIST.md) covers the remaining system path. Rollback: revert the focused M1b commit; ignored build/evidence artifacts may be removed separately. No global clipboard/system configuration needs restoration.
