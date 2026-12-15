---
name: jade-icons
description: Author, extend, refine, and verify WeavePivot's native Swift 6 / SwiftUI Canvas (Metal) Liquid-Glass Jade dynamic icons with traditional Chinese artifact motifs (液态玻璃 × 温润玉石 × 中国传统器物动态图标). Use whenever adding new icons, redrawing or adjusting existing JadeIconName glyphs, tuning hover motion or jade materials, bridging legacy SF Symbols, or running icon centering/keyframe/atlas verification in WeavePivot.
---

# WeavePivot Jade Icons (`jade-icons`)

Author and maintain WeavePivot's native Swift 6 + SwiftUI `Canvas` (Metal) dynamic icon system without visual drift. Reuse the existing engine in `WeavePivot/DesignSystem/Jade/` — never rewrite `JadeIconRenderer` or introduce SVG/WebView/third-party icon libraries or raw `SF Symbols` in Jade UI surfaces.

## Source Architecture (Do Not Duplicate)

| File | Responsibility |
| :--- | :--- |
| `WeavePivot/DesignSystem/Jade/JadeIconEngine.swift` | `JadeIconGeo` geometry & real-time motion kit (`31 × 29` canvas, `unease`/`rease`/`span`/`dampedWave`/`dampedWaveLinear`/`bump`/`rattle`/`dampedCosine`/`springSettle`, `arrow`/`arrowHead(corner:)`/`gear`/`scaleAt`, `logicalToCanvasTransform`), `JadeIconLayer` (including `.knockout(mask:children:)`), `JadeMarkRole`, `JadeIconScene` (`withCornerSeal`, `withSlash`, stroke/outline/clip `contentBounds`, `layerBreakdown`, `inferredKeyline`, headless `MotionMetrics`), `JadeIconDiagnosticOptions`, and appearance-aware Metal-backed `JadeIconRenderer` (with `active` subsurface caustic luminescence) |
| `WeavePivot/DesignSystem/Jade/JadeMaterials.swift` | 9 authentic jade stone varieties (`JadeMaterial`), `OpticalSpec`, `iconGlassSpec` (pure sRGB translucent ice-jade glaze immune to Dark Mode `NSColor` double-flip), and `resolvedIconBackSpec(for:)` |
| `WeavePivot/DesignSystem/Jade/JadeIconSystem.swift` | `JadeIconMotionKind` (7-pattern motion grammar with `returnsToRestAtEnd`), `JadeIconName` enum (`category`, `displayName`, `artifactMotif`, `motionKind`, `semanticMaterial`, `resolve(_:fallback:)`, `fromLegacySymbolOptional(_:)`, `fromLegacySymbol(_:)`), `JadeIconStyle`, `JadeIcon` (monotonic cyclic wrap-forward without backwards rewind, directional 460 ms enter / 260 ms retreat curves, optional `pulse: Int = 0` tactile click feedback & `active: Bool = false` luminescence, `jadeIconPreviewProgress` / `jadeIconPreviewAnimated` / `jadeIconDiagnostics`), and `jadeHoverTrigger()` |
| `WeavePivot/DesignSystem/Jade/JadeTooltip.swift` | Custom Liquid Celadon Glass hover tooltip (`JadeTooltipBubble`, `JadeTooltipPresenter`, `.jadeTooltip(...)`) mandatory for all icon hovers |
| `WeavePivot/DesignSystem/Jade/JadeIconPathsCore.swift` | `JadeIconScene.forIcon` router + Category **A** (`modules`) |
| `WeavePivot/DesignSystem/Jade/JadeIconPathsActions.swift` | Category **B** (`actions`) |
| `WeavePivot/DesignSystem/Jade/JadeIconPathsContent.swift` | Categories **C** (`content`) & **E** (`settings`) |
| `WeavePivot/DesignSystem/Jade/JadeIconPathsTools.swift` | Categories **D** (`tools`) & **F** (`editor`) |
| `WeavePivot/DesignSystem/Icons/WeaveIcons.swift` | **Frozen AppKit-only legacy boundary** (`systemNSImage` for `NSStatusItem` / `NSMenu`). Legacy `WeaveFeatureIcon` / `WeaveIcons.feature` and `wp-icon-*` SVG assets have been permanently removed; never call `WeaveIcons.system(` or `Image(systemName:)` in SwiftUI views (`JUI-07`). |
| `WeavePivot/App/DesignSystemIconsView.swift` | Settings → Design System → Icons gallery with multi-dimensional filters (category / motion grammar / stone) and the interactive `JadeIconInspectorCard` (Light/Dark/`flat`/Keyline stage, `16/24/36/52 pt` sizes, real-time `rease` scrubber, Live/Retreat/Active interaction toggles, single-shot Replay, telemetry pills & 1-click Swift snippet copy) |
| `Tests/Unit/JadeDesignSystemAndIconsTests.swift` | Automated verification: count, non-empty metadata, 7-pattern motion grammar & headless `MotionMetrics` invariants, 8-keyframe geometry & headroom, catalog-wide `64×64 @2x` native `CGContext` pixel optical & structural audit (ink coverage, centroid offset, edge bleed, stroke-width ladder, `bandHeight`, auto-pruning `auditWaivers`), monotonic cyclic wrap / pulse / active luminescence, `.knockout` & combinator tests, Light/Dark/`flat` contrast, plugin/legacy zero-fallback bridge, hardened `JUI-07` gate, Inspector & targeted review board `@2x` PNG proofs |

