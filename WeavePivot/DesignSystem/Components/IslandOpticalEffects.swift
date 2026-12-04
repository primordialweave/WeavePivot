import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Live background status badge rendered inside the macOS 26 Liquid Glass satellite pearl
/// (`GlassEffectContainer` + `glassEffectID`, `ADR-024` Phase 3).
public enum IslandSatelliteBadgeModel: Sendable, Equatable {
    case activeTask(count: Int)
    case pasteQueue(count: Int)
    case mistActive
    case widget(widgetID: String, iconName: String, badgeText: String?, isUrgent: Bool)

    public var countText: String? {
        switch self {
        case .activeTask(let count) where count > 0:
            return "\(count)"
        case .pasteQueue(let count) where count > 0:
            return "\(count)"
        case .widget(_, _, let badgeText, _):
            guard let badgeText, !badgeText.isEmpty else { return nil }
            return badgeText
        default:
            return nil
        }
    }

    var iconName: JadeIconName {
        switch self {
        case .activeTask: .bolt
        case .pasteQueue: .queue
        case .mistActive: .mistVeil
        case .widget(_, let name, _, _): JadeIconName.resolve(name, fallback: .plugins)
        }
    }

    public var isTaskProgress: Bool {
        if case .activeTask = self { return true }
        return false
    }
}

/// Pure GPU-composited CoreAnimation「游龙玉丝（Jade Border Beam）」contour light (`ADR-024` Phase 3).
///
/// Animates twin celadon-jade comets along `shape.openRimPath()` directly inside WindowServer's GPU
/// compositor using `CAShapeLayer` `strokeStart`/`strokeEnd` keyframe groups:
/// - Zero SwiftUI body invalidations, zero `Timer`, zero `TimelineView`, zero `.repeatForever`.
/// - Strictly stops and removes all animations (`0.00%` idle CPU) whenever `isActive == false`.
/// - Honors `reduceMotion` and `flat` (Reduce Transparency / Increase Contrast) with a static crisp jade arc.
public struct IslandJadeBorderBeamLayerView: NSViewRepresentable {
    public let shape: NotchIslandShape
    public let isActive: Bool
    public let reduceMotion: Bool
    public let flat: Bool
    public let accentColor: Color
    public let accentHighlightColor: Color

    public init(
        shape: NotchIslandShape,
        isActive: Bool,
        reduceMotion: Bool,
        flat: Bool,
        accentColor: Color = WeaveColorToken.jadePrimary.color,
        accentHighlightColor: Color = WeaveColorToken.jadeHover.color
    ) {
        self.shape = shape
        self.isActive = isActive
        self.reduceMotion = reduceMotion
        self.flat = flat
        self.accentColor = accentColor
        self.accentHighlightColor = accentHighlightColor
    }

    public func makeNSView(context: Context) -> IslandJadeBorderBeamNSView {
        let view = IslandJadeBorderBeamNSView()
        view.update(
            shape: shape,
            isActive: isActive,
            reduceMotion: reduceMotion,
            flat: flat,
            accentColor: accentColor,
            accentHighlightColor: accentHighlightColor
        )
        return view
    }

    public func updateNSView(_ nsView: IslandJadeBorderBeamNSView, context: Context) {
        nsView.update(
            shape: shape,
            isActive: isActive,
            reduceMotion: reduceMotion,
            flat: flat,
            accentColor: accentColor,
            accentHighlightColor: accentHighlightColor
        )
    }

    public static func dismantleNSView(_ nsView: IslandJadeBorderBeamNSView, coordinator: ()) {
        nsView.stopAnimations()
    }
}

@MainActor
public final class IslandJadeBorderBeamNSView: NSView {
    private let trackLayer = CAShapeLayer()
    private let bloomCometLayer = CAShapeLayer()
    private let coreCometLayer = CAShapeLayer()

    private var lastShape: NotchIslandShape?
    private var lastBounds: CGRect = .zero
    private var isAnimatingBeam = false

    override public var isFlipped: Bool { true }

    override public init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor.clear.cgColor
        configureLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func hitTest(_ point: NSPoint) -> NSView? { nil }

