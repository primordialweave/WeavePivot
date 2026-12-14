import AppKit
import ApplicationServices
import Foundation
import os
import WeaveMenuBarAssessmentBridge

/// Protocol wrapping the isolated macOS 27+ `MenuBarClientCore` assessment backend (`ADR-033`).
@MainActor
public protocol MenuBarAssessmentControlling: AnyObject {
    func probeAvailability() -> (loaded: Bool, compatible: Bool, detail: String)
    func applyAllowlist(bundleIDs: [String], systemItems: [NSNumber]) async -> Result<Void, Error>
    func suspendForSystemControl()
    func resumeAfterSystemControl() async -> Result<Void, Error>
    func clear()
    var isActive: Bool { get }
    var isSuspended: Bool { get }
}

/// Protocol wrapping the public `NSStatusItem` spacer fallback engine.
@MainActor
public protocol MenuBarSpacerControlling: AnyObject {
    func setCollapsed(_ collapsed: Bool, macOSMajorVersion: Int)
    func clear()
    var isCollapsed: Bool { get }
}

public enum MenuBarAssessmentError: Error, LocalizedError, Equatable, Sendable {
    case activationTimedOut
    case bridgeUnavailable(String)
    case rejected(String)

    public var errorDescription: String? {
        switch self {
        case .activationTimedOut:
            "Assessment mode activation timed out (fail-open)"
        case .bridgeUnavailable(let detail):
            "Assessment bridge unavailable: \(detail)"
        case .rejected(let reason):
            "Assessment mode rejected: \(reason)"
        }
    }
}

/// Live isolated `MenuBarClientCore` controller (`ADR-033`).
/// Guarantees generation-tracked seamless handoff, `3 s` fail-open timeout, and unconditional cleanup on `clear()` / `deinit`.
@MainActor
public final class LiveMenuBarAssessmentController: MenuBarAssessmentControlling {
    private static let logger = Logger(subsystem: "com.primordialweave.weavepivot", category: "MenuBarAssessment")
    private static let activationTimeoutNanoseconds: UInt64 = 3_000_000_000

    private var activeToken: WeaveMenuBarAssessmentToken?
    private var pendingToken: WeaveMenuBarAssessmentToken?
    private var timeoutTask: Task<Void, Never>?
    private var generation: UInt64 = 0
    private var suspendedBundleIDs: [String]?
    private var suspendedSystemItems: [NSNumber]?

    public private(set) var isSuspended: Bool = false

    public var isActive: Bool {
        activeToken?.isValid == true
    }

    public init() {}

    isolated deinit {
        timeoutTask?.cancel()
        timeoutTask = nil
        pendingToken?.invalidate()
        pendingToken = nil
        activeToken?.invalidate()
        activeToken = nil
    }

    public func probeAvailability() -> (loaded: Bool, compatible: Bool, detail: String) {
        let status = WeaveMenuBarAssessmentBridge.probeAvailability()
        return (status.frameworkLoaded, status.abiCompatible, status.detail)
    }

