import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

/// Pure parabolic catenary & scroll/knot geometry engine for the Golden Weft (`金纬`, `ADR-021`, `CLP-13`/`CLP-14`).
/// Zero AppKit view dependency so all layout, knot placement, scrolling, and fade math stays 100% unit-testable.
public enum WeaveWeftLayout {
    public static let ropeTop: CGFloat = 10
    public static let pinAbove: CGFloat = 9.5
    public static let cardFrameInset: CGFloat = 6
    public static let cardCornerRadius: CGFloat = 16

    public static func photoMaxHeight(size: WeaveWeftSize) -> CGFloat {
        (104 * size.scale).rounded()
    }

    public static func cardWidth(size: WeaveWeftSize) -> CGFloat {
        (152 * size.scale).rounded()
    }

    static func isCardFullyVisible(centerX: CGFloat, in bounds: ClosedRange<CGFloat>, size: WeaveWeftSize) -> Bool {
        let halfWidth = cardWidth(size: size) / 2
        return bounds.contains(centerX - halfWidth) && bounds.contains(centerX + halfWidth)
    }

    public static func spacing(size: WeaveWeftSize) -> CGFloat {
        cardWidth(size: size) + 22
    }

    public static func panelHeight(size: WeaveWeftSize, searchVisible: Bool) -> CGFloat {
        photoMaxHeight(size: size) + 104 + (searchVisible ? 48 : 0)
    }

    /// Graceful shallow catenary sag spanning the display width.
    public static func sag(width: CGFloat) -> CGFloat {
        min(28, max(0, width) * 0.016)
    }

    /// Vertical Y coordinate along the golden weft cord at horizontal position `x`.
    /// When `flat` is `true`, returns a level top rail (`ropeTop`) instead of a parabolic catenary.
    public static func ropeY(x: CGFloat, width: CGFloat, flat: Bool = false) -> CGFloat {
        guard width > 0, !flat else { return ropeTop }
        let f = min(1.2, max(-0.2, x / width))
        return ropeTop + 4 * sag(width: width) * f * (1 - f)
    }

    /// Maximum cards comfortably visible side-by-side without crowding edges.
    public static func visibleCapacity(width: CGFloat, size: WeaveWeftSize) -> Int {
        let usable = max(cardWidth(size: size), width - 160)
        return max(1, Int(floor(usable / spacing(size: size))))
    }

    /// Whether pinned items stay anchored left of the Weave Knot while loose items scroll behind them.
    public static func anchorsPinned(pinnedCount: Int, visibleCapacity: Int) -> Bool {
        pinnedCount > 0 && pinnedCount < max(2, visibleCapacity - 1)
    }

    /// Horizontal center X of item `index` along the Golden Weft (`pinnedCount` items lead on the left).
    public static func itemX(
        index: Int,
        count: Int,
        width: CGFloat,
        size: WeaveWeftSize,
        scrollOffset: CGFloat,
        pinnedCount: Int
    ) -> CGFloat {
        let visible = visibleCapacity(width: width, size: size)
        let step = spacing(size: size)
        if count > visible {
            let newest = width / 2 + CGFloat(visible - 1) * step / 2
            if anchorsPinned(pinnedCount: pinnedCount, visibleCapacity: visible), index < pinnedCount {
                return newest - CGFloat(visible - 1 - index) * step
            }
            return newest - CGFloat(count - 1 - index) * step + scrollOffset
        }
        let gaps = CGFloat(max(count - 1, 0))
        let compactStep = gaps > 0 ? min(step, max(0, width - 190) / gaps) : step
        return width / 2 - gaps * compactStep / 2 + CGFloat(index) * compactStep
    }

    /// Maximum horizontal scroll offset (bringing older loose items rightward into view).
    public static func maxScrollOffset(count: Int, width: CGFloat, size: WeaveWeftSize, pinnedCount: Int) -> CGFloat {
        let visible = visibleCapacity(width: width, size: size)
        guard count > visible else { return 0 }
        let anchored = anchorsPinned(pinnedCount: pinnedCount, visibleCapacity: visible) ? pinnedCount : 0
        let looseVisible = max(1, visible - anchored)
        let looseTotal = max(0, count - anchored)
        return CGFloat(max(0, looseTotal - looseVisible)) * spacing(size: size)
    }

