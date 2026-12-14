import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Window Launch Source & Live Anchor Registry

/// Stable geometric launch/return anchor binding an independent `NSWindow` to its triggering
/// UI element (Weave Island, Menu Bar icon, Settings entry, or Desk/Clipboard card) for
/// Spatial Consistency and Dynamic Anchor Re-Query.
public struct WindowLaunchSource {
    /// Stable identifier (e.g. `"island"`, `"menubar"`, `"hub.sidebar.settings"`, `"desk.asset.<uuid>"`).
    public let id: String
    /// Corner radius (`pt`) of the source element in screen points.
    public let cornerRadius: CGFloat
    /// Optional source thumbnail image used for Container-Clipped Content Swap (`FADE_MODE_IN`).
    public let thumbnail: NSImage?
    /// Dynamic Anchor Re-Query closure invoked at open time AND again at close time.
    /// Returns the source's current visible AppKit screen-space `CGRect` (bottom-left origin) or `nil`
    /// when the source is hidden, scrolled off-screen, on another tab, or stale (`Zero-Rect Fallback`).
    public let resolveScreenRect: @MainActor () -> CGRect?

    public init(
        id: String,
        cornerRadius: CGFloat = 14,
        thumbnail: NSImage? = nil,
        resolveScreenRect: @escaping @MainActor () -> CGRect?
    ) {
        self.id = id
        self.cornerRadius = cornerRadius
        self.thumbnail = thumbnail
        self.resolveScreenRect = resolveScreenRect
    }

    /// Fallback source with no screen anchor (triggers clean centered scale+fade Zero-Rect Fallback).
    public static func fallback(
        id: String = "portal.fallback",
        cornerRadius: CGFloat = 18
    ) -> WindowLaunchSource {
        WindowLaunchSource(id: id, cornerRadius: cornerRadius, thumbnail: nil) { nil }
    }
}

/// Zero-overhead weak-reference registry of live `NSView` portal anchors.
/// Queries AppKit screen coordinates strictly on demand at window open/close time — zero scroll cost,
/// zero `GeometryReader` state writes, and 0% idle CPU.
@MainActor
public final class JadeWindowPortalAnchorRegistry {
    public static let shared = JadeWindowPortalAnchorRegistry()

    private struct WeakAnchorEntry {
        weak var view: NSView?
        let viewID: ObjectIdentifier
        let cornerRadius: CGFloat
    }

    private var entries: [String: WeakAnchorEntry] = [:]

    public init() {}

    public func register(id: String, view: NSView, cornerRadius: CGFloat) {
        entries[id] = WeakAnchorEntry(
            view: view,
            viewID: ObjectIdentifier(view),
            cornerRadius: cornerRadius
        )
    }

    public func unregister(id: String, view: NSView) {
        guard let existing = entries[id], existing.viewID == ObjectIdentifier(view) else { return }
        entries.removeValue(forKey: id)
    }

    /// Resolves the live visible screen rect (AppKit bottom-left coordinates) for `id`, or `nil`
    /// if the view is unmounted, in a hidden/miniaturized window, scrolled out of view, or clipped below 20%.
    public func resolveAnchor(id: String) -> (rect: CGRect, cornerRadius: CGFloat)? {
        guard let entry = entries[id] else { return nil }
        guard let view = entry.view else {
            entries.removeValue(forKey: id)
            return nil
        }
        guard let window = view.window,
              window.isVisible,
              !window.isMiniaturized,
              window.alphaValue > 0.05,
              view.jadeIsEffectivelyVisibleInHierarchy else {
            return nil
        }

        let bounds = view.bounds
        guard bounds.width >= 4, bounds.height >= 4 else { return nil }

        let visible = view.visibleRect.intersection(bounds)
        guard !visible.isNull, visible.width >= 6, visible.height >= 6 else { return nil }
        let totalArea = bounds.width * bounds.height
        let visibleArea = visible.width * visible.height
        guard totalArea > 0, (visibleArea / totalArea) >= 0.20 else { return nil }

        let rectInWindow = view.convert(bounds, to: nil)
        if let contentView = window.contentView {
            let contentBoundsInWindow = contentView.convert(contentView.bounds, to: nil)
            let clippedInWindow = rectInWindow.intersection(contentBoundsInWindow)
            guard !clippedInWindow.isNull,
                  clippedInWindow.width >= 6,
                  clippedInWindow.height >= 6 else {
                return nil
            }
        }

        let screenRect = window.convertToScreen(rectInWindow)
        guard screenRect.origin.x.isFinite,
              screenRect.origin.y.isFinite,
              screenRect.width.isFinite,
              screenRect.height.isFinite,
              screenRect.width >= 4,
              screenRect.height >= 4 else {
            return nil
        }
        return (screenRect, entry.cornerRadius)
    }
}

