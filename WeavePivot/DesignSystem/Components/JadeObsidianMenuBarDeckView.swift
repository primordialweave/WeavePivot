import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Bounded `@MainActor` macOS app-icon cache for `JadeObsidianMenuBarDeckView`.
/// Resolves native `.app` bundle icons without repeated disk I/O during scrolling.
@MainActor
final class MenuBarDeckIconCache {
    static let shared = MenuBarDeckIconCache()

    private let cache: NSCache<NSString, NSImage> = {
        let storage = NSCache<NSString, NSImage>()
        storage.countLimit = 96
        return storage
    }()
    private var missedKeys: Set<String> = []
    private let maxMissedKeys = 128

    func clearMisses() {
        missedKeys.removeAll(keepingCapacity: true)
    }

    func appIcon(bundleID: String, bundlePath: String?) -> NSImage? {
        let rawKey = "\(bundleID)::\(bundlePath ?? "")"
        let cacheKey = rawKey as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }
        if missedKeys.contains(rawKey) {
            return nil
        }

        let resolvedPath = preferredAppBundlePath(bundleID: bundleID, rawPath: bundlePath)
        guard let resolvedPath, FileManager.default.fileExists(atPath: resolvedPath) else {
            if missedKeys.count >= maxMissedKeys {
                missedKeys.removeAll(keepingCapacity: true)
            }
            missedKeys.insert(rawKey)
            return nil
        }

        let image = NSWorkspace.shared.icon(forFile: resolvedPath)
        image.size = NSSize(width: 32, height: 32)
        cache.setObject(image, forKey: cacheKey)
        return image
    }

    private func preferredAppBundlePath(bundleID: String, rawPath: String?) -> String? {
        if let rawPath, !rawPath.isEmpty {
            if let outerApp = enclosingTopLevelAppPath(for: rawPath),
               outerApp != rawPath,
               FileManager.default.fileExists(atPath: outerApp) {
                return outerApp
            }
            if FileManager.default.fileExists(atPath: rawPath) {
                return rawPath
            }
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return url.path
        }
        return nil
    }

    private func enclosingTopLevelAppPath(for path: String) -> String? {
        let components = URL(fileURLWithPath: path).pathComponents
        for idx in components.indices where components[idx].hasSuffix(".app") {
            return NSString.path(withComponents: Array(components[0...idx]))
        }
        return nil
    }
}

/// Native Obsidian Gold (`鎏金玄曜`) × Song Celadon Liquid Glass (`宋瓷青玉`) horological Star-Vault deck
/// for **敛星 (Lianxing · Menu Bar Icon Manager, `ADR-033`, `ADR-039`)**.
///
/// Orchestrates all 4 surfaces cleanly from one declarative `JadeMenuBarDeckModel`:
/// 1. **Island 4-Size Bento Matrix**: `1×1` Pocket Star-Gate Iris · `2×1` Horizontal Star-Tray ·
///    `1×2` Vertical Star-Vault · `2×2` Master Star-Vault Console (`JadeObsidianMenuBarDeckView+BentoMatrix.swift`)
/// 2. **Notch-Fused Compartment**: `State 01` Veiled Vault ↔ `State 02` Expanded Constellation (`LianxingCompartmentDeckView.swift`)
/// 3. **Direct Menu Bar Star-Vault Dropdown**: Song Celadon drawer with draggable Meridian Partition Bar (`LianxingDropdownAndControlCenterViews.swift`)
/// 4. **Menu Bar Control Center Cards**: `4×2` `STAR-TRAY // 星盘` with hinged brass latch · `2×2` · Mist Shutter (`LianxingDropdownAndControlCenterViews.swift`)
public struct JadeObsidianMenuBarDeckView: View {
    /// Fixed icon cell edge for `.compactStarGrid` (`MB-P3-01`), sized so 24+ apps fit in the first screen without scrolling.
    public static let starGridCellSize: CGFloat = 42
    /// Uniform inter-cell spacing for `.compactStarGrid` (`MB-P3-01`).
    public static let starGridSpacing: CGFloat = 6
    /// Default scroll viewport height inside Weave Island's dedicated compartment.
    public static let islandCompartmentViewportHeight: CGFloat = 212
    /// Default scroll viewport height when opened from the standalone pinned menu-bar icon popover.
    public static let standalonePopoverViewportHeight: CGFloat = 360
    /// Initial cold-load placeholder height matching the active standalone popover height so frame 0 opens full-height.
    public static let standalonePopoverPlaceholderHeight: CGFloat = 485