    override public func layout() {
        super.layout()
        guard let shape = lastShape, !bounds.isEmpty, lastBounds != bounds else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let rimPath = shape.openRimPath(topClipY: 1.5).cgPath
        trackLayer.path = rimPath
        bloomCometLayer.path = rimPath
        coreCometLayer.path = rimPath
        trackLayer.frame = bounds
        bloomCometLayer.frame = bounds
        coreCometLayer.frame = bounds
        lastBounds = bounds
        CATransaction.commit()
    }

    private func configureLayers() {
        guard let root = layer else { return }

        trackLayer.fillColor = nil
        trackLayer.lineCap = .round
        trackLayer.lineJoin = .round
        trackLayer.lineWidth = 1.25
        root.addSublayer(trackLayer)

        bloomCometLayer.fillColor = nil
        bloomCometLayer.lineCap = .round
        bloomCometLayer.lineJoin = .round
        bloomCometLayer.lineWidth = 3.0
        bloomCometLayer.shadowOffset = .zero
        bloomCometLayer.shadowRadius = 4.5
        root.addSublayer(bloomCometLayer)

        coreCometLayer.fillColor = nil
        coreCometLayer.lineCap = .round
        coreCometLayer.lineJoin = .round
        coreCometLayer.lineWidth = 1.65
        root.addSublayer(coreCometLayer)
    }

    public func update(
        shape: NotchIslandShape,
        isActive: Bool,
        reduceMotion: Bool,
        flat: Bool,
        accentColor: Color,
        accentHighlightColor: Color
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if !isActive {
            stopAnimationsLocked()
            trackLayer.isHidden = true
            bloomCometLayer.isHidden = true
            coreCometLayer.isHidden = true
            CATransaction.commit()
            return
        }

        let bodyNS = NSColor(accentColor).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.16, green: 0.62, blue: 0.49, alpha: 1)
        let crownNS = NSColor(accentHighlightColor).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.40, green: 0.82, blue: 0.69, alpha: 1)

        if lastShape != shape || lastBounds != bounds {
            let rimPath = shape.openRimPath(topClipY: 1.5).cgPath
            trackLayer.path = rimPath
            bloomCometLayer.path = rimPath
            coreCometLayer.path = rimPath
            trackLayer.frame = bounds
            bloomCometLayer.frame = bounds
            coreCometLayer.frame = bounds
            lastShape = shape
            lastBounds = bounds
        }

        trackLayer.isHidden = false
        trackLayer.strokeColor = bodyNS.withAlphaComponent(flat ? 0.85 : 0.28).cgColor
        trackLayer.lineWidth = flat ? 1.75 : 1.25

        if flat || reduceMotion {
            stopAnimationsLocked()
            bloomCometLayer.isHidden = true
            coreCometLayer.isHidden = false
            coreCometLayer.strokeColor = crownNS.withAlphaComponent(flat ? 0.96 : 0.86).cgColor
            coreCometLayer.strokeStart = 0.24
            coreCometLayer.strokeEnd = 0.76
            CATransaction.commit()
            return
        }

        bloomCometLayer.isHidden = false
        coreCometLayer.isHidden = false
        bloomCometLayer.strokeColor = bodyNS.withAlphaComponent(0.58).cgColor
        bloomCometLayer.shadowColor = crownNS.cgColor
        bloomCometLayer.shadowOpacity = 0.82
        coreCometLayer.strokeColor = crownNS.withAlphaComponent(0.96).cgColor

        if !isAnimatingBeam {
            startCometAnimationsLocked()
        }

        CATransaction.commit()
    }

    public func stopAnimations() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stopAnimationsLocked()
        CATransaction.commit()
    }

    private func startCometAnimationsLocked() {
        isAnimatingBeam = true
        let duration: CFTimeInterval = 2.15
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)

        // Outer soft bloom comet glides cleanly along the full curved superellipse perimeter.
        let bloomStart = CAKeyframeAnimation(keyPath: "strokeStart")
        bloomStart.values = [0.0, 0.0, 0.74, 1.0]
        bloomStart.keyTimes = [0.0, 0.14, 0.86, 1.0]
        bloomStart.timingFunctions = [ease, ease, ease]

        let bloomEnd = CAKeyframeAnimation(keyPath: "strokeEnd")
        bloomEnd.values = [0.0, 0.28, 1.0, 1.0]
        bloomEnd.keyTimes = [0.0, 0.18, 0.86, 1.0]
        bloomEnd.timingFunctions = [ease, ease, ease]

        let bloomOpacity = CAKeyframeAnimation(keyPath: "opacity")
        bloomOpacity.values = [0.0, 1.0, 1.0, 0.0]
        bloomOpacity.keyTimes = [0.0, 0.12, 0.88, 1.0]

        let bloomGroup = CAAnimationGroup()
        bloomGroup.animations = [bloomStart, bloomEnd, bloomOpacity]
        bloomGroup.duration = duration
        bloomGroup.repeatCount = .infinity
        bloomGroup.isRemovedOnCompletion = false
        bloomCometLayer.add(bloomGroup, forKey: "weave.jadeBorderBeam.bloom")

        // Inner luminous core comet rides slightly tighter inside the bloom envelope.
        let coreStart = CAKeyframeAnimation(keyPath: "strokeStart")
        coreStart.values = [0.0, 0.05, 0.82, 1.0]
        coreStart.keyTimes = [0.0, 0.16, 0.88, 1.0]
        coreStart.timingFunctions = [ease, ease, ease]

        let coreEnd = CAKeyframeAnimation(keyPath: "strokeEnd")
        coreEnd.values = [0.0, 0.22, 0.98, 1.0]
        coreEnd.keyTimes = [0.0, 0.18, 0.86, 1.0]
        coreEnd.timingFunctions = [ease, ease, ease]

        let coreOpacity = CAKeyframeAnimation(keyPath: "opacity")
        coreOpacity.values = [0.0, 1.0, 1.0, 0.0]
        coreOpacity.keyTimes = [0.0, 0.10, 0.90, 1.0]

        let coreGroup = CAAnimationGroup()
        coreGroup.animations = [coreStart, coreEnd, coreOpacity]
        coreGroup.duration = duration
        coreGroup.repeatCount = .infinity
        coreGroup.isRemovedOnCompletion = false
        coreCometLayer.add(coreGroup, forKey: "weave.jadeBorderBeam.core")
    }

    private func stopAnimationsLocked() {
        isAnimatingBeam = false
        bloomCometLayer.removeAnimation(forKey: "weave.jadeBorderBeam.bloom")
        coreCometLayer.removeAnimation(forKey: "weave.jadeBorderBeam.core")
        bloomCometLayer.strokeStart = 0
        bloomCometLayer.strokeEnd = 0
        coreCometLayer.strokeStart = 0
        coreCometLayer.strokeEnd = 0
    }
}