## Bundled References & Verifier

Load only what the task requires:

- **Hard visual, geometry, optical & motion rules**: Read [references/design-rules.md](references/design-rules.md) before designing any new or modified icon.
- **Swift API & 7 canonical structural recipes**: Read [references/swift-api-and-patterns.md](references/swift-api-and-patterns.md) when writing `JadeIconScene` Swift code.
- **Current 209-icon catalog & semantic materials (SSOT-generated)**: Read [references/catalog-index.md](references/catalog-index.md) or query via `python3 .agents/skills/jade-icons/scripts/lookup_jade_icon.py <query>` first to verify an icon does not already exist and to match neighboring motifs. Regenerate via `python3 .agents/skills/jade-icons/scripts/sync_jade_catalog.py --write` (never edit manually).
- **Pre-delivery review checklist**: Read [references/review-checklist.md](references/review-checklist.md) before signing off any icon PR.
- **Pitfalls & engineering changelog**: Read [references/pitfalls-changelog.md](references/pitfalls-changelog.md) to avoid known optical, motion, Dark Mode, and `JUI-07` pitfalls.
- **CLI lookup & fallback auditor**: Run `python3 .agents/skills/jade-icons/scripts/lookup_jade_icon.py <query>` to search by rawValue/alias/EN/ZH/motif, or `--audit-fallbacks` to audit production SwiftUI surfaces for legacy icon leaks.
- **Deterministic verification script**: Run `python3 scripts/wp.py icons` (or `python3 .agents/skills/jade-icons/scripts/verify_jade_icons.py`) after every icon change (runs SSOT + l10n + engineering standards fail-fast checks, then full Jade Icon XCTest suite with cached DerivedData; supports `--proof-dir <dir>` for `@2x` PNG proofs, `--only <csv>` / `--changed` + `--with <csv>` for fast targeted review boards `prod-icon-targeted-review.png`, and `--clean` for a fresh build).

## Step-by-Step Workflow

### 1. Check Existing Catalog First
Read [references/catalog-index.md](references/catalog-index.md). If an existing `JadeIconName` already matches the concept, reuse it instead of adding a duplicate.

