import AppKit
import ApplicationServices
import Darwin
import Foundation

/// Abstraction over macOS public Accessibility menu-bar discovery and invocation (`ADR-033`).
/// Zero Screen Recording permission is used; passive trust checks never trigger OS prompts.
public protocol MenuBarScanning: Sendable {
    func isAccessibilityTrusted() -> Bool
    func requestAccessibilityTrust() -> Bool
    func runningApplicationBundleIDs() -> Set<String>
    func scanMenuBarItems() async -> [MenuBarItemEntry]
    func triggerItem(_ item: MenuBarItemEntry) async -> Bool
    /// Read-only inspection of Apple system menu bar indicators for Settings guidance (`MB-P4-02`).
    /// Implementations must NEVER mutate, hide, or invoke `AXPress` on system items.
    func scanSystemIndicatorsReadOnly() async -> [MenuBarSystemIndicatorEntry]
}

public extension MenuBarScanning {
    func scanSystemIndicatorsReadOnly() async -> [MenuBarSystemIndicatorEntry] {
        []
    }
}

/// Live public-API `AXUIElement` menu-bar scanner (`AXExtrasMenuBar` + `MenuBarAgent` slot tree).
/// Uses a `0.25 s` per-element IPC timeout and bounded parallelism so slow third-party apps never stall scans.
/// Apple system processes (`com.apple.*`) and WeavePivot itself are excluded from user-facing results.
public final class LiveAXMenuBarScanner: MenuBarScanning, Sendable {
    private static let axTimeoutSeconds: Float = 0.25
    private static let maxConcurrentLanes = 8
    private static let maxSlotWalkDepth = 5
    private static let slotWalkBudgetSeconds: TimeInterval = 0.75

    private struct CandidateApp: Sendable {
        let pid: pid_t
        let bundleID: String
        let appName: String
        let bundlePath: String?
    }

    private struct AgentSlotInfo: Sendable {
        let pid: pid_t
        let label: String?
        let isOverflowed: Bool
    }

    private struct DisplayMenuBarBounds: Sendable {
        /// Display bounds converted into Quartz global coordinates (origin top-left of primary screen, +Y downward).
        let quartzFrame: CGRect
        /// Screen-local X offset where the right side of a physical notch ends (`0` on non-notched displays).
        let notchRightLocalX: CGFloat
    }

    public init() {}

    public func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public func requestAccessibilityTrust() -> Bool {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: kCFBooleanTrue as AnyObject] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public func runningApplicationBundleIDs() -> Set<String> {
        let apps = NSWorkspace.shared.runningApplications
        var result = Set<String>()
        result.reserveCapacity(apps.count)
        for app in apps {
            if let bid = app.bundleIdentifier, !bid.isEmpty {
                result.insert(bid)
            }
        }
        return result
    }

    public func scanMenuBarItems() async -> [MenuBarItemEntry] {
        guard AXIsProcessTrusted() else { return [] }

        let ownBundleID = Bundle.main.bundleIdentifier ?? ""
        let candidates: [CandidateApp] = NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated,
                  let bundleID = app.bundleIdentifier,
                  !bundleID.isEmpty,
                  bundleID != ownBundleID,
                  !MenuBarAllowlist.isAppleProcess(bundleID) else {
                return nil
            }
            let appName = app.localizedName ?? bundleID
            return CandidateApp(
                pid: app.processIdentifier,
                bundleID: bundleID,
                appName: appName,
                bundlePath: app.bundleURL?.path
            )
        }
        let candidatesByPID = Dictionary(uniqueKeysWithValues: candidates.map { ($0.pid, $0) })

        let displays = await MainActor.run {
            Self.captureDisplayMenuBarBounds()
        }

        // Run the MenuBarAgent slot walk in parallel with the 8-lane AXExtrasMenuBar sweep.
        // Recording every non-agent ownerPID inside MenuBarAgent catches items that are folded behind
        // macOS's overflow arrow/notch as well as Electron/SwiftUI apps whose own AXExtrasMenuBar is empty.
        async let agentSlotsTask = Task.detached(priority: .userInitiated) {
            Self.scanMenuBarAgentSlots(displays: displays)
        }.value