    public func applyAllowlist(bundleIDs: [String], systemItems: [NSNumber]) async -> Result<Void, Error> {
        isSuspended = false
        suspendedBundleIDs = bundleIDs
        suspendedSystemItems = systemItems

        generation &+= 1
        let expectedGen = generation

        // Drop any superseded in-flight assertion immediately.
        pendingToken?.invalidate()
        pendingToken = nil

        final class ContinuationBox: @unchecked Sendable {
            private let lock = NSLock()
            private var continuation: CheckedContinuation<Result<Void, Error>, Never>?

            init(_ continuation: CheckedContinuation<Result<Void, Error>, Never>) {
                self.continuation = continuation
            }

            func resumeOnce(_ result: Result<Void, Error>) {
                let cont: CheckedContinuation<Result<Void, Error>, Never>? = lock.withLock {
                    let existing = continuation
                    continuation = nil
                    return existing
                }
                cont?.resume(returning: result)
            }
        }

        let outcome: Result<Void, Error> = await withCheckedContinuation { continuation in
            let box = ContinuationBox(continuation)
            let token = WeaveMenuBarAssessmentBridge.activateAllowingBundleIdentifiers(
                bundleIDs,
                systemItems: systemItems
            ) { @Sendable error in
                if let error {
                    box.resumeOnce(.failure(MenuBarAssessmentError.rejected(error.localizedDescription)))
                } else {
                    box.resumeOnce(.success(()))
                }
            }

            guard let token else {
                box.resumeOnce(.failure(MenuBarAssessmentError.bridgeUnavailable("Token creation returned nil")))
                return
            }

            self.pendingToken = token

            self.timeoutTask?.cancel()
            self.timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: Self.activationTimeoutNanoseconds)
                guard !Task.isCancelled, let self, self.generation == expectedGen else { return }
                box.resumeOnce(.failure(MenuBarAssessmentError.activationTimedOut))
            }
        }

        timeoutTask?.cancel()
        timeoutTask = nil

        guard generation == expectedGen else {
            // Superseded while awaiting XPC callback — caller already took over.
            return .success(())
        }

        switch outcome {
        case .success:
            let oldActive = activeToken
            activeToken = pendingToken
            pendingToken = nil
            oldActive?.invalidate()
            return .success(())
        case .failure(let error):
            // Strict fail-open: release BOTH pending and active tokens so nothing is stranded.
            Self.logger.error("Assessment activation failed (fail-open): \(error.localizedDescription, privacy: .public)")
            clear()
            return .failure(error)
        }
    }

    public func suspendForSystemControl() {
        guard isActive || pendingToken != nil else { return }
        generation &+= 1
        pendingToken?.invalidate()
        pendingToken = nil
        activeToken?.invalidate()
        activeToken = nil
        isSuspended = true
    }

    public func resumeAfterSystemControl() async -> Result<Void, Error> {
        guard isSuspended,
              let bundles = suspendedBundleIDs,
              let sysItems = suspendedSystemItems else {
            isSuspended = false
            return .success(())
        }
        return await applyAllowlist(bundleIDs: bundles, systemItems: sysItems)
    }

    public func clear() {
        generation &+= 1
        timeoutTask?.cancel()
        timeoutTask = nil
        isSuspended = false
        suspendedBundleIDs = nil
        suspendedSystemItems = nil
        pendingToken?.invalidate()
        pendingToken = nil
        activeToken?.invalidate()
        activeToken = nil
    }
}

/// Public-API `NSStatusItem` spacer controller (macOS 26 standard + macOS 27 calibrated ceiling fallback).
@MainActor
public final class LiveStatusItemSpacerController: MenuBarSpacerControlling {
    /// Empirically verified on macOS 27.2.1 (`poc/menubar-manager/README.md`):
    /// `347 pt` is the hard per-item cap before eviction; `320 pt` stays safely inside the envelope.
    public static let macOS27SafeSpacerLength: CGFloat = 320
    /// macOS 26 accepts wide spacers to fold trailing icons past the notch.
    public static let macOS26SpacerLength: CGFloat = 1_200

    private var statusItem: NSStatusItem?
    public private(set) var isCollapsed: Bool = false

    public init() {}

    isolated deinit {
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    public func setCollapsed(_ collapsed: Bool, macOSMajorVersion: Int) {
        guard collapsed else {
            clear()
            return
        }
        let targetLength = macOSMajorVersion >= 27 ? Self.macOS27SafeSpacerLength : Self.macOS26SpacerLength
        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: targetLength)
            item.button?.title = ""
            item.button?.isEnabled = false
            statusItem = item
        } else {
            statusItem?.length = targetLength
        }
        isCollapsed = true
    }

    public func clear() {
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        isCollapsed = false
    }
}

/// Event-driven Clock click interceptor mounted ONLY while an active macOS 27
/// assessment assertion is held (`ADR-033`). Declares `isolated deinit` per `BKD-12`.
///
/// Matches ONLY the exact `com.apple.menuextra.clock` Accessibility frame (never neighboring
/// system items such as Wi-Fi, Battery, Control Center, Input Method, or Siri, which macOS
/// handles natively while `systemItems: 0...255` is active).
///
/// - When Notification Center is already open, macOS dismisses it natively under Assessment
///   Mode -> returns immediately with zero lift and zero icon flash.
/// - When Notification Center is closed and macOS blocks the Clock click under Assessment
///   Mode, waits for physical button release first, lifts the assertion for the minimal
///   `MenuBarAgent` handoff window, replays a tagged `CGEvent` click onto the Clock, and
///   **immediately re-acquires Assessment Mode** (~60 ms after replay) so Notification Center
///   stays open while hidden third-party icons immediately re-hide.
@MainActor
public final class MenuBarClockClickBridge {
    private static let logger = Logger(subsystem: "com.primordialweave.weavepivot", category: "MenuBarClockBridge")

    private var globalMouseMonitor: Any?
    private var clockSessionTask: Task<Void, Never>?
    private var isHandlingClockSession: Bool = false

