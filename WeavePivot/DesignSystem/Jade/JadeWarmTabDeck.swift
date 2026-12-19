import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Lifecycle category describing why a `JadeWarmTabDeck` slot became active.
public enum JadeWarmTabActivationKind: Equatable, Sendable {
    /// Initial mount of the deck's first tab when the host window appears (window Portal owns entry).
    case initialMount
    /// First visible visit to a tab (including prewarmed first reveal or re-entry after cache eviction).
    case coldSwitch
    /// Warm return to a cached, previously visited tab.
    case warmReturn
}

/// Input origin for a `JadeWarmTabDeck` switch so live search & rapid keyboard traversal can
/// honor Tier 0 instant response while pointer clicks & deep links run the standard transition.
public enum JadeWarmTabNavigationCause: Equatable, Sendable {
    case pointerClick
    case keyboard
    case search
    case deepLink
}

/// Zero-invalidation warm tab activity handle propagated via `@Environment(\.jadeWarmTabActivity)`.
///
/// Intentionally NOT `@Observable` so switching tabs in `JadeWarmTabDeck` NEVER invalidates SwiftUI
/// `body` trees of resting or incoming tabs (`0 ms` SwiftUI diff on warm switch). Views that hold
/// transient monitors, shortcut recorders, live preview locks, or passive refresh hooks subscribe via
/// `.onJadeWarmTabActiveChange { active in ... }` or `.onJadeWarmTabActivation { active, kind in ... }`.
@MainActor
public final class JadeWarmTabSlotActivity {
    public static let alwaysActive = JadeWarmTabSlotActivity(isActive: true, activationKind: .initialMount)

    public private(set) var isActive: Bool
    public private(set) var lastActivationKind: JadeWarmTabActivationKind
    public private(set) var activationSequence: UInt64 = 0
    private var listeners: [UUID: @MainActor (Bool, JadeWarmTabActivationKind) -> Void] = [:]

    public init(isActive: Bool, activationKind: JadeWarmTabActivationKind = .initialMount) {
        self.isActive = isActive
        self.lastActivationKind = activationKind
        if isActive {
            self.activationSequence = 1
        }
    }

    public func subscribe(
        initial: Bool = false,
        _ handler: @escaping @MainActor (Bool) -> Void
    ) -> UUID {
        subscribeActivation(initial: initial) { active, _ in
            handler(active)
        }
    }

    public func subscribeActivation(
        initial: Bool = false,
        _ handler: @escaping @MainActor (Bool, JadeWarmTabActivationKind) -> Void
    ) -> UUID {
        let token = UUID()
        listeners[token] = handler
        if initial {
            handler(isActive, lastActivationKind)
        }
        return token
    }

    public func unsubscribe(_ token: UUID) {
        listeners.removeValue(forKey: token)
    }

