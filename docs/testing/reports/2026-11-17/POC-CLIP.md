# POC-CLIP — M1b execution evidence

Date: 2026-11-17. **Overall: Not verified.** Implemented, compiled and automatically tested on a real Mac in an isolated named-pasteboard/synthetic-cache scope. General privacy prompts, cross-application behavior, true source exclusion and accepted performance budgets remain unverified. No production promotion or ADR-009 decision.

Requirements: CLIP-01/02, optional CLIP-03, limited DATA-01 and SEC-01. Inputs: PRD/FEATURE_MATRIX, TECHNICAL_FEASIBILITY, TEST_PLAN, EXECUTION_CHECKLIST, REPOSITORY_STRUCTURE, ARCHITECTURE, accepted ADR-006/013 and unresolved ADR-009, HANDOFF.MD. No final UI/asset/prototype approval is claimed; this is a CLI/platform experiment.

## Actual environment and source

MacBook Pro Mac16,8, M4 Pro/12 cores/24 GB; macOS 27.0.1 build26A434; Xcode27.2 build27B52; Swift6.4.2 compiler in Swift5 language mode/tools5.9. Local SwiftPM arm64 CLI, unsandboxed, no app bundle/team/entitlements selected. Provisional macOS12 compile floor; older runtime Not run. [environment.json](poc-clipboard/environment.json) excludes hardware serial/UUID. [source hashes](poc-clipboard/source-sha256.json) identify the exact source on base commit `757bb76`; base alone is not this new implementation.

Only unique named NSPasteboard instances are obtained. Actual accessBehavior was `alwaysAllow`. The current public NSPasteboard.h documents different defaults for general (`ask`) and named boards; accessBehavior is public/macOS15.4+. No general permission prompt, system clipboard read/write or TCC change occurred.

## Commands and results

Final command from repository root:

```bash
python3 poc/clipboard/verify.py --evidence-dir docs/testing/reports/2026-11-17/poc-clipboard
```

Completed **exit0**. Internally, with cwd `poc/clipboard/`:

| Command / case | Actual result | Evidence |
|---|---|---|
| `swift test` | **61 XCTest /61 passed /0 failed /0 skipped**: Domain24, Storage19, Platform18 | [tests.log](poc-clipboard/tests.log), [summary](poc-clipboard/test-summary.json) |
| `swift build -c release` | exit0, native CLI compiled | [build log](poc-clipboard/release-build.log) |
| `codesign --verify --strict --verbose=2 <compiled ClipboardPoC>` | exit0 | [signature](poc-clipboard/signature.log) |
| `<compiled ClipboardPoC> --self-test` ×3 independent processes | Each **38/38 passed**, 0 failures/skips, exit0 | [run1](poc-clipboard/native-run-1.jsonl), [run2](poc-clipboard/native-run-2.jsonl), [run3](poc-clipboard/native-run-3.jsonl) |
| `--fixture-cache-write <synthetic-cache>`, new process `--fixture-cache-clear`, new process `--fixture-cache-empty` | Each one nonempty check passed, exit0; write created 2 blobs+index, clear removed them, next process found empty | [write](poc-clipboard/cache-process-write.jsonl), [clear](poc-clipboard/cache-process-clear.jsonl), [empty](poc-clipboard/cache-process-empty.jsonl) |

38 repeated checks are not 114 unique release cases. The tail Swift Testing zero-test lines are separate frameworks; XCTest actually executed61 cases across3 targets. No screenshot/xcresult is fabricated.

Named native checks cover Unicode/multiline bytes, search, typed dedup, pause before payload reads, resume skip/backfill prevention, PNG/TIFF parsing and history-to-new-board copy, URL/file type, opaque rich data, sensitive-marker read gate, oversized input refusal, latest-only burst, cache reload/domain validation, external synthetic sentinel preservation, Clear rebasing and idle no-content reads/stop. Platform tests also prove batch admission and released-observer lifecycle with fake/named readers.

## Test-plan status and boundaries

