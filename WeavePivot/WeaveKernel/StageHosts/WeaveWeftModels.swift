import AppKit
import ApplicationServices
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

/// Reversible Golden Weft actions recorded for `⌘Z` undo (`CLP-15`).
public enum WeaveWeftUndoAction: Equatable, Sendable {
    case toggledPin(assetID: UUID, previousPinned: Bool)
    case hiddenFromWeft(assetIDs: [UUID])
}

/// Eight sculpted traditional Eastern artifact categories suspended from the Golden Weft (`金纬器物分形`),
/// plus Mist Shield cloud-silk veil (`云纱素屏`) which preserves outer silhouette while concealing all content.
public enum WeftArtifactKind: String, CaseIterable, Sendable, Equatable {
    /// 宋画立轴（图片 / 截图）
    case scrollPainting
    /// 乌丝栏宣纸花笺（文本 / 富文本）
    case xuanPaperNote
    /// 墨竹简牍（代码 / JSON / 技术片段）
    case bambooCodeSlip
    /// 丹青颜料碟（色值 HEX / RGB / OKLCH）
    case pigmentColorDish
    /// 削肩青玉牌（链接 / 网页）
    case jadeLinkPlaque
    /// 线装书匣（单个本地文件 / 文件夹）
    case threadBoundFolio
    /// 玉别书函 · 一函多册（多文件原子文件组）
    case folioSlipcase
    /// 封缄锦匣（压缩归档包）
    case sealedArchiveCasket
}

/// Resolved traditional artifact form & craft metadata for a single hanging Golden Weft asset.
public enum WeftArtifactForm: Equatable, Sendable {
    case scrollPainting(isScreenshot: Bool)
    case xuanPaperNote(isRichText: Bool)
    case bambooCodeSlip(languageTag: String)
    case pigmentColorDish(normalizedHex: String, rgba: WeaveRGBA)
    case jadeLinkPlaque
    case threadBoundFolio(isDirectory: Bool)
    case folioSlipcase(fileCount: Int)
    case sealedArchiveCasket(extensionLabel: String)

    public var kind: WeftArtifactKind {
        switch self {
        case .scrollPainting: .scrollPainting
        case .xuanPaperNote: .xuanPaperNote
        case .bambooCodeSlip: .bambooCodeSlip
        case .pigmentColorDish: .pigmentColorDish
        case .jadeLinkPlaque: .jadeLinkPlaque
        case .threadBoundFolio: .threadBoundFolio
        case .folioSlipcase: .folioSlipcase
        case .sealedArchiveCasket: .sealedArchiveCasket
        }
    }
}

/// Pure classifier mapping any `WeaveAsset` to its traditional Song-dynasty craft artifact form
/// without filesystem side effects when overrides are provided (100% unit-testable).
public enum WeftArtifactClassifier {
    public static let archiveExtensions: Set<String> = [
        "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "pkg", "jar", "cbz", "epub"
    ]