    /// Computes how many compact star-grid icons fit completely inside the first viewport without scrolling (`TC-MB-301`).
    public static func starGridFirstScreenCapacity(viewportWidth: CGFloat, viewportHeight: CGFloat) -> Int {
        let cols = max(1, Int(floor((viewportWidth + starGridSpacing) / (starGridCellSize + starGridSpacing))))
        let rows = max(1, Int(floor((viewportHeight + starGridSpacing) / (starGridCellSize + starGridSpacing))))
        return cols * rows
    }

    public let pluginID: String
    public let surfaceID: String
    public let model: JadeMenuBarDeckModel
    public let crownColor: Color
    public let viewportHeight: CGFloat
    public let showsBackdrop: Bool
    public let autoFocusOnAppear: Bool
    public let compactControlCenterCard: Bool
    public let standaloneMenuBarDropdown: Bool
    public let initialExpandedDrawer: Bool?
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void
    public let onDismiss: (@MainActor () -> Void)?

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.jadeSurfacePalette) var surfacePalette
    @Environment(\.islandSurfaceStyle) var islandSurfaceStyle
    @Environment(\.colorScheme) var colorScheme

    @State var statusFilter: JadeMenuBarDeckFilterMode = .all
    @State var partitionSplitRatio: CGFloat = 0.46
    @State var dragStartSplitRatio: CGFloat?

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeMenuBarDeckModel,
        crownColor: Color = JadeObsidianPalette.champagne,
        viewportHeight: CGFloat = JadeObsidianMenuBarDeckView.islandCompartmentViewportHeight,
        showsBackdrop: Bool = true,
        autoFocusOnAppear: Bool = false,
        compactControlCenterCard: Bool = false,
        standaloneMenuBarDropdown: Bool = false,
        initialExpandedDrawer: Bool? = nil,
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void,
        onDismiss: (@MainActor () -> Void)? = nil
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.model = model
        self.crownColor = crownColor
        self.viewportHeight = viewportHeight
        self.showsBackdrop = showsBackdrop
        self.autoFocusOnAppear = autoFocusOnAppear
        self.compactControlCenterCard = compactControlCenterCard
        self.standaloneMenuBarDropdown = standaloneMenuBarDropdown
        self.initialExpandedDrawer = initialExpandedDrawer
        self.resolveText = resolveText
        self.onAction = onAction
        self.onDismiss = onDismiss
    }

    var obsidianStyle: LianxingInstrumentStyle {
        .obsidianGold(islandSurfaceStyle: islandSurfaceStyle, reduceTransparency: reduceTransparency)
    }

    var celadonStyle: LianxingInstrumentStyle {
        .celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
    }

    private var effectiveLayout: JadeMenuBarDeckLayout {
        if standaloneMenuBarDropdown || model.layout == .standalonePopover {
            return .standalonePopover
        }
        if compactControlCenterCard {
            return model.controlCenterTileSize == .card2x2 ? .compact1x1 : .wide2x1
        }
        if surfacePalette == .celadon && model.layout == nil {
            return .standalonePopover
        }
        return model.layout ?? .compartment
    }

    var effectiveHiddenCount: Int {
        max(model.hiddenCount, model.items.filter(\.isHidden).count)
    }

    var filteredItems: [JadeMenuBarDeckAppItem] {
        switch statusFilter {
        case .all:
            model.items
        case .running:
            model.items.filter(\.isRunning)
        case .collected:
            model.items.filter(\.isHidden)
        }
    }

    var visibleBarItems: [JadeMenuBarDeckAppItem] {
        filteredItems.filter { !$0.isHidden }
    }

    var veiledVaultItems: [JadeMenuBarDeckAppItem] {
        filteredItems.filter(\.isHidden)
    }

    public var body: some View {
        Group {
            if compactControlCenterCard {
                LianxingControlCenterDeckView(
                    model: model,
                    tileSize: model.controlCenterTileSize ?? .wide4x2,
                    style: celadonStyle,
                    hiddenCount: effectiveHiddenCount,
                    reduceMotion: reduceMotion,
                    resolveText: resolveText,
                    onActionID: fire(_:)
                )
            } else if effectiveLayout == .standalonePopover {
                LianxingStandaloneDropdownView(
                    model: model,
                    style: celadonStyle,
                    hiddenCount: effectiveHiddenCount,
                    viewportHeight: viewportHeight,
                    autoFocusOnAppear: autoFocusOnAppear,
                    reduceMotion: reduceMotion,
                    resolveText: resolveText,
                    onActionID: fire(_:),
                    onDismiss: onDismiss
                )
            } else if effectiveLayout == .compartment {
                LianxingCompartmentDeckView(
                    model: model,
                    style: obsidianStyle,
                    hiddenCount: effectiveHiddenCount,
                    autoFocusOnAppear: autoFocusOnAppear,
                    initialExpandedDrawer: initialExpandedDrawer,
                    reduceMotion: reduceMotion,
                    resolveText: resolveText,
                    onActionID: fire(_:),
                    onDismiss: onDismiss
                )
            } else {
                bentoMatrixSurface(layout: effectiveLayout)
            }
        }
        .onChange(of: model.items.count) { _, _ in
            MenuBarDeckIconCache.shared.clearMisses()
        }
    }

    func fire(_ actionID: String) {
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID
            )
        )
    }

    @discardableResult
    func handleTierDrop(_ bundleIDs: [String], to tier: JadeMenuBarAppTier) -> Bool {
        guard let first = bundleIDs.first, !first.isEmpty else { return false }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        fire("\(model.setTierActionPrefix)\(tier.rawValue):\(first)")
        return true
    }

    func moveFavorite(_ bundleID: String, up: Bool) {
        let prefix = up ? model.moveFavoriteUpActionPrefix : model.moveFavoriteDownActionPrefix
        fire("\(prefix)\(bundleID)")
    }

    func makeMedallion(
        for item: JadeMenuBarDeckAppItem,
        style: LianxingInstrumentStyle,
        shape: LianxingMedallionShape,
        size: CGFloat,
        isSunken: Bool,
        isSelected: Bool = false,
        isDraggable: Bool = true
    ) -> some View {
        LianxingAppMedallion(
            item: item,
            style: style,
            shapeStyle: shape,
            size: size,
            isSunkenVeiled: isSunken,
            isSelected: isSelected,
            isDraggable: isDraggable,
            resolveText: resolveText,
            onTrigger: {
                if let primaryID = item.primaryItemID {
                    fire("\(model.pressActionPrefix)\(primaryID)")
                } else {
                    fire("\(model.toggleHideActionPrefix)\(item.bundleID)")
                }
            },
            onTriggerSubItem: { subID in
                fire("\(model.pressActionPrefix)\(subID)")
            },
            onToggleHide: {
                fire("\(model.toggleHideActionPrefix)\(item.bundleID)")
            },
            onSetTier: { tier in
                fire("\(model.setTierActionPrefix)\(tier.rawValue):\(item.bundleID)")
            },
            onTogglePin: {
                fire("\(model.togglePinFavoriteActionPrefix)\(item.bundleID)")
            },
            onMoveUp: item.isFavoritePinned ? { moveFavorite(item.bundleID, up: true) } : nil,
            onMoveDown: item.isFavoritePinned ? { moveFavorite(item.bundleID, up: false) } : nil
        )
    }
}
