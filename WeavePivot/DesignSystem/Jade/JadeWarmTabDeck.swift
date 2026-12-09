import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Zero-invalidation warm tab activity handle propagated via `@Environment(\.jadeWarmTabActivity)`.
///
/// Intentionally NOT `@Observable` so switching tabs in `JadeWarmTabDeck` NEVER invalidates SwiftUI
/// `body` trees of resting or incoming tabs (`0 ms` SwiftUI diff on warm switch). Views that hold
/// transient monitors, shortcut recorders, live preview locks, or passive refresh hooks subscribe via
/// `.onJadeWarmTabActiveChange { active in ... }` or inspect `warmTabActivity.isActive` inside callbacks.
@MainActor
public final class JadeWarmTabSlotActivity {
    public static let alwaysActive = JadeWarmTabSlotActivity(isActive: true)

    public private(set) var isActive: Bool
    private var listeners: [UUID: @MainActor (Bool) -> Void] = [:]

    public init(isActive: Bool) {
        self.isActive = isActive
    }

    public func subscribe(
        initial: Bool = false,
        _ handler: @escaping @MainActor (Bool) -> Void
    ) -> UUID {
        let token = UUID()
        listeners[token] = handler
        if initial {
            handler(isActive)
        }
        return token
    }

    public func unsubscribe(_ token: UUID) {
        listeners.removeValue(forKey: token)
    }

    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        guard !listeners.isEmpty else { return }
        let snapshot = Array(listeners.values)
        for handler in snapshot {
            handler(active)
        }
    }
}

public extension Optional where Wrapped == JadeWarmTabSlotActivity {
    /// Returns `true` when rendered outside a warm tab deck (`nil`) or when the enclosing slot is active.
    @MainActor
    var isActive: Bool {
        self?.isActive ?? true
    }
}

public extension EnvironmentValues {
    /// Constant reference to the enclosing `JadeWarmTabDeck` slot's activity controller.
    /// Defaults to `nil` outside a warm tab deck (`warmTabActivity.isActive` evaluates to `true`).
    @Entry var jadeWarmTabActivity: JadeWarmTabSlotActivity? = nil
}

private struct JadeWarmTabActiveChangeModifier: ViewModifier {
    @Environment(\.jadeWarmTabActivity) private var activity
    let initial: Bool
    let action: @MainActor (Bool) -> Void
    @State private var token: UUID?

    func body(content: Content) -> some View {
        content
            .onAppear {
                if let activity {
                    if token == nil {
                        token = activity.subscribe(initial: initial, action)
                    }
                } else if initial {
                    action(true)
                }
            }
            .onDisappear {
                if let token {
                    activity?.unsubscribe(token)
                    self.token = nil
                }
            }
    }
}

public extension View {
    /// Observes warm tab activation/deactivation without triggering SwiftUI `body` re-evaluation on tab switches.
    func onJadeWarmTabActiveChange(
        initial: Bool = false,
        _ action: @escaping @MainActor (Bool) -> Void
    ) -> some View {
        modifier(JadeWarmTabActiveChangeModifier(initial: initial, action: action))
    }
}

/// Plain `NSView` stage wrapping a single warm tab's `NSHostingView`.
/// Blocks clicks, key-equivalents, and AppKit key-view loop traversal whenever `isRestingHidden == true`,
/// without toggling `NSView.isHidden` (which on macOS 26 evicts `CABackingStore` and stalls the main thread).
@MainActor
final class JadeWarmTabSlotStageView: NSView {
    var isRestingHidden: Bool = false

    override var acceptsFirstResponder: Bool {
        !isRestingHidden
    }

