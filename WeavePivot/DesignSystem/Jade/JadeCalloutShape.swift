import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Unified Sculpted Liquid Celadon Jade Callout Geometry & Chrome

/// Which edge of a floating callout surface the sculpted beak protrudes outward from.
enum JadeCalloutArrowEdge: String, CaseIterable, Sendable, Equatable {
    /// Beak rises upward from the top edge (popup positioned below its anchor or cursor).
    case top
    /// Beak drops downward from the bottom edge (popup positioned above its anchor or cursor).
    case bottom
    /// Beak points leftward from the leading edge (popup positioned to the right of its anchor).
    case leading
    /// Beak points rightward from the trailing edge (popup positioned to the left of its anchor).
    case trailing

    var opposite: JadeCalloutArrowEdge {
        switch self {
        case .top: .bottom
        case .bottom: .top
        case .leading: .trailing
        case .trailing: .leading
        }
    }

    var edgeSet: Edge.Set {
        switch self {
        case .top: .top
        case .bottom: .bottom
        case .leading: .leading
        case .trailing: .trailing
        }
    }

    /// Whether the beak extends along the vertical axis (`.top` / `.bottom`, adding to total height).
    var isVertical: Bool {
        self == .top || self == .bottom
    }
}

/// Describes the protruding callout beak attached to a floating popup surface.
struct JadeCalloutArrow: Sendable, Equatable {
    /// Edge of the popup surface where the beak protrudes outward toward the anchor/cursor.
    let edge: JadeCalloutArrowEdge
    /// Distance in SwiftUI local coordinates along `edge` from the leading edge (for `.top`/`.bottom`)
    /// or top edge (for `.leading`/`.trailing`) to the beak apex. `nil` centers the beak at 50%.
    let offset: CGFloat?

    init(edge: JadeCalloutArrowEdge, offset: CGFloat? = nil) {
        self.edge = edge
        self.offset = offset
    }

    /// Compares two arrows treating `offset == nil` as centered (`span * 0.5`) so presenters skip
    /// redundant full SwiftUI `rootView` rebuilds when a resolved arrow lands on center.
    func isVisuallyEquivalent(to other: JadeCalloutArrow, alongSpan span: CGFloat, tolerance: CGFloat = 0.5) -> Bool {
        guard edge == other.edge else { return false }
        let lhsOffset = offset ?? (span * 0.5)
        let rhsOffset = other.offset ?? (span * 0.5)
        return abs(lhsOffset - rhsOffset) <= tolerance
    }
}

/// Asymmetric transparent shadow padding around a sculpted callout inside its borderless `NSPanel`.
///
/// Drop shadows project downward (`+y` in SwiftUI / `-y` in AppKit) while the protruding beak already
/// provides `arrowHeight` (9–10 pt) of clearance from the rounded body. Keeping the beak-facing margin
/// at `2 pt` (strictly `< tipGap = 2.5 pt`) guarantees the floating panel NEVER overlaps the anchor button
/// or neighboring toolbar controls while preserving unclipped downward shadows.
struct JadeCalloutShadowPadding: Sendable, Equatable {
    let top: CGFloat
    let bottom: CGFloat
    let leading: CGFloat
    let trailing: CGFloat

