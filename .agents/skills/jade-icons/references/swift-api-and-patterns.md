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
| `g.lerp(a, b, t)` | Linear interpolation for `t ∈ [0, 1]` |
| `g.phase(t, from: 0.0, to: 0.5)` | Sub-range `[0, 1]` progress for staged choreography |
| `g.dampedWave(t, cycles: 2.0)` | Damped oscillation `(1 - t) * sin(cycles * π * t)` returning to `0` smoothly |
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
| `g.arrowHead(tip:dir:length:halfWidth:)` | Crisp solid rounded triangular arrowhead (never thick V-strokes) |
| `g.ruyiFolderBack(x:y:w:h:tabW:tabH:tiltX:)` | Ruyi-eared traditional jade folio back piece (`如意云耳`) |
| `g.transformed(path, translate:rotateDeg:scaleX:scaleY:pivot:)` | Transforms geometry before lighting so top-down luster stays upright |

## 2. `JadeIconLayer` & `JadeMarkRole`

```swift
// Layer cases (drawn strictly back-to-front)
.backJade(Path, bandHeight: CGFloat? = nil, shadow: Bool = true, outline: Bool = true, evenOdd: Bool = false)
.ivory(Path, outline: Bool = false, opacity: CGFloat = 1.0)
.frontGlass(Path, bandHeight: CGFloat? = nil, shadow: Bool = false, outline: Bool = true, evenOdd: Bool = false)
.fill(Path, role: JadeMarkRole, opacity: CGFloat = 1.0, evenOdd: Bool = false)
.stroke(Path, width: CGFloat = 1.8, role: JadeMarkRole, opacity: CGFloat = 1.0, trimTo: CGFloat = 1.0)
.clipped(Path, [JadeIconLayer])
.group(opacity: CGFloat, [JadeIconLayer])

// Roles: .whiteMark | .deepMark | .softLine | .accent | .cinnabarSeal | .secondaryStone(JadeMaterial)
```

## 3. Six Canonical Structural Archetypes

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
    .stroke(g.lines(x: 10.2, y: scrollY + 2.6, widths: [7.4]), width: 1.3, role: .softLine),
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

### Archetype F — Damped Oscillation (Zero Terminal Velocity Snap)
Use for bells, tags, pendulums, whisks (`bell`, `tag`, `broom`):
```swift
let swing = g.dampedWave(t, cycles: 2.0) * 14.0
let body = g.transformed(rawBody, rotateDeg: swing, pivot: CGPoint(x: 15.5, y: 3.0))
```

## 4. UI Call-Site Usage Rules

```swift
// Navigation / toolbar / list icon (15–22 pt)
JadeIcon(name: .clipboard, size: 18, style: isSelected ? .relief : .duoJade, useSemanticMaterial: true)

// Monochrome incised icon sitting on a solid saturated emerald button
JadeIcon(name: .copy, size: 16, style: .engraved, monochromeColor: .white)

// Large header / card emblem (32–52 pt)
JadeGlyph(.capture, size: 38)

// Propagate parent hover into descendant JadeIcon / JadeGlyph
rowView.jadeHoverTrigger()
```