    public static func classify(
        _ asset: WeaveAsset,
        isDirectoryOverride: Bool? = nil
    ) -> WeftArtifactForm {
        switch asset.kind {
        case .image:
            return .scrollPainting(isScreenshot: isLikelyScreenshot(asset))

        case .link:
            return .jadeLinkPlaque

        case .file:
            if asset.isMultiFileBundle {
                return .folioSlipcase(fileCount: asset.bundledFilePaths.count)
            }
            let path = resolvedFilePath(for: asset)
            let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
            if isDirectoryOverride != true, let language = SourceCodeLanguage.infer(for: asset) {
                return .bambooCodeSlip(languageTag: language.tag)
            }
            if !ext.isEmpty, archiveExtensions.contains(ext) {
                return .sealedArchiveCasket(extensionLabel: ext.uppercased())
            }
            let isDir: Bool = {
                if let override = isDirectoryOverride { return override }
                if path.hasSuffix("/") { return true }
                if !ext.isEmpty { return false }
                var dirFlag: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &dirFlag) {
                    return dirFlag.boolValue
                }
                return false
            }()
            return .threadBoundFolio(isDirectory: isDir)

        case .text:
            let raw = asset.readableText ?? asset.defaultDisplayTitle
            if let hint = AssetContextDetector.detect(in: raw) {
                switch hint {
                case let .hexColor(normalized, rgba):
                    return .pigmentColorDish(normalizedHex: normalized, rgba: rgba)
                case .webURL:
                    return .jadeLinkPlaque
                case .prettyJSON:
                    return .bambooCodeSlip(languageTag: "JSON")
                }
            }
            if ClipboardSmartGroupClassifier.looksLikeCode(raw) {
                return .bambooCodeSlip(languageTag: inferCodeTag(from: raw))
            }
            return .xuanPaperNote(isRichText: asset.isRichText)
        }
    }

    public static func isLikelyScreenshot(_ asset: WeaveAsset) -> Bool {
        if asset.contentFingerprint.lowercased().hasPrefix("capture-") {
            return true
        }
        if let bundleID = asset.sourceBundleID?.lowercased(),
           bundleID == "com.willxue.pw.weavepivot" || bundleID.contains("screencapture") {
            return true
        }
        if asset.tags.contains(where: { tag in
            let lower = tag.lowercased()
            return lower.contains("screenshot") || lower.contains("capture") || lower.contains("截图") || lower.contains("截屏")
        }) {
            return true
        }
        let title = (asset.customAlias ?? asset.defaultDisplayTitle).lowercased()
        return title.contains("screenshot") || title.contains("截屏") || title.contains("截图")
    }

    public static func resolvedFilePath(for asset: WeaveAsset) -> String {
        if case .externalReference(_, let lastKnownPath) = asset.payloadLocation {
            return lastKnownPath
        }
        return asset.defaultDisplayTitle
    }

    public static func inferCodeTag(from raw: String) -> String {
        let sample = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if sample.hasPrefix("{") || sample.hasPrefix("[") { return "JSON" }
        if sample.hasPrefix("#!/") || sample.contains("sudo ") || sample.contains("xcodebuild") { return "SH" }
        if sample.contains("SELECT ") || sample.contains("INSERT ") || sample.contains("CREATE TABLE") { return "SQL" }
        if sample.contains("import SwiftUI") || sample.contains("func ") || sample.contains("struct ") || sample.contains("@MainActor") { return "SWIFT" }
        if sample.contains("def ") || sample.contains("import ") && sample.contains(":") { return "PY" }
        if sample.contains("const ") || sample.contains("=>") || sample.contains("interface ") { return "TS" }
        return "{}"
    }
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
            .filter(\.isPinned)
            .sorted { $0.updatedAt < $1.updatedAt }
        let loose = visible
            .filter { !$0.isPinned }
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

        // 2. Auto-hidden menu bar Space on non-notch or notch-covering fullscreen displays.
        let topBarGap = screenFrame.maxY - visibleFrame.maxY
        let expectedMenuGap: CGFloat = safeAreaTop > 0 ? safeAreaTop : 20
        if topBarGap < max(4, expectedMenuGap - 14) {
            return true
        }

        // Convert AppKit bottom-up screenFrame into Quartz top-down global coordinates to match CGWindowBounds.
        let quartzScreenTop = primaryScreenHeight - screenFrame.maxY
        let quartzScreenBottom = quartzScreenTop + screenFrame.height
        let screenW = screenFrame.width
        let screenH = screenFrame.height
        let notchReserve = max(safeAreaTop, topBarGap)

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

    private static func passiveAXFullScreenState(forPID pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        var focusedWindowRef: CFTypeRef?
        let winErr = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedWindowRef)
        guard winErr == .success, let focusedWindowRef, CFGetTypeID(focusedWindowRef) == AXUIElementGetTypeID() else {
            return nil
        }
        let windowElement = focusedWindowRef as! AXUIElement
        var fullScreenRef: CFTypeRef?
        let fsErr = AXUIElementCopyAttributeValue(windowElement, "AXFullScreen" as CFString, &fullScreenRef)
        guard fsErr == .success, let flag = fullScreenRef as? Bool else {
            return nil
        }
        return flag
    }
}