    var edgeInsets: EdgeInsets {
        EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing)
    }

    var horizontalTotal: CGFloat { leading + trailing }
    var verticalTotal: CGFloat { top + bottom }

    /// Converts callout screen-space origin & total size (body + beak) into AppKit panel frame.
    func panelFrame(forCalloutOrigin origin: CGPoint, totalSize: CGSize) -> CGRect {
        CGRect(
            x: origin.x - leading,
            y: origin.y - bottom,
            width: totalSize.width + horizontalTotal,
            height: totalSize.height + verticalTotal
        )
    }

    /// Visible callout rect in the panel's AppKit local coordinates (origin bottom-left).
    func calloutLocalRect(forPanelSize panelSize: CGSize) -> CGRect {
        CGRect(
            x: leading,
            y: bottom,
            width: max(0, panelSize.width - horizontalTotal),
            height: max(0, panelSize.height - verticalTotal)
        )
    }

    /// Visible callout rect in screen coordinates from the padded AppKit `panelFrame`.
    func calloutScreenRect(fromPanelFrame panelFrame: CGRect) -> CGRect {
        CGRect(
            x: panelFrame.minX + leading,
            y: panelFrame.minY + bottom,
            width: max(0, panelFrame.width - horizontalTotal),
            height: max(0, panelFrame.height - verticalTotal)
        )
    }

    static func forElevation(_ elevation: JadeCalloutElevation, arrowEdge: JadeCalloutArrowEdge?) -> Self {
        let baseSide: CGFloat
        let baseTop: CGFloat
        let baseBottom: CGFloat
        let beakSide: CGFloat
        switch elevation {
        case .popover:
            baseSide = 18
            baseTop = 14
            baseBottom = 26
            beakSide = 2
        case .menu:
            baseSide = 16
            baseTop = 12
            baseBottom = 24
            beakSide = 2
        case .tooltip:
            baseSide = 12
            baseTop = 8
            baseBottom = 16
            beakSide = 2
        }
        switch arrowEdge {
        case .top:
            return Self(top: beakSide, bottom: baseBottom, leading: baseSide, trailing: baseSide)
        case .bottom:
            return Self(top: baseTop, bottom: beakSide, leading: baseSide, trailing: baseSide)
        case .leading:
            return Self(top: baseTop, bottom: baseBottom, leading: beakSide, trailing: baseSide)
        case .trailing:
            return Self(top: baseTop, bottom: baseBottom, leading: baseSide, trailing: beakSide)
        case nil:
            return Self(top: baseTop, bottom: baseBottom, leading: baseSide, trailing: baseSide)
        }
    }
}

/// Borderless callout hosting view that restricts AppKit hit-testing to the visible callout bounds
/// so clicks in transparent shadow margins never swallow hits intended for underlying toolbar controls.
final class JadeCalloutHostingView<Content: View>: NSHostingView<Content> {
    var interactiveRect: CGRect = .zero
    var onIntrinsicContentSizeChanged: (@MainActor () -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        onIntrinsicContentSizeChanged?()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard interactiveRect.isEmpty || interactiveRect.contains(point) else { return nil }
        return super.hitTest(point)
    }
}

/// Proportions for the sculpted 45-degree tangent-arc organic callout beak.
/// Using exact circular tangent arcs for the rounded apex (`tipRadius`), concave shoulder fillets
/// (`baseFilletRadius`), and rounded body corners guarantees mathematically exact parallel offset
/// curves under `InsettableShape.inset(by:)` with zero border pinching or clip leakage.
struct JadeCalloutMetrics: Sendable, Equatable {
    let cornerRadius: CGFloat
    let arrowHeight: CGFloat
    let tipRadius: CGFloat
    let baseFilletRadius: CGFloat
    let tipGap: CGFloat

    /// `tan(22.5°) = sqrt(2) - 1`, exact tangent factor for 45-degree flanks.
    private static let tanHalf45: CGFloat = 2.0.squareRoot() - 1.0

    /// Half of the beak's total footprint along the body edge (from apex center to fillet tangency).
    var halfFootprint: CGFloat {
        let sharpHeight = arrowHeight + tipRadius * Self.tanHalf45
        let baseTangent = baseFilletRadius * Self.tanHalf45
        return sharpHeight + baseTangent
    }

    /// Full shoulder-to-shoulder footprint of the beak along the body edge.
    var totalFootprint: CGFloat {
        halfFootprint * 2
    }

    /// Minimum clear distance from the start/end of the body edge to the beak apex so the concave
    /// shoulder fillet never overlaps a rounded body corner.
    var cornerClearance: CGFloat {
        cornerRadius + halfFootprint
    }

    /// Sculpted popover & dropdown callout (`JadePopoverSurface`, `JadeDropdown`, `JadeChoicePicker`, `JadeHelpPopover`).
    static let popover = JadeCalloutMetrics(
        cornerRadius: 15.5,
        arrowHeight: 10.0,
        tipRadius: 3.8,
        baseFilletRadius: 9.0,
        tipGap: 2.5
    )

    /// Sculpted Liquid Celadon Control Center & menu-bar floating sheet with organic 45° top beak (`ADR-039`).
    static let controlCenterBeaked = JadeCalloutMetrics(
        cornerRadius: 21.0,
        arrowHeight: 9.0,
        tipRadius: 3.4,
        baseFilletRadius: 8.5,
        tipGap: 2.5
    )