    public func setActive(_ active: Bool, kind: JadeWarmTabActivationKind = .warmReturn) {
        guard isActive != active else { return }
        isActive = active
        if active {
            lastActivationKind = kind
            activationSequence &+= 1
        }
        guard !listeners.isEmpty else { return }
        let snapshot = Array(listeners.values)
        let currentKind = lastActivationKind
        for handler in snapshot {
            handler(active, currentKind)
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
private final class JadeWarmTabActivationBox {
    var action: @MainActor (Bool, JadeWarmTabActivationKind) -> Void
    var lastDeliveredSequence: UInt64 = 0

    init(_ action: @escaping @MainActor (Bool, JadeWarmTabActivationKind) -> Void) {
        self.action = action
    }
}

private struct JadeWarmTabActiveChangeModifier: ViewModifier {
    @Environment(\.jadeWarmTabActivity) private var activity
    let initial: Bool
    let deliverColdSwitchOnAppear: Bool
    let action: @MainActor (Bool, JadeWarmTabActivationKind) -> Void
    @State private var token: UUID?
    @State private var actionBox: JadeWarmTabActivationBox

    init(
        initial: Bool,
        deliverColdSwitchOnAppear: Bool,
        action: @escaping @MainActor (Bool, JadeWarmTabActivationKind) -> Void
    ) {
        self.initial = initial
        self.deliverColdSwitchOnAppear = deliverColdSwitchOnAppear
        self.action = action
        _actionBox = State(initialValue: JadeWarmTabActivationBox(action))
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
                        let shouldFireOnSubscribe = initial
                            || (deliverColdSwitchOnAppear
                                && activity.isActive
                                && activity.lastActivationKind == .coldSwitch
                                && box.lastDeliveredSequence != activity.activationSequence)
                        token = activity.subscribeActivation(initial: false) { active, kind in
                            if active {
                                box.lastDeliveredSequence = activity.activationSequence
                            }
                            box.action(active, kind)
                        }
                        if shouldFireOnSubscribe {
                            if activity.isActive {
                                box.lastDeliveredSequence = activity.activationSequence
                            }
                            box.action(activity.isActive, activity.lastActivationKind)
                        }
                    }
                } else if initial {
                    box.action(true, .initialMount)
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
        modifier(
            JadeWarmTabActiveChangeModifier(
                initial: initial,
                deliverColdSwitchOnAppear: false
            ) { active, _ in
                action(active)
            }
        )
    }

    /// Observes warm tab activation/deactivation with explicit lifecycle kind
    /// (`.initialMount`, `.coldSwitch` including post-eviction rebuild, and `.warmReturn`).
    /// Automatically delivers `.coldSwitch` once on first appear even when `initial == false`.
    func onJadeWarmTabActivation(
        initial: Bool = false,
        _ action: @escaping @MainActor (Bool, JadeWarmTabActivationKind) -> Void
    ) -> some View {
        modifier(
            JadeWarmTabActiveChangeModifier(
                initial: initial,
                deliverColdSwitchOnAppear: true,
                action: action
            )
        )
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

struct JadeWarmTabSlotWrapper<PageContent: View>: View {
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
    /// In-place layered depth dissolve (single canonical recipe for ShellHub & Settings):
    /// zero whole-page translation — outgoing recedes softly in place (`1.0 -> outgoingScale`, fast fade)
    /// while incoming blooms in place (`incomingScale -> 1.0`, crisp fade), sourcing all durations from
    /// `JadeMotion` (`170 ms` enter / `105 ms` exit / `16 ms` stagger).
    case layeredDepthDissolve(
        incomingScale: CGFloat = 0.992,
        outgoingScale: CGFloat = 0.992,
        enterDelay: Double = JadeMotion.deckEnterDelay,
        enterDuration: Double = JadeMotion.deckEnterSpring.duration,
        exitDuration: Double = JadeMotion.deckExitSpring.duration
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
    public let navigationCause: JadeWarmTabNavigationCause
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
        navigationCause: JadeWarmTabNavigationCause = .pointerClick,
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
        self.navigationCause = navigationCause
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
        navigationCause: JadeWarmTabNavigationCause = .pointerClick,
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
        self.navigationCause = navigationCause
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
            navigationCause: navigationCause,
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
            navigationCause: navigationCause,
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
    static var transformAnimKey: String { "weave.tabdeck.transform" }
    static var opacityAnimKey: String { "weave.tabdeck.opacity" }
    /// Off-window origin for resting-hidden and prewarmed slots. Shifting ONLY `frame.origin`
    /// while preserving `frame.size` and `isHidden = false` keeps `CABackingStore` hot with zero
    /// SwiftUI relayout while removing inactive tabs from AppKit cursor-rect / `.pointerStyle` hit-testing.
    static var parkedHiddenOrigin: CGPoint { CGPoint(x: 100_000, y: 0) }

    @MainActor
    final class PageSlot {
        struct ActiveScaleMotion {
            let startTime: CFTimeInterval
            let fromScale: Double
            let toScale: Double
            let duration: Double
            let initialVelocity: Double
        }

        struct ActiveOpacityMotion {
            let startTime: CFTimeInterval
            let fromOpacity: Float
            let duration: Double
        }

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
        var hasBeenVisiblyShown: Bool = false
        var hideTask: Task<Void, Never>?
        var activeScaleMotion: ActiveScaleMotion?
        var activeOpacityMotion: ActiveOpacityMotion?
        var lastEnterInitialVelocity: CGFloat?

        init(
            key: Key,
            stageView: JadeWarmTabSlotStageView,
            activity: JadeWarmTabSlotActivity,
            hostingView: NSHostingView<JadeWarmTabSlotWrapper<PageContent>>,
            token: InvalidationToken,
            isRestingHidden: Bool,
            hasBeenVisiblyShown: Bool
        ) {
            self.key = key
            self.stageView = stageView
            self.activity = activity
            self.hostingView = hostingView
            self.lastToken = token
            self.isRestingHidden = isRestingHidden
            self.hasBeenVisiblyShown = hasBeenVisiblyShown
            self.stageView.isRestingHidden = isRestingHidden
        }
    }

    var slots: [Key: PageSlot] = [:]
    var currentKey: Key?
    var lastEvictionSignature: String?
    var lastScrubOffsetX: CGFloat = 0
    var accessCounter: UInt64 = 0
    var maxCachedSlots: Int = 3
    var windowCloseObserver: NSObjectProtocol?
    var windowOcclusionObserver: NSObjectProtocol?
    var idleEvictionTask: Task<Void, Never>?
    var prewarmTask: Task<Void, Never>?
    var deferredTokenRefreshGeneration: UInt64 = 0
    var pendingHiddenWindowRefresh: (@MainActor () -> Void)?
    var hiddenWindowRefreshTask: Task<Void, Never>?
    var alternateSignatureSlot: (signature: String, slot: PageSlot)?
    var alternateSlotEvictionTask: Task<Void, Never>?
    var alternateTwinPrewarmTask: Task<Void, Never>?
    var deferredCursorRectRefreshTask: Task<Void, Never>?

    /// Assigns `hostingView.rootView` inside an explicitly non-animated SwiftUI `Transaction` and
    /// disabled `CATransaction` so outer `NSHostingView.layout()` `NSAnimationContext` groups never
    /// leak into the child `NSHostingView` and trigger 120 Hz `AnimatableFrameAttribute` layout storms.
    static func assignRootViewWithoutAnimation<V: View>(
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

    static func resolvedNSAppearance(from evictionSignature: String) -> NSAppearance? {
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

    public func slotHasActiveOpacityAnimation(for key: Key) -> Bool {
        slots[key]?.stageView.layer?.animation(forKey: Self.opacityAnimKey) != nil
    }

    public func slotLayerZPosition(for key: Key) -> CGFloat? {
        slots[key]?.stageView.layer?.zPosition
    }

    public func lastAppliedEnterInitialVelocity(for key: Key) -> CGFloat? {
        slots[key]?.lastEnterInitialVelocity
    }

    public func slotLastActivationKind(for key: Key) -> JadeWarmTabActivationKind? {
        slots[key]?.activity.lastActivationKind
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
        navigationCause: JadeWarmTabNavigationCause = .pointerClick,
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

                        let activity = JadeWarmTabSlotActivity(isActive: true, activationKind: .initialMount)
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
                            isRestingHidden: false,
                            hasBeenVisiblyShown: true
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
                    let activationKind: JadeWarmTabActivationKind
                    if isInitialMount {
                        activationKind = .initialMount
                    } else if existing.hasBeenVisiblyShown {
                        activationKind = .warmReturn
                    } else {
                        activationKind = .coldSwitch
                    }
                    existing.hasBeenVisiblyShown = true
                    existing.activity.setActive(true, kind: activationKind)
                }
            }
        } else {
            deferredTokenRefreshGeneration &+= 1
            let stageView = JadeWarmTabSlotStageView(frame: bounds)
            stageView.wantsLayer = true
            stageView.autoresizingMask = []
            stageView.appearance = Self.resolvedNSAppearance(from: evictionSignature)

            let initialKind: JadeWarmTabActivationKind = isInitialMount ? .initialMount : .coldSwitch
            let activity = JadeWarmTabSlotActivity(isActive: true, activationKind: initialKind)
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
                isRestingHidden: !isInitialMount,
                hasBeenVisiblyShown: true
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
            let kind: JadeWarmTabActivationKind = isInitialMount
                ? .initialMount
                : (targetSlot.hasBeenVisiblyShown ? .warmReturn : .coldSwitch)
            targetSlot.hasBeenVisiblyShown = true
            targetSlot.activity.setActive(true, kind: kind)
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
        // Live search jump & keyboard arrow traversal bypass cross-dissolve for Tier 0 instant response.
        let switchMotionDisabled = motionDisabled
            || navigationCause == .search
            || navigationCause == .keyboard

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
                motionDisabled: switchMotionDisabled,
                transitionStyle: transitionStyle,
                styleDurationScale: styleDurationScale
            )
        }
        // Handle any other non-active, non-outgoing slot that is still visible (e.g., rapid A -> B -> C):
        // instead of hard-cutting an in-flight exit in 1 frame, demote it behind B/C (zPosition = 0)
        // and finish its fade smoothly over 45–65 ms before parking off-window.
        for (key, slot) in slots where key != activeKey && key != previousKey && !slot.isRestingHidden {
            slot.activity.setActive(false)
            if !switchMotionDisabled && slot.hideTask != nil {
                accelerateExitingSlot(slot: slot, motionDisabled: switchMotionDisabled)
            } else {
                settleImmediately(slot: slot, hidden: true)
            }
        }

        // 6. Incoming tab enter animation on its plain stageView.layer (supports C¹ mid-exit retargeting & flick momentum).
        animateEnter(
            slot: targetSlot,
            direction: normalizedDir,
            rhythm: rhythm,
            motionDisabled: switchMotionDisabled,
            transitionStyle: transitionStyle,
            releaseVelocityPtPerSec: releaseVelocityPtPerSec,
            styleDurationScale: styleDurationScale,
            styleBounceScale: styleBounceScale
        )
        // A prewarmed host can be composed off-window without evaluating lazy SwiftUI content.
        // Rebuild once after activation so the visible page performs its initial rendering.
        buildPrewarmedSlotIfNeeded()

        // 7. Refresh active-always panel cursor immediately only when tracked, while deferring full-tree
        // AppKit `invalidateCursorRects(for:)` until the pageEnter spring settles off Frame 0.
        JadeActiveCursorCoordinator.shared.refreshForCurrentPointerIfTracking(window: window)
        scheduleSettledCursorRectInvalidation(motionDisabled: switchMotionDisabled)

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
            isRestingHidden: true,
            hasBeenVisiblyShown: false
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
}