/// macOS 26 Liquid Glass satellite pearl container (`GlassEffectContainer` + `glassEffectID`, `ADR-024` Phase 3).
///
/// Centralized inside `DesignSystem/Components/` to satisfy `JUI-13`. Uses strictly untinted
/// `.glassEffect(.regular, in: ...)` (never `.tint(...)`, avoiding macOS 27 `cacheDisplay` blanking)
/// paired with an obsidian-celadon optical glaze and full `if flat` Reduce Transparency protection.
public struct IslandLiquidSatelliteOverlay: View {
    public let islandRect: CGRect
    public let satelliteRect: CGRect?
    public let badge: IslandSatelliteBadgeModel?
    public let surfaceStyle: IslandSurfaceStyle
    public let accentColor: Color
    public let accentHighlightColor: Color
    public let reduceMotion: Bool
    public let reduceTransparency: Bool
    public let onTap: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Namespace private var glassNamespace

    public init(
        islandRect: CGRect,
        satelliteRect: CGRect?,
        badge: IslandSatelliteBadgeModel?,
        surfaceStyle: IslandSurfaceStyle,
        accentColor: Color,
        accentHighlightColor: Color,
        reduceMotion: Bool,
        reduceTransparency: Bool,
        onTap: @escaping () -> Void
    ) {
        self.islandRect = islandRect
        self.satelliteRect = satelliteRect
        self.badge = badge
        self.surfaceStyle = surfaceStyle
        self.accentColor = accentColor
        self.accentHighlightColor = accentHighlightColor
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.onTap = onTap
    }

    public var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
        let orbSize: CGFloat = satelliteRect?.width ?? 28
        let bridgeSpacing: CGFloat = 18