    private let onSuspendRequested: @MainActor () -> Void
    private let onResumeRequested: @MainActor () async -> Void
    private let nativeClickSettleNanoseconds: UInt64
    private let liftDelayNanoseconds: UInt64
    private let restoreAfterPressNanoseconds: UInt64
    private let panelPollNanoseconds: UInt64
    private let curtainSettleNanoseconds: UInt64
    private let curtainHoldAfterResumeNanoseconds: UInt64
    private let ghostCurtain: any MenuBarGhostCurtainControlling
    private let clockFramesProvider: @Sendable () -> [CGRect]
    private let waitForMenuBarAgentProvider: @Sendable () -> Bool
    private let replayClockClickAction: @Sendable (_ quartzPoint: CGPoint) -> Bool
    private let notificationCenterWindowsProvider: @Sendable () -> Set<CGWindowID>

    /// Identifier of macOS's menu-bar Clock item in `MenuBarAgent` / `ControlCenter` AX trees.
    public nonisolated static let clockAXIdentifier = "com.apple.menuextra.clock"
    /// Accessibility identifier present ONLY inside an open Notification Center panel
    /// (absent when `com.apple.notificationcenterui` only displays a notification banner toast).
    public nonisolated static let notificationCenterPanelControlIdentifier = "widget-editor-button"
    /// Maximum vertical menu-bar hit strip height fallback when a screen hides its menu bar (points).
    public nonisolated static let menuBarHitZoneHeight: CGFloat = 44
    /// Small left-edge slack (points) inside macOS's Clock hit target without reaching Control Center (8+ pt away).
    public nonisolated static let clockNeighborPadding: CGFloat = 4
    /// Only extend the Clock's right edge to the display edge when no other icon (e.g. Siri ~28 pt) sits to its right.
    public nonisolated static let clockScreenEdgeMargin: CGFloat = 16
    /// Marker attached to synthetic `CGEvent` replays so our own monitor ignores them.
    public nonisolated static let syntheticReplayTag: Int64 = 0x5750_434C_4B01
    /// Tight per-element AX timeout so an unresponsive system process never stalls clicks.
    private nonisolated static let axTimeoutSeconds: Float = 0.15

    public init(
        nativeClickSettleNanoseconds: UInt64 = 35_000_000,
        liftDelayNanoseconds: UInt64 = 30_000_000,
        restoreAfterPressNanoseconds: UInt64 = 60_000_000,
        panelPollNanoseconds: UInt64 = 10_000_000,
        curtainSettleNanoseconds: UInt64 = 16_000_000,
        curtainHoldAfterResumeNanoseconds: UInt64 = 480_000_000,
        ghostCurtain: (any MenuBarGhostCurtainControlling)? = nil,
        clockFramesProvider: (@Sendable () -> [CGRect])? = nil,
        waitForMenuBarAgentProvider: (@Sendable () -> Bool)? = nil,
        replayClockClickAction: (@Sendable (_ quartzPoint: CGPoint) -> Bool)? = nil,
        notificationCenterWindowsProvider: (@Sendable () -> Set<CGWindowID>)? = nil,
        onSuspendRequested: @escaping @MainActor () -> Void,
        onResumeRequested: @escaping @MainActor () async -> Void
    ) {
        self.nativeClickSettleNanoseconds = nativeClickSettleNanoseconds
        self.liftDelayNanoseconds = liftDelayNanoseconds
        self.restoreAfterPressNanoseconds = restoreAfterPressNanoseconds
        self.panelPollNanoseconds = panelPollNanoseconds
        self.curtainSettleNanoseconds = curtainSettleNanoseconds
        self.curtainHoldAfterResumeNanoseconds = curtainHoldAfterResumeNanoseconds
        self.ghostCurtain = ghostCurtain ?? LiveMenuBarGhostCurtain()
        self.clockFramesProvider = clockFramesProvider ?? { Self.liveClockQuartzFrames() }
        self.waitForMenuBarAgentProvider = waitForMenuBarAgentProvider ?? { Self.pingMenuBarAgent() }
        self.replayClockClickAction = replayClockClickAction ?? { quartzPoint in
            Self.clickLiveClock(atQuartzPoint: quartzPoint)
        }
        self.notificationCenterWindowsProvider = notificationCenterWindowsProvider ?? {
            Self.liveNotificationCenterWindowIDs()
        }
        self.onSuspendRequested = onSuspendRequested
        self.onResumeRequested = onResumeRequested
    }