private final class PassthroughPortalAnchorView: NSView {
    var registeredID: String?
    var cornerRadius: CGFloat = 14

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override var acceptsFirstResponder: Bool {
        false
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let id = registeredID else { return }
        if window != nil {
            JadeWindowPortalAnchorRegistry.shared.register(id: id, view: self, cornerRadius: cornerRadius)
        } else {
            JadeWindowPortalAnchorRegistry.shared.unregister(id: id, view: self)
        }
    }
}

private struct JadeWindowPortalAnchorProbe: NSViewRepresentable {
    let id: String
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> PassthroughPortalAnchorView {
        let view = PassthroughPortalAnchorView(frame: .zero)
        view.registeredID = id
        view.cornerRadius = cornerRadius
        return view
    }

    func updateNSView(_ nsView: PassthroughPortalAnchorView, context: Context) {
        if let previousID = nsView.registeredID, previousID != id {
            JadeWindowPortalAnchorRegistry.shared.unregister(id: previousID, view: nsView)
        }
        nsView.registeredID = id
        nsView.cornerRadius = cornerRadius
        if nsView.window != nil {
            JadeWindowPortalAnchorRegistry.shared.register(id: id, view: nsView, cornerRadius: cornerRadius)
        }
    }

    static func dismantleNSView(_ nsView: PassthroughPortalAnchorView, coordinator: ()) {
        if let id = nsView.registeredID {
            JadeWindowPortalAnchorRegistry.shared.unregister(id: id, view: nsView)
        }
    }
}

public extension View {
    /// Registers this view's live AppKit frame as a queryable Cross-Window Portal anchor with zero scroll cost.
    func jadeWindowPortalAnchor(id: String, cornerRadius: CGFloat = 14) -> some View {
        background(
            JadeWindowPortalAnchorProbe(id: id, cornerRadius: cornerRadius)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        )
    }
}

// MARK: - Pure Portal Geometry, FLIP & Distortion-Correction Math

/// Pure coordinate, validation, and FLIP container-transform pose math for Cross-Window Portal
/// Zoom Transitions. Fully deterministic and unit-testable without live displays.
public enum JadeWindowPortalGeometry {
    /// Standard macOS 26 Tahoe Jade shell window corner radius (`L2 .shell`, `20–22 pt`).
    public static let defaultWindowCornerRadius: CGFloat = 21

    /// Resolves the screen frame hosting `targetFrame` (center containment preferred, largest overlap fallback).
    public static func resolveDisplayFrame(targetFrame: CGRect, screens: [CGRect]) -> CGRect? {
        let valid = screens.filter { $0.width > 0 && $0.height > 0 }
        guard !valid.isEmpty else { return nil }
        let center = CGPoint(x: targetFrame.midX, y: targetFrame.midY)
        if let containing = valid.first(where: { $0.contains(center) }) {
            return containing
        }
        return valid.max { lhs, rhs in
            let lArea = overlapArea(targetFrame, lhs)
            let rArea = overlapArea(targetFrame, rhs)
            return lArea < rArea
        }
    }

    /// Validates a dynamically re-queried source rectangle against the target window's display.
    /// Returns `nil` (triggering `Zero-Rect Fallback`) when `sourceRect` is nil, degenerate,
    /// non-finite, or located on a different display.
    public static func validateSourceRect(
        _ sourceRect: CGRect?,
        targetFrame: CGRect,
        screenFrame: CGRect
    ) -> CGRect? {
        guard let rect = sourceRect,
              !rect.isNull,
              !rect.isInfinite,
              rect.origin.x.isFinite,
              rect.origin.y.isFinite,
              rect.width.isFinite,
              rect.height.isFinite,
              rect.width >= 4,
              rect.height >= 4,
              screenFrame.width > 0,
              screenFrame.height > 0 else {
            return nil
        }

        // Cross-display rejection: never stretch a single-display portal panel across heterogeneous DPI displays.
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let expandedScreen = screenFrame.insetBy(dx: -48, dy: -48)
        guard expandedScreen.contains(center) || overlapArea(rect, screenFrame) > 0 else {
            return nil
        }

        let clampedWidth = min(rect.width, screenFrame.width)
        let clampedHeight = min(rect.height, screenFrame.height)
        let clampedX = min(max(rect.minX, screenFrame.minX), screenFrame.maxX - clampedWidth)
        let clampedY = min(max(rect.minY, screenFrame.minY), screenFrame.maxY - clampedHeight)
        return CGRect(x: clampedX, y: clampedY, width: clampedWidth, height: clampedHeight)
    }

