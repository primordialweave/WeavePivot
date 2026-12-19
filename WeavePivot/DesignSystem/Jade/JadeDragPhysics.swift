import AppKit
import CoreGraphics
import SwiftUI

// MARK: - Dual-Mode Drag Physics Specification (`MOTION_STANDARD V3.1`)

/// Pure deterministic specification for WeavePivot's Dual-Mode Drag Physics:
/// - **Mode A (Outbound System Drag)**: `NSDraggingSession` with source-card ghost recess,
///   Celadon / Obsidian Gold plaque rendering, stack count badge, and native spring-back on cancel.
/// - **Mode B (In-App Semantic Drag & Drop Targets)**: magnetic drop-zone aura, critical-damped
///   insertion bars, and tactile alignment haptics with full `Reduce Motion` fallbacks.
public enum JadeDragPhysicsSpec {
    public static let outboundLiftThreshold: CGFloat = 6
    public static let compactLiftThreshold: CGFloat = 4

    public static let sourceGhostOpacity: Double = 0.42
    public static let reduceMotionSourceGhostOpacity: Double = 0.48
    public static let sourceGhostScale: CGFloat = 0.97

    public static let dropMagnetScale: CGFloat = 1.008
    public static let dropAuraGlowOpacity: Double = 0.10

    public static let plaqueCornerRadius: CGFloat = 14
    public static let plaqueStackOffset: CGFloat = 5
    public static let plaqueTextSize = CGSize(width: 192, height: 50)
    public static let plaqueMinImageWidth: CGFloat = 96
    public static let plaqueMaxImageWidth: CGFloat = 148
    public static let plaqueMinImageHeight: CGFloat = 68
    public static let plaqueMaxImageHeight: CGFloat = 108

    public struct SourceLiftTransform: Sendable, Equatable {
        public let opacity: Double
        public let scale: CGFloat

        public init(opacity: Double, scale: CGFloat) {
            self.opacity = opacity
            self.scale = scale
        }
    }

    public struct DropMagnetTransform: Sendable, Equatable {
        public let scale: CGFloat
        public let glowOpacity: Double

        public init(scale: CGFloat, glowOpacity: Double) {
            self.scale = scale
            self.glowOpacity = glowOpacity
        }
    }

    /// Computes source-card resting/ghosted transform while dragging.
    public static func resolveSourceLift(isDragging: Bool, reduceMotion: Bool) -> SourceLiftTransform {
        guard isDragging else {
            return SourceLiftTransform(opacity: 1.0, scale: 1.0)
        }
        if reduceMotion {
            return SourceLiftTransform(opacity: reduceMotionSourceGhostOpacity, scale: 1.0)
        }
        return SourceLiftTransform(opacity: sourceGhostOpacity, scale: sourceGhostScale)
    }

    /// Computes magnetic drop-target highlight transform.
    public static func resolveDropMagnet(isTargeted: Bool, reduceMotion: Bool) -> DropMagnetTransform {
        guard isTargeted else {
            return DropMagnetTransform(scale: 1.0, glowOpacity: 0.0)
        }
        return DropMagnetTransform(
            scale: reduceMotion ? 1.0 : dropMagnetScale,
            glowOpacity: dropAuraGlowOpacity
        )
    }

    /// Computes aspect-preserving plaque dimensions (in points) including subtle multi-item stack margin.
    public static func plaqueSize(
        hasThumbnail: Bool,
        aspectRatio: CGFloat?,
        itemCount: Int
    ) -> CGSize {
        let base: CGSize
        if hasThumbnail {
            let ratio = max(0.55, min(2.2, aspectRatio ?? (4.0 / 3.0)))
            if ratio >= 1.0 {
                let width = min(plaqueMaxImageWidth, max(plaqueMinImageWidth, 128))
                let height = min(plaqueMaxImageHeight, max(plaqueMinImageHeight, (width / ratio).rounded()))
                base = CGSize(width: width, height: height)
            } else {
                let height = min(plaqueMaxImageHeight, max(plaqueMinImageHeight, 102))
                let width = min(plaqueMaxImageWidth, max(plaqueMinImageWidth, (height * ratio).rounded()))
                base = CGSize(width: width, height: height)
            }
        } else {
            base = plaqueTextSize
        }
        let stackExtra: CGFloat = itemCount > 1 ? plaqueStackOffset : 0
        return CGSize(width: base.width + stackExtra, height: base.height + stackExtra)
    }