    /// Horizontal position of the traditional Weave Knot (`同心织结`) separating pinned (left) and loose (right) items.
    public static func knotX(
        pinnedCount: Int,
        totalCount: Int,
        width: CGFloat,
        size: WeaveWeftSize,
        scrollOffset: CGFloat
    ) -> CGFloat? {
        guard pinnedCount > 0 else { return nil }
        let lastPinned = pinnedCount - 1
        let visible = visibleCapacity(width: width, size: size)
        let step = spacing(size: size)
        let lastX = itemX(index: lastPinned, count: totalCount, width: width, size: size, scrollOffset: scrollOffset, pinnedCount: pinnedCount)
        if totalCount > visible && anchorsPinned(pinnedCount: pinnedCount, visibleCapacity: visible) {
            return lastX + step / 2
        }
        if pinnedCount < totalCount {
            let nextX = itemX(index: pinnedCount, count: totalCount, width: width, size: size, scrollOffset: scrollOffset, pinnedCount: pinnedCount)
            return (lastX + nextX) / 2
        }
        return lastX + step / 2
    }

    /// Active horizontal visibility bounds for scrolling loose items.
    public static func looseScrollBounds(
        pinnedCount: Int,
        totalCount: Int,
        width: CGFloat,
        size: WeaveWeftSize,
        scrollOffset: CGFloat
    ) -> ClosedRange<CGFloat>? {
        let visible = visibleCapacity(width: width, size: size)
        guard totalCount > visible else { return nil }
        let anchored = anchorsPinned(pinnedCount: pinnedCount, visibleCapacity: visible)
        let start = anchored ? (knotX(pinnedCount: pinnedCount, totalCount: totalCount, width: width, size: size, scrollOffset: scrollOffset) ?? 0) : 0
        return min(start, width)...width
    }

    /// Computes proportional photo content size inside a hanging glass card.
    public static func fittedContentSize(for naturalSize: CGSize, size: WeaveWeftSize) -> CGSize {
        let maxW = cardWidth(size: size) - cardFrameInset * 2 - 6
        let maxH = photoMaxHeight(size: size)
        guard naturalSize.width > 0, naturalSize.height > 0 else {
            return CGSize(width: maxW, height: maxH)
        }
        let ratio = min(maxW / naturalSize.width, maxH / naturalSize.height)
        return CGSize(
            width: max(68, (naturalSize.width * ratio).rounded()),
            height: max(54, (naturalSize.height * ratio).rounded())
        )
    }
}

/// The hanging cards are evenly spaced once the cord overflows. A scroll step then
/// changes only the mounted indices near the viewport and the presentation of those cards.
struct WeftTrackLayout: Equatable {
    let count: Int
    let width: CGFloat
    let size: WeaveWeftSize
    let pinnedCount: Int
    let isFlat: Bool
    let scrollBounds: ClosedRange<CGFloat>?
    let anchoredCount: Int
    let hasOverflow: Bool
    let cardWidth: CGFloat
    let spacing: CGFloat

    init(count: Int, width: CGFloat, size: WeaveWeftSize, pinnedCount: Int, isFlat: Bool, isSearchActive: Bool) {
        self.count = count
        self.width = width
        self.size = size
        self.pinnedCount = pinnedCount
        self.isFlat = isFlat
        cardWidth = WeaveWeftLayout.cardWidth(size: size)
        spacing = WeaveWeftLayout.spacing(size: size)
        let capacity = WeaveWeftLayout.visibleCapacity(width: width, size: size)
        hasOverflow = count > capacity
        anchoredCount = hasOverflow && WeaveWeftLayout.anchorsPinned(pinnedCount: pinnedCount, visibleCapacity: capacity)
            ? pinnedCount : 0
        scrollBounds = isSearchActive ? 0...width : WeaveWeftLayout.looseScrollBounds(
            pinnedCount: pinnedCount, totalCount: count, width: width, size: size, scrollOffset: 0
        )
    }

