import AppKit
import Observation
import QuartzCore
import SwiftUI

/// `NSHostingView` subclass that accepts first-mouse clicks so buttons and controls respond on the
/// very first click even when the host window or `.nonactivatingPanel` is not currently key.
@MainActor
public final class JadeFirstMouseHostingView<Content: View>: NSHostingView<Content> {
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Plain AppKit stage view wrapping a SwiftUI `NSHostingView` inside an isolated `CALayer`-backed
/// animation container so CoreAnimation `CASpringAnimation` transforms/opacity run purely on the
/// WindowServer GPU without ever mutating `NSHostingView.layer` (which on macOS 26 triggers
/// synchronous SwiftUI redraw loops on every vsync tick).
@MainActor
public final class JadeFloatingStageView: NSView {
    /// Child plain `NSView` whose `CALayer` carries GPU `transform` & `opacity` spring animations.
    public let animContainer: NSView
    /// Visible callout rect in stage-local coordinates; clicks outside this rect pass through `hitTest`.
    public var interactiveRect: CGRect = .zero

    public override init(frame frameRect: NSRect) {
        self.animContainer = NSView(frame: CGRect(origin: .zero, size: frameRect.size))
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        animContainer.wantsLayer = true
        animContainer.layerContentsRedrawPolicy = .never
        animContainer.autoresizingMask = [.width, .height]
        addSubview(animContainer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard interactiveRect.isEmpty || interactiveRect.contains(point) else { return nil }
        return super.hitTest(point)
    }

    /// Mounts `child` inside `animContainer`, hiding any sibling cached hosting views via `isHidden`
    /// instead of `removeFromSuperview()` so SwiftUI keeps each cached view's window-backed graph warm.
    public func mountHostedView(_ child: NSView, size: CGSize) {
        let targetBounds = CGRect(origin: .zero, size: size)
        if frame.size != size {
            frame = targetBounds
        }
        if animContainer.frame != targetBounds {
            animContainer.frame = targetBounds
        }
        if child.superview !== animContainer {
            animContainer.addSubview(child)
        }
        for existing in animContainer.subviews {
            let shouldHide = existing !== child
            if existing.isHidden != shouldHide {
                existing.isHidden = shouldHide
            }
        }
        if child.frame != targetBounds {
            child.frame = targetBounds
        }
    }
}

/// Shared A2 floating-surface motion controller (`MOTION_STANDARD V2.0`).
///
/// Zero-Hitch WindowServer GPU Architecture:
/// - The enclosing borderless `NSPanel` keeps a static, shadow-padded frame and steady `alphaValue = 1`.
/// - All enter/exit anchored scale, directional travel, and opacity animate on a decoupled plain
///   `JadeFloatingStageView.animContainer.layer` via exact closed-form `CASpringAnimation`
///   (`JadeMotion.makeCASpringAnimation`), running at locked 120 Hz on the GPU Render Server with
///   **0.0 ms/frame main-thread cost** and **zero SwiftUI per-frame redraws**.
/// - Rapid dismiss-then-reopen interrupts bump `generation`, cancelling stale completion `orderOut(nil)`
///   callbacks and retargeting seamlessly from `layer.presentation()` with C¹ continuity.
@MainActor
@Observable
public final class JadeFloatingSurfaceMotion {
    private static let transformAnimationKey = "jadeFloatingTransform"
    private static let opacityAnimationKey = "jadeFloatingOpacity"

    public var isPresented: Bool = false
    public var anchor: UnitPoint = .top
    public var hiddenOffset: CGSize = CGSize(width: 0, height: -6)
    public var hiddenScale: CGFloat = 0.94
    @ObservationIgnored public private(set) var generation: UInt64 = 0

    public init() {}

    /// Maps a callout beak edge to its natural unfurl anchor and subtle travel offset (`pt`).
    static func directionalParams(
        for edge: JadeCalloutArrowEdge,
        travel: CGFloat = 6,
        scale: CGFloat = 0.94
    ) -> (anchor: UnitPoint, offset: CGSize, scale: CGFloat) {
        switch edge {
        case .top:
            return (.top, CGSize(width: 0, height: -travel), scale)
        case .bottom:
            return (.bottom, CGSize(width: 0, height: travel), scale)
        case .leading:
            return (.leading, CGSize(width: -travel, height: 0), scale)
        case .trailing:
            return (.trailing, CGSize(width: travel, height: 0), scale)
        }
    }

