# Menu Bar Manager Dual-Route PoC (`poc/menubar-manager/`)

Isolated technical feasibility PoC evaluating **Route A (macOS 27 `MenuBarClientCore` Assessment Mode)** vs **Route B (100% Public API `NSStatusItem` Calibrated Spacer + Public `AXUIElement`)** for the proposed WeavePivot built-in menu bar manager plugin.

> **Governance note**: This directory is strictly an isolated PoC (`AGENTS.md §7`). Nothing here is linked into `Package.swift`, `WeavePivot.xcodeproj`, or `WeavePivot/` production targets. Build artifacts default to `/tmp/weave-menubar-poc` (never inside `poc/`) to avoid violating `scripts/wp_lib/size_audit.py`.

---

## 1. Test Hardware & OS Environment

| Field | Measured Value |
| --- | --- |
| macOS Version | `macOS 27.2.1 (Build 26B131)` |
| Display | Built-in Retina Display, `frame = (0, 0, 1512, 982)` |
| Notch Geometry | `hasNotch = true`, `notchW = 185.0 pt`, `auxLeft = (0, 950, 663.5, 32)`, `auxRight = (848.5, 950, 663.5, 32)` |
| Menu Bar WindowServer Architecture | `CGWindowListCopyWindowInfo` layer `24/25` returns **1 single window** (`wid=6`, `owner=Window Server`, `name='Menubar'`, `rect=(0, 0, 1512, 33)`) |
| `MenuBarAgent` | Running (`/System/Library/CoreServices/MenuBarAgent.app/Contents/MacOS/MenuBarAgent`) |
| Local Signing Identities Tested | Ad-hoc (`-`) and `Apple Development` (no paid `Developer ID Application` cert on machine) |
| Accessibility (`AXIsProcessTrusted`) | `false` for unsigned/temporary PoC binaries (not granted TCC) |

---

## 2. Empirical Results

### 2.1 Environment & Private ABI Probe (`--probe-env`)

- **macOS 27 Single-Window Confirmation**: Traditional macOS ≤26 `CGWindowList` per-status-item enumeration is completely gone on `27.2.1`; all menu bar items are composited into 1 WindowServer window (`1512 × 33`).
- **`MenuBarClientCore.framework` ABI Probe** (read-only `dlopen` + `method_getTypeEncoding`):
  - `frameworkLoaded = true`
  - `configClassFound = true` (`MBAssessmentModeConfiguration`)
  - `assertionClassFound = true` (`MBAssessmentModeAssertion`)
  - `abiMatched = true` (all 4 ObjC method signatures matched `26B131` identically)

### 2.2 Route B — 100% Public API Calibrated `NSStatusItem` Spacer (`--test-spacer`)

Measured on `1512 × 982` notched display (`auxRightWidth = 663.5 pt`) with an already-populated menu bar:

| Probe Length (`pt`) | `spacer` Frame (`x, y, w, h`) | `ΔmaxX` | `MenuBarAgent` Layout Decision |
| --- | --- | --- | --- |
| `24` (baseline) | `(869.0, 949.0, 30.0, 33.0)` | `0.0` | `LAID_OUT` |
| `150` | `(743.0, 949.0, 156.0, 33.0)` | `0.0` | `LAID_OUT` |
| `300` | `(593.0, 949.0, 306.0, 33.0)` | `0.0` | `LAID_OUT` |
| **`347`** (binary search max) | **`(568.0, 949.0, 353.0, 33.0)`** | **`22.0`** | **Max honored (`LAID_OUT`)** |
| `450` | `(593.0, 949.0, 456.0, 33.0)` | `150.0` | `EJECTED` (`x` froze, `maxX` shifted right) |
| `5000` / `10000` | `(593.0, 949.0, 5006.0, 33.0)` | `4700.0` | `EJECTED` & width clamped to `5006.0` |
| Dual-spacer (`2 × 347 pt`) | `spacer2 = (0.0, -33.0, 353.0, 33.0)` | — | `spacer2` dropped off-screen (`y = -33.0`) |
| Restore `variableLength` | `(885.0, 949.0, 14.0, 33.0)` | — | Cleanly restored |

