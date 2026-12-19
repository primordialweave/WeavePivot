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
            // For nested helpers like `Foo.app/Contents/MacOS/FooServer.app`, prefer the outer `.app` icon.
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

/// Native Obsidian Gold (`鎏金墨玉`) × Liquid Celadon Jade dedicated compartment for 敛星 (`ADR-033`).
/// Displays every discovered third-party menu-bar application with its real macOS icon, split cleanly into
/// starred (`常驻星位`), collected (`已敛入`), and live menu-bar (`顶栏中`) groups with full keyboard flow,
/// three-tier context controls, and clickable `×N` multi-item expansion.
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
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void
    public let onDismiss: (@MainActor () -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    @State private var searchQuery: String = ""
    @State private var searchFocused: Bool = false
    @State private var searchFocusToken: UInt64 = 0
    @State private var selectedBundleID: String?
    @State private var statusFilter: JadeMenuBarDeckFilterMode = .all
    @State private var isNotRunningExpanded: Bool = false

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeMenuBarDeckModel,
        crownColor: Color = JadeObsidianPalette.champagne,
        viewportHeight: CGFloat = JadeObsidianMenuBarDeckView.islandCompartmentViewportHeight,
        showsBackdrop: Bool = true,
        autoFocusOnAppear: Bool = false,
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
        self.resolveText = resolveText
        self.onAction = onAction
        self.onDismiss = onDismiss
    }

    // MARK: - Dual Palette (`JadeDeckPalette`: Obsidian Gold on Island, Liquid Celadon in Menu Bar / Hub)

    private var deckPalette: JadeDeckPalette {
        JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency
        )
    }

    private var champagne: Color { deckPalette.accent }
    private var champagneBright: Color { deckPalette.accentBright }
    private var amberGlow: Color { deckPalette.amberGlow }
    private var primaryInk: Color { deckPalette.primaryInk }
    private var secondaryInk: Color { deckPalette.secondaryInk }
    private var tertiaryInk: Color { deckPalette.tertiaryInk }
    private var obsidianBase: Color { deckPalette.wellBottom }
    private var obsidianGlyph: Color { deckPalette.onAccentGlyph }

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var compactQuery: String {
        trimmedQuery.filter { !$0.isWhitespace }
    }

    private var queryFilteredItems: [JadeMenuBarDeckAppItem] {
        guard !trimmedQuery.isEmpty else { return model.items }
        let compact = compactQuery
        return model.items.filter { item in
            let loweredName = item.appName.lowercased()
            if loweredName.contains(trimmedQuery) || item.bundleID.lowercased().contains(trimmedQuery) {
                return true
            }
            if !item.searchTokens.isEmpty {
                if item.searchTokens.contains(trimmedQuery) {
                    return true
                }
                if !compact.isEmpty && item.searchTokens.contains(compact) {
                    return true
                }
            }
            return false
        }
    }

    private var filteredItems: [JadeMenuBarDeckAppItem] {
        switch statusFilter {
        case .all:
            queryFilteredItems
        case .running:
            queryFilteredItems.filter(\.isRunning)
        case .collected:
            queryFilteredItems.filter(\.isHidden)
        }
    }

    private var runningFilteredItems: [JadeMenuBarDeckAppItem] {
        filteredItems.filter(\.isRunning)
    }

    private var notRunningFilteredItems: [JadeMenuBarDeckAppItem] {
        filteredItems.filter { !$0.isRunning }
    }

    private var favoriteItems: [JadeMenuBarDeckAppItem] {
        runningFilteredItems.filter(\.isFavoritePinned)
    }

    private var hiddenItems: [JadeMenuBarDeckAppItem] {
        runningFilteredItems.filter { !$0.isFavoritePinned && $0.isHidden }
    }

    private var visibleItems: [JadeMenuBarDeckAppItem] {
        runningFilteredItems.filter { !$0.isFavoritePinned && !$0.isHidden }
    }

    private var showsNotRunningItems: Bool {
        isNotRunningExpanded || (!trimmedQuery.isEmpty && runningFilteredItems.isEmpty && !notRunningFilteredItems.isEmpty)
    }

    private var navigableItems: [JadeMenuBarDeckAppItem] {
        let active = favoriteItems + hiddenItems + visibleItems
        return showsNotRunningItems ? (active + notRunningFilteredItems) : active
    }

    private var selectedItem: JadeMenuBarDeckAppItem? {
        guard let selectedBundleID else { return nil }
        return navigableItems.first { $0.bundleID == selectedBundleID }
    }

    private var engineDotColor: Color {
        switch model.engineTone {
        case .jade: champagneBright
        case .amber: amberGlow
        case .muted: tertiaryInk
        }
    }

    private var isCeladonPopover: Bool {
        !showsBackdrop && !deckPalette.isObsidianGold
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            if showsBackdrop {
                obsidianSurfaceBackdrop
            }
            VStack(alignment: .leading, spacing: isCeladonPopover ? 10 : 8) {
                headerStrip
                if model.status == .active {
                    searchCapsule
                    statusFilterStrip
                    if isCeladonPopover {
                        JadeDivider(opacity: 0.22)
                    }
                }
                contentArea
            }
            .padding(.horizontal, isCeladonPopover ? 14 : 12)
            .padding(.vertical, isCeladonPopover ? 14 : 10)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: showsBackdrop ? 16 : 0, style: .continuous))
        .overlay {
            if showsBackdrop {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: deckPalette.isObsidianGold
                                ? [
                                    champagne.opacity(0.28),
                                    Color.white.opacity(0.08),
                                    Color.white.opacity(0.04)
                                ]
                                : [
                                    champagne.opacity(0.26),
                                    JadePalette.deep.opacity(0.14),
                                    JadePalette.deep.opacity(0.10)
                                ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
            }
        }
        .onAppear {
            if searchQuery.isEmpty && !model.searchQuery.isEmpty {
                searchQuery = model.searchQuery
            }
            if autoFocusOnAppear && model.status == .active {
                focusSearchBar()
            }
        }
        .onChange(of: model.searchQuery) { _, next in
            if next != searchQuery {
                searchQuery = next
            }
        }
        .onChange(of: model.autoFocusSearchToken) { _, next in
            if next > 0 && model.status == .active {
                focusSearchBar()
            }
        }
        .onChange(of: searchQuery) { _, next in
            if !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let items = navigableItems
                if let current = selectedBundleID, items.contains(where: { $0.bundleID == current }) {
                    return
                }
                selectedBundleID = items.first?.bundleID
            } else if let current = selectedBundleID, !navigableItems.contains(where: { $0.bundleID == current }) {
                selectedBundleID = nil
            }
        }
    }

    private func focusSearchBar() {
        searchFocused = true
        searchFocusToken &+= 1
        if selectedBundleID == nil {
            selectedBundleID = navigableItems.first?.bundleID
        }
    }

    private func moveSelection(by delta: Int) {
        let items = navigableItems
        guard !items.isEmpty else {
            selectedBundleID = nil
            return
        }
        guard let currentID = selectedBundleID,
              let index = items.firstIndex(where: { $0.bundleID == currentID }) else {
            selectedBundleID = delta >= 0 ? items.first?.bundleID : items.last?.bundleID
            return
        }
        let nextIndex = (index + delta + items.count) % items.count
        selectedBundleID = items[nextIndex].bundleID
    }

    private func submitSelectedItem() {
        if let target = selectedItem ?? (trimmedQuery.isEmpty ? nil : navigableItems.first) {
            if let primaryID = target.primaryItemID {
                emitAction(model.pressActionPrefix + primaryID)
            }
            return
        }
        if let first = navigableItems.first, let primaryID = first.primaryItemID {
            selectedBundleID = first.bundleID
            emitAction(model.pressActionPrefix + primaryID)
            return
        }
        emitAction(model.scanActionID)
    }

    private func toggleHideSelectedItem() {
        guard let target = selectedItem ?? navigableItems.first else { return }
        selectedBundleID = target.bundleID
        emitAction(model.toggleHideActionPrefix + target.bundleID)
    }

    // MARK: - Backdrop

    private var obsidianSurfaceBackdrop: some View {
        ZStack {
            if deckPalette.isObsidianGold {
                obsidianBase.opacity(reduceTransparency ? 1.0 : 0.94)
                if !reduceTransparency {
                    RadialGradient(
                        colors: [
                            crownColor.opacity(0.11),
                            champagne.opacity(0.03),
                            Color.clear
                        ],
                        center: .topLeading,
                        startRadius: 8,
                        endRadius: 240
                    )
                    RadialGradient(
                        colors: [
                            champagne.opacity(0.055),
                            Color.clear
                        ],
                        center: .bottomTrailing,
                        startRadius: 12,
                        endRadius: 220
                    )
                }
            } else {
                deckPalette.tileFill
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Header Strip

    private var headerStrip: some View {
        let isCeladon = !deckPalette.isObsidianGold
        return HStack(spacing: 8) {
            HStack(spacing: isCeladonPopover ? 7 : 6) {
                JadeIcon(
                    name: .menuBarStars,
                    size: isCeladonPopover ? 17 : 16,
                    style: isCeladon ? .relief : .duoJade,
                    material: deckPalette.iconAccentMaterial
                )
                Text(resolveText(model.titleKey))
                    .font(.system(size: isCeladonPopover ? 13.5 : 12.5, weight: .semibold))
                    .foregroundStyle(primaryInk)

                if model.status == .active {
                    Text(model.hiddenCount > 0 ? "\(model.hiddenCount)/\(model.totalCount)" : "\(model.totalCount)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(model.hiddenCount > 0 ? champagneBright : secondaryInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background {
                            if isCeladon {
                                if model.hiddenCount > 0 {
                                    JadeStoneSurface(
                                        shape: Capsule(style: .continuous),
                                        spec: deckPalette.iconAccentMaterial.resolvedSoftSelectionSpec(for: colorScheme),
                                        elevation: 0.42
                                    )
                                } else {
                                    JadeStoneSurface(
                                        shape: Capsule(style: .continuous),
                                        material: .muttonFatWhite,
                                        elevation: 0.40
                                    )
                                }
                            } else {
                                Capsule(style: .continuous)
                                    .fill(model.hiddenCount > 0 ? champagne.opacity(0.14) : deckPalette.subtleCellFill)
                            }
                        }

                    Circle()
                        .fill(engineDotColor)
                        .frame(width: 6.5, height: 6.5)
                        .shadow(color: engineDotColor.opacity(0.55), radius: 3, x: 0, y: 0)
                        .jadeTooltip(resolveText(model.engineStatusKey))

                    if let warningKey = model.installWarningKey {
                        JadeIcon(name: .warning, size: 12, style: .engraved, material: .amberHoney)
                            .jadeTooltip(resolveText(warningKey))
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 0)

            if model.status == .active {
                HStack(spacing: isCeladonPopover ? 6 : 5) {
                    if model.hiddenCount > 0 {
                        MenuBarDeckHeaderPill(
                            title: resolveText(
                                model.isTemporarilyRevealed
                                    ? "plugin.menubar.action.rehide"
                                    : "plugin.menubar.action.reveal"
                            ),
                            icon: model.isTemporarilyRevealed ? .eyeSlash : .eye,
                            highlighted: model.isTemporarilyRevealed,
                            champagne: champagne,
                            champagneBright: champagneBright,
                            obsidianGlyph: obsidianGlyph
                        ) {
                            emitAction(model.toggleRevealActionID)
                        }
                    }

                    MenuBarDeckIconControl(
                        icon: model.displayMode == .detailedList ? .grid : .list,
                        tooltip: resolveText(
                            model.displayMode == .detailedList
                                ? "plugin.menubar.deck.switchToStarGrid"
                                : "plugin.menubar.deck.switchToDetailList"
                        ),
                        champagne: champagne
                    ) {
                        let nextMode: JadeMenuBarDeckDisplayMode =
                            model.displayMode == .detailedList ? .compactStarGrid : .detailedList
                        emitAction(model.setDisplayModeActionPrefix + nextMode.rawValue)
                    }

                    MenuBarDeckIconControl(
                        icon: .refresh,
                        tooltip: resolveText("plugin.menubar.action.scan"),
                        champagne: champagne
                    ) {
                        emitAction(model.scanActionID)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .frame(height: isCeladonPopover ? 28 : 24)
    }

    /// Dual-palette `JadeSearchCapsule` + `JadeResponderSearchField` (Obsidian Gold in Island, clean Celadon in Menu Bar).
    private var searchCapsule: some View {
        JadeSearchCapsule(
            hasQuery: !searchQuery.isEmpty,
            focused: searchFocused,
            clearLabel: resolveText("component.search.clear"),
            showsFiligree: deckPalette.isObsidianGold,
            clear: {
                searchQuery = ""
                searchFocusToken &+= 1
            }
        ) {
            JadeResponderSearchField(
                placeholder: resolveText("plugin.menubar.search.placeholder"),
                text: $searchQuery,
                focusToken: searchFocusToken,
                resetToken: 0,
                shouldHoldFocus: searchFocused,
                accentColor: NSColor(deckPalette.isObsidianGold ? crownColor : deckPalette.accent),
                accessibilityID: "menubar-deck-search-field",
                onRequestFocus: {
                    searchFocused = true
                    searchFocusToken &+= 1
                },
                onMoveSelection: { delta in
                    moveSelection(by: delta)
                },
                onSubmit: {
                    submitSelectedItem()
                },
                onSecondarySubmit: {
                    toggleHideSelectedItem()
                },
                onEscape: {
                    if !searchQuery.isEmpty {
                        searchQuery = ""
                    } else if selectedBundleID != nil {
                        selectedBundleID = nil
                    } else {
                        searchFocused = false
                        onDismiss?()
                    }
                }
            )
            .frame(height: 20)
        }
    }

    // MARK: - Status Filter Strip (`MB-P3-03`)

    private var statusFilterStrip: some View {
        let allCount = queryFilteredItems.count
        let runningCount = queryFilteredItems.filter(\.isRunning).count
        let collectedCount = queryFilteredItems.filter(\.isHidden).count

        return HStack(spacing: 5) {
            MenuBarDeckFilterPill(
                title: resolveText("plugin.menubar.filter.all"),
                count: allCount,
                isSelected: statusFilter == .all,
                champagne: champagne,
                champagneBright: champagneBright,
                secondaryInk: secondaryInk,
                obsidianGlyph: obsidianGlyph
            ) {
                withAnimation(reduceMotion ? nil : JadeMotion.micro) {
                    statusFilter = .all
                }
            }
            MenuBarDeckFilterPill(
                title: resolveText("plugin.menubar.filter.running"),
                count: runningCount,
                isSelected: statusFilter == .running,
                champagne: champagne,
                champagneBright: champagneBright,
                secondaryInk: secondaryInk,
                obsidianGlyph: obsidianGlyph
            ) {
                withAnimation(reduceMotion ? nil : JadeMotion.micro) {
                    statusFilter = .running
                }
            }
            MenuBarDeckFilterPill(
                title: resolveText("plugin.menubar.filter.collected"),
                count: collectedCount,
                isSelected: statusFilter == .collected,
                champagne: champagne,
                champagneBright: champagneBright,
                secondaryInk: secondaryInk,
                obsidianGlyph: obsidianGlyph
            ) {
                withAnimation(reduceMotion ? nil : JadeMotion.micro) {
                    statusFilter = .collected
                }
            }

            Spacer(minLength: 0)

            if model.uninstalledCount > 0 {
                Button {
                    emitAction(model.cleanupUninstalledActionID)
                } label: {
                    HStack(spacing: 3) {
                        JadeIcon(name: .broom, size: 10, style: .engraved, material: .amberHoney)
                        Text(resolveText("plugin.menubar.action.cleanupUninstalled"))
                            .font(.system(size: 10, weight: .medium))
                        Text("\(model.uninstalledCount)")
                            .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    }
                    .foregroundStyle(amberGlow)
                    .padding(.horizontal, 8)
                    .frame(height: isCeladonPopover ? 24 : 20)
                    .background(
                        Capsule(style: .continuous)
                            .fill(amberGlow.opacity(reduceTransparency ? 0.22 : 0.13))
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(amberGlow.opacity(0.32), lineWidth: 0.65)
                    )
                }
                .buttonStyle(JadePressableStyle())
                .jadeTooltip(resolveText("plugin.menubar.action.cleanupUninstalled.tooltip"))
            }
        }
        .frame(height: isCeladonPopover ? 26 : 22)
    }

    // MARK: - Main Content

    @ViewBuilder
    private var contentArea: some View {
        switch model.status {
        case .mistRedacted:
            mistStateView
        case .needsAccessibility:
            permissionStateView
        case .active:
            if model.items.isEmpty {
                emptyStateView
            } else if filteredItems.isEmpty {
                noMatchingAppsStateView
            } else {
                appGridViewport
            }
        }
    }

    private var starGridColumns: [GridItem] {
        [
            GridItem(
                .adaptive(minimum: Self.starGridCellSize, maximum: Self.starGridCellSize + 6),
                spacing: Self.starGridSpacing
            )
        ]
    }

    private var appGridViewport: some View {
        let gridSpacing: CGFloat = isCeladonPopover ? 9 : 8
        let gridColumns = [
            GridItem(.flexible(minimum: 150), spacing: gridSpacing),
            GridItem(.flexible(minimum: 150), spacing: gridSpacing),
        ]
        let rowSpacing: CGFloat = isCeladonPopover ? 8 : 7
        let favorites = favoriteItems
        let hidden = hiddenItems
        let visible = visibleItems
        let runningCombined = favorites + hidden + visible
        let notRunning = notRunningFilteredItems
        let favoriteIndexLookup: [String: Int] = Dictionary(
            uniqueKeysWithValues: favorites.enumerated().map { ($0.element.bundleID, $0.offset) }
        )
        let usesBoxedSections = deckPalette.isObsidianGold

        return ScrollViewReader { proxy in
            JadeScrollViewport {
                VStack(alignment: .leading, spacing: model.displayMode == .compactStarGrid ? 8 : (isCeladonPopover ? 12 : 10)) {
                    if model.displayMode == .compactStarGrid {
                        if !runningCombined.isEmpty {
                            LazyVGrid(columns: starGridColumns, alignment: .leading, spacing: Self.starGridSpacing) {
                                ForEach(runningCombined) { item in
                                    starCellView(
                                        for: item,
                                        favoriteIndex: favoriteIndexLookup[item.bundleID],
                                        favoriteCount: favorites.count
                                    )
                                }
                            }
                        }
                    } else {
                        if !favorites.isEmpty {
                            let favSection = VStack(alignment: .leading, spacing: 7) {
                                sectionHeader(
                                    title: resolveText("plugin.menubar.section.favorites"),
                                    count: favorites.count,
                                    accent: amberGlow,
                                    icon: .starFilled
                                )
                                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: rowSpacing) {
                                    ForEach(Array(favorites.enumerated()), id: \.element.id) { idx, item in
                                        tileView(
                                            for: item,
                                            favoriteIndex: idx,
                                            favoriteCount: favorites.count
                                        )
                                    }
                                }
                            }
                            if usesBoxedSections {
                                favSection
                                    .padding(8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(amberGlow.opacity(reduceTransparency ? 0.14 : 0.065))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(amberGlow.opacity(0.24), lineWidth: 0.75)
                                    )
                            } else {
                                favSection
                            }
                        }

                        if !hidden.isEmpty {
                            let hiddenSection = VStack(alignment: .leading, spacing: 7) {
                                sectionHeader(
                                    title: resolveText("plugin.menubar.section.hidden"),
                                    count: hidden.count,
                                    accent: champagneBright
                                )
                                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: rowSpacing) {
                                    ForEach(hidden) { item in
                                        tileView(for: item, favoriteIndex: nil, favoriteCount: favorites.count)
                                    }
                                }
                            }
                            if usesBoxedSections {
                                hiddenSection
                                    .padding(8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(champagne.opacity(reduceTransparency ? 0.12 : 0.06))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(champagne.opacity(0.20), lineWidth: 0.75)
                                    )
                            } else {
                                hiddenSection
                            }
                        }

                        if !visible.isEmpty {
                            VStack(alignment: .leading, spacing: 7) {
                                if !favorites.isEmpty || !hidden.isEmpty {
                                    sectionHeader(
                                        title: resolveText("plugin.menubar.section.visible"),
                                        count: visible.count,
                                        accent: secondaryInk
                                    )
                                }
                                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: rowSpacing) {
                                    ForEach(visible) { item in
                                        tileView(for: item, favoriteIndex: nil, favoriteCount: favorites.count)
                                    }
                                }
                            }
                        }
                    }

                    if !notRunning.isEmpty {
                        notRunningFoldSection(
                            items: notRunning,
                            gridColumns: gridColumns,
                            favoriteCount: favorites.count
                        )
                    }
                }
                .padding(.horizontal, isCeladonPopover ? 4 : 0)
                .padding(.vertical, isCeladonPopover ? 4 : 0)
                .padding(.bottom, 2)
            }
            .frame(height: viewportHeight)
            .padding(.leading, isCeladonPopover ? -4 : 0)
            .padding(.trailing, isCeladonPopover ? -10 : 0)
            .onChange(of: selectedBundleID) { _, nextID in
                guard let nextID else { return }
                withAnimation(reduceMotion ? nil : JadeMotion.micro) {
                    proxy.scrollTo(nextID, anchor: .center)
                }
            }
        }
    }

    private func notRunningFoldSection(
        items: [JadeMenuBarDeckAppItem],
        gridColumns: [GridItem],
        favoriteCount: Int
    ) -> some View {
        let expanded = showsNotRunningItems
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(reduceMotion ? nil : JadeMotion.micro) {
                    isNotRunningExpanded.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    JadeIcon(
                        name: expanded ? .chevronDown : .chevronRight,
                        size: 9.5,
                        style: .engraved,
                        material: deckPalette.isObsidianGold ? .muttonFatWhite : deckPalette.iconAccentMaterial,
                        monochromeColor: deckPalette.isObsidianGold ? nil : secondaryInk
                    )
                    .opacity(deckPalette.isObsidianGold ? 0.75 : 0.88)
                    Text(resolveText("plugin.menubar.section.notRunning"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(secondaryInk)
                    Text("(\(items.count))")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(tertiaryInk)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                if model.displayMode == .compactStarGrid {
                    LazyVGrid(columns: starGridColumns, alignment: .leading, spacing: Self.starGridSpacing) {
                        ForEach(items) { item in
                            starCellView(for: item, favoriteIndex: nil, favoriteCount: favoriteCount)
                        }
                    }
                    .opacity(0.78)
                } else {
                    LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 7) {
                        ForEach(items) { item in
                            tileView(for: item, favoriteIndex: nil, favoriteCount: favoriteCount)
                        }
                    }
                    .opacity(0.78)
                }
            }
        }
        .padding(.horizontal, isCeladonPopover ? 10 : 8)
        .padding(.vertical, isCeladonPopover ? 8 : 6)
        .background {
            if isCeladonPopover {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        colorScheme == .dark
                            ? Color.black.opacity(reduceTransparency ? 0.34 : 0.20)
                            : JadePalette.deep.opacity(reduceTransparency ? 0.10 : 0.05)
                    )
            } else {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(deckPalette.subtleCellFill)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: isCeladonPopover ? 13 : 11, style: .continuous)
                .strokeBorder(deckPalette.subtleCellStroke, lineWidth: 0.7)
        )
    }

    private func starCellView(
        for item: JadeMenuBarDeckAppItem,
        favoriteIndex: Int?,
        favoriteCount: Int
    ) -> some View {
        MenuBarDeckStarCell(
            item: item,
            isSelected: selectedBundleID == item.bundleID,
            resolveText: resolveText,
            champagne: champagne,
            champagneBright: champagneBright,
            overflowGlow: amberGlow,
            onTrigger: {
                selectedBundleID = item.bundleID
                if let primaryID = item.primaryItemID {
                    emitAction(model.pressActionPrefix + primaryID)
                } else {
                    emitAction(model.toggleHideActionPrefix + item.bundleID)
                }
            }
        )
        .id(item.bundleID)
        .jadeContextMenu {
            tileContextMenuEntries(
                for: item,
                favoriteIndex: favoriteIndex,
                favoriteCount: favoriteCount
            )
        }
    }

    private func tileView(
        for item: JadeMenuBarDeckAppItem,
        favoriteIndex: Int?,
        favoriteCount: Int
    ) -> some View {
        MenuBarDeckAppTile(
            item: item,
            isSelected: selectedBundleID == item.bundleID,
            resolveText: resolveText,
            champagne: champagne,
            champagneBright: champagneBright,
            overflowGlow: amberGlow,
            primaryInk: primaryInk,
            secondaryInk: secondaryInk,
            onTrigger: {
                selectedBundleID = item.bundleID
                if let primaryID = item.primaryItemID {
                    emitAction(model.pressActionPrefix + primaryID)
                }
            },
            onTriggerSubItem: { subItemID in
                selectedBundleID = item.bundleID
                emitAction(model.pressActionPrefix + subItemID)
            },
            onToggleHide: {
                selectedBundleID = item.bundleID
                emitAction(model.toggleHideActionPrefix + item.bundleID)
            }
        )
        .id(item.bundleID)
        .jadeContextMenu {
            tileContextMenuEntries(
                for: item,
                favoriteIndex: favoriteIndex,
                favoriteCount: favoriteCount
            )
        }
    }

    private func tileContextMenuEntries(
        for item: JadeMenuBarDeckAppItem,
        favoriteIndex: Int?,
        favoriteCount: Int
    ) -> [JadeMenuEntry] {
        var entries: [JadeMenuEntry] = []

        if let primaryID = item.primaryItemID {
            entries.append(
                .item(
                    resolveText("plugin.menubar.action.open"),
                    id: "open:\(item.bundleID)",
                    icon: .menuBarStars
                ) {
                    emitAction(model.pressActionPrefix + primaryID)
                }
            )
        }

        if item.subItems.count > 1 {
            let subEntries = item.subItems.enumerated().map { idx, sub in
                let label = sub.title.isEmpty || sub.title == item.appName
                    ? "\(item.appName) #\(idx + 1)"
                    : sub.title
                return JadeMenuEntry.item(
                    label,
                    id: "sub:\(sub.id)",
                    icon: .menuBarStars
                ) {
                    emitAction(model.pressActionPrefix + sub.id)
                }
            }
            entries.append(
                .submenu(
                    resolveText("plugin.menubar.action.subItems"),
                    id: "submenu:\(item.bundleID)",
                    icon: .chevronDown,
                    items: subEntries
                )
            )
        }

        entries.append(.divider(id: "div-fav:\(item.bundleID)"))

        entries.append(
            .item(
                resolveText(item.isFavoritePinned ? "plugin.menubar.action.unpin" : "plugin.menubar.action.pin"),
                id: "pin:\(item.bundleID)",
                icon: item.isFavoritePinned ? .starFilled : .star,
                selected: item.isFavoritePinned
            ) {
                emitAction(model.togglePinFavoriteActionPrefix + item.bundleID)
            }
        )

        if item.isFavoritePinned, let idx = favoriteIndex, favoriteCount > 1 {
            entries.append(
                .item(
                    resolveText("plugin.menubar.action.moveUp"),
                    id: "moveUp:\(item.bundleID)",
                    icon: .arrowUp,
                    enabled: idx > 0
                ) {
                    emitAction(model.moveFavoriteUpActionPrefix + item.bundleID)
                }
            )
            entries.append(
                .item(
                    resolveText("plugin.menubar.action.moveDown"),
                    id: "moveDown:\(item.bundleID)",
                    icon: .arrowDown,
                    enabled: idx < favoriteCount - 1
                ) {
                    emitAction(model.moveFavoriteDownActionPrefix + item.bundleID)
                }
            )
        }

        entries.append(.divider(id: "div-tier:\(item.bundleID)"))
        entries.append(.section(resolveText("plugin.menubar.section.tier"), id: "sec-tier:\(item.bundleID)"))

        entries.append(
            .item(
                resolveText("plugin.menubar.tier.pinnedVisible"),
                id: "tier-pinned:\(item.bundleID)",
                icon: .pin,
                selected: item.tier == .pinnedVisible
            ) {
                emitAction(model.setTierActionPrefix + "pinnedVisible:" + item.bundleID)
            }
        )
        entries.append(
            .item(
                resolveText("plugin.menubar.tier.collected"),
                id: "tier-collected:\(item.bundleID)",
                icon: .eyeSlash,
                selected: item.tier == .collected
            ) {
                emitAction(model.setTierActionPrefix + "collected:" + item.bundleID)
            }
        )
        entries.append(
            .item(
                resolveText("plugin.menubar.tier.alwaysHidden"),
                id: "tier-alwaysHidden:\(item.bundleID)",
                icon: .mistVeil,
                selected: item.tier == .alwaysHidden
            ) {
                emitAction(model.setTierActionPrefix + "alwaysHidden:" + item.bundleID)
            }
        )

        return entries
    }

    private func sectionHeader(title: String, count: Int, accent: Color, icon: JadeIconName? = nil) -> some View {
        HStack(spacing: 5) {
            if let icon {
                JadeIcon(name: icon, size: 10, style: .engraved, material: deckPalette.iconAccentMaterial)
                    .foregroundStyle(accent)
            }
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(accent)
            Text("\(count)")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(accent.opacity(0.75))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
    }

    private var mistStateView: some View {
        HStack(spacing: 8) {
            JadeIcon(name: .mistVeil, size: 18, style: .duoJade, material: deckPalette.iconAccentMaterial)
            Text(resolveText("island.action.mist"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(secondaryInk)
            Spacer(minLength: 0)
            Text("\(model.totalCount)")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(tertiaryInk)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 88)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(deckPalette.subtleCellFill)
        )
    }

    private var permissionStateView: some View {
        VStack(spacing: 10) {
            JadeIcon(name: .accessibility, size: 24, style: .duoJade, material: deckPalette.iconAccentMaterial)
            Text(resolveText("plugin.menubar.permission.title"))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(primaryInk)
            JadePill(
                resolveText("plugin.menubar.permission.authorize"),
                icon: .permissionKey,
                emphasis: .prominent,
                material: deckPalette.iconAccentMaterial,
                height: 28,
                horizontalPadding: 14,
                fontSize: 11.5
            ) {
                emitAction(model.requestAccessibilityActionID)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 132)
    }

    private var emptyStateView: some View {
        VStack(spacing: 8) {
            JadeIcon(name: .menuBarStars, size: 22, style: .duoJade, material: deckPalette.iconAccentMaterial)
                .opacity(0.75)
            Text(resolveText("plugin.menubar.empty.title"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(secondaryInk)
            MenuBarDeckHeaderPill(
                title: resolveText("plugin.menubar.action.scan"),
                icon: .refresh,
                highlighted: false,
                champagne: champagne,
                champagneBright: champagneBright,
                obsidianGlyph: obsidianGlyph
            ) {
                emitAction(model.scanActionID)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 132)
    }

    private var noMatchingAppsStateView: some View {
        VStack(spacing: 8) {
            JadeIcon(name: .search, size: 20, style: .duoJade, material: deckPalette.iconAccentMaterial)
                .opacity(0.75)
            Text(resolveText("plugin.menubar.empty.noMatches"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(secondaryInk)
            MenuBarDeckHeaderPill(
                title: resolveText("plugin.menubar.action.resetFilter"),
                icon: .resetTransform,
                highlighted: false,
                champagne: champagne,
                champagneBright: champagneBright,
                obsidianGlyph: obsidianGlyph
            ) {
                searchQuery = ""
                statusFilter = .all
            }
        }
        .frame(maxWidth: .infinity, minHeight: 132)
    }

    // MARK: - Action Dispatch

    private func emitAction(_ actionID: String) {
        if actionID == model.scanActionID {
            MenuBarDeckIconCache.shared.clearMisses()
        }
        var fields: [String: PluginSettingValue] = [:]
        if !searchQuery.isEmpty {
            fields["search"] = .string(searchQuery)
        }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID,
                fieldValues: fields
            )
        )
    }
}