    /// Computes a gentle in-place `Zero-Rect Fallback` start/end rectangle when the original anchor
    /// is scrolled away, hidden, or on another display.
    public static func fallbackRect(
        for targetFrame: CGRect,
        scale: CGFloat = 0.91,
        verticalOffset: CGFloat = -12
    ) -> CGRect {
        let clampedScale = min(max(scale, 0.5), 0.99)
        let width = max(1, targetFrame.width * clampedScale)
        let height = max(1, targetFrame.height * clampedScale)
        return CGRect(
            x: targetFrame.midX - width * 0.5,
            y: targetFrame.midY - height * 0.5 + verticalOffset,
            width: width,
            height: height
        )
    }

    /// Converts an AppKit bottom-left screen `CGRect` into SwiftUI top-left coordinates inside `screenFrame`.
    public static func localRect(forScreenRect rect: CGRect, inScreenFrame screenFrame: CGRect) -> CGRect {
        CGRect(
            x: rect.minX - screenFrame.minX,
            y: screenFrame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// Compositor-only pose for a single frame of the Cross-Window Container Transform.
    public struct PortalPose: Equatable, Sendable {
        public let containerRect: CGRect
        public let cornerRadius: CGFloat
        /// Aspect-fill uniform FLIP scale applied to the target window snapshot so text/icons never squash.
        public let targetUniformScale: CGFloat
        public let targetOpacity: Double
        public let sourceOpacity: Double
        public let containerOpacity: Double
        public let chromeBorderOpacity: Double
    }

    /// Evaluates the distortion-corrected FLIP Container Transform pose at normalized `progress`
    /// (`0 = sourceRect`, `1 = targetFrame`, allowing slight natural spring overshoot above `1.0`).
    public static func pose(
        progress: CGFloat,
        sourceLocal: CGRect,
        targetLocal: CGRect,
        sourceCornerRadius: CGFloat,
        targetCornerRadius: CGFloat = defaultWindowCornerRadius,
        hasSourceThumbnail: Bool,
        isFallback: Bool,
        isClosing: Bool
    ) -> PortalPose {
        let t = max(0, progress)
        let u = min(max(Double(progress), 0.0), 1.0)

        let width = max(4, sourceLocal.width + (targetLocal.width - sourceLocal.width) * t)
        let height = max(4, sourceLocal.height + (targetLocal.height - sourceLocal.height) * t)
        let midX = sourceLocal.midX + (targetLocal.midX - sourceLocal.midX) * t
        let midY = sourceLocal.midY + (targetLocal.midY - sourceLocal.midY) * t
        let containerRect = CGRect(
            x: midX - width * 0.5,
            y: midY - height * 0.5,
            width: width,
            height: height
        )

        // Continuous corner-radius distortion correction: interpolate in screen points, never squashed by scale.
        let rawRadius = sourceCornerRadius + (targetCornerRadius - sourceCornerRadius) * CGFloat(u)
        let cornerRadius = min(max(0, rawRadius), min(width, height) * 0.5)

        // Aspect-fill uniform FLIP scale prevents horizontal/vertical text & icon distortion across mismatched aspect ratios.
        let targetW = max(1, targetLocal.width)
        let targetH = max(1, targetLocal.height)
        let targetUniformScale = max(width / targetW, height / targetH)

        let containerOpacity: Double
        let targetOpacity: Double
        let sourceOpacity: Double

        if isFallback {
            containerOpacity = u
            targetOpacity = 1.0
            sourceOpacity = 0.0
        } else if hasSourceThumbnail {
            containerOpacity = min(1.0, u / 0.12)
            if isClosing {
                targetOpacity = smoothstep(u, edge0: 0.08, edge1: 0.40)
                sourceOpacity = 1.0 - smoothstep(u, edge0: 0.16, edge1: 0.46)
            } else {
                targetOpacity = smoothstep(u, edge0: 0.06, edge1: 0.36)
                sourceOpacity = 1.0 - smoothstep(u, edge0: 0.18, edge1: 0.46)
            }
        } else {
            containerOpacity = min(1.0, u / 0.14)
            targetOpacity = smoothstep(u, edge0: 0.05, edge1: 0.30)
            sourceOpacity = 1.0 - targetOpacity
        }

        let chromeBorderOpacity = sin(u * .pi) * 0.85 + u * 0.15

        return PortalPose(
            containerRect: containerRect,
            cornerRadius: cornerRadius,
            targetUniformScale: targetUniformScale,
            targetOpacity: targetOpacity,
            sourceOpacity: sourceOpacity,
            containerOpacity: containerOpacity,
            chromeBorderOpacity: chromeBorderOpacity
        )
    }

    /// Pure GPU transform parameters for Direct Window Layer Portal transitions (zero CPU snapshot).
    public struct DirectPortalSpec: Equatable, Sendable {
        public let localAnchor: CGPoint
        public let translation: CGSize
        public let scale: CGFloat
        public let cornerRadius: CGFloat
        public let isFallback: Bool
    }

    /// Computes the uniform scale, clamped local anchor, and directional travel vector pointing toward
    /// `sourceRect` (or clean vertical lift-in on `Zero-Rect Fallback`) in `contentBounds` coordinates.
    public static func directPortalSpec(
        sourceRect: CGRect?,
        targetFrame: CGRect,
        contentBounds: CGRect,
        isFlipped: Bool,
        sourceCornerRadius: CGFloat,
        targetCornerRadius: CGFloat = defaultWindowCornerRadius
    ) -> DirectPortalSpec {
        let width = max(1, contentBounds.width)
        let height = max(1, contentBounds.height)
        let center = CGPoint(x: width * 0.5, y: height * 0.5)

        guard let sourceRect else {
            return DirectPortalSpec(
                localAnchor: center,
                translation: CGSize(width: 0, height: isFlipped ? 12 : -12),
                scale: 0.92,
                cornerRadius: targetCornerRadius,
                isFallback: true
            )
        }

        let rawX = sourceRect.midX - targetFrame.minX
        let rawY = isFlipped
            ? (targetFrame.maxY - sourceRect.midY)
            : (sourceRect.midY - targetFrame.minY)

        let anchorX = min(max(rawX, width * 0.04), width * 0.96)
        let anchorY = min(max(rawY, height * 0.04), height * 0.96)

        let rawDX = rawX - width * 0.5
        let rawDY = rawY - height * 0.5
        let maxDX = min(280, width * 0.38)
        let maxDY = min(240, height * 0.36)
        let tx = maxDX * CGFloat(tanh(Double(rawDX / max(1, maxDX * 1.15))))
        let ty = maxDY * CGFloat(tanh(Double(rawDY / max(1, maxDY * 1.15))))

        let sizeRatio = max(
            sourceRect.width / max(1, targetFrame.width),
            sourceRect.height / max(1, targetFrame.height)
        )
        let scale = min(0.68, max(0.24, 0.22 + sizeRatio * 0.85))
        let visualStartRadius = min(
            max(targetCornerRadius, sourceCornerRadius / max(scale, 0.36)),
            min(width, height) * 0.22
        )

        return DirectPortalSpec(
            localAnchor: CGPoint(x: anchorX, y: anchorY),
            translation: CGSize(width: tx, height: ty),
            scale: scale,
            cornerRadius: visualStartRadius,
            isFallback: false
        )
    }

    /// Builds an exact 3D affine transform scaling uniformly around `localAnchor` and translating by
    /// `translation` without mutating `layer.anchorPoint` (preserves AppKit/SwiftUI layout coordinates).
    public static func anchoredTransform(
        spec: DirectPortalSpec,
        layerBounds: CGRect,
        layerAnchorPoint: CGPoint
    ) -> CATransform3D {
        let pivotX = layerBounds.minX + layerBounds.width * layerAnchorPoint.x
        let pivotY = layerBounds.minY + layerBounds.height * layerAnchorPoint.y
        let dx = spec.localAnchor.x - pivotX
        let dy = spec.localAnchor.y - pivotY

        var transform = CATransform3DIdentity
        transform = CATransform3DTranslate(transform, dx + spec.translation.width, dy + spec.translation.height, 0)
        transform = CATransform3DScale(transform, spec.scale, spec.scale, 1.0)
        transform = CATransform3DTranslate(transform, -dx, -dy, 0)
        return transform
    }

    /// Computes the tightest integral display-clipped corridor covering both `sourceRect` and
    /// `targetFrame` plus spring-overshoot padding so `PortalFlightBridgePanel` allocates only the
    /// exact flight area instead of a 30–60 MB full-display Retina IOSurface on every open/close.
    public static func flightSurfaceFrame(
        sourceRect: CGRect,
        targetFrame: CGRect,
        screenFrame: CGRect,
        padding: CGFloat = 44
    ) -> CGRect {
        let union = sourceRect.union(targetFrame).insetBy(dx: -padding, dy: -padding)
        let clipped = union.intersection(screenFrame).integral
        guard !clipped.isNull, clipped.width >= 16, clipped.height >= 16 else {
            return screenFrame
        }
        return clipped
    }

    private static func overlapArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull else { return 0 }
        return max(0, intersection.width) * max(0, intersection.height)
    }

    private static func smoothstep(_ x: Double, edge0: Double, edge1: Double) -> Double {
        guard edge1 > edge0 else { return x >= edge1 ? 1.0 : 0.0 }
        let clamped = min(max((x - edge0) / (edge1 - edge0), 0.0), 1.0)
        return clamped * clamped * (3.0 - 2.0 * clamped)
    }
}

// MARK: - Dedicated Plain CALayer Portal Hosting Container

/// Protocol adopted by window `contentViewController`s that expose an isolated plain `NSView`
/// animation stage wrapping `NSHostingController.view`, preventing macOS 26 `NSHostingView`
/// from overwriting or fighting WindowServer GPU `CASpringAnimation` portal transforms.
@MainActor
public protocol JadePortalStageProviding: AnyObject {
    var portalAnimStageView: NSView { get }
}

/// Lightweight `NSViewController` wrapping an `NSHostingController<Content>` inside a plain
/// `NSView` (`portalAnimStageView`) so Cross-Window Portal GPU animations run purely on a plain
/// `CALayer` without mutating `NSHostingView.layer` or triggering SwiftUI re-layout.
@MainActor
public final class JadePortalHostingContainerController<Content: View>: NSViewController, JadePortalStageProviding {
    private let hostingController: NSHostingController<Content>
    public let portalAnimStageView = NSView(frame: .zero)

