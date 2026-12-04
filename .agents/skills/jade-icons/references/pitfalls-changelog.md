# WeavePivot Jade Icons — Pitfalls & Engineering Changelog

Hard-won lessons from building and upgrading the Liquid-Glass Jade Dynamic Icon System (P0 → P1 → P2). Consult before editing `JadeIconEngine.swift`, `JadeIconSystem.swift`, or icon paths.

## Known Pitfalls (Do Not Repeat)

1. **Feeding Eased `t` Into `sin`/`cos`/`phase` Compresses Motion Into ~75 ms**
   - SwiftUI animates `progress` with `cubic-bezier(0.22, 1, 0.36, 1)`. At linear real time `u = 0.25`, eased `t` is already `~0.68`.
   - **Rule**: Always convert to linear real time via `g.span(t, from:to:)` or `g.dampedWave` / `g.dampedWaveLinear` / `g.bump` / `g.rattle`. Never call `g.phase(t, ...)` in new icons.

2. **Hover-Out Backwards Rewind on Cyclic Icons (`.oscillate` / `.ripple`)**
   - Toggling a `0 → 1 → 0` `progress` target causes bells, ripples, and pulses to play in reverse when the cursor leaves mid-swing.
   - **Rule**: `JadeIcon` drives cyclic icons via a monotonic `cycleCount` (`0 → 1 → 2 → ...`) wrapped by `JadeIcon.wrappedCyclicProgress(_:)`, so hover-out finishes forward cleanly to rest. Persistent icons use directional timing (`460 ms` enter / `260 ms` retreat).

3. **Dark Mode `NSColor` Double-Flip on `.frontGlass`**
   - Dynamic system `NSColor` instances double-adapt inside SwiftUI `Canvas` under Dark Mode, washing out frosted ice-jade glazes.
   - **Rule**: `JadeMaterials.iconGlassSpec` uses pure sRGB translucent stops; always verify Obsidian Dark rendering in `prod-icon-system-atlas-dark.png`.

4. **Collapsing `active` Selection Into `hovered`**
   - Passing `hovered: isSelected || isHovered` locks selected icons permanently in their hover end-pose and kills hover feedback on active tabs/buttons.
   - **Rule**: Keep `hovered` exclusively for pointer hover (propagated via `.environment(\.jadeIconHovered, ...)`), and express selection/active state via `active: Bool` (subsurface caustic luminescence) and `style: .relief` / `.duoJade`.

5. **Opaque Patch Fills Instead of `.knockout` for Badges & Slashes**
   - Painting a solid background-colored circle behind a corner badge or slash breaks over translucent `.floatingGlass` / Dark Mode surfaces.
   - **Rule**: Always use `JadeIconLayer.knockout(mask:children:)` (isolated `ctx.drawLayer` + `.destinationOut`) via `JadeIconScene.withCornerSeal(...)` / `withSlash(...)`.

6. **Rigid Multi-Part Tools Shearing Apart Mid-Flight**
   - Rotating a handle around one pivot while linearly translating a head/collar pulls the instrument apart at intermediate keyframes (`u = 0.35–0.70`).
   - **Rule**: Pre-orient rigid sub-parts in rest pose and apply the exact same `pivot` and `rotateDeg` to every joined layer.

7. **Out-of-Band Stroke Widths & Dead `bandHeight`**
   - Sub-1.4 pt interior lines turn muddy at `16 pt`, and `bandHeight < 8.0` collapses the bottom jade bevel highlight.
   - **Rule**: Keep every `.stroke(..., width:)` in `1.4...2.8` and omit `bandHeight` (`nil`) unless the flat-bottom piece is `≥ 8.0` units tall.

8. **Legacy Icon Leaks Inside `DesignSystem/Components` & Comment/String False Positives**
   - Early `JUI-07` only scanned `App`, `Plugins`, and `StageHosts` for `Image(systemName:)`, allowing `WeaveIcons.system(` or `Label(..., systemImage:)` inside `DesignSystem/Components` to slip past.
   - **Rule**: `JUI-07` now scans `WeavePivot/DesignSystem/Components` too, strips `//` + nested `/* */` comments and blanks string literals for call-site checks, and freezes `WeaveIcons.swift` strictly to AppKit menu/status-bar templates (`systemNSImage`); legacy `WeaveFeatureIcon` / `WeaveIcons.feature` and `wp-icon-*` SVG assets are removed with zero allowlist exceptions.

## Engineering Changelog

- **P0 (Foundation & SSOT Hardening)**:
  - Fixed real-time `unease`/`rease` cubic-bezier inversion and 8-keyframe motion math; unified `logicalToCanvasTransform`; fixed Dark Mode `iconGlassSpec` double-flip; created `sync_jade_catalog.py` SSOT generator & `verify_jade_icons.sh` fail-fast gate.
- **P1 (7-Pattern Motion Grammar & Live Inspector)**:
  - Added `JadeIconMotionKind` across all catalog icons with headless `MotionMetrics` invariants; upgraded `JadeIconInspectorCard` with Light/Dark/`flat`/Keyline stage, `16–52 pt` preview strip, real-time `rease` scrubber, Replay, and 1-click Swift snippet copy.
- **P2 (Motion Physics, Knockout/Geometry, Optical Pixel Audit & Legacy Freeze)**:
  - Added monotonic cyclic wrap-forward, directional `460 ms` enter / `260 ms` retreat curves, `pulse: Int` click feedback, `active: Bool` subsurface caustic luminescence, and hover-vs-active separation across `JadeControls`/`JadeDisplayComponents`.
  - Added `JadeIconLayer.knockout`, `withCornerSeal`/`withSlash` combinators, and `JadeIconGeo.arrow`/`arrowHead(corner:)`/`gear`/`scaleAt`.
  - Froze `WeaveIcons.swift`, migrated all production SwiftUI legacy icon leaks, removed 7 dead legacy string shims, and hardened `JUI-07` in both Python and XCTest.
  - Normalized 5 out-of-band stroke widths and `.mail`'s dead `bandHeight`; added catalog-wide `64×64 @2x` native `CGContext` pixel optical & structural auditor with auto-pruning `auditWaivers`; added `--only`/`--with`/`--changed` targeted review proof board and `lookup_jade_icon.py`.
