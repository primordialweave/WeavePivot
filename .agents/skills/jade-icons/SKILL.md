---
name: jade-icons
description: Author, extend, refine, and verify WeavePivot's native Swift 6 / SwiftUI Canvas (Metal) Liquid-Glass Jade dynamic icons with traditional Chinese artifact motifs (液态玻璃 × 温润玉石 × 中国传统器物动态图标). Use whenever adding new icons, redrawing or adjusting existing JadeIconName glyphs, tuning hover motion or jade materials, bridging legacy SF Symbols, or running icon centering/keyframe/atlas verification in WeavePivot.
---

# WeavePivot Jade Icons (`jade-icons`)

Author and maintain WeavePivot's native Swift 6 + SwiftUI `Canvas` (Metal) dynamic icon system without visual drift. Reuse the existing engine in `WeavePivot/DesignSystem/Jade/` — never rewrite `JadeIconRenderer` or introduce SVG/WebView/third-party icon libraries or raw `SF Symbols` in Jade UI surfaces.

## Source Architecture (Do Not Duplicate)

| File | Responsibility |
| :--- | :--- |
| `WeavePivot/DesignSystem/Jade/JadeIconEngine.swift` | `JadeIconGeo` geometry kit (`31 × 29` canvas), `JadeIconLayer`, `JadeMarkRole`, `JadeIconScene`, and Metal-backed `JadeIconRenderer` (reuse as-is unless adding a reusable geometric primitive) |
| `WeavePivot/DesignSystem/Jade/JadeMaterials.swift` | 9 authentic jade stone varieties (`JadeMaterial`) and `OpticalSpec` / `softSelectionSpec` |
| `WeavePivot/DesignSystem/Jade/JadeIconSystem.swift` | `JadeIconName` enum (`category`, `displayName`, `artifactMotif`, `semanticMaterial`, `fromLegacySymbol`), `JadeIconStyle`, `JadeIcon`, and `jadeHoverTrigger()` |
| `WeavePivot/DesignSystem/Jade/JadeTooltip.swift` | Custom Liquid Celadon Glass hover tooltip (`JadeTooltipBubble`, `JadeTooltipPresenter`, `.jadeTooltip(...)`) mandatory for all icon hovers |
| `WeavePivot/DesignSystem/Jade/JadeIconPathsCore.swift` | `JadeIconScene.forIcon` router + Categories **A** (`modules`) & **B** (`actions`) |
| `WeavePivot/DesignSystem/Jade/JadeIconPathsContent.swift` | Categories **C** (`content`) & **E** (`settings`) |
| `WeavePivot/DesignSystem/Jade/JadeIconPathsTools.swift` | Categories **D** (`tools`) & **F** (`editor`) |
| `Tests/Unit/JadeDesignSystemAndIconsTests.swift` | Automated verification: count, non-empty metadata, 5-keyframe geometry, optical centering, headroom, `@2x` atlas + motion storyboard proof rendering |

## Bundled References & Verifier

Load only what the task requires:

- **Hard visual, geometry, optical & motion rules**: Read [references/design-rules.md](references/design-rules.md) before designing any new or modified icon.
- **Swift API & 6 canonical structural recipes**: Read [references/swift-api-and-patterns.md](references/swift-api-and-patterns.md) when writing `JadeIconScene` Swift code.
- **Current 121-icon catalog & semantic materials**: Read [references/catalog-index.md](references/catalog-index.md) first to verify an icon does not already exist and to match neighboring motifs.
- **Deterministic verification script**: Run `scripts/verify_jade_icons.sh` after every icon change (supports `--proof-dir <dir>` to render `@2x` PNG atlas & 5-keyframe motion storyboard for visual inspection).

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

Wire all 4 touchpoints:
1. Add the enum case + `category` + `displayName` + `artifactMotif` (+ optional `semanticMaterial` & `fromLegacySymbol`) in `WeavePivot/DesignSystem/Jade/JadeIconSystem.swift`.
2. Add the `case .<name>:` scene builder in the matching `JadeIconPaths*.swift` file for its category.
3. Update the expected total count in `Tests/Unit/JadeDesignSystemAndIconsTests.swift` (`XCTAssertEqual(JadeIconName.allCases.count, N)` and unique rawValue count) and update [references/catalog-index.md](references/catalog-index.md).
4. If the icon sits inside a button, card, or selectable row, attach `.jadeHoverTrigger()` on the parent container so hover propagates smoothly into the nested `JadeIcon`.
5. **Mandatory Custom Tooltip (`JadeTooltip`)**: Every hoverable icon button, toolbar icon, icon tile, or compact swatch MUST use `.jadeTooltip(...)` (`JadeTooltip.swift`) instead of system `.help(...)`. `JadeIconButton`, `JadeCircleButton`, and `JadeColorSwatch` wire `.jadeTooltip(...)` automatically.

### 5. Run Mandatory Verification & Visual QA
Run the bundled verification script:

```bash
.agents/skills/jade-icons/scripts/verify_jade_icons.sh --proof-dir /tmp/jade-icon-proof
```

Verify every check passes with **0 failures and 0 Swift warnings**:
1. Automated test asserts non-empty geometry across all 5 keyframes (`0.0, 0.35, 0.50, 0.70, 1.0`).
2. Rest bounds satisfy optical centering (`midX = 15.5 ± 1.1`, `midY = 12.5 ± 0.95`) and safe headroom (`±14.5 + 1.5` from center) so nothing clips at 14–52 pt.
3. Inspect `/tmp/jade-icon-proof/prod-icon-system-atlas.png` and `prod-icon-motion-frames.png` (using `read_file`) to confirm silhouette clarity at small sizes, clean outside outlines, no sliver gaps, smooth hover arrival with zero terminal snap, and visual parity with neighboring icons.
4. Clean up `/tmp/jade-icon-proof` after inspection.

## Non-Negotiable Guardrails
- **Missing Icons MUST Be Generated Here**: Whenever a UI surface needs an icon that does not yet exist in `JadeIconName` (or would otherwise fall back to an SF Symbol or reuse a semantically unrelated icon), ALWAYS author a new dedicated dynamic Liquid-Glass Jade icon with this skill and verify it with `scripts/verify_jade_icons.sh`.
- **100% Native Swift 6 + SwiftUI `Canvas` (Metal)**: Zero third-party deps, zero WebView/SVG runtime, zero raw SF Symbols in Jade UI controls.
- **0% Idle CPU**: Never add `TimelineView` or infinite loops inside icons; all animation must be driven solely by `progress ∈ [0, 1]` through `JadeAnimatedIconCanvas` (`460 ms cubic-bezier(0.22, 1, 0.36, 1)`), collapsing cleanly under `accessibilityReduceMotion`.
- **Accessibility & Opaque Fallback**: Every icon must stay legible when `flat == true` (`Reduce Transparency` / `Increased Contrast`) and under `.engraved` monochrome mode.
- **Originality**: Never copy proprietary text, scripts, or branding from external icon repos; all geometry, naming, and motifs belong natively to WeavePivot.