    func movesWithScroll(_ index: Int) -> Bool {
        hasOverflow && index >= anchoredCount
    }

    func unscrolledCenterX(at index: Int) -> CGFloat {
        WeaveWeftLayout.itemX(
            index: index, count: count, width: width, size: size, scrollOffset: 0, pinnedCount: pinnedCount
        )
    }

    /// Keep the same identities mounted across each whole spacing of input, with the old
    /// overscan margin at both ends for the entire interval.
    func retainedIndices(in windowStep: Int) -> [Int] {
        let margin = cardWidth + 140
        return indices(in: (-margin - spacing)...(width + margin), at: CGFloat(windowStep) * spacing)
    }

    /// Include partly visible cards and one adjacent card so sway can continue across an edge.
    func nearbyIndices(at offset: CGFloat) -> [Int] {
        let start = scrollBounds?.lowerBound ?? 0
        return indices(in: (start - cardWidth)...(width + cardWidth), at: offset)
    }

    private func indices(in centerRange: ClosedRange<CGFloat>, at offset: CGFloat) -> [Int] {
        guard hasOverflow else { return Array(0..<count) }
        let firstCenter = unscrolledCenterX(at: anchoredCount) + offset
        let first = max(anchoredCount, anchoredCount + Int(ceil((centerRange.lowerBound - firstCenter) / spacing)))
        let last = min(count - 1, anchoredCount + Int(floor((centerRange.upperBound - firstCenter) / spacing)))
        let loose = first <= last ? Array(first...last) : []
        return Array(0..<anchoredCount) + loose
    }
}

/// Reversible Golden Weft actions recorded for `⌘Z` undo (`CLP-15`).
public enum WeaveWeftUndoAction: Equatable, Sendable {
    case toggledPin(assetID: UUID, previousPinned: Bool)
    case hiddenFromWeft(assetIDs: [UUID])
}

/// Pure ordering & filtering logic for items hanging on the Golden Weft (`CLP-14`, `CLP-16`).
public enum WeaveWeftCatalog {
    /// Orders pinned items on the left (oldest-to-newest or recency) followed by loose items with newest on the right.
    public static func orderedItems(
        from assets: [WeaveAsset],
        hiddenIDs: Set<UUID>,
        searchQuery: String,
        mistEnabled: Bool,
        isSearchActive: Bool = false,
        selectedBoardID: UUID? = nil,
        maxLooseCount: Int = 24
    ) -> (items: [WeaveAsset], pinnedCount: Int) {
        let unhidden = assets.filter { !hiddenIDs.contains($0.id) }
        let visible: [WeaveAsset] = if !mistEnabled, let boardID = selectedBoardID {
            unhidden.filter { $0.boardIDs.contains(boardID) }
        } else {
            unhidden
        }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if isSearchActive || !trimmed.isEmpty {
            let matches = visible.filter { asset in
                guard !trimmed.isEmpty else { return true }
                if mistEnabled {
                    return asset.kind.rawValue.lowercased().contains(trimmed)
                }
                let haystack = [
                    asset.customAlias ?? "",
                    asset.tags.joined(separator: " "),
                    asset.defaultDisplayTitle,
                    asset.defaultSearchableText,
                    asset.readableText ?? "",
                    asset.ocrText ?? "",
                    asset.detectedQRPayloads.joined(separator: "\n"),
                    asset.sourceBundleID ?? ""
                ].joined(separator: "\n")
                if haystack.lowercased().contains(trimmed) {
                    return true
                }
                return ClipboardPinyinHelper.matchesPinyin(query: trimmed, in: haystack)
            }
            let ranked = matches.sorted { left, right in
                if !mistEnabled && !trimmed.isEmpty {
                    let lRank = aliasRank(for: left, needle: trimmed)
                    let rRank = aliasRank(for: right, needle: trimmed)
                    if lRank != rRank { return lRank < rRank }
                }
                if left.updatedAt != right.updatedAt { return left.updatedAt > right.updatedAt }
                return left.id.uuidString < right.id.uuidString
            }
            // Keep the most relevant/recent matches, with rank #1 card on the right.
            return (Array(ranked.prefix(16).reversed()), 0)
        }

        let pinned = visible
            .filter(\.isPinnedInClipboard)
            .sorted { $0.updatedAt < $1.updatedAt }
        let loose = visible
            .filter { !$0.isPinnedInClipboard }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(maxLooseCount)
            .reversed()
        return (pinned + Array(loose), pinned.count)
    }