    /// Beakless rounded floating sheet variant for Control Center callers that explicitly opt out of the beak (`ADR-039`).
    static let controlCenter = JadeCalloutMetrics(
        cornerRadius: 21.0,
        arrowHeight: 0.0,
        tipRadius: 0.0,
        baseFilletRadius: 0.0,
        tipGap: 7.0
    )

    var usesControlCenterGlassChrome: Bool {
        self == .controlCenterBeaked || self == .controlCenter
    }

    /// Sculpted menu callout (`JadeMenuSurface`, `JadeCommandMenu`, `.jadeContextMenu`, submenus).
    static let menu = JadeCalloutMetrics(
        cornerRadius: 13.5,
        arrowHeight: 9.0,
        tipRadius: 3.2,
        baseFilletRadius: 7.2,
        tipGap: 2.5
    )

    /// Slightly wider breathing gap from the cursor tip to a right-click context menu apex.
    static let contextMenuTipGap: CGFloat = 4.0

    /// Crisp spacing from a parent menu edge to a submenu's side beak apex.
    static let submenuTipGap: CGFloat = 2.0

    /// Compact sculpted hover tooltip callout (`JadeTooltipBubble`).
    static func tooltip(hasDetail: Bool) -> JadeCalloutMetrics {
        JadeCalloutMetrics(
            cornerRadius: hasDetail ? 12.0 : 10.5,
            arrowHeight: 6.5,
            tipRadius: 2.3,
            baseFilletRadius: 5.0,
            tipGap: 3.0
        )
    }
}

/// Resolves the screen clamping bounds for floating callout panels (`JadeTooltip`, `JadePopover`, `JadeMenu`).
/// Regular windows stay inside `screen.visibleFrame` (respecting the menu bar and Dock), while
/// `.statusBar`-level or above-menu-bar hosts (Weave Island, Golden Weft) extend the top bound to
/// `screen.frame.maxY` so callouts stay tightly anchored instead of getting pushed down below the menu bar.
enum JadeCalloutScreenBounds {
    static func boundingFrame(
        visibleFrame: CGRect,
        fullScreenFrame: CGRect,
        hostLevelRawValue: Int,
        anchorRect: CGRect
    ) -> CGRect {
        let aboveMenuBar = hostLevelRawValue >= NSWindow.Level.statusBar.rawValue
            || anchorRect.maxY > visibleFrame.maxY
        guard aboveMenuBar else { return visibleFrame }
        let topY = max(visibleFrame.maxY, fullScreenFrame.maxY)
        return CGRect(
            x: visibleFrame.minX,
            y: visibleFrame.minY,
            width: visibleFrame.width,
            height: max(visibleFrame.height, topY - visibleFrame.minY)
        )
    }

    @MainActor
    static func boundingFrame(
        for hostWindow: NSWindow?,
        anchorRect: CGRect,
        on screen: NSScreen?
    ) -> CGRect {
        let fallback = CGRect(x: 0, y: 0, width: 1440, height: 900)
        guard let screen else { return fallback }
        return boundingFrame(
            visibleFrame: screen.visibleFrame,
            fullScreenFrame: screen.frame,
            hostLevelRawValue: hostWindow?.level.rawValue ?? NSWindow.Level.normal.rawValue,
            anchorRect: anchorRect
        )
    }
}

/// Visual shadow tier matching each floating popup category.
enum JadeCalloutElevation: Sendable, Equatable {
    case popover
    case menu
    case tooltip
}

// MARK: - Unified Insettable Callout Shape

/// Single closed `InsettableShape` combining a rounded rectangular body with an organically flared
/// callout beak (smooth concave shoulders, 45° flanks, and softly rounded apex) on any of the four edges.
struct JadeCalloutShape: InsettableShape, Sendable, Equatable {
    let cornerRadius: CGFloat
    let arrow: JadeCalloutArrow?
    let arrowHeight: CGFloat
    let tipRadius: CGFloat
    let baseFilletRadius: CGFloat
    var insetAmount: CGFloat = 0

    private static let tanHalf45: CGFloat = 2.0.squareRoot() - 1.0