    /// Centers the plaque neatly around the pointer inside the source view's coordinate space.
    public static func draggingFrame(around pointerInView: NSPoint, plaqueSize: CGSize) -> NSRect {
        NSRect(
            x: (pointerInView.x - plaqueSize.width * 0.5).rounded(),
            y: (pointerInView.y - plaqueSize.height * 0.5).rounded(),
            width: plaqueSize.width,
            height: plaqueSize.height
        )
    }
}

// MARK: - Pure Offscreen Jade Drag Plaque Renderer (Zero SwiftUI Rebuild)

public struct JadeDragPlaqueSpec {
    public let title: String
    public let thumbnail: NSImage?
    public let icon: NSImage?
    public let itemCount: Int
    public let palette: JadeSurfacePalette
    public let isDark: Bool

    public init(
        title: String,
        thumbnail: NSImage? = nil,
        icon: NSImage? = nil,
        itemCount: Int = 1,
        palette: JadeSurfacePalette = .celadon,
        isDark: Bool = false
    ) {
        self.title = title
        self.thumbnail = thumbnail
        self.icon = icon
        self.itemCount = max(1, itemCount)
        self.palette = palette
        self.isDark = isDark
    }
}

public enum JadeDragPlaqueRenderer {
    /// Renders a crisp 2x Retina drag plaque synchronously in CoreGraphics/AppKit without touching
    /// SwiftUI view hierarchies or WindowServer surfaces. Typical cost: < 1 ms per drag lift.
    public static func render(_ spec: JadeDragPlaqueSpec, scale: CGFloat = 2.0) -> (image: NSImage, size: CGSize) {
        let thumbAspect: CGFloat? = spec.thumbnail.flatMap { img in
            guard img.size.width > 0, img.size.height > 0 else { return nil }
            return img.size.width / img.size.height
        }
        let size = JadeDragPhysicsSpec.plaqueSize(
            hasThumbnail: spec.thumbnail != nil,
            aspectRatio: thumbAspect,
            itemCount: spec.itemCount
        )
        let clampedScale = max(1.0, min(3.0, scale))
        let pixelWidth = max(1, Int((size.width * clampedScale).rounded(.up)))
        let pixelHeight = max(1, Int((size.height * clampedScale).rounded(.up)))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return (NSImage(size: size), size)
        }
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        if let graphicsContext = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = graphicsContext
            graphicsContext.imageInterpolation = .high
            drawPlaque(spec, in: NSRect(origin: .zero, size: size))
        }
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return (image, size)
    }

    private static func drawPlaque(_ spec: JadeDragPlaqueSpec, in bounds: NSRect) {
        let stackOffset: CGFloat = spec.itemCount > 1 ? JadeDragPhysicsSpec.plaqueStackOffset : 0
        let cardRect = NSRect(
            x: 1,
            y: 1 + stackOffset,
            width: bounds.width - 2 - stackOffset,
            height: bounds.height - 2 - stackOffset
        )
        let radius = JadeDragPhysicsSpec.plaqueCornerRadius

        let isObsidian = spec.palette == .obsidianGold
        let fillTop: NSColor
        let fillBottom: NSColor
        let borderColor: NSColor
        let titleColor: NSColor
        let badgeFill: NSColor
        let badgeText: NSColor

        if isObsidian {
            fillTop = NSColor(srgbRed: 0.11, green: 0.11, blue: 0.105, alpha: 0.96)
            fillBottom = NSColor(srgbRed: 0.055, green: 0.055, blue: 0.052, alpha: 0.98)
            borderColor = NSColor(srgbRed: 0.933, green: 0.796, blue: 0.478, alpha: 0.62)
            titleColor = NSColor(srgbRed: 0.976, green: 0.969, blue: 0.953, alpha: 0.96)
            badgeFill = NSColor(srgbRed: 0.890, green: 0.700, blue: 0.310, alpha: 0.98)
            badgeText = NSColor(srgbRed: 0.08, green: 0.05, blue: 0.02, alpha: 1.0)
        } else if spec.isDark {
            fillTop = NSColor(srgbRed: 0.11, green: 0.155, blue: 0.145, alpha: 0.95)
            fillBottom = NSColor(srgbRed: 0.075, green: 0.115, blue: 0.105, alpha: 0.97)
            borderColor = NSColor(srgbRed: 0.36, green: 0.84, blue: 0.64, alpha: 0.48)
            titleColor = NSColor(srgbRed: 0.92, green: 0.96, blue: 0.94, alpha: 0.96)
            badgeFill = NSColor(srgbRed: 0.14, green: 0.68, blue: 0.46, alpha: 0.98)
            badgeText = NSColor.white
        } else {
            fillTop = NSColor(srgbRed: 0.965, green: 0.992, blue: 0.980, alpha: 0.96)
            fillBottom = NSColor(srgbRed: 0.905, green: 0.960, blue: 0.938, alpha: 0.97)
            borderColor = NSColor(srgbRed: 0.12, green: 0.62, blue: 0.42, alpha: 0.46)
            titleColor = NSColor(srgbRed: 0.11, green: 0.18, blue: 0.165, alpha: 0.95)
            badgeFill = NSColor(srgbRed: 0.09, green: 0.615, blue: 0.388, alpha: 0.98)
            badgeText = NSColor.white
        }

        // Back-card stack silhouette when dragging multiple items.
        if spec.itemCount > 1 {
            let backRect = NSRect(
                x: cardRect.minX + stackOffset,
                y: 1,
                width: cardRect.width,
                height: cardRect.height
            )
            let backPath = NSBezierPath(roundedRect: backRect, xRadius: radius, yRadius: radius)
            fillBottom.withAlphaComponent(0.68).setFill()
            backPath.fill()
            borderColor.withAlphaComponent(0.32).setStroke()
            backPath.lineWidth = 1.0
            backPath.stroke()
        }

        let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
        if let gradient = NSGradient(starting: fillTop, ending: fillBottom) {
            gradient.draw(in: cardPath, angle: -90)
        } else {
            fillTop.setFill()
            cardPath.fill()
        }

        if let thumbnail = spec.thumbnail {
            NSGraphicsContext.saveGraphicsState()
            let insetRect = cardRect.insetBy(dx: 2, dy: 2)
            let clipPath = NSBezierPath(roundedRect: insetRect, xRadius: max(4, radius - 2), yRadius: max(4, radius - 2))
            clipPath.addClip()
            drawAspectFill(thumbnail, in: insetRect)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            let iconSize: CGFloat = 26
            let iconX = cardRect.minX + 12
            let iconY = cardRect.midY - iconSize * 0.5
            let iconRect = NSRect(x: iconX, y: iconY, width: iconSize, height: iconSize)
            if let icon = spec.icon {
                icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            } else {
                let dotPath = NSBezierPath(roundedRect: iconRect.insetBy(dx: 4, dy: 4), xRadius: 5, yRadius: 5)
                badgeFill.withAlphaComponent(0.24).setFill()
                dotPath.fill()
            }

            let textX = iconRect.maxX + 9
            let badgeReserve: CGFloat = spec.itemCount > 1 ? 26 : 10
            let textWidth = max(24, cardRect.maxX - textX - badgeReserve)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
                .foregroundColor: titleColor,
                .paragraphStyle: paragraph,
            ]
            let displayTitle = spec.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = displayTitle.isEmpty ? "WeavePivot" : displayTitle
            let textSize = (label as NSString).size(withAttributes: attrs)
            let textRect = NSRect(
                x: textX,
                y: cardRect.midY - min(18, textSize.height) * 0.5,
                width: textWidth,
                height: 18
            )
            (label as NSString).draw(in: textRect, withAttributes: attrs)
        }

        // Crisp 1.25 pt inner jade/gold rim.
        borderColor.setStroke()
        cardPath.lineWidth = 1.25
        cardPath.stroke()

        // Multi-item count pill badge (top-right corner).
        if spec.itemCount > 1 {
            let countLabel = spec.itemCount > 99 ? "99+" : "\(spec.itemCount)"
            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold),
                .foregroundColor: badgeText,
            ]
            let measured = (countLabel as NSString).size(withAttributes: badgeAttrs)
            let badgeH: CGFloat = 20
            let badgeW = max(20, ceil(measured.width) + 10)
            let badgeRect = NSRect(
                x: cardRect.maxX - badgeW - 6,
                y: cardRect.maxY - badgeH - 6,
                width: badgeW,
                height: badgeH
            )
            let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: badgeH * 0.5, yRadius: badgeH * 0.5)
            badgeFill.setFill()
            badgePath.fill()

            let drawRect = NSRect(
                x: badgeRect.midX - measured.width * 0.5,
                y: badgeRect.midY - measured.height * 0.5 - 0.5,
                width: measured.width,
                height: measured.height
            )
            (countLabel as NSString).draw(in: drawRect, withAttributes: badgeAttrs)
        }
    }

    private static func drawAspectFill(_ image: NSImage, in targetRect: NSRect) {
        let srcSize = image.size
        guard srcSize.width > 0, srcSize.height > 0 else {
            image.draw(in: targetRect)
            return
        }
        let scale = max(targetRect.width / srcSize.width, targetRect.height / srcSize.height)
        let drawW = srcSize.width * scale
        let drawH = srcSize.height * scale
        let drawRect = NSRect(
            x: targetRect.midX - drawW * 0.5,
            y: targetRect.midY - drawH * 0.5,
            width: drawW,
            height: drawH
        )
        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }
}