### 2. Define Artifact Metaphor + Semantic Motion
For every new icon, write a single Chinese artifact phrase before coding:
- Format: **`<传统器物意象> · 悬停<器物自身动作>`** (e.g., `青玉书匣卷夹 · 悬停启扉`, `宋式梅花玉璧 · 悬停旋璧`, `玉簪定针 · 悬停轻簪`).
- Pick a recognizable front- or side-elevation physical object composable from rectangles, circles, arcs, and rounded polygons.
- Motion MUST be what the physical object naturally does (lid opens, scroll rises, disc rotates, clasp tightens, scan bar sweeps) — never an arbitrary bounce or color-only shift.
- Ensure readability at **16–24 pt** (toolbar / sidebar scale) as well as **36–52 pt** (`JadeGlyph` header scale).

### 3. Pick Keyline, Layers, and Stone Material
Follow [references/design-rules.md](references/design-rules.md):
- Align strictly around `JadeIconGeo.center = (15.5, 12.5)` inside one of the 4 keylines (`Ø23`, `20.6²`, `23×18.4`, `18.4×23`).
- Use at least 2 layers: mid-tone `.backJade` + translucent `.frontGlass` (or `.backJade` + prominent `.ivory` content). Never draw bare unoutlined `.ivory` extending onto light backgrounds.
- Only assign a non-nil `semanticMaterial` in `JadeIconSystem.swift` if the concept inherently belongs to a semantic stone family (`.blueWater` media/network, `.amberHoney` archive/energy/gold, `.lavenderViolet` code/data, `.roseHibiscus` art/audio, `.cinnabarRed` pin/seal); otherwise return `nil` so the icon follows the user's active `jadeAccentMaterial`.

### 4. Study 1–2 Nearest Production Examples, Then Implement
Read the structurally closest icon(s) in `JadeIconPathsCore.swift`, `JadeIconPathsContent.swift`, or `JadeIconPathsTools.swift` (or use [references/swift-api-and-patterns.md](references/swift-api-and-patterns.md)).

Wire all 5 touchpoints:
1. Add the enum case + `category` + `displayName` + `artifactMotif` + `motionKind` (`JadeIconMotionKind`: `.unfold` / `.revolve` / `.translate` / `.converge` / `.sweep` / `.oscillate` / `.ripple`) (+ optional `semanticMaterial` & `fromLegacySymbolOptional`) in `WeavePivot/DesignSystem/Jade/JadeIconSystem.swift`.
2. Add the matching `"designSystem.icon.<name>"` bilingual entry (`en` + `zh-Hans`, with `zh-Hans == displayName`) in `WeavePivot/Resources/Localizable.xcstrings`, then regenerate [references/catalog-index.md](references/catalog-index.md) via `python3 .agents/skills/jade-icons/scripts/sync_jade_catalog.py --write`.
3. Add the `case .<name>:` scene builder in the matching `JadeIconPaths*.swift` file for its category:
   - Use `g.span(t, from:to:)` (real-time `unease`-based) instead of eased-`t` `g.phase(...)` or raw `sin(t * ...)`.
   - For cyclic icons (`motionKind.returnsToRestAtEnd == true`, i.e. `.oscillate` / `.ripple`), use `g.dampedWave` / `g.dampedWaveLinear` / `g.bump` / `g.rattle` so the icon animates decisively mid-flight (`u ∈ (0, 1)`) and returns cleanly to rest at `t = 1`.
   - For persistent-end icons (`returnsToRestAtEnd == false`), ensure measurable end-state delta (`MotionMetrics.restToEndTotalDelta`) and use `g.springSettle(t)` where tactile settling fits.
   - For multi-part rigid tools (brushes, droppers, pens), share one pivot + rotation angle across all rigidly joined parts so sub-parts never shear apart.