    init(
        cornerRadius: CGFloat,
        arrow: JadeCalloutArrow? = nil,
        arrowHeight: CGFloat = JadeCalloutMetrics.popover.arrowHeight,
        tipRadius: CGFloat = JadeCalloutMetrics.popover.tipRadius,
        baseFilletRadius: CGFloat = JadeCalloutMetrics.popover.baseFilletRadius,
        insetAmount: CGFloat = 0
    ) {
        self.cornerRadius = cornerRadius
        self.arrow = arrow
        self.arrowHeight = arrowHeight
        self.tipRadius = tipRadius
        self.baseFilletRadius = baseFilletRadius
        self.insetAmount = insetAmount
    }

    init(metrics: JadeCalloutMetrics, arrow: JadeCalloutArrow?, insetAmount: CGFloat = 0) {
        self.cornerRadius = metrics.cornerRadius
        self.arrow = arrow
        self.arrowHeight = metrics.arrowHeight
        self.tipRadius = metrics.tipRadius
        self.baseFilletRadius = metrics.baseFilletRadius
        self.insetAmount = insetAmount
    }

    func inset(by amount: CGFloat) -> JadeCalloutShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        guard rect.width > 1, rect.height > 1 else { return Path() }

        guard let arrow, arrowHeight > 0.5 else {
            let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
            guard insetRect.width > 0, insetRect.height > 0 else { return Path() }
            let r = max(0, min(cornerRadius - insetAmount, min(insetRect.width, insetRect.height) / 2))
            return Path(roundedRect: insetRect, cornerRadius: r, style: .continuous)
        }

        let w = rect.width
        let h = rect.height

        // Build canonically with the beak protruding upward from the top edge, then apply an exact
        // orientation-preserving rotation into `rect` so all 4 edges share identical math & winding.
        let canonicalWidth: CGFloat
        let canonicalHeight: CGFloat
        let canonicalArrowX: CGFloat
        let transform: CGAffineTransform

        switch arrow.edge {
        case .top:
            canonicalWidth = w
            canonicalHeight = h
            canonicalArrowX = arrow.offset ?? (w / 2)
            transform = CGAffineTransform(translationX: rect.minX, y: rect.minY)

        case .bottom:
            // 180° rotation around rect center: (u, v) -> (w - u, h - v)
            canonicalWidth = w
            canonicalHeight = h
            let requested = arrow.offset ?? (w / 2)
            canonicalArrowX = w - requested
            transform = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: rect.minX + w, ty: rect.minY + h)