**Takeaway for Route B on macOS 27.2.1**:
- **Works as a 100% Public API spacer on macOS 26**, and on macOS 27 up to a dynamically calibrated cap (`347 pt` on this display/occupancy).
- **Hard ceiling on macOS 27**: Exceeding the cap ejects the spacer instead of hiding arbitrary items; chaining a 2nd spacer is dropped (`y = -33.0`). On an already-full notched bar, newly created items start stacked near `x ≈ 869` (just right of the notch `x = 848.5`), so a spacer alone cannot reliably hide specific per-app icons on macOS 27 without user manual `⌘`-drag positioning and still hits the `347 pt` width cap.
- **Public AX (`AXExtrasMenuBar` + `MenuBarAgent` AX tree)**: 100% public API (used by CapyBar's `MenuBarScanner.swift` too), zero Screen Recording permission required, needs Accessibility permission (`AXIsProcessTrusted`) at point-of-use to enumerate & click (`AXPress`) hidden/overflowed items.

### 2.3 Route A — Private `MenuBarClientCore` Assessment Mode (`--test-assessment`)

Tested across 4 combinations (Ad-hoc `-` & `Apple Development` signing; `/tmp` vs home directory `.build/menubar-poc-test` with `lsregister -f`; `systemItems = 0...255`):

- **XPC Activation**: In all 4 runs, `activateAllowingBundleIdentifiers:systemItems:completion:` returned a non-nil assertion token and fired `Activation callback SUCCESS (error == nil)` (not blocked by entitlements or Ad-hoc/Apple Development signing).
- **Fail-Open Cleanup**: `invalidate()` executed cleanly at `+1.6s` with zero crash or lingering restriction.
- **Hard Structural Constraints Confirmed (PoC + `stepn1k/CapyBar` `InstallLocation.swift` & `Restriction.swift`)**:
  1. **`/Applications` Hard Lock**: On macOS 27.2+, `MenuBarAgent` only recognizes an allowlisted bundle ID if LaunchServices resolves it inside `/Applications` (`~/Applications`, `/tmp`, `.build/`, and Xcode `DerivedData` are ignored — running from outside `/Applications` hides the app's own menu bar icon).
  2. **AppKit Cached Frame Blindness**: `NSStatusItem.button.window.frame` remained static (`x=871.0, visible=true`) before/during/after activation, meaning an app cannot self-verify visibility via AppKit window frame alone without Accessibility inspection or `/Applications` install.
  3. **System Side Effects**: Holding an assertion blocks clicks on the macOS Clock / Notification Center (requires `suspend()`/`resume()` interception) and affects mic/camera privacy indicators on ≤27.2.
  4. **WeavePivot Governance Conflict**: Direct conflict with `ADR-001` (public API iron law), `BKD-04` (bans `dlopen`/`dlsym`/`NSClassFromString` in production `WeavePivot/`), `ADR-007` (must support `macOS 26.0+`), and `ADR-008` (Community Direct Distribution / Ad-hoc builds & dev runs outside `/Applications`).

### 2.4 Not Verified (Honest Disclosure)

- **Accessibility AX enumeration (`AXExtrasMenuBar` / `MenuBarAgent` tree)**: Not executed with `AXIsProcessTrusted == true` because temporary PoC binaries were not added to System Settings → Privacy & Security → Accessibility.
- **`/Applications` + Developer ID visual hide verification**: Not copied into `/Applications` (kept out of system directories) and not signed with a paid `Developer ID Application` certificate (none installed locally).

---

## 3. Reproduction & Cleanup

```bash
# Build into /tmp (keeps poc/ clean of build artifacts)
bash poc/menubar-manager/build.sh /tmp/weave-menubar-poc

# 1. Probe display/notch geometry, CGWindowList, AX status, and MenuBarClientCore ABI
/tmp/weave-menubar-poc/MenuBarPoC.app/Contents/MacOS/MenuBarPoC --probe-env

# 2. Run Route B calibrated spacer benchmark
/tmp/weave-menubar-poc/MenuBarPoC.app/Contents/MacOS/MenuBarPoC --test-spacer

# 3. Run Route A 1.6s fail-open assessment test
/tmp/weave-menubar-poc/MenuBarPoC.app/Contents/MacOS/MenuBarPoC --test-assessment

# Clean up temporary build output
rm -rf /tmp/weave-menubar-poc
```

To remove the entire PoC cleanly:

```bash
rm -rf poc/menubar-manager
```