        async let extrasItemsTask = Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: [MenuBarItemEntry].self, returning: [MenuBarItemEntry].self) { group in
                var iterator = candidates.makeIterator()
                var collected: [MenuBarItemEntry] = []

                func enqueueNext() {
                    guard let next = iterator.next() else { return }
                    group.addTask {
                        Self.inspectAppExtras(
                            candidate: next,
                            displays: displays
                        )
                    }
                }

                for _ in 0..<Self.maxConcurrentLanes {
                    enqueueNext()
                }
                while let batch = await group.next() {
                    collected.append(contentsOf: batch)
                    enqueueNext()
                }
                return collected
            }
        }.value

        let agentSlots = await agentSlotsTask
        let extrasItems = await extrasItemsTask

        var discoveredPIDs = Set<pid_t>()
        var discoveredBundleIDs = Set<String>()
        var merged: [MenuBarItemEntry] = []
        merged.reserveCapacity(extrasItems.count + agentSlots.count)

        for item in extrasItems {
            discoveredPIDs.insert(item.pid)
            discoveredBundleIDs.insert(item.bundleID)
            let slotOverflow = agentSlots[item.pid]?.isOverflowed ?? false
            if slotOverflow && !item.isOverflowed {
                merged.append(
                    MenuBarItemEntry(
                        id: item.id,
                        bundleID: item.bundleID,
                        appName: item.appName,
                        appBundlePath: item.appBundlePath,
                        itemTitle: item.itemTitle,
                        pid: item.pid,
                        isOverflowed: true,
                        isSystemApp: item.isSystemApp,
                        itemIndex: item.itemIndex
                    )
                )
            } else {
                merged.append(item)
            }
        }

        // Synthesize entries for apps present in MenuBarAgent's slot tree whose AXExtrasMenuBar returned empty.
        for (slotPID, slot) in agentSlots where !discoveredPIDs.contains(slotPID) {
            guard let resolved = Self.resolveCandidate(
                forPID: slotPID,
                candidatesByPID: candidatesByPID,
                ownBundleID: ownBundleID
            ) else {
                continue
            }
            guard !discoveredBundleIDs.contains(resolved.bundleID) else { continue }
            discoveredPIDs.insert(slotPID)
            discoveredBundleIDs.insert(resolved.bundleID)
            merged.append(
                MenuBarItemEntry(
                    id: "\(resolved.bundleID)#0",
                    bundleID: resolved.bundleID,
                    appName: resolved.appName,
                    appBundlePath: resolved.bundlePath,
                    itemTitle: slot.label ?? resolved.appName,
                    pid: slotPID,
                    isOverflowed: slot.isOverflowed,
                    isSystemApp: false,
                    itemIndex: 0
                )
            )
        }

        return merged.sorted { lhs, rhs in
            let nameOrder = lhs.appName.localizedCaseInsensitiveCompare(rhs.appName)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.itemIndex < rhs.itemIndex
        }
    }

    /// Read-only scan of Apple system indicators currently occupying top menu bar width (`MB-P4-02`).
    /// Strictly calls `AXUIElementCopyAttributeValue` ONLY — never triggers actions or mutates any system process.
    public func scanSystemIndicatorsReadOnly() async -> [MenuBarSystemIndicatorEntry] {
        guard AXIsProcessTrusted() else { return [] }

        let systemHosts: [(pid: pid_t, bundleID: String, appName: String)] = await MainActor.run {
            let excludedHosts: Set<String> = [
                "com.apple.MenuBarAgent",
                "com.apple.WindowServer",
                "com.apple.dock",
                "com.apple.finder",
                "com.apple.loginwindow",
            ]
            return NSWorkspace.shared.runningApplications.compactMap { app in
                guard !app.isTerminated,
                      let bundleID = app.bundleIdentifier,
                      !bundleID.isEmpty,
                      MenuBarAllowlist.isAppleProcess(bundleID),
                      !excludedHosts.contains(bundleID) else {
                    return nil
                }
                return (
                    pid: app.processIdentifier,
                    bundleID: bundleID,
                    appName: app.localizedName ?? bundleID
                )
            }
        }

        return await Task.detached(priority: .utility) {
            let controlCenterManagedHosts: Set<String> = [
                "com.apple.controlcenter",
                "com.apple.Spotlight",
                "com.apple.Siri",
                "com.apple.TextInputMenuAgent",
                "com.apple.SystemUIServer",
                "com.apple.WeatherMenu",
            ]
            var rawEntries: [(minX: CGFloat, entry: MenuBarSystemIndicatorEntry)] = []
            for host in systemHosts {
                let appElement = AXUIElementCreateApplication(host.pid)
                AXUIElementSetMessagingTimeout(appElement, Self.axTimeoutSeconds)

                guard let barElement = Self.axElementAttribute(appElement, kAXExtrasMenuBarAttribute) else {
                    continue
                }
                AXUIElementSetMessagingTimeout(barElement, Self.axTimeoutSeconds)

                let children = Self.axElementsAttribute(barElement, kAXChildrenAttribute)
                guard !children.isEmpty else {
                    continue
                }

                let isControlCenter = controlCenterManagedHosts.contains(host.bundleID)
                for (idx, child) in children.enumerated() {
                    AXUIElementSetMessagingTimeout(child, Self.axTimeoutSeconds)
                    let frame = Self.axFrame(for: child)
                    if let frame, frame.width <= 0.5 {
                        continue
                    }
                    let label = Self.axLabel(for: child) ?? host.appName
                    let widthPts = frame.map { max(1, Int($0.width.rounded())) }
                    let entry = MenuBarSystemIndicatorEntry(
                        id: "\(host.bundleID)#\(idx)",
                        bundleID: host.bundleID,
                        displayName: label,
                        widthPoints: widthPts,
                        isControlCenterManaged: isControlCenter
                    )
                    rawEntries.append((minX: frame?.minX ?? .greatestFiniteMagnitude, entry: entry))
                }
            }

            return rawEntries
                .sorted { lhs, rhs in
                    if lhs.minX != rhs.minX {
                        return lhs.minX < rhs.minX
                    }
                    return lhs.entry.displayName.localizedCaseInsensitiveCompare(rhs.entry.displayName) == .orderedAscending
                }
                .map(\.entry)
        }.value
    }

    public func triggerItem(_ item: MenuBarItemEntry) async -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let resolvedItem: MenuBarItemEntry = await MainActor.run {
            let existingRunning = item.pid > 0
                ? NSRunningApplication(processIdentifier: item.pid).flatMap { $0.isTerminated ? nil : $0 }
                : nil
            let liveApp = existingRunning
                ?? NSRunningApplication.runningApplications(withBundleIdentifier: item.bundleID)
                    .first(where: { !$0.isTerminated })
            guard let liveApp, liveApp.processIdentifier != item.pid else {
                return item
            }
            return MenuBarItemEntry(
                id: item.id,
                bundleID: item.bundleID,
                appName: item.appName,
                appBundlePath: item.appBundlePath ?? liveApp.bundleURL?.path,
                itemTitle: item.itemTitle,
                pid: liveApp.processIdentifier,
                isOverflowed: item.isOverflowed,
                isSystemApp: item.isSystemApp,
                itemIndex: item.itemIndex
            )
        }

        let pressedViaAX = await Task.detached(priority: .userInitiated) {
            guard resolvedItem.pid > 0 else { return false }
            if Self.pressViaAppExtras(resolvedItem) {
                return true
            }
            return Self.pressViaMenuBarAgentSlot(pid: resolvedItem.pid)
        }.value

        if pressedViaAX {
            return true
        }

        // Graceful fallback for Electron/SwiftUI status items that do not respond to AXPress:
        // surface the owning application directly so clicking an app in 敛星 remains responsive.
        return await MainActor.run {
            let app = (resolvedItem.pid > 0
                ? NSRunningApplication(processIdentifier: resolvedItem.pid).flatMap { $0.isTerminated ? nil : $0 }
                : nil)
                ?? NSRunningApplication.runningApplications(withBundleIdentifier: resolvedItem.bundleID)
                    .first(where: { !$0.isTerminated })
            guard let app else {
                return false
            }
            return app.activate()
        }
    }

    // MARK: - Private AX Helpers

    private static func pressViaAppExtras(_ item: MenuBarItemEntry) -> Bool {
        let appElement = AXUIElementCreateApplication(item.pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

        guard let barElement = axElementAttribute(appElement, kAXExtrasMenuBarAttribute) else {
            return false
        }
        AXUIElementSetMessagingTimeout(barElement, axTimeoutSeconds)

        let children = axElementsAttribute(barElement, kAXChildrenAttribute)
        guard !children.isEmpty else {
            return false
        }

        let target: AXUIElement
        if item.itemIndex >= 0 && item.itemIndex < children.count {
            target = children[item.itemIndex]
        } else if let matched = children.first(where: { axLabel(for: $0) == item.itemTitle }) {
            target = matched
        } else {
            target = children[0]
        }

        AXUIElementSetMessagingTimeout(target, axTimeoutSeconds)
        return AXUIElementPerformAction(target, kAXPressAction as CFString) == .success
    }

    private static func pressViaMenuBarAgentSlot(pid targetPID: pid_t) -> Bool {
        guard let agentApp = menuBarAgentApplication() else { return false }
        let agentPID = agentApp.processIdentifier
        let deadline = Date().addingTimeInterval(slotWalkBudgetSeconds)
        let root = AXUIElementCreateApplication(agentPID)
        AXUIElementSetMessagingTimeout(root, axTimeoutSeconds)

        let roots = axElementsAttribute(root, kAXWindowsAttribute)

        var matchedElement: AXUIElement?
        func find(_ element: AXUIElement, depth: Int) {
            guard matchedElement == nil, depth <= maxSlotWalkDepth, Date() < deadline else { return }
            AXUIElementSetMessagingTimeout(element, axTimeoutSeconds)

            var ownerPID: pid_t = 0
            if AXUIElementGetPid(element, &ownerPID) == .success, ownerPID == targetPID {
                matchedElement = element
                return
            }

            guard depth < maxSlotWalkDepth else { return }
            let children = axElementsAttribute(element, kAXChildrenAttribute)
            for child in children {
                guard matchedElement == nil, Date() < deadline else { break }
                find(child, depth: depth + 1)
            }
        }

        for r in roots {
            find(r, depth: 0)
            if matchedElement != nil { break }
        }
        guard let element = matchedElement else { return false }
        AXUIElementSetMessagingTimeout(element, axTimeoutSeconds)
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    private static func inspectAppExtras(
        candidate: CandidateApp,
        displays: [DisplayMenuBarBounds]
    ) -> [MenuBarItemEntry] {
        let appElement = AXUIElementCreateApplication(candidate.pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

        guard let barElement = axElementAttribute(appElement, kAXExtrasMenuBarAttribute) else {
            return []
        }
        AXUIElementSetMessagingTimeout(barElement, axTimeoutSeconds)

        let children = axElementsAttribute(barElement, kAXChildrenAttribute)
        guard !children.isEmpty else {
            return []
        }

        var entries: [MenuBarItemEntry] = []
        entries.reserveCapacity(children.count)

        for (idx, child) in children.enumerated() {
            AXUIElementSetMessagingTimeout(child, axTimeoutSeconds)
            let label = axLabel(for: child) ?? candidate.appName
            let frame = axFrame(for: child)
            let geometricallyOccluded = isFrameOccluded(frame, displays: displays)

            entries.append(
                MenuBarItemEntry(
                    id: "\(candidate.bundleID)#\(idx)",
                    bundleID: candidate.bundleID,
                    appName: candidate.appName,
                    appBundlePath: candidate.bundlePath,
                    itemTitle: label,
                    pid: candidate.pid,
                    isOverflowed: geometricallyOccluded,
                    isSystemApp: false,
                    itemIndex: idx
                )
            )
        }
        return entries
    }

    /// Walks `MenuBarAgent` AX windows down to `maxSlotWalkDepth` within `slotWalkBudgetSeconds`
    /// and collects EVERY non-agent `ownerPID` slot (visible, folded, or Electron/SwiftUI-hosted).
    private static func scanMenuBarAgentSlots(
        displays: [DisplayMenuBarBounds]
    ) -> [pid_t: AgentSlotInfo] {
        guard let agentApp = menuBarAgentApplication() else {
            return [:]
        }

        let agentPID = agentApp.processIdentifier
        let deadline = Date().addingTimeInterval(slotWalkBudgetSeconds)
        let root = AXUIElementCreateApplication(agentPID)
        AXUIElementSetMessagingTimeout(root, axTimeoutSeconds)

        var rootElements = axElementsAttribute(root, kAXWindowsAttribute)
        if rootElements.isEmpty {
            rootElements = axElementsAttribute(root, kAXChildrenAttribute)
        }
        guard !rootElements.isEmpty else { return [:] }

        var slots: [pid_t: AgentSlotInfo] = [:]
        func walk(_ element: AXUIElement, depth: Int) {
            guard depth <= maxSlotWalkDepth, Date() < deadline else { return }
            AXUIElementSetMessagingTimeout(element, axTimeoutSeconds)

            var ownerPID: pid_t = 0
            if AXUIElementGetPid(element, &ownerPID) == .success,
               ownerPID > 0,
               ownerPID != agentPID {
                let frame = axFrame(for: element)
                let label = axLabel(for: element)
                let occluded = frame.map {
                    isFrameOccluded($0, displays: displays)
                } ?? false

                if let existing = slots[ownerPID] {
                    slots[ownerPID] = AgentSlotInfo(
                        pid: ownerPID,
                        label: existing.label ?? label,
                        isOverflowed: existing.isOverflowed || occluded
                    )
                } else {
                    slots[ownerPID] = AgentSlotInfo(
                        pid: ownerPID,
                        label: label,
                        isOverflowed: occluded
                    )
                }
                // Once we cross into an owning app's status-item subtree, do not recurse into its internals.
                return
            }

            guard depth < maxSlotWalkDepth else { return }
            let children = axElementsAttribute(element, kAXChildrenAttribute)
            for child in children {
                guard Date() < deadline else { break }
                walk(child, depth: depth + 1)
            }
        }

        for rootElement in rootElements {
            guard Date() < deadline else { break }
            walk(rootElement, depth: 0)
        }
        return slots
    }

    private static func menuBarAgentApplication() -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == "com.apple.MenuBarAgent" || $0.localizedName == "MenuBarAgent"
        }
    }

    private static func resolveCandidate(
        forPID pid: pid_t,
        candidatesByPID: [pid_t: CandidateApp],
        ownBundleID: String
    ) -> CandidateApp? {
        if let direct = candidatesByPID[pid] {
            return direct
        }
        if let app = NSRunningApplication(processIdentifier: pid),
           !app.isTerminated,
           let bid = app.bundleIdentifier,
           !bid.isEmpty {
            guard bid != ownBundleID, !MenuBarAllowlist.isAppleProcess(bid) else { return nil }
            return CandidateApp(
                pid: pid,
                bundleID: bid,
                appName: app.localizedName ?? bid,
                bundlePath: app.bundleURL?.path
            )
        }

        // Fallback for helper sub-processes hosted inside an enclosing `.app` bundle.
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        guard pathLen > 0 else { return nil }
        let rawPath = pathBuffer.withUnsafeBufferPointer { buf -> String in
            guard let base = buf.baseAddress else { return "" }
            return String(cString: base)
        }
        guard let enclosingAppPath = enclosingTopLevelAppPath(forExecutablePath: rawPath),
              let bundle = Bundle(path: enclosingAppPath),
              let bid = bundle.bundleIdentifier,
              !bid.isEmpty,
              bid != ownBundleID,
              !MenuBarAllowlist.isAppleProcess(bid) else {
            return nil
        }
        let displayName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? URL(fileURLWithPath: enclosingAppPath).deletingPathExtension().lastPathComponent
        return CandidateApp(
            pid: pid,
            bundleID: bid,
            appName: displayName,
            bundlePath: enclosingAppPath
        )
    }

    private static func enclosingTopLevelAppPath(forExecutablePath path: String) -> String? {
        let components = URL(fileURLWithPath: path).pathComponents
        for idx in components.indices where components[idx].hasSuffix(".app") {
            let prefix = components[0...idx]
            return NSString.path(withComponents: Array(prefix))
        }
        return nil
    }

    @MainActor
    private static func captureDisplayMenuBarBounds() -> [DisplayMenuBarBounds] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return [] }
        let primaryScreen = screens.first(where: { $0.frame.origin == .zero }) ?? screens[0]
        let primaryHeight = primaryScreen.frame.height
        return screens.map { screen in
            let appKitFrame = screen.frame
            let quartzFrame = CGRect(
                x: appKitFrame.minX,
                y: primaryHeight - appKitFrame.maxY,
                width: appKitFrame.width,
                height: appKitFrame.height
            )
            let notchRightLocalX: CGFloat
            if screen.auxiliaryTopLeftArea != nil,
               let rightArea = screen.auxiliaryTopRightArea {
                notchRightLocalX = max(0, rightArea.minX - appKitFrame.minX)
            } else {
                notchRightLocalX = 0
            }
            return DisplayMenuBarBounds(
                quartzFrame: quartzFrame,
                notchRightLocalX: notchRightLocalX
            )
        }
    }

    private static func isFrameOccluded(
        _ frame: CGRect?,
        displays: [DisplayMenuBarBounds]
    ) -> Bool {
        guard let frame else { return false }
        if frame.width <= 1.0 {
            return true
        }
        guard !displays.isEmpty else {
            return frame.maxX <= 1.0 || frame.minY < -2.0
        }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard let display = displays.first(where: { $0.quartzFrame.contains(center) })
            ?? displays.first(where: { $0.quartzFrame.intersects(frame) }) else {
            return true
        }
        let localMinX = frame.minX - display.quartzFrame.minX
        let localMaxX = frame.maxX - display.quartzFrame.minX
        let localMinY = frame.minY - display.quartzFrame.minY
        return localMaxX <= 1.0
            || localMinY < -2.0
            || localMinX >= display.quartzFrame.width
            || (display.notchRightLocalX > 0 && localMinX < display.notchRightLocalX)
    }

    private static func axLabel(for element: AXUIElement) -> String? {
        for attr in [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] {
            var valueRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, attr as CFString, &valueRef) == .success,
               let text = valueRef as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return nil
    }

    private static func axElementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &valueRef) == .success,
              let value = valueRef,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func axElementsAttribute(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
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

    private static func axFrame(for element: AXUIElement) -> CGRect? {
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

/// Deterministic offline scanner for unit tests and `--smoke` runs (zero TCC prompts, zero AX IPC).
public final class MockMenuBarScanner: MenuBarScanning, @unchecked Sendable {
    private let lock = NSLock()
    private var _trusted: Bool
    private var _items: [MenuBarItemEntry]
    private var _runningBundleIDs: Set<String>
    private var _systemIndicators: [MenuBarSystemIndicatorEntry]
    private var _triggeredItemIDs: [String] = []
    private var _requestTrustCallCount: Int = 0

    public init(
        trusted: Bool = true,
        items: [MenuBarItemEntry] = MockMenuBarScanner.sampleItems(),
        runningBundleIDs: Set<String>? = nil,
        systemIndicators: [MenuBarSystemIndicatorEntry] = []
    ) {
        self._trusted = trusted
        self._items = items
        self._runningBundleIDs = runningBundleIDs ?? Set(items.map(\.bundleID))
        self._systemIndicators = systemIndicators
    }

    public static func sampleItems() -> [MenuBarItemEntry] {
        [
            MenuBarItemEntry(
                id: "com.raycast.macos#0",
                bundleID: "com.raycast.macos",
                appName: "Raycast",
                itemTitle: "Raycast",
                pid: 4101,
                isOverflowed: true,
                isSystemApp: false,
                itemIndex: 0
            ),
            MenuBarItemEntry(
                id: "com.docker.docker#0",
                bundleID: "com.docker.docker",
                appName: "Docker Desktop",
                itemTitle: "Docker Desktop",
                pid: 4102,
                isOverflowed: true,
                isSystemApp: false,
                itemIndex: 0
            ),
            MenuBarItemEntry(
                id: "com.1password.1password#0",
                bundleID: "com.1password.1password",
                appName: "1Password",
                itemTitle: "1Password",
                pid: 4103,
                isOverflowed: false,
                isSystemApp: false,
                itemIndex: 0
            ),
            MenuBarItemEntry(
                id: "com.apple.controlcenter#0",
                bundleID: "com.apple.controlcenter",
                appName: "Control Center",
                itemTitle: "Control Center",
                pid: 4104,
                isOverflowed: false,
                isSystemApp: true,
                itemIndex: 0
            ),
        ]
    }

    public func isAccessibilityTrusted() -> Bool {
        lock.withLock { _trusted }
    }

    public func requestAccessibilityTrust() -> Bool {
        lock.withLock {
            _requestTrustCallCount += 1
            return _trusted
        }
    }

    public func runningApplicationBundleIDs() -> Set<String> {
        lock.withLock { _runningBundleIDs }
    }

    public func scanMenuBarItems() async -> [MenuBarItemEntry] {
        lock.withLock { _trusted ? _items : [] }
    }

    public func scanSystemIndicatorsReadOnly() async -> [MenuBarSystemIndicatorEntry] {
        lock.withLock { _trusted ? _systemIndicators : [] }
    }

    public func setSystemIndicators(_ indicators: [MenuBarSystemIndicatorEntry]) {
        lock.withLock { _systemIndicators = indicators }
    }

    public func triggerItem(_ item: MenuBarItemEntry) async -> Bool {
        lock.withLock {
            guard _trusted else { return false }
            _triggeredItemIDs.append(item.id)
            return true
        }
    }

    public func setTrusted(_ trusted: Bool) {
        lock.withLock { _trusted = trusted }
    }

    public func setItems(_ items: [MenuBarItemEntry], runningBundleIDs: Set<String>? = nil) {
        lock.withLock {
            _items = items
            _runningBundleIDs = runningBundleIDs ?? Set(items.map(\.bundleID))
        }
    }

    public func triggeredItemIDs() -> [String] {
        lock.withLock { _triggeredItemIDs }
    }

    public func requestTrustCallCount() -> Int {
        lock.withLock { _requestTrustCallCount }
    }
}