        case .leading:
            // -90° rotation (CCW in y-down): (u, v) -> (v, h - u), det = +1
            canonicalWidth = h
            canonicalHeight = w
            let requested = arrow.offset ?? (h / 2)
            canonicalArrowX = h - requested
            transform = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: rect.minX, ty: rect.minY + h)

        case .trailing:
            // +90° rotation (CW in y-down): (u, v) -> (w - v, u), det = +1
            canonicalWidth = h
            canonicalHeight = w
            let requested = arrow.offset ?? (h / 2)
            canonicalArrowX = requested
            transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: rect.minX + w, ty: rect.minY)
        }

        let canonical = canonicalTopArrowPath(
            width: canonicalWidth,
            height: canonicalHeight,
            requestedArrowX: canonicalArrowX
        )
        return canonical.applying(transform)
    }

    /// Constructs the closed silhouette in canonical local space `[0, width] × [0, height]`
    /// where the beak apex sits at `y = insetAmount` and the rounded body spans `y ∈ [arrowHeight + insetAmount, height - insetAmount]`.
    private func canonicalTopArrowPath(width: CGFloat, height: CGFloat, requestedArrowX: CGFloat) -> Path {
        let d = insetAmount
        let bodyHeight = height - arrowHeight
        guard bodyHeight > d * 2 + 2, width > d * 2 + 2 else {
            let fallback = CGRect(x: 0, y: 0, width: width, height: height).insetBy(dx: d, dy: d)
            guard fallback.width > 0, fallback.height > 0 else { return Path() }
            let r = max(0, min(cornerRadius - d, min(fallback.width, fallback.height) / 2))
            return Path(roundedRect: fallback, cornerRadius: r, style: .continuous)
        }

        let outerCorner = max(0, min(cornerRadius, min(width, bodyHeight) / 2))
        // Relax only the two corners adjacent to the beak when the beak edge is very short
        // (e.g., a single-line side-anchored popover or 1-row submenu) so a clean beak still fits.
        let topOuterCorner = min(outerCorner, max(min(outerCorner, 7.0), (width - 15.0) / 2))
        let topInnerCorner = max(0, topOuterCorner - d)
        let bottomInnerCorner = max(0, outerCorner - d)

        // Straight segment available along the outer beak edge between the two corner tangency points.
        let straightSpan = max(0, width - topOuterCorner * 2)

        // Scale the beak down gracefully if a tiny surface (e.g. narrow 1-glyph tooltip or 1-row submenu)
        // cannot accommodate the full shoulder footprint without touching the rounded corners.
        let baseSharpH = arrowHeight + tipRadius * Self.tanHalf45
        let baseFootprint = (baseSharpH + baseFilletRadius * Self.tanHalf45) * 2
        let scale: CGFloat
        if baseFootprint > 0, straightSpan < baseFootprint {
            scale = straightSpan / baseFootprint
        } else {
            scale = 1.0
        }

        let effArrowH = arrowHeight * scale
        let effTipR = tipRadius * scale
        let effBaseR = baseFilletRadius * scale

        // If the available edge span is too narrow to render a legible beak, fall back cleanly to the body rounded rect.
        guard effArrowH >= 2.0, effTipR > 0.25 else {
            let bodyRect = CGRect(
                x: d,
                y: arrowHeight + d,
                width: max(0, width - d * 2),
                height: max(0, bodyHeight - d * 2)
            )
            return Path(roundedRect: bodyRect, cornerRadius: bottomInnerCorner, style: .continuous)
        }

        // Outer top flat edge lies at `y = arrowHeight` (body always starts at `arrowHeight`, so even
        // when scaled on ultra-narrow views the beak grows cleanly from `y = arrowHeight` upward).
        let outerTopY = arrowHeight
        let insetTopY = outerTopY + d
        let insetBottomY = height - d
        let insetLeftX = d
        let insetRightX = width - d

        let sharpH = effArrowH + effTipR * Self.tanHalf45
        let halfBaseSharp = sharpH // tan(45°) == 1
        let baseTangent = effBaseR * Self.tanHalf45
        let halfFoot = halfBaseSharp + baseTangent

        // Clamp apex X so the concave shoulders stay strictly within [topOuterCorner, width - topOuterCorner].
        let minCenter = topOuterCorner + halfFoot
        let maxCenter = max(minCenter, width - topOuterCorner - halfFoot)
        let cx = min(max(requestedArrowX, minCenter), maxCenter)

        // Exact fixed circle centers (invariant under `inset(by: d)`):
        // - Concave base fillets grow from `effBaseR` to `effBaseR + d`
        // - Convex apex shrinks from `effTipR` to `max(0.05, effTipR - d)`
        // - Convex body corners shrink from `topOuterCorner`/`outerCorner` to `topInnerCorner`/`bottomInnerCorner`
        let leftFilletCenter = CGPoint(x: cx - halfFoot, y: outerTopY - effBaseR)
        let rightFilletCenter = CGPoint(x: cx + halfFoot, y: outerTopY - effBaseR)
        let tipCenter = CGPoint(x: cx, y: outerTopY - effArrowH + effTipR)

        let insetBaseR = effBaseR + d
        let insetTipR = max(0.05, effTipR - d)

        // Corner centers (invariant under `inset(by: d)`).
        let tlCenter = CGPoint(x: topOuterCorner, y: outerTopY + topOuterCorner)
        let trCenter = CGPoint(x: width - topOuterCorner, y: outerTopY + topOuterCorner)
        let brCenter = CGPoint(x: width - outerCorner, y: height - outerCorner)
        let blCenter = CGPoint(x: outerCorner, y: height - outerCorner)

        var path = Path()

        // Start on top edge at end of top-left corner arc.
        path.move(to: CGPoint(x: topOuterCorner, y: insetTopY))

        // Top edge segment up to left concave shoulder tangency (`leftFilletCenter.x`, `insetTopY`).
        if leftFilletCenter.x > topOuterCorner + 0.01 {
            path.addLine(to: CGPoint(x: leftFilletCenter.x, y: insetTopY))
        }

        // Left concave base fillet: sweeps CCW in y-down (decreasing angle: 90° -> 45°).
        path.addArc(
            center: leftFilletCenter,
            radius: insetBaseR,
            startAngle: .degrees(90),
            endAngle: .degrees(45),
            clockwise: true
        )

        // Left 45° flank -> rounded apex arc: sweeps CW in y-down (increasing angle: 225° -> 315°).
        path.addArc(
            center: tipCenter,
            radius: insetTipR,
            startAngle: .degrees(225),
            endAngle: .degrees(315),
            clockwise: false
        )

        // Right 45° flank -> right concave base fillet: sweeps CCW in y-down (decreasing angle: 135° -> 90°).
        path.addArc(
            center: rightFilletCenter,
            radius: insetBaseR,
            startAngle: .degrees(135),
            endAngle: .degrees(90),
            clockwise: true
        )

        // Top edge segment to top-right corner start.
        if width - topOuterCorner > rightFilletCenter.x + 0.01 {
            path.addLine(to: CGPoint(x: width - topOuterCorner, y: insetTopY))
        }

        // Top-right corner: 270° -> 360° (CW in y-down -> clockwise: false).
        if topInnerCorner > 0 {
            path.addArc(
                center: trCenter,
                radius: topInnerCorner,
                startAngle: .degrees(270),
                endAngle: .degrees(360),
                clockwise: false
            )
        } else {
            path.addLine(to: CGPoint(x: insetRightX, y: insetTopY))
        }

        // Right edge + bottom-right corner: 0° -> 90°.
        if bottomInnerCorner > 0 {
            path.addArc(
                center: brCenter,
                radius: bottomInnerCorner,
                startAngle: .degrees(0),
                endAngle: .degrees(90),
                clockwise: false
            )
        } else {
            path.addLine(to: CGPoint(x: insetRightX, y: insetBottomY))
        }

        // Bottom edge + bottom-left corner: 90° -> 180°.
        if bottomInnerCorner > 0 {
            path.addArc(
                center: blCenter,
                radius: bottomInnerCorner,
                startAngle: .degrees(90),
                endAngle: .degrees(180),
                clockwise: false
            )
        } else {
            path.addLine(to: CGPoint(x: insetLeftX, y: insetBottomY))
        }

        // Left edge + top-left corner: 180° -> 270°.
        if topInnerCorner > 0 {
            path.addArc(
                center: tlCenter,
                radius: topInnerCorner,
                startAngle: .degrees(180),
                endAngle: .degrees(270),
                clockwise: false
            )
        } else {
            path.addLine(to: CGPoint(x: insetLeftX, y: insetTopY))
        }

        path.closeSubpath()
        return path
    }
}

