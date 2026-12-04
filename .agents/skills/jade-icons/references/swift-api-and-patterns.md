# Swift 6 API & Canonical Icon Recipes

Reference for authoring `JadeIconScene` definitions inside `WeavePivot/DesignSystem/Jade/JadeIconPaths*.swift`.

## 1. `JadeIconGeo` Primitives (`JadeIconEngine.swift`)

```swift
let g = JadeIconGeo.self
let kr = g.kr // 2.2 (outer jade body fill radius)
let cr = g.cr // 1.2 (interior ivory content radius)
```

| Helper | Purpose |
| :--- | :--- |
| `g.lerp(a, b, t)` | Linear interpolation for eased `t ∈ [0, 1]` |
| `g.unease(t)` | Exact inverse of `cubic-bezier(0.22, 1, 0.36, 1)` returning linear real time `u ∈ [0, 1]` |
| `g.rease(u)` | Forward `cubic-bezier(0.22, 1, 0.36, 1)` converting linear real time `u ∈ [0, 1]` → eased `t` (for Inspector scrubbing & sampling) |
| `g.span(t, from: 0.0, to: 0.55)` | Real-time sub-window `[0, 1]` progress (uses `unease(t)` internally; **always prefer over `phase`**) |
| `g.dampedWave(t, cycles: 2.0)` | Real-time damped oscillation `(1 - s) · sin(cycles · π · s)` where `s = smoothstep(unease(t))`, zero value & derivative at `t = 0, 1` |
| `g.dampedWaveLinear(u, cycles: 2.0)` | Same damped oscillation `(1 - s) · sin(cycles · π · s)` on an already-linear sub-window `u = g.span(...)` |
| `g.dampedCosine(t, cycles: 1.5)` | Real-time damped cosine `(1 - u)² · cos(cycles · π · u)` starting at `1` and settling smoothly to `0` |
| `g.bump(t)` | Smooth real-time `0 → 1 → 0` pulse `sin(π · settle(unease(t)))` with zero terminal slope for blinks & pulses |
| `g.rattle(t, amplitude: 14.0, halfTurns: 3.0)` | Real-time damped alert/whisk shake (`amplitude · 0.75 · (1 - s) · sin(k · π · s)`, `k ≤ 3`) returning smoothly to `0` |
| `g.springSettle(t, cycles: 1.5)` | Tactile arrival `1 - (1 - u)³ · cos(cycles · π · u)` (`0 → ~1.05–1.06 → 1.0`) settling onto exact `1.0` |
| `g.logicalToCanvasTransform(for: size)` | Shared `31 × 29` → `Canvas` transform used identically by `JadeIconRenderer.render` and `renderDiagnostics` |
| `g.rect(x, y, w, h, r: kr)` | Uniform rounded rectangle |
| `g.rect(x, y, w, h, radii: (tl, tr, br, bl))` | Per-corner rounded rectangle (great for front flaps & header strips) |
| `g.poly([(x, y), ...], r: kr)` / `radii: [...]` | Smooth quadratic-corner rounded polygon |
| `g.circle(cx, cy, r)` / `g.oval(cx, cy, rx, ry)` | Circle or ellipse |
| `g.capsuleRing(cx:, cy:, w:, h:, wall:)` | Even-odd hollowed capsule ring (pass `evenOdd: true` to layer) |
| `g.lines(x:, y:, widths: [...], spacing: 3.0)` | Horizontal content strokes spaced for 16–24 pt legibility |
| `g.polyline([(x, y), ...], closed: false)` | Open or closed polyline |
| `g.frontPiece(leftCircle:rightCircle:chordY:cornerRadius:)` | Curved liquid-glass front slice matching circular/cloud silhouettes |
| `g.cloud(left:top:right:)` | Triple-lobe Eastern auspicious cloud (`祥云`) |
| `g.plumBiDisc(cx:cy:petals:rOut:rIn:)` | Song-dynasty carved 8-petal plum-blossom jade bi-disc (`宋式梅花玉璧`) |
| `g.star(cx:cy:points:rOut:rIn:corner:)` | Carved Chinese begonia-star (`海棠玉星`) |
| `g.sector(cx:cy:startDeg:sweepDeg:r:)` | Circular pie sector (`0°` = 12 o'clock clockwise) |
| `g.arcArrow(cx:cy:fromDeg:toDeg:r:)` | Returns `(arc: Path, head: Path)` with crisp solid triangle arrowhead |
| `g.arrowHead(tip:dir:length:halfWidth:corner:)` | Crisp solid rounded triangular arrowhead (`corner = 0.45` default; never thick V-strokes) |
| `g.arrow(from:to:headLength:headHalfWidth:headCorner:)` | Returns `(shaft: Path, head: Path)` with shaft automatically trimmed inside arrowhead base |
| `g.gear(cx:cy:teeth:rOut:rIn:toothRatio:corner:holeRadius:)` | Smooth rounded mechanical gear (with optional even-odd center hole when `holeRadius > 0`) |
| `g.scaleAt(path, scaleX, scaleY:pivot:)` | Shorthand scaling helper around a chosen pivot point (`JadeIconGeo.center` default) |
| `g.ruyiFolderBack(x:y:w:h:tabW:tabH:tiltX:)` | Ruyi-eared traditional jade folio back piece (`如意云耳`) |
| `g.transformed(path, translate:rotateDeg:scaleX:scaleY:pivot:)` | Transforms geometry before lighting so top-down luster stays upright |

> **Deprecated pattern**: Never call `g.phase(t, ...)` or pass eased `t` directly to `sin`/`cos` in new icons — always use `g.span(t, from:to:)` or real-time helpers (`dampedWave`, `bump`, `rattle`).

## 2. `JadeIconLayer`, Combinators & `JadeMarkRole`

```swift
// Layer cases (drawn strictly back-to-front)
.backJade(Path, bandHeight: CGFloat? = nil, shadow: Bool = true, outline: Bool = true, evenOdd: Bool = false)
.ivory(Path, outline: Bool = false, opacity: CGFloat = 1.0)
.frontGlass(Path, bandHeight: CGFloat? = nil, shadow: Bool = false, outline: Bool = true, evenOdd: Bool = false)
.fill(Path, role: JadeMarkRole, opacity: CGFloat = 1.0, evenOdd: Bool = false)
.stroke(Path, width: CGFloat = 1.8, role: JadeMarkRole, opacity: CGFloat = 1.0, trimTo: CGFloat = 1.0)
.clipped(Path, [JadeIconLayer])
.group(opacity: CGFloat, [JadeIconLayer])
.knockout(mask: Path, opacity: CGFloat = 1.0, children: [JadeIconLayer]) // isolated ctx.drawLayer + .destinationOut

// Scene combinators built on .knockout
scene.withCornerSeal(at: .bottomRight, radius: 4.8, gap: 1.4, role: .cinnabarSeal, glyph: ...)
scene.withCornerSeal(mask: customMask, opacity: 1.0, sealLayers: [...])
scene.withSlash(from: (5.0, 21.5), to: (26.0, 3.5), width: 2.2, gap: 1.6, role: .deepMark, trimTo: t)

// Roles: .whiteMark | .deepMark | .softLine | .accent | .cinnabarSeal | .secondaryStone(JadeMaterial)
```

## 3. Seven Canonical Structural Archetypes

Pick the closest archetype before writing a new icon.

### Archetype A — Layered Folio / Coffer (Opening Flap + Rising Ivory Content)
Use for containers, folders, archives, toolboxes, wallets (`files`, `toolbox`, `archive`):
```swift
let back = g.ruyiFolderBack(x: 4.2, y: g.lerp(2.2, 3.0, t), w: 22.6, h: g.lerp(20.6, 19.8, t), tabW: 8.2, tabH: 3.0, tiltX: g.lerp(0, 0.5, t))
let scrollY = g.lerp(9.0, 7.6, t)
let scroll = g.rect(7.2, scrollY, 16.4, 9.4, r: cr)
let front = g.poly([
    (g.lerp(4.2, 6.4, t), g.lerp(7.6, 12.6, t)),
    (g.lerp(26.8, 28.6, t), g.lerp(7.6, 12.6, t)),
    (g.lerp(26.8, 27.3, t), 22.8),
    (g.lerp(4.2, 5.1, t), 22.8)
], radii: [g.lerp(1.9, 1.7, t), g.lerp(1.9, 1.7, t), kr, kr])
return JadeIconScene(layers: [
    .backJade(back, bandHeight: 19.8),
    .ivory(scroll),
    .stroke(g.lines(x: 10.2, y: scrollY + 2.6, widths: [7.4]), width: 1.5, role: .softLine),
    .fill(g.rect(19.4, scrollY + 1.8, 2.2, 2.2, r: 0.5), role: .cinnabarSeal),
    .frontGlass(front, bandHeight: g.lerp(15.2, 10.2, t), shadow: true)
])
```

### Archetype B — Rotating Bi-Disc / Medallion (Top Light Locked)
Use for settings, convert, refresh, star, clock (`settings`, `convert`, `refresh`):
```swift
let outer = g.circle(15.5, 12.5, 11.4)
let inner = g.circle(15.5, 12.5, 7.6)
let rot = g.lerp(0, 180, t)
let a1 = g.arcArrow(fromDeg: 205, toDeg: 310, r: 4.5)
let a2 = g.arcArrow(fromDeg: 25, toDeg: 130, r: 4.5)
return JadeIconScene(layers: [
    .backJade(outer),
    .frontGlass(inner, shadow: true),
    .stroke(g.transformed(a1.arc, rotateDeg: rot), width: 2.0, role: .deepMark),
    .fill(g.transformed(a1.head, rotateDeg: rot), role: .deepMark),
    .stroke(g.transformed(a2.arc, rotateDeg: rot), width: 2.0, role: .deepMark),
    .fill(g.transformed(a2.head, rotateDeg: rot), role: .deepMark)
])
```

### Archetype C — Interlocking Even-Odd Jade Rings
Use for brand knot, links, chains (`brand`, `link`, `command`):
```swift
let gap = g.lerp(4.2, 3.4, t)
let rot = g.lerp(-45, -38, t)
let r1 = g.transformed(g.capsuleRing(cx: 15.5 - gap, cy: 12.5, w: 14.8, h: 9.2, wall: 2.8), rotateDeg: rot)
let r2 = g.transformed(g.capsuleRing(cx: 15.5 + gap, cy: 12.5, w: 14.8, h: 9.2, wall: 2.8), rotateDeg: rot)
return JadeIconScene(layers: [
    .backJade(r1, evenOdd: true),
    .frontGlass(r2, shadow: true, evenOdd: true)
])
```

### Archetype D — Portrait Board + Ivory Slip + Clasp + Animated Stroke Trim
Use for clipboard, document, notes, checklist (`clipboard`):
```swift
let board = g.rect(6.3, 3.0, 18.4, 20.4, r: kr)
let paper = g.rect(8.7, 7.0, 13.6, 14.0, r: cr)
let clasp = g.rect(10.6, g.lerp(1.2, 0.7, t), 9.8, 4.4, radii: (1.8, 1.8, 1.2, 1.2))
let check = g.polyline([(11.8, 15.6), (14.4, 18.2), (19.2, 13.2)])
return JadeIconScene(layers: [
    .backJade(board),
    .ivory(paper),
    .stroke(g.lines(x: 11.2, y: 10.2, widths: [8.6]), width: 1.6, role: .softLine),
    .stroke(check, width: 2.2, role: .deepMark, trimTo: g.lerp(0.32, 1.0, t)),
    .frontGlass(clasp, shadow: true),
    .fill(g.circle(15.5, g.lerp(3.4, 2.9, t), 1.1), role: .cinnabarSeal)
])
```

### Archetype E — Clipped Interior Scene (No Edge Bleed)
Use for images, scans, split panes, meters (`image`, `split`, `ocr`):
```swift
let frame = g.rect(4.2, 5.6, 22.6, 16.0, r: kr)
return JadeIconScene(layers: [
    .backJade(backFrame, bandHeight: 14.8),
    .frontGlass(frame, shadow: true),
    .clipped(frame, [
        .ivory(moon),
        .backJade(mtn1, shadow: false, outline: false),
        .fill(mtn2, role: .deepMark, opacity: 0.72)
    ])
])
```

### Archetype F — Real-Time Damped Oscillation & Staggered Ripple (`returnsToRestAtEnd == true`)
Use for bells, tags, warnings, whisks (`.oscillate`) and ripples/pulses/blinks (`.ripple`):
```swift
// Pendulum / alert rattle (returns cleanly to rest at t = 1)
let swing = g.rattle(t, amplitude: 14.0)
let body = g.transformed(rawBody, rotateDeg: swing, pivot: CGPoint(x: 15.5, y: 3.0))

// Staggered real-time ripple across 3 beads
let r0 = g.dampedWaveLinear(g.span(t, from: 0.00, to: 0.65), cycles: 1.0)
let r1 = g.dampedWaveLinear(g.span(t, from: 0.15, to: 0.80), cycles: 1.0)
let r2 = g.dampedWaveLinear(g.span(t, from: 0.30, to: 0.95), cycles: 1.0)
```

### Archetype G — Rigid-Body Compound Tool with Shared Pivot (`eyedropper` / `broom`)
When multiple layers represent one rigid physical instrument, build or pre-rotate them in rest pose and share one `pivot` + `rotateDeg` so parts stay locked together across every frame:
```swift
let pivot = CGPoint(x: 15.5, y: 12.5)
let angle = g.lerp(42.0, 32.0, g.springSettle(t))
let bulb   = g.transformed(g.rect(12.8, 2.2, 5.4, 7.6, r: 2.5), rotateDeg: angle, pivot: pivot)
let collar = g.transformed(g.rect(11.3, 9.0, 8.4, 2.6, r: 1.1), rotateDeg: angle, pivot: pivot)
let tube   = g.transformed(g.rect(13.6, 11.2, 3.8, 9.8, radii: (0.8, 0.8, 1.8, 1.8)), rotateDeg: angle, pivot: pivot)
```

## 4. UI Call-Site & Inspector Environment Rules

```swift
// Navigation / toolbar / list icon (15–22 pt) with hover vs active luminescence separation
JadeIcon(
    name: .clipboard,
    size: 18,
    style: isSelected ? .relief : .duoJade,
    useSemanticMaterial: true,
    active: isSelected,     // optional subsurface caustic luminescence (independent of hover)
    pulse: clickCount       // optional tactile 320 ms compression-rebound + glow boost
)

// Monochrome incised icon sitting on a solid saturated emerald button
JadeIcon(name: .copy, size: 16, style: .engraved, monochromeColor: .white)

// Adaptive engraved icon (auto Light/Dark foreground ink when monochromeColor is nil)
JadeIcon(name: .copy, size: 16, style: .engraved)

// Large header / card emblem (32–52 pt) — supports optional active / pulse (hover propagates via .jadeHoverTrigger())
JadeGlyph(.capture, size: 38, active: isRunning)

// Propagate parent hover into descendant JadeIcon / JadeGlyph
rowView.jadeHoverTrigger()

// Deterministic scrubbing & optical diagnostics (Icon Inspector / visual tests)
JadeIcon(name: .eyedropper, size: 52, style: .duoJade, useSemanticMaterial: true)
    .environment(\.jadeIconPreviewProgress, JadeIconGeo.rease(linearU))
    .environment(\.jadeIconPreviewAnimated, false)
    .environment(\.jadeIconDiagnostics, .all)
```

## 5. Headless Telemetry API (`JadeIconScene.motionMetrics`)

```swift
let metrics = JadeIconScene.motionMetrics(for: .bell)
// metrics.restBounds, metrics.unionBounds, metrics.flattenedLayerCount, metrics.inferredKeyline
// metrics.restToEndTotalDelta, metrics.maxMidFlightTotalDelta, metrics.hasMeasurableMotion
```