    override var canBecomeKeyView: Bool {
        !isRestingHidden
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isRestingHidden else { return nil }
        return super.hitTest(point)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !isRestingHidden else { return false }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
public extension NSView {
    /// Returns `true` only when `self` and all of its ancestor views are unhidden, visibly opaque,
    /// and not parked inside a resting-hidden `JadeWarmTabDeck` slot.
    var jadeIsEffectivelyVisibleInHierarchy: Bool {
        guard !isHiddenOrHasHiddenAncestor, alphaValue > 0.05 else { return false }
        var cursor: NSView? = self
        while let current = cursor {
            if let stage = current as? JadeWarmTabSlotStageView, stage.isRestingHidden {
                return false
            }
            if let layer = current.layer, layer.opacity <= 0.05 {
                return false
            }
            cursor = current.superview
        }
        return true
    }
}

private struct JadeWarmTabSlotWrapper<PageContent: View>: View {
    let activity: JadeWarmTabSlotActivity
    let content: PageContent

    var body: some View {
        content
            .environment(\.jadeWarmTabActivity, activity)
    }
}

/// Pure-GPU CoreAnimation warm tab deck (`NSViewRepresentable`) shared by `ShellHubView` and `ShellSettingsView`.
///
/// Architectural guarantees (`MOTION_STANDARD.md` V2.0):
/// - Each visited tab lives inside its own isolated `NSHostingView` wrapped in a `JadeWarmTabSlotStageView`.
/// - Resting inactive tabs remain mounted with `isRestingHidden = true`, `layer.opacity = 0`, and `layer.zPosition = -1`
///   (avoiding macOS 26 `NSView.isHidden` `CABackingStore` eviction stalls) while isolating `hitTest`, `performKeyEquivalent`,
///   `accessibilityChildren`, live resize `layout()`, and `@Environment(\.jadeWarmTabIsActive)`.
/// - Warm tab switches never re-evaluate SwiftUI `body` when the target tab's `invalidationToken` is unchanged;
///   Direction-Aware Shared-Axis + Fade-Through runs 100% on WindowServer GPU via `CASpringAnimation` on `stageView.layer`
///   (never mutating `NSHostingView.layer`), with C¹ Spring Retargeting from `layer.presentation()` on rapid switching.
/// - Theme/backdrop/locale flips (`evictionSignature` change) immediately evict off-screen hidden tabs so only the visible
///   tab re-renders, and closing the host window automatically evicts inactive slots after a short grace period to reclaim
///   GPU `IOSurface` memory while idle.
public struct JadeWarmTabDeck<Key: Hashable, InvalidationToken: Equatable, PageContent: View>: NSViewRepresentable {
    public let activeKey: Key
    public let direction: Int
    public let evictionSignature: String
    public let invalidationToken: InvalidationToken
    public let rhythm: MotionRhythm
    public let disableMotion: Bool
    public let pageBuilder: (Key) -> PageContent

    public init(
        activeKey: Key,
        direction: Int,
        evictionSignature: String,
        invalidationToken: InvalidationToken,
        rhythm: MotionRhythm,
        disableMotion: Bool,
        @ViewBuilder pageBuilder: @escaping (Key) -> PageContent
    ) {
        self.activeKey = activeKey
        self.direction = direction
        self.evictionSignature = evictionSignature
        self.invalidationToken = invalidationToken
        self.rhythm = rhythm
        self.disableMotion = disableMotion
        self.pageBuilder = pageBuilder
    }

    public func makeNSView(context: Context) -> JadeWarmTabDeckView<Key, InvalidationToken, PageContent> {
        let deck = JadeWarmTabDeckView<Key, InvalidationToken, PageContent>()
        deck.apply(
            activeKey: activeKey,
            direction: direction,
            evictionSignature: evictionSignature,
            invalidationToken: invalidationToken,
            rhythm: rhythm,
            disableMotion: disableMotion,
            pageBuilder: pageBuilder
        )
        return deck
    }

    public func updateNSView(
        _ nsView: JadeWarmTabDeckView<Key, InvalidationToken, PageContent>,
        context: Context
    ) {
        nsView.apply(
            activeKey: activeKey,
            direction: direction,
            evictionSignature: evictionSignature,
            invalidationToken: invalidationToken,
            rhythm: rhythm,
            disableMotion: disableMotion,
            pageBuilder: pageBuilder
        )
    }

    public static func dismantleNSView(
        _ nsView: JadeWarmTabDeckView<Key, InvalidationToken, PageContent>,
        coordinator: ()
    ) {
        nsView.tearDownAllSlots()
    }
}

/// AppKit container backing `JadeWarmTabDeck`. Exposed `public` for deterministic unit tests.
@MainActor
public final class JadeWarmTabDeckView<Key: Hashable, InvalidationToken: Equatable, PageContent: View>: NSView {
    private static var transformAnimKey: String { "weave.tabdeck.transform" }
    private static var opacityAnimKey: String { "weave.tabdeck.opacity" }

    @MainActor
    private final class PageSlot {
        let key: Key
        let stageView: JadeWarmTabSlotStageView
        let activity: JadeWarmTabSlotActivity
        let hostingView: NSHostingView<JadeWarmTabSlotWrapper<PageContent>>
        var lastToken: InvalidationToken
        var isRestingHidden: Bool {
            didSet {
                stageView.isRestingHidden = isRestingHidden
            }
        }
        var generation: UInt64 = 0
        var hideTask: Task<Void, Never>?

        init(
            key: Key,
            stageView: JadeWarmTabSlotStageView,
            activity: JadeWarmTabSlotActivity,
            hostingView: NSHostingView<JadeWarmTabSlotWrapper<PageContent>>,
            token: InvalidationToken,
            isRestingHidden: Bool
        ) {
            self.key = key
            self.stageView = stageView
            self.activity = activity
            self.hostingView = hostingView
            self.lastToken = token
            self.isRestingHidden = isRestingHidden
            self.stageView.isRestingHidden = isRestingHidden
        }
    }

    private var slots: [Key: PageSlot] = [:]
    private var currentKey: Key?
    private var lastEvictionSignature: String?
    private var windowCloseObserver: NSObjectProtocol?
    private var idleEvictionTask: Task<Void, Never>?

    public override var isFlipped: Bool { true }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    isolated deinit {
        tearDownWindowObserver()
        tearDownAllSlots()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        tearDownWindowObserver()
        guard let hostWindow = window else { return }
        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: hostWindow,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleIdleMemoryEviction()
            }
        }
    }