// MARK: - Unified Drag Haptic Feedback

@MainActor
public enum JadeDragFeedback {
    private static var canPerformLiveHaptics: Bool {
        NSApp != nil && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    }

    public static func performLiftHaptic(reduceMotion: Bool = false) {
        guard canPerformLiveHaptics, !reduceMotion else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    public static func performTargetChangeHaptic(reduceMotion: Bool = false) {
        guard canPerformLiveHaptics, !reduceMotion else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    public static func performDropSettleHaptic(reduceMotion: Bool = false) {
        guard canPerformLiveHaptics, !reduceMotion else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}

// MARK: - SwiftUI Dual-Mode Drag Modifiers

private struct JadeDragSourceLiftModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isDragging: Bool

    func body(content: Content) -> some View {
        let transform = JadeDragPhysicsSpec.resolveSourceLift(isDragging: isDragging, reduceMotion: reduceMotion)
        let anim = JadeMotion.resolve(
            isDragging ? JadeMotion.tactile : JadeMotion.surfaceExit,
            reduceMotion: reduceMotion
        )
        content
            .opacity(transform.opacity)
            .scaleEffect(transform.scale)
            .animation(anim, value: isDragging)
    }
}

private struct JadeDropTargetAuraModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    let isTargeted: Bool
    let cornerRadius: CGFloat
    let palette: JadeSurfacePalette
    let accentColor: Color?
    let enableScale: Bool

    func body(content: Content) -> some View {
        let transform = JadeDragPhysicsSpec.resolveDropMagnet(isTargeted: isTargeted, reduceMotion: reduceMotion)
        let strokeBase = accentColor
            ?? (palette == .obsidianGold ? JadeObsidianPalette.champagne : accentMaterial.spec.body)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .overlay {
                if isTargeted {
                    shape
                        .fill(strokeBase.opacity(transform.glowOpacity))
                        .overlay {
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: [
                                        strokeBase.opacity(0.92),
                                        strokeBase.opacity(0.55),
                                        strokeBase.opacity(0.88),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 2
                            )
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .scaleEffect(enableScale ? transform.scale : 1.0)
            .animation(
                JadeMotion.resolve(isTargeted ? JadeMotion.micro : JadeMotion.surfaceExit, reduceMotion: reduceMotion),
                value: isTargeted
            )
            .onChange(of: isTargeted) { oldValue, newValue in
                if !oldValue && newValue {
                    JadeDragFeedback.performTargetChangeHaptic(reduceMotion: reduceMotion)
                }
            }
    }
}

/// Mode B in-app reorder insertion bar (Celadon hairline + luminous end beads).
public struct JadeReorderInsertionBar: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    public let width: CGFloat?

    public init(width: CGFloat? = nil) {
        self.width = width
    }

    public var body: some View {
        let tint = accentMaterial.spec.body
        HStack(spacing: 0) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(0.95), tint.opacity(0.65), tint.opacity(0.95)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 2.2)
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
        }
        .frame(maxWidth: width ?? .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

public extension View {
    /// Applies Mode A source-card lift/ghost transform while an outbound drag session is active.
    func jadeDragSourceLift(isDragging: Bool) -> some View {
        modifier(JadeDragSourceLiftModifier(isDragging: isDragging))
    }

    /// Applies Mode B magnetic drop-target aura (pure-GPU gradient stroke, optional micro-scale, alignment haptic).
    func jadeDropTargetAura(
        isTargeted: Bool,
        cornerRadius: CGFloat = 18,
        palette: JadeSurfacePalette = .celadon,
        accentColor: Color? = nil,
        enableScale: Bool = true
    ) -> some View {
        modifier(
            JadeDropTargetAuraModifier(
                isTargeted: isTargeted,
                cornerRadius: cornerRadius,
                palette: palette,
                accentColor: accentColor,
                enableScale: enableScale
            )
        )
    }
}
