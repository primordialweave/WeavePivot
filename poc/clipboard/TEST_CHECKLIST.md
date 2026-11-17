# POC-CLIP remaining/manual acceptance

These cases are planned unless marked executed in the [report](../../docs/testing/reports/2026-11-17/POC-CLIP.md). Do not enable real clipboard collection or upload contents merely because a case is listed. Use controlled fixtures and explicit point-of-use consent in a later manual adapter; this CLI does not expose general observation.

| TEST_PLAN case | Expected | Current scope/status |
|---|---|---|
| CLIP-01 | Copy text/Unicode/multiline → collect/search/delete → copy back → other app paste | Named-board/history path executed; general/other-app paste Not run |
| CLIP-02 image | Copy PNG/TIFF from real app, correct preview/history/copy | Synthetic 8×8 PNG/TIFF metadata and byte-copy executed; real-app/large-image/color/profile combinations Not run |
| CLIP-02 URL/file | Correct type/ref; missing file recoverable; source never deleted | Synthetic typed reference and outside-cache sentinel preservation executed; actual Finder URLs/missing-source UI Not run |
| CLIP-03 | Pause before any payload read; resume skips paused copies; exclude only reliable sources | Named/fake reader pause+strict source gate executed; actual source attribution/general exclusion Not run |
| CLIP-04 | Clear metadata/owned cache, restart remains empty, original files survive | Separate synthetic cache write/clear/empty processes executed; product restart/migration/storage policy Not run |
| CLIP-05 | Rapid/multi-item/duplicate/large input has explicit bounds and limitations | Typed dedup, per-item/batch limits and latest-only burst executed; high-rate cross-app promised providers/latency Not run |
| PRIV-CLIP | General default/ask/allow/deny behavior; user initiated vs programmatic access; no repeated prompt | Not run; named access policy only queried; current system settings not changed |
| SEC-01 | No contents/hashes/paths in logs; app-owned deletion only | Synthetic diagnostic/source review executed; real-user/crash artifact audit Not run |
| PERF-CLIP | 3+ independent CPU/RSS/wakeup measurements, budgets reviewed | Short Mach/getrusage/poll baseline executed; Instruments Energy/Allocations/long-run/accepted thresholds Not run |
| A11Y-01/02 | Product keyboard/VoiceOver/settings permission path | Not run; developer CLI is not production Clipboard UI |
| DIST-01 | Intended sandbox/channel/privacy/signing behavior | Local executable signature only; sandbox/notarization/older OS Not run |

For later general tests, record exact OS/app identity/access policy; use only voluntarily copied synthetic text/images; explicitly record allow/deny/unavailable instead of treating nil as successful empty history. Do not invent source attribution from the foreground app or claim automatic password exclusion. ADR-009 defaults remain undecided.