        // Anchor an invisible sibling glass coupling proxy at the island's trailing edge inside the same
        // `GlassEffectContainer` so when the satellite orb splits away or merges back into the island,
        // macOS 26 Liquid Glass renders true droplet tension without tinting or clipping the main notch body.
        GlassEffectContainer(spacing: bridgeSpacing) {
            ZStack(alignment: .topLeading) {
                if !flat && surfaceStyle != .pureObsidian && satelliteRect != nil && badge != nil {
                    Capsule(style: .continuous)
                        .fill(Color.clear)
                        .frame(width: 14, height: min(orbSize, max(16, islandRect.height - 6)))
                        .glassEffect(.regular, in: Capsule(style: .continuous))
                        .glassEffectID("weave.island.mainAnchor", in: glassNamespace)
                        .opacity(0.02)
                        .allowsHitTesting(false)
                        .position(
                            x: islandRect.maxX - 8,
                            y: satelliteRect?.midY ?? islandRect.midY
                        )
                }

                if let rect = satelliteRect, let badge {
                    Button(action: onTap) {
                        satellitePearlBody(badge: badge, size: rect.width, flat: flat)
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.92))
                    .focusEffectDisabled()
                    .glassEffectID("weave.island.satelliteOrb", in: glassNamespace)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .scale(scale: 0.55).combined(with: .opacity).combined(with: .offset(x: -14)),
                                removal: .scale(scale: 0.50).combined(with: .opacity).combined(with: .offset(x: -14))
                            )
                    )
                    .position(x: rect.midX, y: rect.midY)
                }
            }
        }
        .animation(
            JadeMotion.resolve(
                .spring(response: 0.34, dampingFraction: 0.78),
                reduceMotion: reduceMotion
            ),
            value: satelliteRect != nil
        )
        .animation(
            JadeMotion.resolve(
                .spring(response: 0.30, dampingFraction: 0.84),
                reduceMotion: reduceMotion
            ),
            value: badge
        )
    }

    @ViewBuilder
    private func satellitePearlBody(
        badge: IslandSatelliteBadgeModel,
        size: CGFloat,
        flat: Bool
    ) -> some View {
        let iconTint: Color = switch badge {
        case .activeTask: accentHighlightColor
        case .pasteQueue: JadeMaterial.amberHoney.spec.crown
        case .mistActive: accentHighlightColor
        case .widget(_, _, _, let isUrgent):
            isUrgent ? JadeMaterial.amberHoney.spec.crown : accentHighlightColor
        }
        let bodyFill: Color = {
            if flat {
                return Color(red: 7.0 / 255.0, green: 14.0 / 255.0, blue: 12.0 / 255.0)
            }
            switch surfaceStyle {
            case .pureObsidian:
                return Color(red: 4.0 / 255.0, green: 6.0 / 255.0, blue: 6.0 / 255.0, opacity: 0.96)
            case .obsidianGlass:
                return Color(red: 8.0 / 255.0, green: 18.0 / 255.0, blue: 15.0 / 255.0, opacity: 0.80)
            case .celadonLustre:
                return Color(red: 12.0 / 255.0, green: 34.0 / 255.0, blue: 27.0 / 255.0, opacity: 0.78)
            }
        }()

        let coreContent = ZStack {
            Circle()
                .fill(bodyFill)

            if !flat && surfaceStyle == .celadonLustre {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [accentHighlightColor.opacity(0.26), Color.clear],
                            center: .center,
                            startRadius: 1,
                            endRadius: size * 0.55
                        )
                    )
            }

            HStack(spacing: 2) {
                JadeIcon(
                    name: badge.iconName,
                    size: badge.countText == nil ? 12 : 10,
                    style: .engraved,
                    monochromeColor: iconTint
                )
                if let countText = badge.countText {
                    Text(countText)
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.95))
                        .contentTransition(.numericText())
                }
            }
        }
        .frame(width: size, height: size)
        .overlay(
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            iconTint.opacity(flat ? 0.88 : 0.72),
                            accentColor.opacity(flat ? 0.65 : 0.36)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: flat ? 1.15 : 0.95
                )
        )

        if flat || surfaceStyle == .pureObsidian {
            coreContent
                .shadow(color: Color.black.opacity(flat ? 0 : 0.34), radius: 6, y: 2)
        } else {
            coreContent
                .glassEffect(.regular, in: Circle())
                .shadow(color: Color.black.opacity(0.32), radius: 8, y: 3)
        }
    }
}