    private static func aliasRank(for asset: WeaveAsset, needle: String) -> Int {
        guard let alias = asset.customAlias?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !alias.isEmpty else { return 2 }
        if alias == needle { return 0 }
        if alias.hasPrefix(needle) { return 1 }
        return 2
    }
}

/// Public-API full-screen Space detector so hovering top edge in full-screen apps never intrudes (`ADR-021`, `CLP-12`/`CLP-13`, `MT-14`).
@MainActor
public enum WeaveWeftFullScreenDetector {
    /// Pure geometric evaluation extracted for deterministic unit testing across notched & non-notched displays.
    public static func evaluateFullScreen(
        screenFrame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat,
        primaryScreenHeight: CGFloat,
        axFullScreen: Bool?,
        frontmostWindowRects: [CGRect]
    ) -> Bool {
        // 1. Authoritative passive AXFullScreen signal (only populated when Accessibility is already trusted).
        if axFullScreen == true {
            return true
        }

        // Convert AppKit bottom-up screenFrame into Quartz top-down global coordinates to match CGWindowBounds.
        let quartzScreenTop = primaryScreenHeight - screenFrame.maxY
        let quartzScreenBottom = quartzScreenTop + screenFrame.height
        let screenW = screenFrame.width
        let screenH = screenFrame.height
        let topBarGap = screenFrame.maxY - visibleFrame.maxY
        let expectedMenuGap: CGFloat = safeAreaTop > 0 ? safeAreaTop : 20
        let notchReserve = max(safeAreaTop, topBarGap)

        // 2. Auto-hidden menu bar Space (e.g. non-notch native fullscreen or Split View fullscreen).
        // Do NOT treat an auto-hidden menu bar ("Always") on a desktop Space as fullscreen: require
        // `axFullScreen != false` AND a frontmost window on this display actually covering top-to-bottom.
        if topBarGap < max(4, expectedMenuGap - 14), axFullScreen != false {
            let hasTopCoveringWindow = frontmostWindowRects.contains { rect in
                let overlapsScreenX = rect.maxX > screenFrame.minX + 4 && rect.minX < screenFrame.maxX - 4
                let touchesTopEdge = rect.minY <= quartzScreenTop + 4
                let spansFullHeight = rect.maxY >= quartzScreenBottom - 4 && rect.height >= screenH - 4
                return overlapsScreenX && rect.width >= screenW * 0.25 && touchesTopEdge && spansFullHeight
            }
            if hasTopCoveringWindow {
                return true
            }
        }

        for rect in frontmostWindowRects {
            guard abs(rect.minX - screenFrame.minX) <= 4,
                  abs(rect.width - screenW) <= 4 else {
                continue
            }
            // Full display coverage (video player / game / non-notch native fullscreen).
            if rect.height >= screenH - 4 && rect.minY <= quartzScreenTop + 4 {
                return true
            }
            // Native macOS full-screen Space on notched displays: macOS reserves the top camera bar (~32-33 pt)
            // so the fullscreen window occupies (x: 0, y: 32..33, width: screenW, height: screenH - 32..33)
            // all the way to the bottom edge with zero Dock gap (`MT-14`).
            if safeAreaTop > 0,
               axFullScreen != false,
               rect.minY <= quartzScreenTop + notchReserve + 4,
               rect.maxY >= quartzScreenBottom - 4,
               rect.height >= screenH - notchReserve - 4 {
                return true
            }
        }
        return false
    }

