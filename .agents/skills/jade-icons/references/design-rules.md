# WeavePivot Jade Icons — Design, Optical & Motion Rules

Hard visual and mathematical specifications for WeavePivot's **Liquid-Glass Jade × Traditional Chinese Artifact** dynamic icon system. Every new or edited icon MUST obey every rule below so all icons read as one hand-carved set.

## Table of Contents
1. [Canvas, Centering & Keylines](#1-canvas-centering--keylines)
2. [Three-Layer Liquid-Glass Jade Stack](#2-three-layer-liquid-glass-jade-stack)
3. [Corners, Outside Outlines, Spacing & Thickness Band](#3-corners-outside-outlines-spacing--thickness-band)
4. [Nine Jade Stone Varieties & Mark Roles](#4-nine-jade-stone-varieties--mark-roles)
5. [Traditional Chinese Artifact Aesthetic Discipline](#5-traditional-chinese-artifact-aesthetic-discipline)
6. [Hover Motion Choreography (460 ms Curve)](#6-hover-motion-choreography-460-ms-curve)
7. [Automated Verification Thresholds & Visual Checklist](#7-automated-verification-thresholds--visual-checklist)

---

## 1. Canvas, Centering & Keylines

- **Logical coordinate space**: `31 × 29` canvas (`x ∈ [0, 31]`, `y ∈ [-2, 27]`), rendered inside `JadeIconRenderer` with `logicalSpan = 29.0` mapped dead-center onto the SwiftUI `Canvas`.
- **Optical center**: **`JadeIconGeo.center = (15.5, 12.5)`**. Always align icons to this optical center — NEVER bottom-align.
- **Four fill keylines** (outside outline adds `+1.0` per side automatically):
  - **Circle**: diameter `23.0` (radius `11.5`, typically `r = 11.2–11.4`).
  - **Square**: `20.6 × 20.6` (`x = 5.2, y = 2.2`).
  - **Landscape**: `23.0 × 18.4` (`x = 4.0, y = 3.3`, or `22.6 × 18.6`).
  - **Portrait**: `18.4 × 23.0` (`x = 6.3, y = 1.0`, or `18.4 × 20.4` + top clasp).
- **Organic compensation**: Stars, clouds, and plum-blossom bi-discs may extend up to `~1.0` unit beyond the nominal keyline to match visual mass.
- **Compound icons** (primary object + badge/loupe/arrow): Keep the primary object full-sized along at least one keyline axis; keep total bounds within `23 × 23` and place secondary attachments at `1.0–1.5` gap or overlapping cleanly on one corner.
- **Hard automated bounds** (enforced in `JadeDesignSystemAndIconsTests.swift`):
  - Rest `midX`: **`15.5 ± 1.1`**
  - Rest `midY`: **`12.5 ± 0.95`**
  - Safe headroom across all edges: `minX ≥ -0.5`, `maxX ≤ 31.5`, `minY ≥ -3.5`, `maxY ≤ 28.5` (leaves room for outside outlines and hover lift without clipping).

---

## 2. Three-Layer Liquid-Glass Jade Stack

`JadeIconRenderer` renders layers strictly **back-to-front**. Compose every physical-object icon with at least **two structural layers**:

1. **Back Jade Stone (`.backJade`)**:
   - Mid-tone translucent jade gradient (`crown → body → deepEdge`), warm lower subsurface luminescence ("水头" caustic), top wet-polish inner highlight (`dy = +0.80`), colored ambient cast shadow, and true outside outline.
2. **Mutton-Fat Ivory Content (`.ivory`, optional)**:
   - Warm宣纸 / 羊脂白玉片 nestled between back jade and front glass (e.g., scroll inside folio, dial inside clock, slip inside clipboard).
   - Default `outline: false` when fully enclosed inside jade layers.
   - **Critical rule**: If `.ivory` protrudes outside the jade body onto a light canvas (e.g., a rising card, tray, or top clasp), either pass `outline: true` or render the protruding piece as `.frontGlass` so its edge never vanishes against pale backgrounds.
3. **Front Liquid-Glass Ice Jade (`.frontGlass`)**:
   - Semi-transparent frosted ice-jade glaze (`0.74–0.86` opacity) that gently refracts underlying `.ivory` and `.backJade`, topped with a diagonal specular sheen, lower warm caustic bounce, bright upper bevel rim (`dy = +0.90`), and true outside outline.
   - Give front flaps rounded upper corners (`1.6–2.0`) so the darker `.backJade` peeks out behind the corners, establishing unmistakable depth. Never slice a front flap flush across the entire silhouette with identical corners unless it is an integral top header strip (like a calendar/window title bar).
4. **Carved Marks (`.fill` / `.stroke`) & Clipped/Grouped Sub-Layers (`.clipped` / `.group`)**:
   - Objects emerging from an opening (rising scroll, moving strip, landscape inside frame) MUST sit inside `.clipped(openingMask, [...])` so they visibly emerge from the aperture rather than floating behind the back layer.
   - **Single-layer exception**: Pure UI utility symbols centered on a standard disc (`Ø23`) or plaque (`20.6²`) (e.g., `check`, `plus`, `play`, `info`) may use `.backJade` + crisp `.whiteMark` symbol without shrinking the symbol inside a front flap.

---

## 3. Corners, Outside Outlines, Spacing & Thickness Band

- **Corner radii**:
  - Primary body fill: `JadeIconGeo.kr = 2.2` (outside outline `+1.0` produces perceived outer radius `3.2`).
  - Interior ivory content: `JadeIconGeo.cr = 1.2`.
  - Front flap upper shoulders: `1.6–2.0`.
- **True outside outline**: `JadeIconRenderer.drawOutsideOutline` strokes `2 × outlineWidth` and punches out the interior with `.destinationOut`. Never manually double-stroke paths.
- **No doubled seam lines**: Adjacent parts (e.g., lid over coffer rim) must overlap cleanly by `0.5–1.0` unit rather than sitting edge-to-edge with two parallel strokes. Draw assembled parts sequentially back-to-front (each with its own outline) instead of drawing all fills then all outlines.
- **No sliver gaps**:
  - Any framed color ring/border inside an outline must be at least `2.0` units wide; otherwise let the content meet the edge cleanly.
  - Marks (lines, dots, seals) must either touch cleanly or stay **`≥ 2.0` units** away from shape edges and neighboring marks in both rest (`t = 0`) and hover (`t = 1`) states.
- **Minimum readable detail**: Every meaningful dot, seal, or feature must be **`≥ 2.2–2.4` units** (visible at `16–24 pt`). Limit interior text lines to **1–3 lines** spaced `3.0–3.6` units apart (`JadeIconGeo.lines`).
- **Stroke weight ladder** (engine scales automatically by `strokeBoost` at `≤ 16 pt`):
  - Secondary / ivory content lines: `1.3–1.6`
  - Structural brackets / standard strokes: `1.8–2.0`
  - Directional arrows & primary glyphs: `2.1–2.3`
  - Never build arrowheads from thick overlapping V-strokes — ALWAYS use `JadeIconGeo.arrowHead(...)` or `JadeIconGeo.arcArrow(...)` for a solid rounded triangle tip.
- **Bottom bevel thickness band (`bandHeight`)**:
  - Pass `bandHeight` ONLY on flat-bottom rectangular pieces where `height ≥ 8.0` and the lower `~3.0` units are visually uncluttered.
  - Omit `bandHeight` (`nil`) on circles, clouds, bi-discs, stars, diamonds, or busy-bottomed shapes.

---

## 4. Nine Jade Stone Varieties & Mark Roles

Defined in `WeavePivot/DesignSystem/Jade/JadeMaterials.swift`:

| `JadeMaterial` | Chinese Name | Semantic Role |
| :--- | :--- | :--- |
| `.imperialEmerald` | 帝王绿翡翠 | Default workspace accent & primary modules/actions |
| `.celadonJade` | 冰种青玉 | Soft selection surfaces, light jade bodies |
| `.muttonFatWhite` | 羊脂白玉 | Waxy porcelain-white stone surfaces |
| `.blueWater` | 晴水蓝玉 | Links, images, video, cloud/network, desktop, globe, eyedropper, download |
| `.amberHoney` | 黄沁蜜玉 | Archives, unarchive, filled stars, bolts, sketch gem, highlighter, sun, bell |
| `.roseHibiscus` | 芙蓉粉玉 | Palette, music, sticker, creative accents |
| `.lavenderViolet` | 春彩紫玉 | Code, JSON braces, regex sparkles, Base64, science/flask |
| `.cinnabarRed` | 朱砂红玉 | Bookmarks, filled pins, tiny red seal accents (`.cinnabarSeal`) |
| `.obsidianInk` | 玄墨玉 | Dark badges & high-contrast ink accents |

**Mark contrast rules (`JadeMarkRole`)**:
- On mid-tone `.backJade` → use **`.whiteMark`** (automatically switches to dark ink when `spec.isLight` or `.engraved`).
- On light `.frontGlass` or `.ivory` → use **`.deepMark`** or **`.softLine`**.
- Overlapping moving parts (e.g., clock hands, opposing arrows) → contrast with `.whiteMark` vs `.deepMark` or `.accent` vs `.deepMark`, capped by a small hub bead on top.
- Subtle Chinese seal accent → **`.cinnabarSeal`** (use sparingly — a single `1.1–2.2` bead or `2.2 × 2.2` square seal, never overpowering the jade stone).

---

## 5. Traditional Chinese Artifact Aesthetic Discipline

- Fuse **modern macOS clarity** with **Song-dynasty jade craft**: every icon must remain immediately recognizable as a desktop software action at `16 pt`, with Eastern character expressed through **proportion, stone layering, ruyi tabs (`ruyiFolderBack`), plum bi-discs (`plumBiDisc`), lattice corners, auspicious clouds (`cloud`), and occasional tiny cinnabar seals** — NEVER intricate calligraphy or cluttered ornament that turns muddy at small sizes.
- Naming rule in `JadeIconName.artifactMotif`: concise 4–6 character artifact name + ` · 悬停` + 2–3 character physical action (e.g., `如意玉夹手札 · 悬停批钩`).

---

## 6. Hover Motion Choreography (460 ms Curve)

- **Timing curve**: `Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.46)` driven solely by `progress: CGFloat` (`0.0` rest → `1.0` hover) inside `JadeAnimatedIconCanvas`.
- **Interruptible & zero-idle**: Because every path is a pure function of `t ∈ [0, 1]`, rapid pointer enter/leave reverses smoothly mid-flight with zero jumps and **0% CPU at rest**.
- **Choreographed sequencing**: Use `JadeIconGeo.phase(t, from:to:)` for multi-stage motion (e.g., lid lifts `0.0...0.55`, then scroll rises `0.35...1.0`).
- **Oscillating / reciprocating motion** (bells, chimes, gentle sweeps): Use `JadeIconGeo.dampedWave(t, cycles: 2.0)` (`(1 - t) * sin(k * π * t)`), which starts at `0`, oscillates cleanly in the front half, and arrives at `0` with smooth deceleration — never an infinite loop or abrupt snap.
- **Keep lighting top-down during rotation**: Rotating parts (`g.transformed(..., rotateDeg: ...)`) transform the path geometry BEFORE passing to `.backJade`/`.frontGlass`, so `JadeIconRenderer`'s top-down gradient, wet rim, and downward shadow always stay locked to the upper light source!
- **Readability at 24–28 pt**: Hover delta must be unmistakably visible at small sizes (translate `1.0–3.0` units, rotate `6°–45°`, trim stroke `0.32 → 1.0`, or open flap `3–5` units) without introducing awkward occlusions at `t = 1.0`.
- **Reduce Motion**: `JadeIcon` disables the animation automatically when `accessibilityReduceMotion` is enabled; ensure both `t = 0.0` and `t = 1.0` look balanced as static frames.

---

## 7. Automated Verification Thresholds & Visual Checklist

Always run `.agents/skills/jade-icons/scripts/verify_jade_icons.sh --proof-dir /tmp/jade-icon-proof` and check both automated gates and rendered PNGs:

- [ ] **Automated tests green**: `JadeDesignSystemAndIconsTests` passes (`allCases.count`, non-empty `displayName` & `artifactMotif`, 5 keyframes `0.0 / 0.35 / 0.50 / 0.70 / 1.0`, centering `midX = 15.5 ± 1.1` & `midY = 12.5 ± 0.95`, headroom, legacy bridge, `@2x` atlas & storyboard).
- [ ] **Small-size clarity (`16–24 pt`)**: Instantly recognizable alongside neighboring icons in `prod-icon-system-atlas.png`.
- [ ] **5-frame motion inspection**: Inspect `prod-icon-motion-frames.png` for smooth interpolation, no Z-order stroke leaks, and clean terminal rest.
- [ ] **Multi-material & flat contrast**: Legible under `.imperialEmerald`, `.amberHoney` (light/warm stone), `.blueWater`, `.engraved` monochrome, and `flat = true` (`Reduce Transparency`).
- [ ] **Zero Swift 6 compiler warnings**.