    public init(rootView: Content) {
        self.hostingController = NSHostingController(rootView: rootView)
        self.hostingController.sizingOptions = []
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor
        root.autoresizesSubviews = true

        portalAnimStageView.frame = root.bounds
        portalAnimStageView.autoresizingMask = [.width, .height]
        portalAnimStageView.wantsLayer = true
        portalAnimStageView.autoresizesSubviews = true

        addChild(hostingController)
        let hostedView = hostingController.view
        hostedView.frame = portalAnimStageView.bounds
        hostedView.autoresizingMask = [.width, .height]
        portalAnimStageView.addSubview(hostedView)
        root.addSubview(portalAnimStageView)
        self.view = root
    }
}

// MARK: - Zero-Snapshot Pure-CALayer Screen-Space Portal Flight Bridge

/// Ultra-lightweight click-through `NSPanel` holding a single plain `CALayer` (`cardLayer`)
/// — ZERO `NSHostingView`, ZERO `NSView.cacheDisplay`, tight flight-corridor IOSurface, and pure
/// GPU `transform` + `position` + `opacity` animations (zero per-frame `bounds` re-rasterization) —
/// that bridges the screen-space trajectory from any `sourceRect` all the way to `targetFrame` and back
/// on WindowServer GPU at 120 Hz.
@MainActor
final class PortalFlightBridgePanel {
    struct LivePose {
        let transform: CATransform3D
        let screenPosition: CGPoint
        let targetSize: CGSize
        let opacity: Float
    }

