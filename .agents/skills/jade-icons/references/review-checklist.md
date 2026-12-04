# WeavePivot Jade Icons — Pre-Delivery Review Checklist

Run through this checklist before signing off any new or modified `JadeIconName` icon or icon-engine change.

## 1. Catalog & Uniqueness (`JUI-15` / `JUI-07`)
- [ ] Searched existing catalog first via `python3 .agents/skills/jade-icons/scripts/lookup_jade_icon.py <keywords>`.
- [ ] No duplicate motif or semantic overlap with an existing `JadeIconName` case.
- [ ] `WeaveIcons.system(` / `WeaveIcons.feature(` / `Image(systemName:)` / `Label(..., systemImage:)` count is **0** across all SwiftUI views (`lookup_jade_icon.py --audit-fallbacks` passes).
- [ ] `sync_jade_catalog.py --write` regenerated `references/catalog-index.md` and `--check` passes with 100% `zh-Hans` + `en` localization parity.

## 2. Geometry, Silhouette & Optical Audit
- [ ] Rest optical center sits within `midX = 15.5 ± 1.2`, `midY = 12.5 ± 1.05` across `31 × 29` canvas.
- [ ] All 8 real-time keyframes (`u ∈ {0.0, 0.10, 0.20, 0.35, 0.50, 0.70, 0.85, 1.0}` mapped via `rease(u)`) stay within safe headroom (`±17.0` rest, `±18.1` animated).
- [ ] All strokes stay inside `1.4...2.8` logical units; every `bandHeight` is `nil` or `≥ 8.0`.
- [ ] `testJadeIconCatalogPixelOpticalAndStructuralAudit` passes at `64×64 @2x` without adding new `auditWaivers` (`inkCoverage ∈ [0.05, 0.78]`, `|opticalOffsetX/Y| ≤ 1.80`, `borderEdgeBleed ≤ 0.18`).
- [ ] At least two structural layers (`.backJade` + `.frontGlass` or `.ivory`), with `outline: true` on any `.ivory` protruding onto light surfaces.
- [ ] Corner seals and diagonal negation slashes use `.knockout` (`withCornerSeal` / `withSlash`) rather than opaque patch fills.

## 3. Motion Grammar & Interaction
- [ ] `motionKind` accurately matches physical behavior (`.oscillate`/`.ripple` return cleanly to rest at `t = 1`; persistent kinds produce measurable `restToEndTotalDelta`).
- [ ] All sub-windows use `g.span(t, from:to:)` and cyclic waves use `g.dampedWave` / `g.dampedWaveLinear` / `g.bump` / `g.rattle` — zero raw `sin(t * ...)` or deprecated `g.phase(t, ...)`.
- [ ] Rigid multi-part tools share a single `pivot` and `rotateDeg` so parts never shear apart mid-flight.
- [ ] Hover-out retreats cleanly (`retreatCurve` 260 ms for persistent icons; forward monotonic wrap for cyclic icons with zero backwards rewind).
- [ ] `accessibilityReduceMotion` collapses cleanly and both `t = 0` and `t = 1` read cleanly as static frames.
- [ ] Zero idle CPU (`MOT-01`..`MOT-04`: no `TimelineView`, `Timer`, `.repeatForever`, or async `Canvas`).

## 4. Visual Proofs & Compiler Hygiene
- [ ] Targeted review board inspected:
  ```bash
  .agents/skills/jade-icons/scripts/verify_jade_icons.sh --changed --with clipboard,settings --proof-dir /tmp/jade-icon-proof
  ```
- [ ] Full verification & all 4 proof sheets passed (`prod-icon-system-atlas.png`, `prod-icon-system-atlas-dark.png`, `prod-icon-motion-frames.png`, `prod-icon-inspector-proof.png`):
  ```bash
  .agents/skills/jade-icons/scripts/verify_jade_icons.sh --proof-dir /tmp/jade-icon-proof
  ```
- [ ] Light, Obsidian Dark, `active: true` luminescence, `flat = true` (`Reduce Transparency`), and `.engraved` monochrome modes verified.
- [ ] `python3 scripts/check-engineering-standards.py` reports **0 violations** (32 rules active) and `xcodebuild test` finishes with **0 failures & 0 Swift warnings**.
- [ ] Temporary `/tmp/jade-icon-proof` directory deleted after inspection.