| Case | Scope result |
|---|---|
| CLIP-01 | Named text/history/search/delete/copy subcases Pass; general/other-app paste Not run |
| CLIP-02 | Synthetic PNG/TIFF byte-copy Pass; URL/file type Pass; actual apps/color profiles/expired file permission Not run |
| CLIP-03 | Fake and named pause/read gates Pass; synthetic verified-source exclusion/unknown strict policy Pass; real app-source exclusion Not run |
| CLIP-04 | Owned synthetic cache load/clear and separate process empty restart Pass; product persistence/migration/crash/power-loss Not run |
| CLIP-05 | Typed-byte dedup, per-item/batch/retained-history guards and controlled latest-only burst Pass; all intermediate clips between polls cannot be guaranteed |
| SEC-01 | Synthetic source/log/cache boundary review; no contents/hashes/private paths emitted. Real-user/crash artifact audit Not run |
| A11Y/DIST | Product UI/VoiceOver/keyboard permission path, sandbox/notarization and old OS Not run |

[Manual checklist](../../../../poc/clipboard/TEST_CHECKLIST.md) keeps remaining scenarios explicit. Current reader provenance is always unknown; fake verifiedApplication metadata is not a real NSPasteboard origin API. Foreground application is not treated as copy source. Concealed/Transient markers are voluntary conventions, not automatic password protection.

## Resource baseline

Three independent self-test processes, three idle intervals each:9 samples, actual4.074–4.266s. After synthetic work, observer backed off to1.6s; each interval had2–3 polls and **zero payload reads**. [Metrics](poc-clipboard/performance-summary.json):

| Metric | Minimum | Median | Maximum |
|---|---:|---:|---:|
| Process CPU | 0.0074% | 0.0211% | 0.0254% |
| Resident memory | 17.59MiB | 27.78MiB | 27.91MiB |
| Kernel task interrupt wakeups/s | 0.703 | 0.725 | 0.982 |
| Kernel platform-idle wakeups/s | 0 | 0 | 0 |

CPU uses getrusage deltas/wall time; resident memory and actual wakeup counters use public Mach task_info, status0 observed. Kernel wakeups include the harness/other process work and are **not all attributed to clipboard polling**. Poll count is a separate metric. No p95 from9 brief samples or acceptable-performance claim; Instruments Energy/Allocations, long run, provider latency and reviewed thresholds remain Not run.

## Data/API/implementation and retained pitfalls

Public AppKit pasteboard/item APIs, ImageIO metadata, CryptoKit, Swift Task, Darwin/Mach measurement, and FileManager/POSIX directory-fd/no-follow/atomic rename were used. Apple frameworks only; no network/dependency/background agent/login item/telemetry/real file collection. Auto mode never requests a protected system clipboard read.

History experiment limits are100 items/4MiB per payload/16MiB retained; batch16 items/16MiB; cache defaults8MiB blob/32MiB total/1024 records. These are PoC parameters, **not product defaults**. data(forType:) allocates before length is known, and pasteboardItems metadata may also allocate before item guards. Rich data is opaque/no HTML importer. File URL bytes are copied into owned cache, never resolved to read/delete their target. All fixtures/cache are temporary/local; original files and current clipboard remain untouched.

Cache index contains metadata/digests, not raw payloads or a caller-controlled blob path. Blob names derive from UUID; fd/no-follow/single-link checks prevent path replacement, symlink and hardlink operations. Unknown entries are preserved with an error; Clear cannot falsely report zero. Existing IDs' bytes are immutable before index commit. Cache.load validates blob integrity; history.restoreEntries additionally validates logical fingerprint/policy. Normal and separate-process reload are verified; directory durability, multiwriter locking, migration and power-loss/crash recovery are not.

Initial run executed58 tests with1 RTF failure. [Targeted failing retest](poc-clipboard/initial-rich-format-failure.log) retained: AppKit advertised plain-text RTF conversion but its data was nil, so original RTF/HTML now precedes plain fallback. This fixes the tested case, not every cross-app format provider. Other construction errors (missing test directory before subtask completion, verify helper cwd, actor annotation for fixture logging) were resolved before final evidence. Independent review led to explicit batch admission and weak timer lifecycle guards with regressions. Pitfalls are in [HANDOFF.MD](../../../../HANDOFF.MD).

Created `poc/clipboard/` package, Domain/history, Storage/cache, Platform/reader+observer, CLI/metrics/native harness/independent cache phases, four XCTest files, verify.py, README/checklist and .gitignore. This report and dated sanitized logs were added; engineering tracker, root README and HANDOFF updated. No frozen product/design/privacy/default retention decision changed.

Reviewer acceptance pending. R3 remains open for general privacy/cross-app/source attribution and approved budgets. M1a manual matrix remains Not verified. M3 production promotion is not approved. Rollback: revert the focused M1b commit; ignored build/evidence artifacts can be removed separately. No user clipboard, settings, credentials or original documents need restoring.