    private static let transformKey = "weave.portal.bridge.transform"
    private static let positionKey = "weave.portal.bridge.position"
    private static let opacityKey = "weave.portal.bridge.opacity"
    private static let idleRestingFrame = CGRect(x: -10_000, y: -10_000, width: 16, height: 16)

    private let panel: NSPanel
    private let cardLayer = CALayer()
    private var currentSurfaceFrame: CGRect = .zero
    private var idleReleaseTask: Task<Void, Never>?

    init() {
        let p = NSPanel(
            contentRect: Self.idleRestingFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        p.hidesOnDeactivate = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let rootView = NSView(frame: p.contentRect(forFrameRect: p.frame))
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = NSColor.clear.cgColor
        p.contentView = rootView

        cardLayer.masksToBounds = true
        cardLayer.cornerCurve = .continuous
        cardLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        cardLayer.contentsGravity = .resizeAspectFill
        cardLayer.allowsGroupOpacity = false
        cardLayer.allowsEdgeAntialiasing = false
        cardLayer.opacity = 0
        rootView.layer?.addSublayer(cardLayer)
        self.panel = p
    }

    isolated deinit {
        tearDownImmediately()
    }

    var isVisible: Bool {
        panel.isVisible
    }

    func livePresentationPose() -> LivePose? {
        guard panel.isVisible, currentSurfaceFrame != .zero else { return nil }
        let pres = cardLayer.presentation() ?? cardLayer
        let screenPos = CGPoint(
            x: currentSurfaceFrame.minX + pres.position.x,
            y: currentSurfaceFrame.minY + pres.position.y
        )
        return LivePose(
            transform: pres.transform,
            screenPosition: screenPos,
            targetSize: cardLayer.bounds.size,
            opacity: pres.opacity
        )
    }

    func launchOpen(
        screenFrame: CGRect,
        sourceRect: CGRect,
        targetFrame: CGRect,
        sourceCornerRadius: CGFloat,
        targetCornerRadius: CGFloat,
        thumbnail: NSImage?,
        isDark: Bool,
        rhythm: MotionRhythm,
        fromLivePose: LivePose? = nil
    ) {
        idleReleaseTask?.cancel()
        idleReleaseTask = nil

        let surfaceFrame = resolveSurfaceFrame(
            sourceRect: sourceRect,
            targetFrame: targetFrame,
            screenFrame: screenFrame
        )
        configureSurface(
            surfaceFrame: surfaceFrame,
            thumbnail: thumbnail,
            isDark: isDark
        )
        let localSource = localRect(sourceRect, in: surfaceFrame)
        let localTarget = localRect(targetFrame, in: surfaceFrame)
        let targetBounds = CGRect(origin: .zero, size: localTarget.size)

        let sourceTransform = Self.scaleTransform(from: localSource.size, to: localTarget.size)
        let fromTransform = Self.resolvedStartTransform(
            livePose: fromLivePose,
            targetSize: localTarget.size,
            fallback: sourceTransform
        )
        let fromPosition: CGPoint = if let live = fromLivePose {
            CGPoint(x: live.screenPosition.x - surfaceFrame.minX, y: live.screenPosition.y - surfaceFrame.minY)
        } else {
            CGPoint(x: localSource.midX, y: localSource.midY)
        }
        let toPosition = CGPoint(x: localTarget.midX, y: localTarget.midY)

        let logicalDuration = JadeMotion.portalOpenSpring.duration * rhythm.durationScale

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeAnimations()
        cardLayer.bounds = targetBounds
        cardLayer.cornerRadius = targetCornerRadius

        if let transformSpring = JadeMotion.makeCASpringAnimation(
            keyPath: "transform",
            spring: JadeMotion.portalOpenSpring,
            reduceMotion: false,
            rhythm: rhythm
        ) {
            transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
            transformSpring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            transformSpring.fillMode = .both
            transformSpring.isRemovedOnCompletion = false
            cardLayer.transform = CATransform3DIdentity
            cardLayer.add(transformSpring, forKey: Self.transformKey)
        } else {
            cardLayer.transform = CATransform3DIdentity
        }
        if let posSpring = JadeMotion.makeCASpringAnimation(
            keyPath: "position",
            spring: JadeMotion.portalOpenSpring,
            reduceMotion: false,
            rhythm: rhythm
        ) {
            posSpring.fromValue = NSValue(point: fromPosition)
            posSpring.toValue = NSValue(point: toPosition)
            posSpring.fillMode = .both
            posSpring.isRemovedOnCompletion = false
            cardLayer.position = toPosition
            cardLayer.add(posSpring, forKey: Self.positionKey)
        } else {
            cardLayer.position = toPosition
        }

        // Hold crisp launch card out of the icon/card, then cross-dissolve seamlessly into the live zooming window.
        let opacityAnim = CAKeyframeAnimation(keyPath: "opacity")
        let startOpacity = fromLivePose?.opacity ?? Float(0.96)
        opacityAnim.values = [startOpacity, Float(0.96), Float(0.0)]
        opacityAnim.keyTimes = [0.0, 0.36, 1.0]
        opacityAnim.duration = max(0.11, logicalDuration * 0.48)
        opacityAnim.timingFunctions = [
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(name: .easeOut),
        ]
        opacityAnim.fillMode = .both
        opacityAnim.isRemovedOnCompletion = false
        cardLayer.opacity = 0.0
        cardLayer.add(opacityAnim, forKey: Self.opacityKey)
        CATransaction.commit()

        panel.orderFrontRegardless()
    }

    func launchClose(
        screenFrame: CGRect,
        sourceRect: CGRect,
        targetFrame: CGRect,
        sourceCornerRadius: CGFloat,
        targetCornerRadius: CGFloat,
        thumbnail: NSImage?,
        isDark: Bool,
        rhythm: MotionRhythm,
        fromLivePose: LivePose? = nil
    ) {
        idleReleaseTask?.cancel()
        idleReleaseTask = nil

        let surfaceFrame = resolveSurfaceFrame(
            sourceRect: sourceRect,
            targetFrame: targetFrame,
            screenFrame: screenFrame
        )
        configureSurface(
            surfaceFrame: surfaceFrame,
            thumbnail: thumbnail,
            isDark: isDark
        )
        let localSource = localRect(sourceRect, in: surfaceFrame)
        let localTarget = localRect(targetFrame, in: surfaceFrame)
        let targetBounds = CGRect(origin: .zero, size: localTarget.size)

        let fromTransform = Self.resolvedStartTransform(
            livePose: fromLivePose,
            targetSize: localTarget.size,
            fallback: CATransform3DIdentity
        )
        let toTransform = Self.scaleTransform(from: localSource.size, to: localTarget.size)
        let fromPosition: CGPoint = if let live = fromLivePose {
            CGPoint(x: live.screenPosition.x - surfaceFrame.minX, y: live.screenPosition.y - surfaceFrame.minY)
        } else {
            CGPoint(x: localTarget.midX, y: localTarget.midY)
        }
        let toPosition = CGPoint(x: localSource.midX, y: localSource.midY)

        let logicalDuration = JadeMotion.portalCloseSpring.duration * rhythm.durationScale

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeAnimations()
        cardLayer.bounds = targetBounds
        cardLayer.cornerRadius = targetCornerRadius

        if let transformSpring = JadeMotion.makeCASpringAnimation(
            keyPath: "transform",
            spring: JadeMotion.portalCloseSpring,
            reduceMotion: false,
            rhythm: rhythm
        ) {
            transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
            transformSpring.toValue = NSValue(caTransform3D: toTransform)
            transformSpring.fillMode = .both
            transformSpring.isRemovedOnCompletion = false
            cardLayer.transform = toTransform
            cardLayer.add(transformSpring, forKey: Self.transformKey)
        } else {
            cardLayer.transform = toTransform
        }
        if let posSpring = JadeMotion.makeCASpringAnimation(
            keyPath: "position",
            spring: JadeMotion.portalCloseSpring,
            reduceMotion: false,
            rhythm: rhythm
        ) {
            posSpring.fromValue = NSValue(point: fromPosition)
            posSpring.toValue = NSValue(point: toPosition)
            posSpring.fillMode = .both
            posSpring.isRemovedOnCompletion = false
            cardLayer.position = toPosition
            cardLayer.add(posSpring, forKey: Self.positionKey)
        } else {
            cardLayer.position = toPosition
        }

        // Catch the shrinking window, fly visibly all the way back into the icon/card, then vanish cleanly into it.
        let opacityAnim = CAKeyframeAnimation(keyPath: "opacity")
        let startOpacity = fromLivePose?.opacity ?? Float(0.0)
        opacityAnim.values = [startOpacity, Float(0.94), Float(0.90), Float(0.0)]
        opacityAnim.keyTimes = [0.0, 0.24, 0.80, 1.0]
        opacityAnim.duration = max(0.14, logicalDuration * 1.05)
        opacityAnim.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(name: .easeIn),
        ]
        opacityAnim.fillMode = .both
        opacityAnim.isRemovedOnCompletion = false
        cardLayer.opacity = 0.0
        cardLayer.add(opacityAnim, forKey: Self.opacityKey)
        CATransaction.commit()

        panel.orderFrontRegardless()
    }

