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

    public func setActive(_ active: Bool) {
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

@MainActor
private final class JadeWarmTabActionBox {
    var action: @MainActor (Bool) -> Void

    init(_ action: @escaping @MainActor (Bool) -> Void) {
        self.action = action
    }
}

private struct JadeWarmTabActiveChangeModifier: ViewModifier {
    @Environment(\.jadeWarmTabActivity) private var activity
    let initial: Bool
    let action: @MainActor (Bool) -> Void
    @State private var token: UUID?
    @State private var actionBox: JadeWarmTabActionBox

    init(initial: Bool, action: @escaping @MainActor (Bool) -> Void) {
        self.initial = initial
        self.action = action
        _actionBox = State(initialValue: JadeWarmTabActionBox(action))
    }

    func body(content: Content) -> some View {
        // Keep the indirection box pointing at the latest SwiftUI-evaluated closure so warm reactivation
        // always observes fresh models and @Environment values without triggering body invalidation.
        actionBox.action = action
        return content
            .onAppear {
                let box = actionBox
                box.action = action
                if let activity {
                    if token == nil {
                        token = activity.subscribe(initial: initial) { active in
                            box.action(active)
                        }
                    }
                } else if initial {
                    box.action(true)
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
    /// Returns the nearest ancestor `JadeWarmTabSlotStageView` if this view resides inside a warm tab deck.
    internal var jadeEnclosingWarmTabStage: JadeWarmTabSlotStageView? {
        var cursor: NSView? = self
        while let current = cursor {
            if let stage = current as? JadeWarmTabSlotStageView {
                return stage
            }
            cursor = current.superview
        }
        return nil
    }

    /// Returns `true` only when `self` and all of its ancestor views are unhidden, visibly opaque,
    /// and not parked inside a resting-hidden `JadeWarmTabDeck` slot.
    var jadeIsEffectivelyVisibleInHierarchy: Bool {
        guard !isHiddenOrHasHiddenAncestor, alphaValue > 0.05 else { return false }
        var cursor: NSView? = self
        while let current = cursor {
            if let stage = current as? JadeWarmTabSlotStageView, stage.isRestingHidden {
                return false
            }
            if let layer = current.layer {
                if layer.opacity <= 0.05 {
                    return false
                }
                if let presentation = layer.presentation(), presentation.opacity <= 0.05 {
                    return false
                }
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

/// Transition choreography for `JadeWarmTabDeck`.
public enum JadeWarmTabTransitionStyle: Equatable, Sendable {
    /// Vertical sidebar tab shared-axis (legacy lateral/vertical translation style).
    case verticalSharedAxis
    /// In-place layered depth dissolve (default for ShellHub & Settings):
    /// zero whole-page translation — outgoing recedes softly in place (`1.0 -> outgoingScale`, fast fade)
    /// while incoming blooms in place (`incomingScale -> 1.0`, crisp fade), letting inner staged
    /// chrome/cards/inspector layers own spatial motion.
    case layeredDepthDissolve(
        incomingScale: CGFloat = 0.992,
        outgoingScale: CGFloat = 0.992,
        enterDelay: Double = 0.016,
        enterDuration: Double = 0.175,
        exitDuration: Double = 0.105
    )
    /// Horizontal directional parallax depth slide (for Weave Island compartments):
    /// incoming glides in along `+dir * incomingOffsetX` with `incomingScale -> 1.0`,
    /// while outgoing retreats along `-dir * outgoingOffsetX` with `1.0 -> outgoingScale` & crisp fast fade-out.
    case horizontalDepthParallax(
        incomingOffsetX: CGFloat = 36,
        outgoingOffsetX: CGFloat = 16,
        incomingScale: CGFloat = 0.975,
        outgoingScale: CGFloat = 0.965,
        enterDelay: Double = 0.012,
        enterDuration: Double = 0.27,
        enterBounce: Double = 0.12,
        exitDuration: Double = 0.135
    )
}

/// Pure-GPU CoreAnimation warm tab deck (`NSViewRepresentable`) shared by `ShellHubView`, `ShellSettingsView`,
/// and Weave Island compartments.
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
    public let transitionStyle: JadeWarmTabTransitionStyle
    public let interactiveScrubOffsetX: CGFloat
    public let releaseVelocityPtPerSec: CGFloat
    public let styleDurationScale: Double
    public let styleBounceScale: Double
    public let maxCachedSlots: Int
    public let prewarmKeys: [Key]
    public let pageBuilder: @MainActor (Key) -> PageContent
    public let alternateTwinSignature: String?
    public let alternateTwinToken: InvalidationToken?
    public let alternateTwinBuilder: @MainActor (Key) -> PageContent

    public init(
        activeKey: Key,
        direction: Int,
        evictionSignature: String,
        invalidationToken: InvalidationToken,
        rhythm: MotionRhythm,
        disableMotion: Bool,
        transitionStyle: JadeWarmTabTransitionStyle = .verticalSharedAxis,
        interactiveScrubOffsetX: CGFloat = 0,
        releaseVelocityPtPerSec: CGFloat = 0,
        styleDurationScale: Double = 1.0,
        styleBounceScale: Double = 1.0,
        maxCachedSlots: Int = 3,
        prewarmKeys: [Key] = [],
        alternateTwinSignature: String? = nil,
        alternateTwinToken: InvalidationToken? = nil,
        @ViewBuilder alternateTwinBuilder: @escaping @MainActor (Key) -> PageContent,
        @ViewBuilder pageBuilder: @escaping @MainActor (Key) -> PageContent
    ) {
        self.activeKey = activeKey
        self.direction = direction
        self.evictionSignature = evictionSignature
        self.invalidationToken = invalidationToken
        self.rhythm = rhythm
        self.disableMotion = disableMotion
        self.transitionStyle = transitionStyle
        self.interactiveScrubOffsetX = interactiveScrubOffsetX
        self.releaseVelocityPtPerSec = releaseVelocityPtPerSec
        self.styleDurationScale = styleDurationScale
        self.styleBounceScale = styleBounceScale
        self.maxCachedSlots = max(1, maxCachedSlots)
        self.prewarmKeys = prewarmKeys
        self.alternateTwinSignature = alternateTwinSignature
        self.alternateTwinToken = alternateTwinToken
        self.alternateTwinBuilder = alternateTwinBuilder
        self.pageBuilder = pageBuilder
    }

    public init(
        activeKey: Key,
        direction: Int,
        evictionSignature: String,
        invalidationToken: InvalidationToken,
        rhythm: MotionRhythm,
        disableMotion: Bool,
        transitionStyle: JadeWarmTabTransitionStyle = .verticalSharedAxis,
        interactiveScrubOffsetX: CGFloat = 0,
        releaseVelocityPtPerSec: CGFloat = 0,
        styleDurationScale: Double = 1.0,
        styleBounceScale: Double = 1.0,
        maxCachedSlots: Int = 3,
        prewarmKeys: [Key] = [],
        @ViewBuilder pageBuilder: @escaping @MainActor (Key) -> PageContent
    ) {
        self.activeKey = activeKey
        self.direction = direction
        self.evictionSignature = evictionSignature
        self.invalidationToken = invalidationToken
        self.rhythm = rhythm
        self.disableMotion = disableMotion
        self.transitionStyle = transitionStyle
        self.interactiveScrubOffsetX = interactiveScrubOffsetX
        self.releaseVelocityPtPerSec = releaseVelocityPtPerSec
        self.styleDurationScale = styleDurationScale
        self.styleBounceScale = styleBounceScale
        self.maxCachedSlots = max(1, maxCachedSlots)
        self.prewarmKeys = prewarmKeys
        self.alternateTwinSignature = nil
        self.alternateTwinToken = nil
        self.alternateTwinBuilder = pageBuilder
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
            transitionStyle: transitionStyle,
            interactiveScrubOffsetX: interactiveScrubOffsetX,
            releaseVelocityPtPerSec: releaseVelocityPtPerSec,
            styleDurationScale: styleDurationScale,
            styleBounceScale: styleBounceScale,
            maxCachedSlots: maxCachedSlots,
            prewarmKeys: prewarmKeys,
            alternateTwinSignature: alternateTwinSignature,
            alternateTwinToken: alternateTwinToken,
            alternateTwinBuilder: alternateTwinBuilder,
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
            transitionStyle: transitionStyle,
            interactiveScrubOffsetX: interactiveScrubOffsetX,
            releaseVelocityPtPerSec: releaseVelocityPtPerSec,
            styleDurationScale: styleDurationScale,
            styleBounceScale: styleBounceScale,
            maxCachedSlots: maxCachedSlots,
            prewarmKeys: prewarmKeys,
            alternateTwinSignature: alternateTwinSignature,
            alternateTwinToken: alternateTwinToken,
            alternateTwinBuilder: alternateTwinBuilder,
            pageBuilder: pageBuilder
        )
    }

    public func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: JadeWarmTabDeckView<Key, InvalidationToken, PageContent>,
        context: Context
    ) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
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
    /// Off-window origin for resting-hidden and prewarmed slots. Shifting ONLY `frame.origin`
    /// while preserving `frame.size` and `isHidden = false` keeps `CABackingStore` hot with zero
    /// SwiftUI relayout while removing inactive tabs from AppKit cursor-rect / `.pointerStyle` hit-testing.
    private static var parkedHiddenOrigin: CGPoint { CGPoint(x: 100_000, y: 0) }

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
        var lastAccessOrder: UInt64 = 0
        var needsVisibleBuild: Bool = false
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
    private var lastScrubOffsetX: CGFloat = 0
    private var accessCounter: UInt64 = 0
    private var maxCachedSlots: Int = 3
    private var windowCloseObserver: NSObjectProtocol?
    private var windowOcclusionObserver: NSObjectProtocol?
    private var idleEvictionTask: Task<Void, Never>?
    private var prewarmTask: Task<Void, Never>?
    private var deferredTokenRefreshGeneration: UInt64 = 0
    private var pendingHiddenWindowRefresh: (@MainActor () -> Void)?
    private var hiddenWindowRefreshTask: Task<Void, Never>?
    private var alternateSignatureSlot: (signature: String, slot: PageSlot)?
    private var alternateSlotEvictionTask: Task<Void, Never>?
    private var alternateTwinPrewarmTask: Task<Void, Never>?
    private var deferredCursorRectRefreshTask: Task<Void, Never>?

    /// Assigns `hostingView.rootView` inside an explicitly non-animated SwiftUI `Transaction` and
    /// disabled `CATransaction` so outer `NSHostingView.layout()` `NSAnimationContext` groups never
    /// leak into the child `NSHostingView` and trigger 120 Hz `AnimatableFrameAttribute` layout storms.
    private static func assignRootViewWithoutAnimation<V: View>(
        _ hostingView: NSHostingView<V>,
        _ rootView: V
    ) {
        var tx = Transaction()
        tx.disablesAnimations = true
        tx.animation = nil
        withTransaction(tx) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hostingView.rootView = rootView
            CATransaction.commit()
        }
    }

    public override var isFlipped: Bool { true }

    private static func resolvedNSAppearance(from evictionSignature: String) -> NSAppearance? {
        if evictionSignature.hasPrefix("d|") {
            return NSAppearance(named: .darkAqua)
        } else if evictionSignature.hasPrefix("l|") {
            return NSAppearance(named: .aqua)
        }
        return nil
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        autoresizesSubviews = false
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
        windowOcclusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: hostWindow,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.window?.isVisible == true else { return }
                self.flushPendingHiddenWindowRefreshIfNeeded()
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

    public func slotStageFrame(for key: Key) -> CGRect? {
        slots[key]?.stageView.frame
    }

    public func slotLayerTransform(for key: Key) -> CATransform3D? {
        slots[key]?.stageView.layer?.transform
    }

    public func slotHasActiveTransformAnimation(for key: Key) -> Bool {
        slots[key]?.stageView.layer?.animation(forKey: Self.transformAnimKey) != nil
    }

    public override func layout() {
        super.layout()
        if window?.isVisible == true {
            flushPendingHiddenWindowRefreshIfNeeded()
        }
        let deckBounds = bounds
        // Only resize the currently active slot so live window resizing or Island height breathing
        // never triggers N× hidden SwiftUI layouts or squashes an exiting slot mid-fade.
        if let activeKey = currentKey, let activeSlot = slots[activeKey], !activeSlot.isRestingHidden {
            if activeSlot.stageView.frame != deckBounds {
                activeSlot.stageView.frame = deckBounds
            }
            if activeSlot.hostingView.frame != activeSlot.stageView.bounds {
                activeSlot.hostingView.frame = activeSlot.stageView.bounds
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
        transitionStyle: JadeWarmTabTransitionStyle = .verticalSharedAxis,
        interactiveScrubOffsetX: CGFloat = 0,
        releaseVelocityPtPerSec: CGFloat = 0,
        styleDurationScale: Double = 1.0,
        styleBounceScale: Double = 1.0,
        maxCachedSlots: Int = 3,
        prewarmKeys: [Key] = [],
        alternateTwinSignature: String? = nil,
        alternateTwinToken: InvalidationToken? = nil,
        alternateTwinBuilder: (@MainActor (Key) -> PageContent)? = nil,
        pageBuilder: @escaping @MainActor (Key) -> PageContent
    ) {
        idleEvictionTask?.cancel()
        idleEvictionTask = nil
        prewarmTask?.cancel()
        prewarmTask = nil
        alternateTwinPrewarmTask?.cancel()
        alternateTwinPrewarmTask = nil
        self.maxCachedSlots = max(1, maxCachedSlots)

        // 1. Theme/backdrop/locale flip eviction: immediately drop hidden off-screen tabs so only the visible tab re-renders.
        let previousSignature = lastEvictionSignature
        let evictionSignatureChanged: Bool
        if let previousSig = previousSignature, previousSig != evictionSignature {
            evictionSignatureChanged = true
            evictInactiveSlots(keeping: activeKey)
            if let alt = alternateSignatureSlot, alt.slot.key != activeKey {
                tearDownAlternateSignatureSlot()
            }
        } else {
            evictionSignatureChanged = false
        }
        lastEvictionSignature = evictionSignature

        let previousKey = currentKey
        let isInitialMount = (previousKey == nil)
        let isTabSwitch = (previousKey != nil && previousKey != activeKey)
        currentKey = activeKey
        let motionDisabled = disableMotion || rhythm == .reduced
        if isTabSwitch {
            tearDownAlternateSignatureSlot()
        }
        if window?.isVisible == true {
            flushPendingHiddenWindowRefreshIfNeeded()
        }

        // 2. Fetch or lazily construct the active page's isolated NSHostingView + plain CALayer stage.
        let targetSlot: PageSlot
        if let existing = slots[activeKey] {
            if evictionSignatureChanged,
               !motionDisabled,
               !isTabSwitch,
               let hostWindow = window,
               hostWindow.isVisible,
               let prevSig = previousSignature,
               !existing.needsVisibleBuild,
               existing.lastToken != invalidationToken {
                deferredTokenRefreshGeneration &+= 1
                if let alt = alternateSignatureSlot,
                   alt.slot.key == activeKey,
                   alt.signature == evictionSignature {
                    // O(1) warm alternate-theme swap (`0.15 ms`): keep both slots mounted (so their
                    // `CABackingStore` IOSurfaces stay hot at `parkedHiddenOrigin` with zero
                    // `removeFromSuperview()` teardown/re-rasterization), while `ShellHubView` keeps
                    // parent `EnvironmentValues` above `JadeWarmTabDeck` invariant across theme flips!
                    if let responderView = hostWindow.firstResponder as? NSView,
                       responderView.isDescendant(of: existing.stageView) {
                        hostWindow.makeFirstResponder(nil)
                    }
                    existing.activity.setActive(false)
                    settleImmediately(slot: existing, hidden: true)
                    alternateSignatureSlot = (signature: prevSig, slot: existing)

                    let restored = alt.slot
                    if restored.lastToken != invalidationToken {
                        restored.lastToken = invalidationToken
                        Self.assignRootViewWithoutAnimation(
                            restored.hostingView,
                            JadeWarmTabSlotWrapper(
                                activity: restored.activity,
                                content: pageBuilder(activeKey)
                            )
                        )
                    }
                    slots[activeKey] = restored
                    syncFrame(of: restored)
                    settleImmediately(slot: restored, hidden: false)
                    restored.activity.setActive(true)
                    scheduleAlternateSignatureSlotIdleEviction()
                    targetSlot = restored
                } else {
                    // First visit to opposite theme on `activeKey`: park current slot at `parkedHiddenOrigin`
                    // as the warm alternate twin on Turn 1 while Frame 0 commits the GPU corona wavefront in < 5 ms.
                    let expectedGen = deferredTokenRefreshGeneration
                    let targetKey = activeKey
                    let targetSig = evictionSignature
                    let targetToken = invalidationToken
                    DispatchQueue.main.async { [weak self, weak existing] in
                        guard let self,
                              let existing,
                              self.deferredTokenRefreshGeneration == expectedGen,
                              self.currentKey == targetKey,
                              self.slots[targetKey] === existing,
                              self.lastEvictionSignature == targetSig else {
                            return
                        }
                        self.tearDownAlternateSignatureSlot()
                        if let responderView = self.window?.firstResponder as? NSView,
                           responderView.isDescendant(of: existing.stageView) {
                            self.window?.makeFirstResponder(nil)
                        }
                        existing.activity.setActive(false)
                        self.settleImmediately(slot: existing, hidden: true)
                        self.alternateSignatureSlot = (signature: prevSig, slot: existing)

                        let stageView = JadeWarmTabSlotStageView(frame: self.bounds)
                        stageView.wantsLayer = true
                        stageView.autoresizingMask = []
                        stageView.appearance = Self.resolvedNSAppearance(from: targetSig)

                        let activity = JadeWarmTabSlotActivity(isActive: true)
                        var tx = Transaction()
                        tx.disablesAnimations = true
                        tx.animation = nil
                        let hostingView: JadeFirstMouseHostingView<JadeWarmTabSlotWrapper<PageContent>> = withTransaction(tx) {
                            JadeFirstMouseHostingView(
                                rootView: JadeWarmTabSlotWrapper(
                                    activity: activity,
                                    content: pageBuilder(targetKey)
                                )
                            )
                        }
                        hostingView.sizingOptions = []
                        hostingView.frame = stageView.bounds
                        hostingView.autoresizingMask = [.width, .height]
                        stageView.addSubview(hostingView)
                        self.addSubview(stageView)
                        stageView.layer?.masksToBounds = false

                        let created = PageSlot(
                            key: targetKey,
                            stageView: stageView,
                            activity: activity,
                            hostingView: hostingView,
                            token: targetToken,
                            isRestingHidden: false
                        )
                        self.slots[targetKey] = created
                        self.syncFrame(of: created)
                        self.settleImmediately(slot: created, hidden: false)
                        self.scheduleAlternateSignatureSlotIdleEviction()
                    }
                    targetSlot = existing
                }
            } else {
                targetSlot = existing
                if existing.lastToken != invalidationToken {
                    if existing.needsVisibleBuild {
                        existing.lastToken = invalidationToken
                    } else if evictionSignatureChanged,
                              !motionDisabled,
                              let hostWindow = window,
                              !hostWindow.isVisible {
                        // Hidden prewarmed window (e.g., off-screen `windows.settings` while Hub is active):
                        // defer rebuilding until the visible window's wavefront finishes (with immediate
                        // synchronous flush if this window becomes visible earlier).
                        deferredTokenRefreshGeneration &+= 1
                        let targetKey = activeKey
                        let targetToken = invalidationToken
                        let targetAppearance = Self.resolvedNSAppearance(from: evictionSignature)
                        pendingHiddenWindowRefresh = { [weak self, weak existing] in
                            guard let self,
                                  let existing,
                                  self.slots[targetKey] === existing,
                                  !existing.needsVisibleBuild,
                                  existing.lastToken != targetToken else {
                                return
                            }
                            if existing.stageView.appearance?.name != targetAppearance?.name {
                                existing.stageView.appearance = targetAppearance
                            }
                            existing.lastToken = targetToken
                            Self.assignRootViewWithoutAnimation(
                                existing.hostingView,
                                JadeWarmTabSlotWrapper(
                                    activity: existing.activity,
                                    content: pageBuilder(targetKey)
                                )
                            )
                        }
                        scheduleHiddenWindowRefreshAfterTransition()
                    } else {
                        deferredTokenRefreshGeneration &+= 1
                        hiddenWindowRefreshTask?.cancel()
                        hiddenWindowRefreshTask = nil
                        pendingHiddenWindowRefresh = nil
                        let targetAppearance = Self.resolvedNSAppearance(from: evictionSignature)
                        if existing.stageView.appearance?.name != targetAppearance?.name {
                            existing.stageView.appearance = targetAppearance
                        }
                        existing.lastToken = invalidationToken
                        Self.assignRootViewWithoutAnimation(
                            existing.hostingView,
                            JadeWarmTabSlotWrapper(
                                activity: existing.activity,
                                content: pageBuilder(activeKey)
                            )
                        )
                    }
                } else {
                    deferredTokenRefreshGeneration &+= 1
                }
                if !existing.needsVisibleBuild {
                    existing.activity.setActive(true)
                }
            }
        } else {
            deferredTokenRefreshGeneration &+= 1
            let stageView = JadeWarmTabSlotStageView(frame: bounds)
            stageView.wantsLayer = true
            stageView.autoresizingMask = []
            stageView.appearance = Self.resolvedNSAppearance(from: evictionSignature)

            let activity = JadeWarmTabSlotActivity(isActive: true)
            let hostingView = JadeFirstMouseHostingView(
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
            stageView.layer?.masksToBounds = false
            stageView.layer?.opacity = isInitialMount ? 1.0 : 0.0
            stageView.layer?.zPosition = isInitialMount ? 2.0 : -1.0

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

        accessCounter &+= 1
        targetSlot.lastAccessOrder = accessCounter
        syncFrame(of: targetSlot)

        func buildPrewarmedSlotIfNeeded() {
            guard targetSlot.needsVisibleBuild else { return }
            Self.assignRootViewWithoutAnimation(
                targetSlot.hostingView,
                JadeWarmTabSlotWrapper(
                    activity: targetSlot.activity,
                    content: pageBuilder(activeKey)
                )
            )
            targetSlot.needsVisibleBuild = false
            targetSlot.activity.setActive(true)
        }

        // 3. Initial mount: appear immediately settled without any launch stutter.
        if isInitialMount {
            lastScrubOffsetX = 0
            settleImmediately(slot: targetSlot, hidden: false)
            buildPrewarmedSlotIfNeeded()
            scheduleIdlePrewarmIfNeeded(
                keys: prewarmKeys,
                invalidationToken: invalidationToken,
                pageBuilder: pageBuilder
            )
            scheduleIdleAlternateTwinPrewarmIfNeeded(
                activeKey: activeKey,
                twinSignature: alternateTwinSignature,
                twinToken: alternateTwinToken,
                twinBuilder: alternateTwinBuilder
            )
            return
        }

        // 4. Same tab re-evaluated: self-heal if a prior layout skip left the active slot parked/hidden,
        //    then apply interactive GPU horizontal scrub if active.
        guard isTabSwitch else {
            if targetSlot.isRestingHidden || targetSlot.stageView.frame.origin != .zero {
                settleImmediately(slot: targetSlot, hidden: false)
                for (key, slot) in slots where key != activeKey && slot.hideTask == nil && !slot.isRestingHidden {
                    settleImmediately(slot: slot, hidden: true)
                }
            }
            buildPrewarmedSlotIfNeeded()
            applyInteractiveScrub(
                to: targetSlot,
                offsetX: interactiveScrubOffsetX,
                rhythm: rhythm,
                motionDisabled: motionDisabled,
                styleDurationScale: styleDurationScale,
                styleBounceScale: styleBounceScale
            )
            if abs(interactiveScrubOffsetX) < 0.5 {
                scheduleIdlePrewarmIfNeeded(
                    keys: prewarmKeys,
                    invalidationToken: invalidationToken,
                    pageBuilder: pageBuilder
                )
                scheduleIdleAlternateTwinPrewarmIfNeeded(
                    activeKey: activeKey,
                    twinSignature: alternateTwinSignature,
                    twinToken: alternateTwinToken,
                    twinBuilder: alternateTwinBuilder
                )
            }
            return
        }

        lastScrubOffsetX = 0
        JadeTooltipPresenter.shared.hideImmediate()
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
                motionDisabled: motionDisabled,
                transitionStyle: transitionStyle,
                styleDurationScale: styleDurationScale
            )
        }
        // Defensively park any other non-active, non-outgoing slot that might still be unhidden
        // (e.g. after rapid A -> B -> C retargeting or a skipped layout pass).
        for (key, slot) in slots where key != activeKey && key != previousKey && !slot.isRestingHidden {
            slot.activity.setActive(false)
            settleImmediately(slot: slot, hidden: true)
        }

        // 6. Incoming tab enter animation on its plain stageView.layer (supports C¹ mid-exit retargeting & flick momentum).
        animateEnter(
            slot: targetSlot,
            direction: normalizedDir,
            rhythm: rhythm,
            motionDisabled: motionDisabled,
            transitionStyle: transitionStyle,
            releaseVelocityPtPerSec: releaseVelocityPtPerSec,
            styleDurationScale: styleDurationScale,
            styleBounceScale: styleBounceScale
        )
        // A prewarmed host can be composed off-window without evaluating lazy SwiftUI content.
        // Rebuild once after activation so the visible page performs its initial rendering.
        buildPrewarmedSlotIfNeeded()

        // 7. Refresh active-always panel cursor immediately, while deferring full-tree AppKit
        // `invalidateCursorRects(for:)` until the pageEnter spring settles off Frame 0.
        JadeActiveCursorCoordinator.shared.refreshForCurrentPointer()
        scheduleSettledCursorRectInvalidation(motionDisabled: motionDisabled)

        // 8. Bound live cached slot count via LRU eviction of already-settled hidden tabs.
        evictExcessRestingSlots()

        // 9. Staggered idle pre-warming for uncached sibling tabs (cancelled immediately on interaction/eviction).
        scheduleIdlePrewarmIfNeeded(
            keys: prewarmKeys,
            invalidationToken: invalidationToken,
            pageBuilder: pageBuilder
        )
        scheduleIdleAlternateTwinPrewarmIfNeeded(
            activeKey: activeKey,
            twinSignature: alternateTwinSignature,
            twinToken: alternateTwinToken,
            twinBuilder: alternateTwinBuilder
        )
    }

    /// Synchronously pre-warms a single off-screen slot when `key` is not yet cached and cache capacity allows.
    /// Useful for deterministic unit tests and staggered idle pre-warming.
    public func prewarmSlotIfNeeded(
        key: Key,
        invalidationToken: InvalidationToken,
        pageBuilder: @MainActor (Key) -> PageContent
    ) {
        guard slots[key] == nil, slots.count < maxCachedSlots else { return }
        let slotBounds = bounds.width > 1 && bounds.height > 1
            ? bounds
            : (currentKey.flatMap { slots[$0]?.stageView.frame } ?? bounds)
        let parkedFrame = CGRect(origin: Self.parkedHiddenOrigin, size: slotBounds.size)
        let stageView = JadeWarmTabSlotStageView(frame: parkedFrame)
        stageView.wantsLayer = true
        stageView.autoresizingMask = []

        let activity = JadeWarmTabSlotActivity(isActive: false)
        let hostingView = JadeFirstMouseHostingView(
            rootView: JadeWarmTabSlotWrapper(
                activity: activity,
                content: pageBuilder(key)
            )
        )
        hostingView.sizingOptions = []
        hostingView.frame = stageView.bounds
        hostingView.autoresizingMask = [.width, .height]
        stageView.addSubview(hostingView)
        if let firstSubview = subviews.first {
            addSubview(stageView, positioned: .below, relativeTo: firstSubview)
        } else {
            addSubview(stageView)
        }
        stageView.layer?.masksToBounds = false
        stageView.layer?.opacity = 0.0
        stageView.layer?.zPosition = -1.0

        let slot = PageSlot(
            key: key,
            stageView: stageView,
            activity: activity,
            hostingView: hostingView,
            token: invalidationToken,
            isRestingHidden: true
        )
        slot.needsVisibleBuild = true
        slot.lastAccessOrder = 0
        slots[key] = slot
        if slotBounds.width > 1 && slotBounds.height > 1 {
            stageView.needsLayout = true
            hostingView.needsLayout = true
        }
    }

    /// Immediately evicts all cached inactive slots (keeping only `currentKey`) to release GPU backing memory.
    public func evictInactiveSlots() {
        prewarmTask?.cancel()
        prewarmTask = nil
        tearDownAlternateSignatureSlot()
        guard let activeKey = currentKey else { return }
        evictInactiveSlots(keeping: activeKey)
    }

    public func tearDownAllSlots() {
        deferredTokenRefreshGeneration &+= 1
        hiddenWindowRefreshTask?.cancel()
        hiddenWindowRefreshTask = nil
        pendingHiddenWindowRefresh = nil
        idleEvictionTask?.cancel()
        idleEvictionTask = nil
        prewarmTask?.cancel()
        prewarmTask = nil
        deferredCursorRectRefreshTask?.cancel()
        deferredCursorRectRefreshTask = nil
        tearDownAlternateSignatureSlot()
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

    private func scheduleSettledCursorRectInvalidation(motionDisabled: Bool) {
        deferredCursorRectRefreshTask?.cancel()
        if motionDisabled {
            deferredCursorRectRefreshTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled, let self, let hostWindow = self.window, hostWindow.isVisible else { return }
                hostWindow.invalidateCursorRects(for: self)
            }
            return
        }
        deferredCursorRectRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(230), tolerance: .milliseconds(30))
            guard !Task.isCancelled, let self, let hostWindow = self.window, hostWindow.isVisible else { return }
            hostWindow.invalidateCursorRects(for: self)
        }
    }

    private func flushPendingHiddenWindowRefreshIfNeeded() {
        hiddenWindowRefreshTask?.cancel()
        hiddenWindowRefreshTask = nil
        guard let pending = pendingHiddenWindowRefresh else { return }
        pendingHiddenWindowRefresh = nil
        pending()
    }

    private func scheduleHiddenWindowRefreshAfterTransition() {
        hiddenWindowRefreshTask?.cancel()
        hiddenWindowRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1000), tolerance: .milliseconds(100))
            while !Task.isCancelled &&
                (JadeTransitionActivity.shared.isTransitioning
                 || !JadeTransitionActivity.shared.hasBeenQuiet(for: 1.2)) {
                try? await Task.sleep(for: .milliseconds(150), tolerance: .milliseconds(30))
            }
            guard !Task.isCancelled, let self else { return }
            self.flushPendingHiddenWindowRefreshIfNeeded()
        }
    }

    private func scheduleAlternateSignatureSlotIdleEviction() {
        alternateSlotEvictionTask?.cancel()
        alternateSlotEvictionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(12), tolerance: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            while !Task.isCancelled && JadeTransitionActivity.shared.isTransitioning {
                try? await Task.sleep(for: .milliseconds(150), tolerance: .milliseconds(30))
            }
            guard !Task.isCancelled else { return }
            self.tearDownAlternateSignatureSlot()
        }
    }

    private func scheduleIdleAlternateTwinPrewarmIfNeeded(
        activeKey: Key,
        twinSignature: String?,
        twinToken: InvalidationToken?,
        twinBuilder: (@MainActor (Key) -> PageContent)?
    ) {
        alternateTwinPrewarmTask?.cancel()
        alternateTwinPrewarmTask = nil
        guard let twinSignature, let twinToken, let twinBuilder, window?.isVisible == true else { return }
        if let existingAlt = alternateSignatureSlot,
           existingAlt.slot.key == activeKey,
           existingAlt.signature == twinSignature,
           existingAlt.slot.lastToken == twinToken {
            return
        }
        let expectedCurrentSig = lastEvictionSignature
        alternateTwinPrewarmTask = Task { @MainActor [weak self] in
            // Wait for genuine user idle (> 2.2 s of continuous quiet) so background twin construction
            // NEVER overlaps with tab-switching, floating overlays, Grid <-> List morphs, or Window Portal cycles.
            try? await Task.sleep(for: .milliseconds(1800), tolerance: .milliseconds(150))
            guard !Task.isCancelled, let self else { return }
            while !Task.isCancelled &&
                (JadeScrollActivity.shared.isScrolling
                 || JadeTransitionActivity.shared.isTransitioning
                 || !JadeTransitionActivity.shared.hasBeenQuiet(for: 2.2)) {
                try? await Task.sleep(for: .milliseconds(180), tolerance: .milliseconds(35))
            }
            guard !Task.isCancelled,
                  self.window?.isVisible == true,
                  self.currentKey == activeKey,
                  self.lastEvictionSignature == expectedCurrentSig,
                  self.bounds.width > 1,
                  self.bounds.height > 1 else {
                return
            }
            if let existingAlt = self.alternateSignatureSlot,
               existingAlt.slot.key == activeKey,
               existingAlt.signature == twinSignature,
               existingAlt.slot.lastToken == twinToken {
                return
            }
            self.tearDownAlternateSignatureSlot()
            let parkedFrame = CGRect(origin: Self.parkedHiddenOrigin, size: self.bounds.size)
            let stageView = JadeWarmTabSlotStageView(frame: parkedFrame)
            stageView.wantsLayer = true
            stageView.autoresizingMask = []
            stageView.appearance = Self.resolvedNSAppearance(from: twinSignature)

            let activity = JadeWarmTabSlotActivity(isActive: false)
            var tx = Transaction()
            tx.disablesAnimations = true
            tx.animation = nil
            let hostingView: JadeFirstMouseHostingView<JadeWarmTabSlotWrapper<PageContent>> = withTransaction(tx) {
                JadeFirstMouseHostingView(
                    rootView: JadeWarmTabSlotWrapper(
                        activity: activity,
                        content: twinBuilder(activeKey)
                    )
                )
            }
            hostingView.sizingOptions = []
            hostingView.frame = stageView.bounds
            hostingView.autoresizingMask = [.width, .height]
            stageView.addSubview(hostingView)
            if let firstSubview = self.subviews.first {
                self.addSubview(stageView, positioned: .below, relativeTo: firstSubview)
            } else {
                self.addSubview(stageView)
            }
            stageView.layer?.masksToBounds = false
            stageView.layer?.opacity = 0.0
            stageView.layer?.zPosition = -1.0
            stageView.layoutSubtreeIfNeeded()

            let created = PageSlot(
                key: activeKey,
                stageView: stageView,
                activity: activity,
                hostingView: hostingView,
                token: twinToken,
                isRestingHidden: true
            )
            self.alternateSignatureSlot = (signature: twinSignature, slot: created)
            self.scheduleAlternateSignatureSlotIdleEviction()
        }
    }

    private func tearDownAlternateSignatureSlot() {
        alternateTwinPrewarmTask?.cancel()
        alternateTwinPrewarmTask = nil
        alternateSlotEvictionTask?.cancel()
        alternateSlotEvictionTask = nil
        guard let alt = alternateSignatureSlot else { return }
        alternateSignatureSlot = nil
        alt.slot.activity.setActive(false)
        alt.slot.hideTask?.cancel()
        alt.slot.hideTask = nil
        alt.slot.stageView.layer?.removeAllAnimations()
        alt.slot.stageView.removeFromSuperview()
    }

    private func tearDownWindowObserver() {
        idleEvictionTask?.cancel()
        idleEvictionTask = nil
        hiddenWindowRefreshTask?.cancel()
        hiddenWindowRefreshTask = nil
        if let observer = windowCloseObserver {
            NotificationCenter.default.removeObserver(observer)
            windowCloseObserver = nil
        }
        if let observer = windowOcclusionObserver {
            NotificationCenter.default.removeObserver(observer)
            windowOcclusionObserver = nil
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

    private func scheduleIdlePrewarmIfNeeded(
        keys: [Key],
        invalidationToken: InvalidationToken,
        pageBuilder: @escaping @MainActor (Key) -> PageContent
    ) {
        let missing = keys.filter { $0 != currentKey && slots[$0] == nil }
        guard !missing.isEmpty, slots.count < maxCachedSlots else { return }
        let expectedSignature = lastEvictionSignature
        prewarmTask = Task { @MainActor [weak self] in
            // Wait until mount/expand/switch springs, theme transitions, and floating overlays settle
            // for genuine idle (> 1.5 s continuous quiet) before warming sibling slots off-screen.
            try? await Task.sleep(for: .milliseconds(1200), tolerance: .milliseconds(100))
            for key in missing {
                guard !Task.isCancelled, let self else { return }
                while !Task.isCancelled &&
                    (JadeScrollActivity.shared.isScrolling
                     || JadeTransitionActivity.shared.isTransitioning
                     || !JadeTransitionActivity.shared.hasBeenQuiet(for: 1.5)) {
                    try? await Task.sleep(for: .milliseconds(150), tolerance: .milliseconds(30))
                }
                guard !Task.isCancelled else { return }
                guard self.lastEvictionSignature == expectedSignature,
                      self.window?.isVisible == true,
                      self.bounds.width > 1,
                      self.bounds.height > 1,
                      self.slots.count < self.maxCachedSlots else {
                    return
                }
                if self.slots[key] == nil {
                    self.prewarmSlotIfNeeded(
                        key: key,
                        invalidationToken: invalidationToken,
                        pageBuilder: pageBuilder
                    )
                    // Stagger sibling prewarming so main-thread input & 120 Hz frames stay unblocked.
                    try? await Task.sleep(for: .milliseconds(320), tolerance: .milliseconds(40))
                }
            }
        }
    }

    private func evictInactiveSlots(keeping activeKey: Key) {
        let keysToRemove = slots.keys.filter { $0 != activeKey }
        for key in keysToRemove {
            evictSlot(forKey: key)
        }
    }

    private func evictExcessRestingSlots() {
        guard slots.count > maxCachedSlots else { return }
        let restingCandidates = slots.values
            .filter { $0.isRestingHidden && $0.key != currentKey }
            .sorted { $0.lastAccessOrder < $1.lastAccessOrder }
        let excess = slots.count - maxCachedSlots
        for candidate in restingCandidates.prefix(excess) {
            evictSlot(forKey: candidate.key)
        }
    }

    private func evictSlot(forKey key: Key) {
        guard let slot = slots.removeValue(forKey: key) else { return }
        slot.activity.setActive(false)
        slot.hideTask?.cancel()
        slot.hideTask = nil
        slot.stageView.layer?.removeAllAnimations()
        slot.stageView.removeFromSuperview()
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
        if hidden {
            // Park origin off-window while preserving `frame.size` and `isHidden = false`:
            // keeps `CABackingStore` hot with zero SwiftUI relayout while preventing hidden
            // tabs' AppKit cursor rects / `.pointerStyle` tracking areas from bleeding through.
            if slot.stageView.frame.origin != Self.parkedHiddenOrigin {
                slot.stageView.frame.origin = Self.parkedHiddenOrigin
            }
        } else {
            syncFrame(of: slot)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        slot.stageView.layer?.removeAnimation(forKey: Self.transformAnimKey)
        slot.stageView.layer?.removeAnimation(forKey: Self.opacityAnimKey)
        slot.stageView.layer?.transform = CATransform3DIdentity
        slot.stageView.layer?.opacity = hidden ? 0.0 : 1.0
        slot.stageView.layer?.zPosition = hidden ? -1.0 : 2.0
        CATransaction.commit()
        window?.invalidateCursorRects(for: self)
        JadeActiveCursorCoordinator.shared.refreshForCurrentPointer()
        if hidden {
            evictExcessRestingSlots()
        }
    }

    private func applyInteractiveScrub(
        to slot: PageSlot,
        offsetX: CGFloat,
        rhythm: MotionRhythm,
        motionDisabled: Bool,
        styleDurationScale: Double,
        styleBounceScale: Double
    ) {
        let clampedOffset = motionDisabled ? 0 : offsetX
        guard abs(clampedOffset - lastScrubOffsetX) > 0.01 else { return }
        lastScrubOffsetX = clampedOffset
        guard let layer = slot.stageView.layer else { return }
        let layerBounds = layer.bounds.width > 0 ? layer.bounds : bounds

        if abs(clampedOffset) > 0.01 {
            let progress = min(1.0, abs(clampedOffset) / 48.0)
            let scrubScale = max(0.985, 1.0 - progress * 0.012)
            let transform = Self.sharedAxisTransform(
                offsetX: clampedOffset,
                offsetY: 0,
                scale: scrubScale,
                bounds: layerBounds,
                anchorPoint: layer.anchorPoint
            )
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: Self.transformAnimKey)
            layer.transform = transform
            CATransaction.commit()
        } else {
            // Cancelled horizontal scrub below threshold: spring smoothly back from live GPU pose.
            let fromTransform = layer.presentation()?.transform ?? layer.transform
            guard !motionDisabled,
                  let snapSpring = JadeMotion.makeCASpringAnimation(
                      keyPath: "transform",
                      spring: Spring(
                          duration: 0.24 * styleDurationScale,
                          bounce: min(0.20, 0.10 * styleBounceScale)
                      ),
                      reduceMotion: false,
                      rhythm: rhythm
                  ) else {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.removeAnimation(forKey: Self.transformAnimKey)
                layer.transform = CATransform3DIdentity
                CATransaction.commit()
                return
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: Self.transformAnimKey)
            snapSpring.fromValue = NSValue(caTransform3D: fromTransform)
            snapSpring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            snapSpring.isRemovedOnCompletion = true
            layer.transform = CATransform3DIdentity
            layer.add(snapSpring, forKey: Self.transformAnimKey)
            CATransaction.commit()
        }
    }

    private func animateEnter(
        slot: PageSlot,
        direction: CGFloat,
        rhythm: MotionRhythm,
        motionDisabled: Bool,
        transitionStyle: JadeWarmTabTransitionStyle,
        releaseVelocityPtPerSec: CGFloat,
        styleDurationScale: Double,
        styleBounceScale: Double
    ) {
        slot.hideTask?.cancel()
        slot.hideTask = nil
        slot.generation &+= 1

        let wasHidden = slot.isRestingHidden
        slot.isRestingHidden = false

        let enterSpringSpec: Spring
        let incomingOffsetX: CGFloat
        let incomingOffsetY: CGFloat
        let incomingScale: CGFloat
        let baseDelay: Double
        let opacityFraction: Double
        let normalizedInitialVelocity: CGFloat

        switch transitionStyle {
        case .verticalSharedAxis:
            enterSpringSpec = JadeMotion.pageEnterSpring
            incomingOffsetX = 0
            incomingOffsetY = direction * JadeSharedAxisSpec.incomingOffset
            incomingScale = JadeSharedAxisSpec.incomingScale
            baseDelay = JadeSharedAxisSpec.enterDelay
            opacityFraction = 0.62
            normalizedInitialVelocity = 0
        case let .layeredDepthDissolve(
            inScale,
            _,
            enterDelay,
            enterDuration,
            _
        ):
            enterSpringSpec = Spring(
                duration: max(0.11, enterDuration * styleDurationScale),
                bounce: 0.0
            )
            incomingOffsetX = 0
            incomingOffsetY = 0
            incomingScale = inScale
            baseDelay = enterDelay * styleDurationScale
            opacityFraction = 0.72
            normalizedInitialVelocity = 0
        case let .horizontalDepthParallax(
            inOffsetX,
            _,
            inScale,
            _,
            enterDelay,
            enterDuration,
            enterBounce,
            _
        ):
            enterSpringSpec = Spring(
                duration: max(0.12, enterDuration * styleDurationScale),
                bounce: min(0.24, max(0.0, enterBounce * styleBounceScale))
            )
            incomingOffsetX = direction * inOffsetX
            incomingOffsetY = 0
            incomingScale = inScale
            // Zero stagger on live flick gestures so hand momentum transfers instantaneously.
            baseDelay = abs(releaseVelocityPtPerSec) > 40 ? 0.0 : (enterDelay * styleDurationScale)
            opacityFraction = 0.44
            normalizedInitialVelocity = abs(releaseVelocityPtPerSec) > 1
                ? min(12.0, abs(releaseVelocityPtPerSec) / max(inOffsetX, 1.0))
                : 0
        }

        guard !motionDisabled,
              let layer = slot.stageView.layer,
              let transformSpring = JadeMotion.makeCASpringAnimation(
                  keyPath: "transform",
                  spring: enterSpringSpec,
                  reduceMotion: false,
                  rhythm: rhythm,
                  initialVelocity: normalizedInitialVelocity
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
                offsetX: incomingOffsetX,
                offsetY: incomingOffsetY,
                scale: incomingScale,
                bounds: layerBounds,
                anchorPoint: layer.anchorPoint
            )
            fromOpacity = 0.0
            delay = baseDelay * rhythm.durationScale
        } else {
            // C¹ Spring Retargeting: pick up seamlessly from live GPU presentation pose mid-exit.
            fromTransform = layer.presentation()?.transform ?? layer.transform
            fromOpacity = layer.presentation()?.opacity ?? layer.opacity
            delay = 0.0
        }

        let startTime = delay > 0 ? (CACurrentMediaTime() + delay) : 0.0
        let opacityDuration = max(0.06, enterSpringSpec.duration * opacityFraction * rhythm.durationScale)
        JadeTransitionActivity.shared.markTransition(
            duration: delay + max(enterSpringSpec.duration * rhythm.durationScale, 0.16) + 0.04
        )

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
        motionDisabled: Bool,
        transitionStyle: JadeWarmTabTransitionStyle,
        styleDurationScale: Double
    ) {
        slot.hideTask?.cancel()
        slot.hideTask = nil
        slot.generation &+= 1
        let exitGen = slot.generation
        let exitingKey = slot.key

        let exitSpringSpec: Spring
        let outgoingOffsetX: CGFloat
        let outgoingOffsetY: CGFloat
        let outgoingScale: CGFloat
        let opacityFraction: Double

        switch transitionStyle {
        case .verticalSharedAxis:
            exitSpringSpec = JadeMotion.pageExitSpring
            outgoingOffsetX = 0
            outgoingOffsetY = -direction * JadeSharedAxisSpec.outgoingOffset
            outgoingScale = 1.0
            opacityFraction = 0.82
        case let .layeredDepthDissolve(
            _,
            outScale,
            _,
            _,
            exitDuration
        ):
            exitSpringSpec = Spring(
                duration: max(0.075, exitDuration * styleDurationScale),
                bounce: 0.0
            )
            outgoingOffsetX = 0
            outgoingOffsetY = 0
            outgoingScale = outScale
            opacityFraction = 0.85
        case let .horizontalDepthParallax(
            _,
            outOffsetX,
            _,
            outScale,
            _,
            _,
            _,
            exitDuration
        ):
            exitSpringSpec = Spring(
                duration: max(0.08, exitDuration * styleDurationScale),
                bounce: 0.0
            )
            outgoingOffsetX = -direction * outOffsetX
            outgoingOffsetY = 0
            outgoingScale = outScale
            opacityFraction = 0.78
        }

        guard !motionDisabled,
              !slot.isRestingHidden,
              let layer = slot.stageView.layer,
              let transformSpring = JadeMotion.makeCASpringAnimation(
                  keyPath: "transform",
                  spring: exitSpringSpec,
                  reduceMotion: false,
                  rhythm: rhythm
              ) else {
            settleImmediately(slot: slot, hidden: true)
            return
        }

        let layerBounds = layer.bounds.width > 0 ? layer.bounds : bounds
        let fromTransform = layer.presentation()?.transform ?? layer.transform
        let fromOpacity = layer.presentation()?.opacity ?? layer.opacity

        // Preserve live horizontal scrub direction so an outgoing slot pushed past threshold never reverses.
        let resolvedExitOffsetX: CGFloat
        if outgoingOffsetX != 0 {
            let currentTx = fromTransform.m41
            let extraTravel = abs(outgoingOffsetX) * 0.65
            if direction > 0 {
                resolvedExitOffsetX = min(currentTx - extraTravel, outgoingOffsetX)
            } else {
                resolvedExitOffsetX = max(currentTx + extraTravel, outgoingOffsetX)
            }
        } else {
            resolvedExitOffsetX = 0
        }

        let toTransform = Self.sharedAxisTransform(
            offsetX: resolvedExitOffsetX,
            offsetY: outgoingOffsetY,
            scale: outgoingScale,
            bounds: layerBounds,
            anchorPoint: layer.anchorPoint
        )

        let logicalDuration = exitSpringSpec.duration * rhythm.durationScale
        let opacityDuration = max(0.06, logicalDuration * opacityFraction)
        let settleMs = max(65, Int((logicalDuration * 1000.0).rounded()) + 16)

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
        offsetX: CGFloat = 0,
        offsetY: CGFloat = 0,
        scale: CGFloat,
        bounds: CGRect,
        anchorPoint: CGPoint
    ) -> CATransform3D {
        let pivotX = bounds.width * (0.5 - anchorPoint.x)
        let pivotY = bounds.height * (0.5 - anchorPoint.y)
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, pivotX + offsetX, pivotY + offsetY, 0)
        t = CATransform3DScale(t, scale, scale, 1.0)
        t = CATransform3DTranslate(t, -pivotX, -pivotY, 0)
        return t
    }
}