    public static func isFrontmostAppFullScreen(on screen: NSScreen? = nil) -> Bool {
        guard let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first else {
            return false
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? targetScreen.frame.height

        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.bundleIdentifier != Bundle.main.bundleIdentifier else {
            return false
        }
        let frontPID = frontApp.processIdentifier

        // Strictly passive AXFullScreen read ONLY when Accessibility is already trusted (never prompts).
        let axFullScreen = passiveAXFullScreenState(forPID: frontPID)
        if axFullScreen == true {
            return true
        }

        var frontWindowRects: [CGRect] = []
        if let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for info in windowList {
                guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid == frontPID,
                      let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                      let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                      let rect = CGRect(dictionaryRepresentation: boundsDict) else {
                    continue
                }
                frontWindowRects.append(rect)
            }
        }

        return evaluateFullScreen(
            screenFrame: targetScreen.frame,
            visibleFrame: targetScreen.visibleFrame,
            safeAreaTop: targetScreen.safeAreaInsets.top,
            primaryScreenHeight: primaryHeight,
            axFullScreen: axFullScreen,
            frontmostWindowRects: frontWindowRects
        )
    }

    private final class AXProbeState: @unchecked Sendable {
        let lock = NSLock()
        var cached: (pid: pid_t, value: Bool?, timestampNs: UInt64)?
        var inFlightPIDs = Set<pid_t>()
    }

    private nonisolated static let axIPCQueue = DispatchQueue(
        label: "com.willxue.pw.weavepivot.weft.axipc",
        qos: .userInteractive,
        attributes: .concurrent
    )
    private nonisolated static let axProbeState = AXProbeState()
    private nonisolated static let axMessagingTimeoutSeconds: Float = 0.15
    private nonisolated static let axMainThreadWaitMilliseconds = 25
    private nonisolated static let axCacheTTLNs: UInt64 = 1_000_000_000

    private static func passiveAXFullScreenState(forPID pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let cachedOrInFlight: (hit: Bool, value: Bool?, alreadyInFlight: Bool) = axProbeState.lock.withLock {
            let nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            if let entry = axProbeState.cached,
               entry.pid == pid,
               nowNs <= entry.timestampNs || nowNs - entry.timestampNs < axCacheTTLNs {
                return (true, entry.value, false)
            }
            if axProbeState.inFlightPIDs.contains(pid) {
                return (false, nil, true)
            }
            axProbeState.inFlightPIDs.insert(pid)
            return (false, nil, false)
        }
        if cachedOrInFlight.hit {
            return cachedOrInFlight.value
        }
        if cachedOrInFlight.alreadyInFlight {
            return nil
        }

        let semaphore = DispatchSemaphore(value: 0)
        final class ResultBox: @unchecked Sendable {
            let lock = NSLock()
            var value: Bool?
        }
        let box = ResultBox()

        axIPCQueue.async {
            let result = Self.queryAXFullScreenBlocking(forPID: pid)
            box.lock.withLock { box.value = result }
            let completedNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            Self.axProbeState.lock.withLock {
                Self.axProbeState.inFlightPIDs.remove(pid)
                Self.axProbeState.cached = (pid: pid, value: result, timestampNs: completedNs)
            }
            semaphore.signal()
        }

        if semaphore.wait(timeout: .now() + .milliseconds(axMainThreadWaitMilliseconds)) == .success {
            return box.lock.withLock { box.value }
        }
        return nil
    }

    private nonisolated static func queryAXFullScreenBlocking(forPID pid: pid_t) -> Bool? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axMessagingTimeoutSeconds)
        var focusedWindowRef: CFTypeRef?
        let winErr = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedWindowRef)
        guard winErr == .success, let focusedWindowRef, CFGetTypeID(focusedWindowRef) == AXUIElementGetTypeID() else {
            return nil
        }
        let windowElement = focusedWindowRef as! AXUIElement
        AXUIElementSetMessagingTimeout(windowElement, axMessagingTimeoutSeconds)
        var fullScreenRef: CFTypeRef?
        let fsErr = AXUIElementCopyAttributeValue(windowElement, "AXFullScreen" as CFString, &fullScreenRef)
        guard fsErr == .success, let flag = fullScreenRef as? Bool else {
            return nil
        }
        return flag
    }
}
