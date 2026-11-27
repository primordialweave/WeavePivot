import AppKit
import CoreGraphics
import Foundation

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
    public static func ropeY(x: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return ropeTop }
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

/// Reversible Golden Weft actions recorded for `⌘Z` undo (`CLP-15`).
public enum WeaveWeftUndoAction: Equatable, Sendable {
    case toggledPin(assetID: UUID, previousPinned: Bool)
    case hiddenFromWeft(assetIDs: [UUID])
    case removedSnapshots(assets: [WeaveAsset])
}

/// Pure ordering & filtering logic for items hanging on the Golden Weft (`CLP-14`, `CLP-16`).
public enum WeaveWeftCatalog {
    /// Orders pinned items on the left (oldest-to-newest or recency) followed by loose items with newest on the right.
    public static func orderedItems(
        from assets: [WeaveAsset],
        hiddenIDs: Set<UUID>,
        searchQuery: String,
        mistEnabled: Bool,
        maxLooseCount: Int = 24
    ) -> (items: [WeaveAsset], pinnedCount: Int) {
        let visible = assets.filter { !hiddenIDs.contains($0.id) }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if !trimmed.isEmpty {
            let matches = visible.filter { asset in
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
                    asset.sourceBundleID ?? ""
                ].joined(separator: "\n")
                if haystack.lowercased().contains(trimmed) {
                    return true
                }
                return ClipboardPinyinHelper.matchesPinyin(query: trimmed, in: haystack)
            }
            // In search mode, newest match hangs prominently without knot separation.
            return (Array(matches.prefix(16).reversed()), 0)
        }

        let pinned = visible
            .filter(\.isPinned)
            .sorted { $0.updatedAt < $1.updatedAt }
        let loose = visible
            .filter { !$0.isPinned }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(maxLooseCount)
            .reversed()
        return (pinned + Array(loose), pinned.count)
    }
}

/// Public-API full-screen Space detector so hovering top edge in full-screen apps never intrudes (`ADR-021`, `CLP-12`/`CLP-13`).
@MainActor
public enum WeaveWeftFullScreenDetector {
    public static func isFrontmostAppFullScreen(on screen: NSScreen? = nil) -> Bool {
        guard let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first else {
            return false
        }
        // On macOS, a standard desktop Space reserves top menu bar height (`frame.maxY - visibleFrame.maxY >= 20`).
        // In native full-screen video/IDE Spaces, the menu bar auto-hides so `visibleFrame.maxY == frame.maxY`
        // (and on notched screens, `visibleFrame.height` expands to cover `frame.height - safeAreaTop`).
        let topBarGap = targetScreen.frame.maxY - targetScreen.visibleFrame.maxY
        let expectedMenuGap: CGFloat = targetScreen.safeAreaInsets.top > 0 ? targetScreen.safeAreaInsets.top : 20
        if topBarGap < max(4, expectedMenuGap - 14) {
            return true
        }
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.bundleIdentifier != Bundle.main.bundleIdentifier,
              let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let frontPID = frontApp.processIdentifier
        let screenW = targetScreen.frame.width
        let screenH = targetScreen.frame.height
        for info in windowList {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid == frontPID,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            if abs(rect.width - screenW) <= 2 && abs(rect.height - screenH) <= 2 {
                return true
            }
        }
        return false
    }
}