    // MARK: - Event, Key-Equivalent & Accessibility Isolation

    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden,
              let key = currentKey,
              let activeStage = slots[key]?.stageView,
              !activeStage.isRestingHidden else {
            return nil
        }
        let localPoint = convert(point, from: superview)
        guard bounds.contains(localPoint) else { return nil }
        return activeStage.hitTest(localPoint)
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !isHidden,
              let key = currentKey,
              let activeStage = slots[key]?.stageView,
              !activeStage.isRestingHidden else {
            return false
        }
        return activeStage.performKeyEquivalent(with: event)
    }

    public override func accessibilityChildren() -> [Any]? {
        guard let key = currentKey, let activeStage = slots[key]?.stageView else {
            return []
        }
        return [activeStage]
    }

    // MARK: - Inspection Surface (Deterministic Unit Tests)

    public var cachedSlotCount: Int {
        slots.count
    }

    public var visibleSlotCount: Int {
        slots.values.filter { !$0.isRestingHidden }.count
    }

    public func isSlotCached(for key: Key) -> Bool {
        slots[key] != nil
    }

    public func isSlotHidden(for key: Key) -> Bool? {
        slots[key]?.isRestingHidden
    }

    public func isSlotActive(for key: Key) -> Bool? {
        slots[key]?.activity.isActive
    }

    public override func layout() {
        super.layout()
        let deckBounds = bounds
        // Only resize active/transitioning slots so live window resizing never triggers N× hidden SwiftUI layouts.
        for slot in slots.values where !slot.isRestingHidden {
            if slot.stageView.frame != deckBounds {
                slot.stageView.frame = deckBounds
            }
            if slot.hostingView.frame != slot.stageView.bounds {
                slot.hostingView.frame = slot.stageView.bounds
            }
        }
    }

    public func apply(
        activeKey: Key,
        direction: Int,
        evictionSignature: String,
        invalidationToken: InvalidationToken,
        rhythm: MotionRhythm,
        disableMotion: Bool,
        pageBuilder: (Key) -> PageContent
    ) {
        idleEvictionTask?.cancel()
        idleEvictionTask = nil

        // 1. Theme/backdrop/locale flip eviction: immediately drop hidden off-screen tabs so only the visible tab re-renders.
        if let previousSig = lastEvictionSignature, previousSig != evictionSignature {
            evictInactiveSlots(keeping: activeKey)
        }
        lastEvictionSignature = evictionSignature

        let previousKey = currentKey
        let isInitialMount = (previousKey == nil)
        let isTabSwitch = (previousKey != nil && previousKey != activeKey)
        currentKey = activeKey

        // 2. Fetch or lazily construct the active page's isolated NSHostingView + plain CALayer stage.
        let targetSlot: PageSlot
        if let existing = slots[activeKey] {
            targetSlot = existing
            if existing.lastToken != invalidationToken {
                existing.lastToken = invalidationToken
                existing.hostingView.rootView = JadeWarmTabSlotWrapper(
                    activity: existing.activity,
                    content: pageBuilder(activeKey)
                )
            }
            existing.activity.setActive(true)
        } else {
            let stageView = JadeWarmTabSlotStageView(frame: bounds)
            stageView.wantsLayer = true
            stageView.layer?.masksToBounds = false
            stageView.layer?.opacity = isInitialMount ? 1.0 : 0.0
            stageView.layer?.zPosition = isInitialMount ? 2.0 : -1.0
            stageView.autoresizingMask = [.width, .height]

            let activity = JadeWarmTabSlotActivity(isActive: true)
            let hostingView = NSHostingView(
                rootView: JadeWarmTabSlotWrapper(
                    activity: activity,
                    content: pageBuilder(activeKey)
                )
            )
            hostingView.sizingOptions = []
            hostingView.frame = stageView.bounds
            hostingView.autoresizingMask = [.width, .height]
            stageView.addSubview(hostingView)
            addSubview(stageView)

            let created = PageSlot(
                key: activeKey,
                stageView: stageView,
                activity: activity,
                hostingView: hostingView,
                token: invalidationToken,
                isRestingHidden: !isInitialMount
            )
            slots[activeKey] = created
            targetSlot = created
        }

        syncFrame(of: targetSlot)

        // 3. Initial mount: appear immediately settled without any launch stutter.
        if isInitialMount {
            settleImmediately(slot: targetSlot, hidden: false)
            return
        }

        // 4. Same tab re-evaluated (e.g. unrelated parent update): nothing to animate.
        guard isTabSwitch else { return }

        let motionDisabled = disableMotion || rhythm == .reduced
        let normalizedDir: CGFloat = direction >= 0 ? 1.0 : -1.0

        // 5. Outgoing tab: mark inactive immediately (cleaning up monitors/recorders/previews),
        // resign any first responder residing inside it, and run GPU exit animation.
        if let outgoingKey = previousKey, let outgoingSlot = slots[outgoingKey] {
            outgoingSlot.activity.setActive(false)
            if let responderView = window?.firstResponder as? NSView,
               responderView.isDescendant(of: outgoingSlot.stageView) {
                window?.makeFirstResponder(nil)
            }
            animateExit(
                slot: outgoingSlot,
                direction: normalizedDir,
                rhythm: rhythm,
                motionDisabled: motionDisabled
            )
        }

        // 6. Incoming tab enter animation on its plain stageView.layer (supports C¹ mid-exit retargeting).
        animateEnter(
            slot: targetSlot,
            direction: normalizedDir,
            rhythm: rhythm,
            motionDisabled: motionDisabled
        )
    }

    /// Immediately evicts all cached inactive slots (keeping only `currentKey`) to release GPU backing memory.
    public func evictInactiveSlots() {
        guard let activeKey = currentKey else { return }
        evictInactiveSlots(keeping: activeKey)
    }

    public func tearDownAllSlots() {
        idleEvictionTask?.cancel()
        idleEvictionTask = nil
        for slot in slots.values {
            slot.activity.setActive(false)
            slot.hideTask?.cancel()
            slot.hideTask = nil
            slot.stageView.layer?.removeAllAnimations()
            slot.stageView.removeFromSuperview()
        }
        slots.removeAll()
        currentKey = nil
    }

    // MARK: - Private Pure-GPU CoreAnimation & Memory Management Helpers

    private func tearDownWindowObserver() {
        idleEvictionTask?.cancel()
        idleEvictionTask = nil
        if let observer = windowCloseObserver {
            NotificationCenter.default.removeObserver(observer)
            windowCloseObserver = nil
        }
    }

    private func scheduleIdleMemoryEviction() {
        idleEvictionTask?.cancel()
        // Wait 3s after window close so immediate re-open keeps warm tabs, then evict inactive slots
        // to reclaim WindowServer IOSurface / CoreAnimation backing memory while the app sits idle.
        idleEvictionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3), tolerance: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            if self.window?.isVisible != true {
                self.evictInactiveSlots()
            }
        }
    }

    private func evictInactiveSlots(keeping activeKey: Key) {
        let keysToRemove = slots.keys.filter { $0 != activeKey }
        for key in keysToRemove {
            guard let slot = slots.removeValue(forKey: key) else { continue }
            slot.activity.setActive(false)
            slot.hideTask?.cancel()
            slot.hideTask = nil
            slot.stageView.layer?.removeAllAnimations()
            slot.stageView.removeFromSuperview()
        }
    }

    private func syncFrame(of slot: PageSlot) {
        let deckBounds = bounds
        if slot.stageView.frame != deckBounds {
            slot.stageView.frame = deckBounds
        }
        if slot.hostingView.frame != slot.stageView.bounds {
            slot.hostingView.frame = slot.stageView.bounds
        }
    }

    private func settleImmediately(slot: PageSlot, hidden: Bool) {
        slot.hideTask?.cancel()
        slot.hideTask = nil
        slot.generation &+= 1
        slot.isRestingHidden = hidden
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        slot.stageView.layer?.removeAnimation(forKey: Self.transformAnimKey)
        slot.stageView.layer?.removeAnimation(forKey: Self.opacityAnimKey)
        slot.stageView.layer?.transform = CATransform3DIdentity
        slot.stageView.layer?.opacity = hidden ? 0.0 : 1.0
        slot.stageView.layer?.zPosition = hidden ? -1.0 : 2.0
        CATransaction.commit()
    }

    private func animateEnter(
        slot: PageSlot,
        direction: CGFloat,
        rhythm: MotionRhythm,
        motionDisabled: Bool
    ) {
        slot.hideTask?.cancel()
        slot.hideTask = nil
        slot.generation &+= 1

        let wasHidden = slot.isRestingHidden
        slot.isRestingHidden = false

        guard !motionDisabled,
              let layer = slot.stageView.layer,
              let transformSpring = JadeMotion.makeCASpringAnimation(
                  keyPath: "transform",
                  spring: JadeMotion.pageEnterSpring,
                  reduceMotion: false,
                  rhythm: rhythm
              ) else {
            settleImmediately(slot: slot, hidden: false)
            return
        }

        let layerBounds = layer.bounds.width > 0 ? layer.bounds : bounds
        let fromTransform: CATransform3D
        let fromOpacity: Float
        let delay: CFTimeInterval

        if wasHidden {
            fromTransform = Self.sharedAxisTransform(
                offsetY: direction * JadeSharedAxisSpec.incomingOffset,
                scale: JadeSharedAxisSpec.incomingScale,
                bounds: layerBounds,
                anchorPoint: layer.anchorPoint
            )
            fromOpacity = 0.0
            delay = JadeSharedAxisSpec.enterDelay * rhythm.durationScale
        } else {
            // C¹ Spring Retargeting: pick up seamlessly from live GPU presentation pose mid-exit.
            fromTransform = layer.presentation()?.transform ?? layer.transform
            fromOpacity = layer.presentation()?.opacity ?? layer.opacity
            delay = 0.0
        }

        let startTime = delay > 0 ? (CACurrentMediaTime() + delay) : 0.0
        let opacityDuration = max(0.08, JadeMotion.pageEnterSpring.duration * 0.62 * rhythm.durationScale)

        // Pure-GPU zPosition + transform + opacity: zero NSView subview mutation & zero isHidden backing-store eviction.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.zPosition = 2.0
        layer.removeAnimation(forKey: Self.transformAnimKey)
        layer.removeAnimation(forKey: Self.opacityAnimKey)

        transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
        transformSpring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        transformSpring.isRemovedOnCompletion = true
        if startTime > 0 {
            transformSpring.beginTime = startTime
            transformSpring.fillMode = .backwards
        }
        layer.transform = CATransform3DIdentity
        layer.add(transformSpring, forKey: Self.transformAnimKey)

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = fromOpacity
        opacityAnim.toValue = Float(1.0)
        opacityAnim.duration = opacityDuration
        opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        opacityAnim.isRemovedOnCompletion = true
        if startTime > 0 {
            opacityAnim.beginTime = startTime
            opacityAnim.fillMode = .backwards
        }
        layer.opacity = 1.0
        layer.add(opacityAnim, forKey: Self.opacityAnimKey)
        CATransaction.commit()
    }

    private func animateExit(
        slot: PageSlot,
        direction: CGFloat,
        rhythm: MotionRhythm,
        motionDisabled: Bool
    ) {
        slot.hideTask?.cancel()
        slot.hideTask = nil
        slot.generation &+= 1
        let exitGen = slot.generation
        let exitingKey = slot.key

        guard !motionDisabled,
              !slot.isRestingHidden,
              let layer = slot.stageView.layer,
              let transformSpring = JadeMotion.makeCASpringAnimation(
                  keyPath: "transform",
                  spring: JadeMotion.pageExitSpring,
                  reduceMotion: false,
                  rhythm: rhythm
              ) else {
            settleImmediately(slot: slot, hidden: true)
            return
        }

        let layerBounds = layer.bounds.width > 0 ? layer.bounds : bounds
        let fromTransform = layer.presentation()?.transform ?? layer.transform
        let fromOpacity = layer.presentation()?.opacity ?? layer.opacity
        let toTransform = Self.sharedAxisTransform(
            offsetY: -direction * JadeSharedAxisSpec.outgoingOffset,
            scale: 1.0,
            bounds: layerBounds,
            anchorPoint: layer.anchorPoint
        )

        let logicalDuration = JadeMotion.pageExitSpring.duration * rhythm.durationScale
        let opacityDuration = max(0.07, logicalDuration * 0.82)
        let settleMs = max(70, Int((logicalDuration * 1000.0).rounded()) + 16)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.zPosition = 1.0
        layer.removeAnimation(forKey: Self.transformAnimKey)
        layer.removeAnimation(forKey: Self.opacityAnimKey)

        transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
        transformSpring.toValue = NSValue(caTransform3D: toTransform)
        transformSpring.fillMode = .both
        transformSpring.isRemovedOnCompletion = false
        layer.transform = toTransform
        layer.add(transformSpring, forKey: Self.transformAnimKey)

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = fromOpacity
        opacityAnim.toValue = Float(0.0)
        opacityAnim.duration = opacityDuration
        opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        opacityAnim.fillMode = .both
        opacityAnim.isRemovedOnCompletion = false
        layer.opacity = 0.0
        layer.add(opacityAnim, forKey: Self.opacityAnimKey)
        CATransaction.commit()

        slot.hideTask = Task { @MainActor [weak self, weak slot] in
            try? await Task.sleep(for: .milliseconds(settleMs))
            guard !Task.isCancelled,
                  let self,
                  let slot,
                  slot.generation == exitGen,
                  self.currentKey != exitingKey else { return }
            self.settleImmediately(slot: slot, hidden: true)
        }
    }

    private static func sharedAxisTransform(
        offsetY: CGFloat,
        scale: CGFloat,
        bounds: CGRect,
        anchorPoint: CGPoint
    ) -> CATransform3D {
        let pivotX = bounds.width * (0.5 - anchorPoint.x)
        let pivotY = bounds.height * (0.5 - anchorPoint.y)
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, pivotX, pivotY + offsetY, 0)
        t = CATransform3DScale(t, scale, scale, 1.0)
        t = CATransform3DTranslate(t, -pivotX, -pivotY, 0)
        return t
    }
}