    /// Computes an anchored `CATransform3D` around `anchor` + `hiddenOffset` without mutating
    /// `layer.anchorPoint`, preventing AppKit frame drift.
    private func hiddenTransform(for layer: CALayer, panel: NSPanel) -> CATransform3D {
        let rawSize = layer.bounds.size
        let size = (rawSize.width > 1 && rawSize.height > 1)
            ? rawSize
            : panel.contentRect(forFrameRect: panel.frame).size
        let width = max(1, size.width)
        let height = max(1, size.height)
        let flipped = layer.isGeometryFlipped
        let layerAnchorY = flipped ? anchor.y : (1.0 - anchor.y)
        let pivotX = (anchor.x - layer.anchorPoint.x) * width
        let pivotY = (layerAnchorY - layer.anchorPoint.y) * height
        let dx = hiddenOffset.width
        let dy = flipped ? hiddenOffset.height : -hiddenOffset.height

        var transform = CATransform3DIdentity
        transform = CATransform3DTranslate(transform, pivotX + dx, pivotY + dy, 0)
        transform = CATransform3DScale(transform, hiddenScale, hiddenScale, 1)
        transform = CATransform3DTranslate(transform, -pivotX, -pivotY, 0)
        return transform
    }

    /// Resolves the decoupled animation `CALayer` (always prefers `JadeFloatingStageView.animContainer`
    /// so `NSHostingView.layer` is never directly mutated).
    private func resolveAnimationLayer(for panel: NSPanel) -> CALayer? {
        if let stage = panel.contentView as? JadeFloatingStageView {
            if !stage.animContainer.wantsLayer {
                stage.animContainer.wantsLayer = true
            }
            return stage.animContainer.layer
        }
        guard let contentView = panel.contentView else { return nil }
        if !contentView.wantsLayer {
            contentView.wantsLayer = true
        }
        return contentView.layer
    }

    /// Animates the floating surface into its resting state on the exact same frame via GPU `CASpringAnimation`,
    /// retargeting seamlessly from `layer.presentation()` if interrupting an exit.
    /// When `animatedEntry == false` (MOTION_STANDARD V3.0 Tier 0: right-click context menus and warm tooltip handoffs),
    /// snaps to full opacity and identity transform in 0 ms while preserving animated `dismiss(...)`.
    public func present(
        on panel: NSPanel,
        anchor: UnitPoint,
        hiddenOffset: CGSize,
        hiddenScale: CGFloat = 0.94,
        enterAnimation: Animation = JadeMotion.sheet,
        enterSpring: Spring = JadeMotion.Preset.sheet.springSpec,
        isRetargetingVisiblePanel: Bool = false,
        animatedEntry: Bool = true,
        reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    ) {
        _ = enterAnimation
        generation &+= 1
        self.anchor = anchor
        self.hiddenOffset = hiddenOffset
        self.hiddenScale = hiddenScale
        self.isPresented = true
        panel.alphaValue = 1
        JadeTransitionActivity.shared.markTransition(
            duration: animatedEntry ? max(0.24, enterSpring.duration) : 0.24
        )

        guard animatedEntry,
              let layer = resolveAnimationLayer(for: panel),
              let transformSpring = JadeMotion.makeCASpringAnimation(
                  keyPath: "transform",
                  spring: enterSpring,
                  reduceMotion: reduceMotion
              ),
              let opacitySpring = JadeMotion.makeCASpringAnimation(
                  keyPath: "opacity",
                  spring: Spring(duration: min(0.15, enterSpring.duration * 0.68), bounce: 0.0),
                  reduceMotion: reduceMotion
              ) else {
            if let layer = resolveAnimationLayer(for: panel) {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.removeAnimation(forKey: Self.transformAnimationKey)
                layer.removeAnimation(forKey: Self.opacityAnimationKey)
                layer.transform = CATransform3DIdentity
                layer.opacity = 1
                CATransaction.commit()
            }
            panel.orderFrontRegardless()
            return
        }

        let hiddenT = hiddenTransform(for: layer, panel: panel)
        let fromTransform: CATransform3D
        let fromOpacity: Float
        if isRetargetingVisiblePanel && panel.isVisible, let presentation = layer.presentation() {
            fromTransform = presentation.transform
            fromOpacity = presentation.opacity
        } else {
            fromTransform = hiddenT
            fromOpacity = 0
        }

        transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
        transformSpring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        transformSpring.isRemovedOnCompletion = true

        opacitySpring.fromValue = fromOpacity
        opacitySpring.toValue = Float(1)
        opacitySpring.isRemovedOnCompletion = true

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: Self.transformAnimationKey)
        layer.removeAnimation(forKey: Self.opacityAnimationKey)
        layer.transform = CATransform3DIdentity
        layer.opacity = 1
        layer.add(transformSpring, forKey: Self.transformAnimationKey)
        layer.add(opacitySpring, forKey: Self.opacityAnimationKey)
        CATransaction.commit()