    isolated deinit {
        clockSessionTask?.cancel()
        clockSessionTask = nil
        isHandlingClockSession = false
        ghostCurtain.dismiss()
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
    }

    public var isArmed: Bool {
        globalMouseMonitor != nil
    }

    public func setArmed(_ armed: Bool) {
        guard armed else {
            disarm()
            return
        }
        guard globalMouseMonitor == nil else { return }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == Self.syntheticReplayTag {
                return
            }
            let mouseLocation = NSEvent.mouseLocation
            let modifiers = event.modifierFlags
            Task { @MainActor [weak self] in
                self?.handleGlobalLeftClick(at: mouseLocation, modifierFlags: modifiers)
            }
        }
    }

    public func disarm() {
        clockSessionTask?.cancel()
        clockSessionTask = nil
        isHandlingClockSession = false
        ghostCurtain.dismiss()
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
    }

    /// Converts a Quartz global top-left-origin AX frame into AppKit bottom-left-origin screen coordinates.
    public nonisolated static func appKitFrame(fromQuartzAXFrame quartzFrame: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: quartzFrame.origin.x,
            y: primaryScreenHeight - quartzFrame.maxY,
            width: quartzFrame.width,
            height: quartzFrame.height
        )
    }

    /// Fast O(1) pre-filter checking whether an AppKit screen point lies inside the display's top menu bar strip.
    public nonisolated static func isPointInMenuBarStrip(
        _ point: CGPoint,
        screenFrame: CGRect,
        visibleFrame: CGRect? = nil
    ) -> Bool {
        let inferredBarHeight = visibleFrame.map { max(24, min(menuBarHitZoneHeight, screenFrame.maxY - $0.maxY)) }
            ?? menuBarHitZoneHeight
        let topStripMinY = screenFrame.maxY - inferredBarHeight
        return point.x >= screenFrame.minX
            && point.x <= screenFrame.maxX
            && point.y >= topStripMinY
            && point.y <= screenFrame.maxY
    }

    /// Returns the index of the matching Clock frame on `screenFrame`, or `nil` when `point`
    /// is outside the Clock (including Control Center, Battery, Wi-Fi, Siri, or empty AX frames).
    public nonisolated static func matchedClockFrameIndex(
        for point: CGPoint,
        clockFrames: [CGRect],
        screenFrame: CGRect,
        visibleFrame: CGRect? = nil
    ) -> Int? {
        guard !clockFrames.isEmpty,
              isPointInMenuBarStrip(point, screenFrame: screenFrame, visibleFrame: visibleFrame) else {
            return nil
        }
        return clockFrames.firstIndex { frame in
            guard frame.width > 0.5, frame.height > 0.5 else { return false }
            let center = CGPoint(x: frame.midX, y: frame.midY)
            guard screenFrame.contains(center) else { return false }
            let minX = max(screenFrame.minX, frame.minX - clockNeighborPadding)
            let isRightmostItem = (screenFrame.maxX - frame.maxX) <= clockScreenEdgeMargin
            let maxX = isRightmostItem ? screenFrame.maxX : frame.maxX
            return point.x >= minX && point.x <= maxX
        }
    }

    /// Pure geometry test exposed for unit testing.
    /// Returns `true` ONLY when `point` falls inside a known `com.apple.menuextra.clock`
    /// frame on `screenFrame` (with zero blind fallback when `clockFrames` is empty).
    public nonisolated static func isClockRegionClick(
        _ point: CGPoint,
        clockFrames: [CGRect],
        screenFrame: CGRect,
        visibleFrame: CGRect? = nil
    ) -> Bool {
        matchedClockFrameIndex(
            for: point,
            clockFrames: clockFrames,
            screenFrame: screenFrame,
            visibleFrame: visibleFrame
        ) != nil
    }

    /// Pure predicate distinguishing an open Notification Center panel from a screen-tall
    /// notification banner toast (`com.apple.notificationcenterui` uses the same window
    /// owner/layer/height for both; only the open panel exposes `widget-editor-button`).
    public nonisolated static func isNotificationCenterPanelOpen(
        windowIDs: Set<CGWindowID>,
        axIdentifiers: [String]?
    ) -> Bool {
        guard !windowIDs.isEmpty else { return false }
        guard let axIdentifiers else { return true }
        return axIdentifiers.contains(notificationCenterPanelControlIdentifier)
    }

    /// Testable entry point for deterministic unit tests (bypasses live `NSScreen` lookups when supplied).
    public func handleGlobalLeftClick(
        at screenPoint: CGPoint,
        modifierFlags: NSEvent.ModifierFlags = [],
        screenFrame: CGRect? = nil,
        visibleFrame: CGRect? = nil,
        primaryScreenHeight: CGFloat? = nil,
        auxiliaryTopRightArea: CGRect? = nil,
        displayID: CGDirectDisplayID? = nil,
        backingScaleFactor: CGFloat? = nil
    ) {
        guard !isHandlingClockSession else { return }
        guard modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return }

        let resolvedScreen = screenFrame == nil
            ? (NSScreen.screens.first(where: { $0.frame.contains(screenPoint) }) ?? NSScreen.main)
            : nil
        guard let effectiveScreenFrame = screenFrame ?? resolvedScreen?.frame else {
            return
        }
        let effectiveVisibleFrame = visibleFrame ?? resolvedScreen?.visibleFrame
        guard Self.isPointInMenuBarStrip(
            screenPoint,
            screenFrame: effectiveScreenFrame,
            visibleFrame: effectiveVisibleFrame
        ) else {
            return
        }
        let effectivePrimaryHeight = primaryScreenHeight
            ?? NSScreen.screens.first?.frame.height
            ?? effectiveScreenFrame.height
        let effectiveAuxiliaryTopRightArea = auxiliaryTopRightArea ?? resolvedScreen?.auxiliaryTopRightArea
        let effectiveDisplayID = displayID
            ?? (resolvedScreen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            ?? CGMainDisplayID()
        let effectiveBackingScale = backingScaleFactor ?? resolvedScreen?.backingScaleFactor ?? 2.0

        let framesProvider = clockFramesProvider
        let agentPingProvider = waitForMenuBarAgentProvider
        let windowsProvider = notificationCenterWindowsProvider
        let replayClockClick = replayClockClickAction
        let nativeSettle = nativeClickSettleNanoseconds
        let liftDelay = liftDelayNanoseconds
        let restoreAfterPress = restoreAfterPressNanoseconds
        let panelPoll = max(1_000_000, panelPollNanoseconds)
        let curtainSettle = curtainSettleNanoseconds
        let curtainHold = curtainHoldAfterResumeNanoseconds

        isHandlingClockSession = true
        clockSessionTask?.cancel()
        clockSessionTask = Task { @MainActor [weak self] in
            defer {
                self?.ghostCurtain.dismiss()
                self?.isHandlingClockSession = false
            }

            let quartzFrames = await Task.detached(priority: .high) {
                framesProvider()
            }.value
            guard !Task.isCancelled, let self else { return }

            let appKitClockFrames = quartzFrames.map {
                Self.appKitFrame(fromQuartzAXFrame: $0, primaryScreenHeight: effectivePrimaryHeight)
            }
            guard let matchedIndex = Self.matchedClockFrameIndex(
                for: screenPoint,
                clockFrames: appKitClockFrames,
                screenFrame: effectiveScreenFrame,
                visibleFrame: effectiveVisibleFrame
            ) else {
                return
            }
            let matchedAppKitFrame = appKitClockFrames[matchedIndex]
            let matchedQuartzFrame = quartzFrames[matchedIndex]
            let replayQuartzPoint = CGPoint(x: matchedQuartzFrame.midX, y: matchedQuartzFrame.midY)

            // 1. If Notification Center is ALREADY open, macOS dismisses it natively even while
            //    Assessment Mode is active -> return immediately with ZERO lift, ZERO curtain, ZERO flash.
            let beforeWindows = await Task.detached(priority: .high) {
                windowsProvider()
            }.value
            guard !Task.isCancelled else { return }
            if !beforeWindows.isEmpty {
                return
            }

            // 2. Give macOS a brief window to see if it opened Notification Center natively from the
            //    click (future-proof for OS updates that unblock the Clock under Assessment Mode).
            if nativeSettle > 0 {
                try? await Task.sleep(nanoseconds: nativeSettle)
            }
            guard !Task.isCancelled else { return }
            let afterNativeWindows = await Task.detached(priority: .high) {
                windowsProvider()
            }.value
            guard !Task.isCancelled else { return }
            if !afterNativeWindows.isEmpty {
                return
            }

            // 3. Wait for the user's physical left mouse button to release BEFORE freezing/lifting
            //    so slow clicks never extend the unhidden window.
            let buttonReleaseDeadline = ContinuousClock.now + .milliseconds(250)
            while (NSEvent.pressedMouseButtons & 1) != 0 && ContinuousClock.now < buttonReleaseDeadline {
                guard !Task.isCancelled else { return }
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
            guard !Task.isCancelled else { return }

            // 4. Silently freeze the collapsed menu-bar strip left of the Clock behind a click-through
            //    ghost curtain when Screen Recording is already granted (zero prompt if ungranted).
            let curtainActive = await self.ghostCurtain.present(
                clockAppKitFrame: matchedAppKitFrame,
                screenFrame: effectiveScreenFrame,
                visibleFrame: effectiveVisibleFrame,
                auxiliaryTopRightArea: effectiveAuxiliaryTopRightArea,
                displayID: effectiveDisplayID,
                backingScaleFactor: effectiveBackingScale
            )
            guard !Task.isCancelled else { return }
            if curtainActive, curtainSettle > 0 {
                try? await Task.sleep(nanoseconds: curtainSettle)
            }
            guard !Task.isCancelled else { return }

            // 5. Lift Assessment Mode behind the curtain for the minimal MenuBarAgent handoff window.
            self.onSuspendRequested()

            if liftDelay > 0 {
                try? await Task.sleep(nanoseconds: liftDelay)
            }
            guard !Task.isCancelled else { return }

            _ = await Task.detached(priority: .high) {
                agentPingProvider()
            }.value
            guard !Task.isCancelled else { return }

            // Avoid replaying a second click if Notification Center appeared late.
            let windowsBeforeReplay = await Task.detached(priority: .high) {
                windowsProvider()
            }.value
            guard !Task.isCancelled else { return }

            if windowsBeforeReplay.isEmpty {
                // 6. Replay a clean tagged left click onto the uncovered Clock.
                let replayed = await Task.detached(priority: .high) {
                    replayClockClick(replayQuartzPoint)
                }.value
                guard !Task.isCancelled else { return }
                Self.logger.debug("Clock click replayed=\(replayed, privacy: .public)")

                // 7. Re-acquire Assessment Mode IMMEDIATELY once MenuBarAgent has accepted the click
                //    (~60 ms, or earlier if the panel is already visible).
                if replayed, restoreAfterPress > 0 {
                    let restoreDeadline = ContinuousClock.now + .nanoseconds(Int64(clamping: restoreAfterPress))
                    while ContinuousClock.now < restoreDeadline {
                        guard !Task.isCancelled else { return }
                        let current = await Task.detached(priority: .high) {
                            windowsProvider()
                        }.value
                        guard !Task.isCancelled else { return }
                        if !current.isEmpty {
                            break
                        }
                        try? await Task.sleep(nanoseconds: panelPoll)
                    }
                }
            }
            guard !Task.isCancelled else { return }
            await self.onResumeRequested()

            // 8. Hold the ghost curtain briefly while MenuBarAgent completes its hidden reveal/re-hide
            //    animation underneath, then dismiss seamlessly in `defer`.
            if curtainActive, curtainHold > 0 {
                try? await Task.sleep(nanoseconds: curtainHold)
            }
        }
    }

    // MARK: - Live Public AX, Window Metadata & Synthetic Click Helpers

    private nonisolated static func liveClockElements() -> [(element: AXUIElement, quartzFrame: CGRect)] {
        guard AXIsProcessTrusted() else { return [] }

        let hostBundleIDs = ["com.apple.MenuBarAgent", "com.apple.controlcenter"]
        for bundleID in hostBundleIDs {
            let matches = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { !$0.isTerminated }
            var found: [(element: AXUIElement, quartzFrame: CGRect)] = []
            for app in matches {
                let pid = app.processIdentifier
                let appElement = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

                if let extrasBar = axElementAttribute(appElement, kAXExtrasMenuBarAttribute) {
                    collectClockElements(from: [extrasBar], ownerPID: pid, maxDepth: 4, into: &found)
                }
                if found.isEmpty, bundleID == "com.apple.MenuBarAgent" {
                    let windows = axElementsAttribute(appElement, kAXWindowsAttribute)
                    if !windows.isEmpty {
                        collectClockElements(from: windows, ownerPID: pid, maxDepth: 4, into: &found)
                    }
                }
            }
            if !found.isEmpty {
                return found
            }
        }
        return []
    }

    private nonisolated static func collectClockElements(
        from roots: [AXUIElement],
        ownerPID: pid_t,
        maxDepth: Int,
        into results: inout [(element: AXUIElement, quartzFrame: CGRect)]
    ) {
        var queue: [(element: AXUIElement, depth: Int)] = roots.map { ($0, 0) }
        while !queue.isEmpty {
            let (node, depth) = queue.removeFirst()
            AXUIElementSetMessagingTimeout(node, axTimeoutSeconds)
            if axStringAttribute(node, kAXIdentifierAttribute) == clockAXIdentifier,
               let frame = axFrame(of: node),
               frame.width > 0.5,
               frame.height > 0.5 {
                results.append((element: node, quartzFrame: frame))
                continue
            }
            guard depth < maxDepth else { continue }
            var nodePID: pid_t = 0
            if depth > 0, AXUIElementGetPid(node, &nodePID) == .success, nodePID != ownerPID {
                continue
            }
            for child in axElementsAttribute(node, kAXChildrenAttribute) {
                queue.append((element: child, depth: depth + 1))
            }
        }
    }

    private nonisolated static func liveClockQuartzFrames() -> [CGRect] {
        liveClockElements().map(\.quartzFrame)
    }

    /// Asks `MenuBarAgent` once over Accessibility after lifting Assessment Mode; `MenuBarAgent`
    /// answers once it has finished applying the lift.
    private nonisolated static func pingMenuBarAgent() -> Bool {
        guard AXIsProcessTrusted(),
              let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent")
                .first(where: { !$0.isTerminated }) else {
            return false
        }
        let appElement = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)
        return axElementAttribute(appElement, kAXExtrasMenuBarAttribute) != nil
    }

    /// Replays a plain left click at `quartzPoint` (Quartz global top-left coordinates) via public
    /// `CGEvent` so `MenuBarAgent` opens Notification Center; falls back to `AXPress` if needed.
    private nonisolated static func clickLiveClock(atQuartzPoint quartzPoint: CGPoint) -> Bool {
        let source = CGEventSource(stateID: .privateState)
        if let down = CGEvent(
            mouseEventSource: source,
            mouseType: .leftMouseDown,
            mouseCursorPosition: quartzPoint,
            mouseButton: .left
        ),
           let up = CGEvent(
            mouseEventSource: source,
            mouseType: .leftMouseUp,
            mouseCursorPosition: quartzPoint,
            mouseButton: .left
        ) {
            for event in [down, up] {
                event.flags = []
                event.setIntegerValueField(.mouseEventClickState, value: 1)
                event.setIntegerValueField(.eventSourceUserData, value: syntheticReplayTag)
            }
            let originalCursor = CGEvent(source: nil)?.location
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            if let originalCursor,
               hypot(originalCursor.x - quartzPoint.x, originalCursor.y - quartzPoint.y) > 2 {
                Thread.sleep(forTimeInterval: 0.005)
                CGWarpMouseCursorPosition(originalCursor)
            }
            return true
        }

        let elements = liveClockElements()
        guard let target = elements.first(where: { $0.quartzFrame.contains(quartzPoint) })?.element
            ?? elements.first?.element else {
            return false
        }
        AXUIElementSetMessagingTimeout(target, axTimeoutSeconds)
        return AXUIElementPerformAction(target, kAXPressAction as CFString) == .success
    }

    private nonisolated static func activeDisplayMinHeight() -> CGFloat {
        var count: UInt32 = 0
        if CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 {
            var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
            if CGGetActiveDisplayList(count, &displays, &count) == .success {
                if let minHeight = displays.prefix(Int(count)).map({ CGDisplayBounds($0).height }).min(),
                   minHeight > 0 {
                    return minHeight
                }
            }
        }
        return CGDisplayBounds(CGMainDisplayID()).height
    }

    private nonisolated static func liveNotificationCenterWindowIDs() -> Set<CGWindowID> {
        let ncPIDs = Set(
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
                .filter { !$0.isTerminated }
                .map(\.processIdentifier)
        )
        guard !ncPIDs.isEmpty else { return [] }
        let minHeight = activeDisplayMinHeight() * 0.45
        guard minHeight > 0,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var ids: Set<CGWindowID> = []
        for entry in list {
            guard let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  ncPIDs.contains(pid),
                  let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  layer >= 0,
                  let windowNumber = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.height >= minHeight else {
                continue
            }
            ids.insert(windowNumber)
        }
        guard !ids.isEmpty else { return [] }
        let axIDs = notificationCenterAXIdentifiers(forPIDs: ncPIDs)
        return isNotificationCenterPanelOpen(windowIDs: ids, axIdentifiers: axIDs) ? ids : []
    }

    private nonisolated static func notificationCenterAXIdentifiers(forPIDs pids: Set<pid_t>) -> [String]? {
        guard AXIsProcessTrusted() else { return nil }
        var sawReadableWindow = false
        var identifiers: [String] = []
        for pid in pids {
            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)
            let windows = axElementsAttribute(appElement, kAXWindowsAttribute)
            guard !windows.isEmpty else { continue }
            sawReadableWindow = true
            var queue: [(element: AXUIElement, depth: Int)] = windows.map { ($0, 0) }
            while !queue.isEmpty {
                let (node, depth) = queue.removeFirst()
                AXUIElementSetMessagingTimeout(node, axTimeoutSeconds)
                if let identifier = axStringAttribute(node, kAXIdentifierAttribute), !identifier.isEmpty {
                    identifiers.append(identifier)
                    if identifier == notificationCenterPanelControlIdentifier {
                        return identifiers
                    }
                }
                guard depth < 5 else { continue }
                for child in axElementsAttribute(node, kAXChildrenAttribute) {
                    queue.append((element: child, depth: depth + 1))
                }
            }
        }
        return sawReadableWindow ? identifiers : nil
    }

    private nonisolated static func axElementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &valueRef) == .success,
              let value = valueRef,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private nonisolated static func axElementsAttribute(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &valueRef) == .success,
              let value = valueRef,
              CFGetTypeID(value) == CFArrayGetTypeID(),
              let items = value as? [CFTypeRef] else {
            return []
        }
        return items.compactMap { item in
            CFGetTypeID(item) == AXUIElementGetTypeID() ? unsafeDowncast(item, to: AXUIElement.self) : nil
        }
    }

    private nonisolated static func axStringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &valueRef) == .success else {
            return nil
        }
        return valueRef as? String
    }

    private nonisolated static func axFrame(of element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(unsafeDowncast(posVal, to: AXValue.self), .cgPoint, &point),
              AXValueGetValue(unsafeDowncast(sizeVal, to: AXValue.self), .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: point, size: size)
    }
}