// MARK: - Unified Liquid Celadon Jade Callout Chrome Modifier

/// Applies sculpted Liquid Celadon Jade floating callout fill, inner highlights, unified outer
/// bevel stroke (seamlessly wrapping the beak), body content clipping, and grounded shadows.
private struct JadeCalloutChromeModifier: ViewModifier {
    let metrics: JadeCalloutMetrics
    let arrow: JadeCalloutArrow?
    let elevation: JadeCalloutElevation

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAppearance) private var appearance
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    func body(content: Content) -> some View {
        let shape = JadeCalloutShape(metrics: metrics, arrow: arrow)
        let bodyClip = RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
        let isDark = colorScheme == .dark
        let softSpec = accentMaterial.resolvedSoftSelectionSpec(for: colorScheme)
        let accentSpec = accentMaterial.resolvedSpec(for: colorScheme)
        let isObsidianGold = surfacePalette == .obsidianGold
        let obsidianTop = Color(red: 0.148, green: 0.139, blue: 0.128)
        let obsidianBase = Color(red: 0.068, green: 0.064, blue: 0.060)
        let gold = JadeMaterial.obsidianGold.resolvedIconBackSpec(for: .dark).crown

        let (primaryShadowRadius, primaryShadowY, primaryShadowOpacity): (CGFloat, CGFloat, Double) = switch elevation {
        case .popover:
            (flat ? 7 : 18, flat ? 3 : 8, flat ? 0.14 : (isDark ? 0.44 : 0.21))
        case .menu:
            (flat ? 6 : 16, flat ? 3 : 7, flat ? 0.14 : (isDark ? 0.42 : 0.20))
        case .tooltip:
            (flat ? 4 : 10, flat ? 2 : 4, flat ? 0.12 : (isDark ? 0.36 : 0.18))
        }

        let shadowColor = isDark || isObsidianGold ? Color.black : JadePalette.deep

        let showCalloutFiligree = elevation != .tooltip && appearance.showsFiligree
        let filigreeTier: JadeSurfaceTier = if metrics.usesControlCenterGlassChrome {
            .floatingGlass
        } else if elevation == .menu {
            .card
        } else {
            .shell
        }

        // Clip inner content to the rounded body rectangle first so scrollable popovers/lists
        // can never bleed into the protruding beak, then overlay optional Song-dynasty filigree
        // strictly inside the body bounds (never distorted by beak padding), then pad by `arrowHeight`.
        if metrics.usesControlCenterGlassChrome && !isObsidianGold {
            // Authentic `L1 .floatingGlass` Liquid Glass (`ADR-015`, `ADR-039`), identical to `JadeSurfaces.floatingGlass`:
            // native macOS 26 `.glassEffect` with zero hazy overlay fill and zero redundant drop shadow.
            let glassTint: Color = isDark
                ? JadePalette.milky.opacity(0.45)
                : JadePalette.milky.opacity(0.24)
            let glassCallout = content
                .clipShape(bodyClip)
                .overlay {
                    if showCalloutFiligree {
                        JadeFiligreeBorder(
                            tier: filigreeTier,
                            radius: metrics.cornerRadius,
                            usesPolishedGold: false
                        )
                        .clipShape(bodyClip)
                    }
                }
                .padding(arrow?.edge.edgeSet ?? [], arrow == nil ? 0 : metrics.arrowHeight)
                .nativeJadeGlass(in: shape, tint: glassTint, interactive: false)
            if flat {
                glassCallout
                    .shadow(
                        color: (isDark ? Color.black : JadePalette.deep).opacity(isDark ? 0.34 : 0.12),
                        radius: 8,
                        y: 3
                    )
            } else {
                glassCallout
            }
        } else {
            content
                .clipShape(bodyClip)
                .overlay {
                    if showCalloutFiligree {
                        JadeFiligreeBorder(
                            tier: filigreeTier,
                            radius: metrics.cornerRadius,
                            usesPolishedGold: isObsidianGold
                        )
                        .clipShape(bodyClip)
                    }
                }
                .padding(arrow?.edge.edgeSet ?? [], arrow == nil ? 0 : metrics.arrowHeight)
                .background {
                    if isObsidianGold {
                        shape.fill(
                            LinearGradient(
                                colors: flat ? [obsidianBase, obsidianBase] : [obsidianTop, obsidianBase],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    } else if flat {
                        shape.fill(JadePalette.milky)
                    } else {
                        shape.fill(
                            LinearGradient(
                                stops: [
                                    .init(color: JadePalette.milky.opacity(elevation == .tooltip ? 0.99 : 0.995), location: 0.0),
                                    .init(color: JadePalette.pearl.opacity(elevation == .tooltip ? 0.96 : 0.97), location: 0.85),
                                    .init(color: softSpec.crown.opacity(isDark ? 0.24 : 0.36), location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: isObsidianGold
                                ? [gold.opacity(flat ? 0.72 : 0.50), gold.opacity(flat ? 0.72 : 0.23)]
                                : flat
                                ? [JadePalette.deep.opacity(0.58), JadePalette.deep.opacity(0.58)]
                                : (isDark
                                    ? [
                                        .white.opacity(0.24),
                                        accentSpec.crown.opacity(0.24),
                                        .white.opacity(0.10)
                                    ]
                                    : [
                                        JadePalette.deep.opacity(0.21),
                                        accentSpec.body.opacity(0.25),
                                        JadePalette.deep.opacity(0.24)
                                    ]),
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: flat ? 1.15 : 0.95
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .shadow(color: shadowColor.opacity(primaryShadowOpacity), radius: primaryShadowRadius, y: primaryShadowY)
        }
    }
}

extension View {
    func jadeCalloutChrome(
        metrics: JadeCalloutMetrics,
        arrow: JadeCalloutArrow?,
        elevation: JadeCalloutElevation
    ) -> some View {
        modifier(JadeCalloutChromeModifier(metrics: metrics, arrow: arrow, elevation: elevation))
    }
}