4. Update the expected total count in `Tests/Unit/JadeDesignSystemAndIconsTests.swift` (`XCTAssertEqual(JadeIconName.allCases.count, N)` and unique rawValue count). In plugins and descriptors, always store canonical `JadeIconName.rawValue` strings (or resolve via `JadeIconName.resolve(_:fallback:)`).
5. Attach `.jadeHoverTrigger()` on the parent button/card/row container so hover propagates smoothly into the nested `JadeIcon`, and use `.jadeTooltip(...)` (`JadeTooltip.swift`) instead of system `.help(...)`.

### 5. Run Mandatory Verification & Visual QA
Run the bundled verification script (or fast targeted review during iteration):

```bash
# Fast targeted review board for newly edited icon(s) + neighbors
python3 scripts/wp.py icons --changed --with clipboard,settings --proof-dir /tmp/jade-icon-proof

# Full catalog verification & all 4 proof sheets (required before delivery)
python3 scripts/wp.py icons --proof-dir /tmp/jade-icon-proof
```

Verify every check passes with **0 failures and 0 Swift warnings**:
1. Fail-fast Python gates verify `sync_jade_catalog.py --check` (100% l10n, `motionKind` coverage, `displayName` parity, zero stale catalog drift) and `scripts/check-engineering-standards.py` (0 violations, including hardened `JUI-07` across `App`, `Plugins`, `StageHosts`, and `DesignSystem/Components`).
2. Automated XCTest asserts non-empty geometry and safe headroom across all **8 real-time keyframes** (`u ∈ {0.0, 0.10, 0.20, 0.35, 0.50, 0.70, 0.85, 1.0}` mapped via `rease(u)`), rest optical centering (`midX = 15.5 ± 1.2`, `midY = 12.5 ± 1.05`), catalog-wide `64×64 @2x` native `CGContext` pixel optical & structural audit (ink coverage, optical centroid, edge bleed, stroke-width ladder `1.4...2.8`, `bandHeight ≥ 8.0`), monotonic cyclic wrap / pulse / active luminescence, headless `MotionMetrics` invariants, real-time `unease`/`rease`/`dampedWave`/`springSettle` math, Light/Dark/`flat` contrast across all 9 jade stones, Inspector & targeted review board proofs, and zero silent plugin/legacy fallbacks.
3. Inspect `/tmp/jade-icon-proof/prod-icon-system-atlas.png`, `prod-icon-system-atlas-dark.png`, `prod-icon-motion-frames.png`, `prod-icon-inspector-proof.png` (or `prod-icon-targeted-review.png` in targeted mode) using `Read` — or interactively scrub the icon in **Settings → Design System → Icons** with the Keylines + Bounds overlay enabled — against [references/review-checklist.md](references/review-checklist.md).
4. Clean up `/tmp/jade-icon-proof` after inspection.

## Non-Negotiable Guardrails
- **Missing Icons MUST Be Generated Here**: Whenever a UI surface needs an icon that does not yet exist in `JadeIconName` (or would otherwise fall back to an SF Symbol or reuse a semantically unrelated icon), ALWAYS author a new dedicated dynamic Liquid-Glass Jade icon with this skill and verify it with `python3 scripts/wp.py icons` (`scripts/verify_jade_icons.py`).
- **100% Native Swift 6 + SwiftUI `Canvas` (Metal)**: Zero third-party deps, zero WebView/SVG runtime, zero raw SF Symbols in Jade UI controls.
- **0% Idle CPU**: Never add `TimelineView` or infinite loops inside icons; all animation must be driven solely by `progress ∈ [0, 1]` through `JadeAnimatedIconCanvas` (`460 ms cubic-bezier(0.22, 1, 0.36, 1)`), collapsing cleanly under `accessibilityReduceMotion`.
- **Accessibility & Opaque Fallback**: Every icon must stay legible when `flat == true` (`Reduce Transparency` / `Increased Contrast`) and under `.engraved` monochrome mode.
- **Originality**: Never copy proprietary text, scripts, or branding from external icon repos; all geometry, naming, and motifs belong natively to WeavePivot.