// MARK: - Deterministic Test & Smoke Mocks

@MainActor
public final class MockMenuBarAssessmentController: MenuBarAssessmentControlling {
    public var availableLoaded: Bool
    public var availableCompatible: Bool
    public var availableDetail: String
    public var nextError: Error?

    public private(set) var appliedAllowlists: [[String]] = []
    public private(set) var clearCallCount: Int = 0
    public private(set) var suspendCallCount: Int = 0
    public private(set) var resumeCallCount: Int = 0
    public private(set) var isActive: Bool = false
    public private(set) var isSuspended: Bool = false

    public init(
        loaded: Bool = true,
        compatible: Bool = true,
        detail: String = "Mock MenuBarClientCore ABI verified"
    ) {
        self.availableLoaded = loaded
        self.availableCompatible = compatible
        self.availableDetail = detail
    }

    public func probeAvailability() -> (loaded: Bool, compatible: Bool, detail: String) {
        (availableLoaded, availableCompatible, availableDetail)
    }

    public func applyAllowlist(bundleIDs: [String], systemItems: [NSNumber]) async -> Result<Void, Error> {
        isSuspended = false
        if let err = nextError {
            isActive = false
            clearCallCount += 1
            return .failure(err)
        }
        appliedAllowlists.append(bundleIDs)
        isActive = true
        return .success(())
    }

    public func suspendForSystemControl() {
        guard isActive else { return }
        isActive = false
        isSuspended = true
        suspendCallCount += 1
    }

    public func resumeAfterSystemControl() async -> Result<Void, Error> {
        guard isSuspended else { return .success(()) }
        resumeCallCount += 1
        isSuspended = false
        if let err = nextError {
            isActive = false
            return .failure(err)
        }
        isActive = true
        return .success(())
    }

    public func clear() {
        isActive = false
        isSuspended = false
        clearCallCount += 1
    }
}

@MainActor
public final class MockMenuBarSpacerController: MenuBarSpacerControlling {
    public private(set) var isCollapsed: Bool = false
    public private(set) var lastMajorVersion: Int?
    public private(set) var clearCallCount: Int = 0

    public init() {}

    public func setCollapsed(_ collapsed: Bool, macOSMajorVersion: Int) {
        isCollapsed = collapsed
        lastMajorVersion = macOSMajorVersion
        if !collapsed {
            clearCallCount += 1
        }
    }

    public func clear() {
        isCollapsed = false
        clearCallCount += 1
    }
}