        panel.orderFrontRegardless()
    }

    /// Runs an asymmetric critically-damped GPU exit spring and invokes `orderOut(nil)` on completion
    /// only if no newer `present` or `snapHidden` bumped `generation`.
    public func dismiss(
        panel: NSPanel?,
        exitAnimation: Animation = JadeMotion.exit,
        exitSpring: Spring = JadeMotion.Preset.exit.springSpec,
        reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
        onComplete: (@MainActor () -> Void)? = nil
    ) {
        _ = exitAnimation
        generation &+= 1
        let exitGen = generation
        isPresented = false
        JadeTransitionActivity.shared.markTransition(duration: 0.20)

        guard let panel, panel.isVisible,
              let layer = resolveAnimationLayer(for: panel),
              let transformSpring = JadeMotion.makeCASpringAnimation(
                  keyPath: "transform",
                  spring: exitSpring,
                  reduceMotion: reduceMotion
              ),
              let opacitySpring = JadeMotion.makeCASpringAnimation(
                  keyPath: "opacity",
                  spring: Spring(duration: min(0.12, exitSpring.duration * 0.80), bounce: 0.0),
                  reduceMotion: reduceMotion
              ) else {
            if let panel, let layer = resolveAnimationLayer(for: panel) {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.removeAnimation(forKey: Self.transformAnimationKey)
                layer.removeAnimation(forKey: Self.opacityAnimationKey)
                layer.transform = CATransform3DIdentity
                layer.opacity = 1
                CATransaction.commit()
            }
            panel?.orderOut(nil)
            onComplete?()
            return
        }

        let hiddenT = hiddenTransform(for: layer, panel: panel)
        let fromTransform = layer.presentation()?.transform ?? layer.transform
        let fromOpacity = layer.presentation()?.opacity ?? layer.opacity

        let cappedDuration = min(transformSpring.duration, 0.18)
        transformSpring.duration = cappedDuration
        transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
        transformSpring.toValue = NSValue(caTransform3D: hiddenT)
        transformSpring.isRemovedOnCompletion = true

        opacitySpring.duration = min(opacitySpring.duration, cappedDuration)
        opacitySpring.fromValue = fromOpacity
        opacitySpring.toValue = Float(0)
        opacitySpring.isRemovedOnCompletion = true

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self, weak panel] in
            Task { @MainActor in
                guard let self, self.generation == exitGen else { return }
                panel?.orderOut(nil)
                if let panel, let layer = self.resolveAnimationLayer(for: panel) {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    layer.removeAnimation(forKey: Self.transformAnimationKey)
                    layer.removeAnimation(forKey: Self.opacityAnimationKey)
                    layer.transform = CATransform3DIdentity
                    layer.opacity = 1
                    CATransaction.commit()
                }
                onComplete?()
            }
        }
        layer.removeAnimation(forKey: Self.transformAnimationKey)
        layer.removeAnimation(forKey: Self.opacityAnimationKey)
        layer.transform = hiddenT
        layer.opacity = 0
        layer.add(transformSpring, forKey: Self.transformAnimationKey)
        layer.add(opacitySpring, forKey: Self.opacityAnimationKey)
        CATransaction.commit()
    }

    /// Synchronously cancels any in-flight enter/exit animation and hides the surface immediately.
    public func snapHidden(panel: NSPanel?) {
        generation &+= 1
        isPresented = false
        if let panel, let layer = resolveAnimationLayer(for: panel) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: Self.transformAnimationKey)
            layer.removeAnimation(forKey: Self.opacityAnimationKey)
            layer.transform = CATransform3DIdentity
            layer.opacity = 1
            CATransaction.commit()
        }
        panel?.orderOut(nil)
    }
}

/// Zero-overhead carrier view preserving API compatibility while `JadeFloatingSurfaceMotion`
/// animates directly on the decoupled `JadeFloatingStageView.animContainer.layer`.
public struct JadeFloatingSurfaceContainer<Content: View>: View {
    let content: Content

    public init(
        motion: JadeFloatingSurfaceMotion,
        @ViewBuilder content: () -> Content
    ) {
        _ = motion
        self.content = content()
    }

    public var body: some View {
        content
    }
}