    /// Hides the bridge panel immediately while keeping its tight IOSurface warm for a brief 4 s
    /// window so consecutive open -> close pairs incur 0 ms WindowServer backing-store allocation.
    func hideAndScheduleIdleRelease() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeAnimations()
        cardLayer.contents = nil
        cardLayer.opacity = 0.0
        CATransaction.commit()
        if panel.isVisible {
            panel.orderOut(nil)
        }
        idleReleaseTask?.cancel()
        idleReleaseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4), tolerance: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.releaseBackingStoreIfHidden()
        }
    }

    func tearDownImmediately() {
        idleReleaseTask?.cancel()
        idleReleaseTask = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeAnimations()
        cardLayer.contents = nil
        cardLayer.opacity = 0.0
        CATransaction.commit()
        if panel.isVisible {
            panel.orderOut(nil)
        }
        releaseBackingStoreIfHidden()
    }

    private func releaseBackingStoreIfHidden() {
        guard !panel.isVisible else { return }
        if currentSurfaceFrame != .zero {
            currentSurfaceFrame = .zero
            panel.setFrame(Self.idleRestingFrame, display: false)
            panel.contentView?.frame = CGRect(origin: .zero, size: Self.idleRestingFrame.size)
        }
    }

    private func resolveSurfaceFrame(
        sourceRect: CGRect,
        targetFrame: CGRect,
        screenFrame: CGRect
    ) -> CGRect {
        let required = JadeWindowPortalGeometry.flightSurfaceFrame(
            sourceRect: sourceRect,
            targetFrame: targetFrame,
            screenFrame: screenFrame
        )
        // Reuse the warm backing store directly whenever it already covers the flight corridor
        // (and isn't vastly oversized), avoiding a WindowServer IOSurface reallocation on close.
        if currentSurfaceFrame != .zero,
           currentSurfaceFrame.contains(required),
           currentSurfaceFrame.width * currentSurfaceFrame.height <= required.width * required.height * 2.2 {
            return currentSurfaceFrame
        }
        return required
    }

    private func configureSurface(
        surfaceFrame: CGRect,
        thumbnail: NSImage?,
        isDark: Bool
    ) {
        if currentSurfaceFrame != surfaceFrame {
            currentSurfaceFrame = surfaceFrame
            panel.setFrame(surfaceFrame, display: false)
            panel.contentView?.frame = CGRect(origin: .zero, size: surfaceFrame.size)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let thumbnail,
           let cgImage = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            cardLayer.contents = cgImage
            cardLayer.backgroundColor = (isDark
                ? NSColor(calibratedRed: 0.07, green: 0.11, blue: 0.10, alpha: 0.96)
                : NSColor(calibratedRed: 0.94, green: 0.97, blue: 0.95, alpha: 0.96)).cgColor
        } else {
            cardLayer.contents = nil
            cardLayer.backgroundColor = (isDark
                ? NSColor(calibratedRed: 0.085, green: 0.145, blue: 0.132, alpha: 0.92)
                : NSColor(calibratedRed: 0.945, green: 0.978, blue: 0.962, alpha: 0.94)).cgColor
        }
        cardLayer.borderWidth = 1.0
        cardLayer.borderColor = (isDark
            ? NSColor(calibratedRed: 0.56, green: 0.86, blue: 0.76, alpha: 0.36)
            : NSColor(calibratedRed: 0.16, green: 0.44, blue: 0.36, alpha: 0.24)).cgColor
        CATransaction.commit()
    }

    private func removeAnimations() {
        cardLayer.removeAnimation(forKey: Self.transformKey)
        cardLayer.removeAnimation(forKey: Self.positionKey)
        cardLayer.removeAnimation(forKey: Self.opacityKey)
    }

    private static func scaleTransform(from sourceSize: CGSize, to targetSize: CGSize) -> CATransform3D {
        let sx = max(0.02, sourceSize.width / max(1, targetSize.width))
        let sy = max(0.02, sourceSize.height / max(1, targetSize.height))
        return CATransform3DMakeScale(sx, sy, 1.0)
    }

    private static func resolvedStartTransform(
        livePose: LivePose?,
        targetSize: CGSize,
        fallback: CATransform3D
    ) -> CATransform3D {
        guard let livePose else { return fallback }
        guard livePose.targetSize.width > 1,
              livePose.targetSize.height > 1,
              (abs(livePose.targetSize.width - targetSize.width) > 0.5
               || abs(livePose.targetSize.height - targetSize.height) > 0.5) else {
            return livePose.transform
        }
        let ratioX = livePose.targetSize.width / max(1, targetSize.width)
        let ratioY = livePose.targetSize.height / max(1, targetSize.height)
        return CATransform3DScale(livePose.transform, ratioX, ratioY, 1.0)
    }

    private func localRect(_ rect: CGRect, in surfaceFrame: CGRect) -> CGRect {
        CGRect(
            x: rect.minX - surfaceFrame.minX,
            y: rect.minY - surfaceFrame.minY,
            width: max(4, rect.width),
            height: max(4, rect.height)
        )
    }
}
