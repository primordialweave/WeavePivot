import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Bounded `@MainActor` macOS app-icon cache for `JadeObsidianMenuBarDeckView`.
/// Resolves native `.app` bundle icons without repeated disk I/O during scrolling.
@MainActor
private final class MenuBarDeckIconCache {
    static let shared = MenuBarDeckIconCache()

    private let cache: NSCache<NSString, NSImage> = {
        let storage = NSCache<NSString, NSImage>()
        storage.countLimit = 96
        return storage
    }()

    func appIcon(bundleID: String, bundlePath: String?) -> NSImage? {
        let cacheKey = "\(bundleID)::\(bundlePath ?? "")" as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }

        let resolvedPath = preferredAppBundlePath(bundleID: bundleID, rawPath: bundlePath)
        guard let resolvedPath, FileManager.default.fileExists(atPath: resolvedPath) else {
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
    public static let islandCompartmentViewportHeight: CGFloat = 158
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
        crownColor: Color = Color(red: 0.902, green: 0.812, blue: 0.627),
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

    // MARK: - Obsidian Gold Palette

    private var champagne: Color { Color(red: 0.902, green: 0.812, blue: 0.627) }
    private var champagneBright: Color { Color(red: 0.965, green: 0.902, blue: 0.761) }
    private var amberGlow: Color { Color(red: 0.929, green: 0.725, blue: 0.369) }
    private var primaryInk: Color { Color(red: 0.968, green: 0.953, blue: 0.918) }
    private var secondaryInk: Color { Color(red: 0.720, green: 0.694, blue: 0.646) }
    private var tertiaryInk: Color { Color(red: 0.545, green: 0.518, blue: 0.470) }
    private var obsidianBase: Color { Color(red: 0.056, green: 0.054, blue: 0.052) }
    private var obsidianGlyph: Color { Color(red: 0.055, green: 0.051, blue: 0.047) }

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

    public var body: some View {
        ZStack(alignment: .topLeading) {
            if showsBackdrop {
                obsidianSurfaceBackdrop
            }
            VStack(alignment: .leading, spacing: 8) {
                headerStrip
                if model.status == .active {
                    searchCapsule
                    statusFilterStrip
                }
                contentArea
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: showsBackdrop ? 16 : 0, style: .continuous))
        .overlay {
            if showsBackdrop {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                champagne.opacity(0.28),
                                Color.white.opacity(0.08),
                                Color.white.opacity(0.04)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
            }
        }
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.jadeAccentMaterial, .obsidianGold)
        .environment(\.jadeTooltipVisualStyle, .obsidianGold)
        .preferredColorScheme(.dark)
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
        }
        .allowsHitTesting(false)
    }

    // MARK: - Header Strip

    private var headerStrip: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                JadeIcon(name: .menuBarStars, size: 16, style: .duoJade, material: .obsidianGold)
                Text(resolveText(model.titleKey))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(primaryInk)

                if model.status == .active {
                    Text(model.hiddenCount > 0 ? "\(model.hiddenCount)/\(model.totalCount)" : "\(model.totalCount)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(model.hiddenCount > 0 ? champagneBright : secondaryInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(model.hiddenCount > 0 ? champagne.opacity(0.14) : Color.white.opacity(0.07))
                        )

                    Circle()
                        .fill(engineDotColor)
                        .frame(width: 6, height: 6)
                        .shadow(color: engineDotColor.opacity(0.65), radius: 3, x: 0, y: 0)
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
                HStack(spacing: 5) {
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
        .frame(height: 24)
    }

    /// Identical Obsidian Gold `JadeSearchCapsule` + `JadeResponderSearchField` used in Weave Island's top search bar.
    private var searchCapsule: some View {
        JadeSearchCapsule(
            hasQuery: !searchQuery.isEmpty,
            focused: searchFocused,
            clearLabel: resolveText("component.search.clear"),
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
                accentColor: NSColor(crownColor),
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
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.jadeAccentMaterial, .obsidianGold)
        .environment(\.jadeTooltipVisualStyle, .obsidianGold)
        .preferredColorScheme(.dark)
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
                    .padding(.horizontal, 7)
                    .frame(height: 20)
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
        .frame(height: 22)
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
            if filteredItems.isEmpty {
                emptyStateView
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
        let gridColumns = [
            GridItem(.flexible(minimum: 150), spacing: 8),
            GridItem(.flexible(minimum: 150), spacing: 8),
        ]
        let favorites = favoriteItems
        let hidden = hiddenItems
        let visible = visibleItems
        let runningCombined = favorites + hidden + visible
        let notRunning = notRunningFilteredItems
        let favoriteIndexLookup: [String: Int] = Dictionary(
            uniqueKeysWithValues: favorites.enumerated().map { ($0.element.bundleID, $0.offset) }
        )

        return ScrollViewReader { proxy in
            JadeScrollViewport {
                VStack(alignment: .leading, spacing: model.displayMode == .compactStarGrid ? 8 : 10) {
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
                            VStack(alignment: .leading, spacing: 6) {
                                sectionHeader(
                                    title: resolveText("plugin.menubar.section.favorites"),
                                    count: favorites.count,
                                    accent: amberGlow,
                                    icon: .starFilled
                                )
                                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 7) {
                                    ForEach(Array(favorites.enumerated()), id: \.element.id) { idx, item in
                                        tileView(
                                            for: item,
                                            favoriteIndex: idx,
                                            favoriteCount: favorites.count
                                        )
                                    }
                                }
                            }
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(amberGlow.opacity(reduceTransparency ? 0.14 : 0.065))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(amberGlow.opacity(0.24), lineWidth: 0.75)
                            )
                        }

                        if !hidden.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                sectionHeader(
                                    title: resolveText("plugin.menubar.section.hidden"),
                                    count: hidden.count,
                                    accent: champagneBright
                                )
                                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 7) {
                                    ForEach(hidden) { item in
                                        tileView(for: item, favoriteIndex: nil, favoriteCount: favorites.count)
                                    }
                                }
                            }
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(champagne.opacity(reduceTransparency ? 0.12 : 0.06))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(champagne.opacity(0.20), lineWidth: 0.75)
                            )
                        }

                        if !visible.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                if !favorites.isEmpty || !hidden.isEmpty {
                                    sectionHeader(
                                        title: resolveText("plugin.menubar.section.visible"),
                                        count: visible.count,
                                        accent: secondaryInk
                                    )
                                }
                                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 7) {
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
                .padding(.bottom, 2)
            }
            .frame(height: viewportHeight)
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
                        material: .muttonFatWhite
                    )
                    .opacity(0.75)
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
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.white.opacity(reduceTransparency ? 0.08 : 0.032))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.65)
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
                JadeIcon(name: icon, size: 10, style: .engraved, material: .obsidianGold)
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
            JadeIcon(name: .mistVeil, size: 18, style: .duoJade, material: .obsidianGold)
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
                .fill(Color.white.opacity(0.035))
        )
    }

    private var permissionStateView: some View {
        VStack(spacing: 10) {
            JadeIcon(name: .accessibility, size: 24, style: .duoJade, material: .obsidianGold)
            Text(resolveText("plugin.menubar.permission.title"))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(primaryInk)
            Button {
                emitAction(model.requestAccessibilityActionID)
            } label: {
                HStack(spacing: 6) {
                    JadeIcon(name: .permissionKey, size: 12, style: .engraved, material: .obsidianGold)
                    Text(resolveText("plugin.menubar.permission.authorize"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(obsidianGlyph)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [champagneBright, champagne],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
            }
            .buttonStyle(JadePressableStyle())
        }
        .frame(maxWidth: .infinity, minHeight: 132)
    }

    private var emptyStateView: some View {
        VStack(spacing: 8) {
            JadeIcon(name: .menuBarStars, size: 22, style: .duoJade, material: .obsidianGold)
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

    // MARK: - Action Dispatch

    private func emitAction(_ actionID: String) {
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

// MARK: - App Tile

private struct MenuBarDeckAppTile: View {
    let item: JadeMenuBarDeckAppItem
    let isSelected: Bool
    let resolveText: (String) -> String
    let champagne: Color
    let champagneBright: Color
    let overflowGlow: Color
    let primaryInk: Color
    let secondaryInk: Color
    let onTrigger: () -> Void
    let onTriggerSubItem: (String) -> Void
    let onToggleHide: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered: Bool = false
    @State private var isToggleHovered: Bool = false
    @State private var isSubBadgeHovered: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onTrigger) {
                HStack(spacing: 8) {
                    appIconView
                    HStack(spacing: 4) {
                        Text(item.appName)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(item.isRunning ? primaryInk : secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if item.isFavoritePinned {
                            JadeIcon(name: .starFilled, size: 9, style: .engraved, material: .obsidianGold)
                                .foregroundStyle(overflowGlow)
                        }

                        if item.isOverflowed {
                            Circle()
                                .fill(overflowGlow)
                                .frame(width: 5, height: 5)
                                .jadeTooltip(resolveText("plugin.menubar.badge.occluded"))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(item.primaryItemID == nil)
            .jadeTooltip(resolveText("plugin.menubar.action.open"))

            if item.itemCount > 1 {
                subItemsBadge
            }

            Button(action: onToggleHide) {
                HStack(spacing: 3) {
                    JadeIcon(
                        name: tierActionIcon,
                        size: 10.5,
                        style: .engraved,
                        material: item.isHidden ? .obsidianGold : .muttonFatWhite
                    )
                    Text(resolveText(tierActionTitleKey))
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(
                    item.isHidden
                        ? champagneBright
                        : (isToggleHovered ? champagneBright : secondaryInk)
                )
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            item.isHidden
                                ? champagne.opacity(isToggleHovered ? 0.24 : 0.15)
                                : Color.white.opacity(isToggleHovered ? 0.14 : 0.065)
                        )
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            item.isHidden
                                ? champagne.opacity(0.36)
                                : (isToggleHovered ? champagne.opacity(0.28) : Color.white.opacity(0.09)),
                            lineWidth: 0.65
                        )
                )
            }
            .buttonStyle(JadePressableStyle())
            .onHover { isToggleHovered = $0 }
            .jadeTooltip(
                item.tier == .alwaysHidden
                    ? resolveText("plugin.menubar.tier.alwaysHidden")
                    : resolveText(item.isHidden ? "plugin.menubar.action.unhide" : "plugin.menubar.action.collect")
            )
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(tileFillColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(tileBorderColor, lineWidth: isSelected ? 1.2 : 0.7)
        )
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : JadeMotion.micro) {
                isHovered = hovering
            }
        }
    }

    @ViewBuilder
    private var subItemsBadge: some View {
        if item.subItems.count > 1 {
            Button {
                let entries = item.subItems.enumerated().map { idx, sub in
                    let label = sub.title.isEmpty || sub.title == item.appName
                        ? "\(item.appName) #\(idx + 1)"
                        : sub.title
                    return JadeMenuEntry.item(
                        label,
                        id: "badge-sub:\(sub.id)",
                        icon: .menuBarStars
                    ) {
                        onTriggerSubItem(sub.id)
                    }
                }
                let hostWindow = NSApplication.shared.keyWindow ?? NSApplication.shared.mainWindow
                JadeMenuPresenter.shared.presentContextMenu(
                    at: NSEvent.mouseLocation,
                    in: hostWindow,
                    entries: entries,
                    accentMaterial: .obsidianGold,
                    surfacePalette: .obsidianGold
                )
            } label: {
                HStack(spacing: 2) {
                    Text("×\(item.itemCount)")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    JadeIcon(name: .chevronDown, size: 7, style: .engraved, material: .muttonFatWhite)
                }
                .foregroundStyle(isSubBadgeHovered ? champagneBright : secondaryInk)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSubBadgeHovered ? champagne.opacity(0.18) : Color.white.opacity(0.08))
                )
            }
            .buttonStyle(.plain)
            .onHover { isSubBadgeHovered = $0 }
            .jadeTooltip(resolveText("plugin.menubar.action.subItems"))
        } else {
            Text("×\(item.itemCount)")
                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(secondaryInk)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.white.opacity(0.08)))
        }
    }

    private var tierActionIcon: JadeIconName {
        switch item.tier {
        case .pinnedVisible: .eyeSlash
        case .collected: .eye
        case .alwaysHidden: .mistVeil
        }
    }

    private var tierActionTitleKey: String {
        switch item.tier {
        case .pinnedVisible: "plugin.menubar.action.collect"
        case .collected, .alwaysHidden: "plugin.menubar.action.unhide"
        }
    }

    private var tileFillColor: Color {
        if isSelected {
            return champagne.opacity(0.16)
        }
        if item.isHidden {
            return isHovered ? champagne.opacity(0.13) : Color.white.opacity(0.04)
        }
        return isHovered ? Color.white.opacity(0.09) : Color.white.opacity(0.042)
    }

    private var tileBorderColor: Color {
        if isSelected {
            return champagneBright.opacity(0.75)
        }
        if item.isHidden {
            return isHovered ? champagne.opacity(0.40) : champagne.opacity(0.18)
        }
        return isHovered ? champagne.opacity(0.28) : Color.white.opacity(0.08)
    }

    @ViewBuilder
    private var appIconView: some View {
        if let nsImage = MenuBarDeckIconCache.shared.appIcon(
            bundleID: item.bundleID,
            bundlePath: item.appBundlePath
        ) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: Color.black.opacity(0.32), radius: 2, x: 0, y: 1)
                .opacity(item.isRunning ? 1.0 : 0.55)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                JadeIcon(name: .menuBarStars, size: 13, style: .duoJade, material: .obsidianGold)
            }
            .frame(width: 24, height: 24)
            .opacity(item.isRunning ? 1.0 : 0.55)
        }
    }
}

// MARK: - Header Controls

private struct MenuBarDeckHeaderPill: View {
    let title: String
    let icon: JadeIconName
    let highlighted: Bool
    let champagne: Color
    let champagneBright: Color
    let obsidianGlyph: Color
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                JadeIcon(
                    name: icon,
                    size: 11,
                    style: .engraved,
                    material: highlighted ? .obsidianGold : .muttonFatWhite
                )
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(highlighted ? obsidianGlyph : champagneBright)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        highlighted
                            ? champagneBright
                            : champagne.opacity(isHovered ? 0.22 : 0.13)
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        highlighted ? champagneBright : champagne.opacity(0.32),
                        lineWidth: 0.7
                    )
            )
        }
        .buttonStyle(JadePressableStyle())
        .onHover { isHovered = $0 }
    }
}

private struct MenuBarDeckIconControl: View {
    let icon: JadeIconName
    let tooltip: String
    let champagne: Color
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            JadeIcon(name: icon, size: 12, style: .engraved, material: .muttonFatWhite)
                .opacity(isHovered ? 0.96 : 0.74)
                .frame(width: 26, height: 26)
                .background(
                    Circle()
                        .fill(Color.white.opacity(isHovered ? 0.12 : 0.06))
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isHovered ? champagne.opacity(0.30) : Color.white.opacity(0.09),
                            lineWidth: 0.7
                        )
                )
        }
        .buttonStyle(JadePressableStyle())
        .onHover { isHovered = $0 }
        .jadeTooltip(tooltip)
    }
}

// MARK: - Compact Obsidian Gold Star-Grid Cell (`MB-P3-01`)

private struct MenuBarDeckStarCell: View {
    let item: JadeMenuBarDeckAppItem
    let isSelected: Bool
    let resolveText: (String) -> String
    let champagne: Color
    let champagneBright: Color
    let overflowGlow: Color
    let onTrigger: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered: Bool = false

    private var cellSize: CGFloat { JadeObsidianMenuBarDeckView.starGridCellSize }

    private var tooltipText: String {
        switch item.tier {
        case .alwaysHidden:
            "\(item.appName) · \(resolveText("plugin.menubar.tier.alwaysHidden"))"
        case .collected:
            "\(item.appName) · \(resolveText("plugin.menubar.tier.collected"))"
        case .pinnedVisible:
            item.appName
        }
    }

    private var cellFillColor: Color {
        if reduceTransparency {
            if isSelected || isHovered {
                return Color(red: 0.165, green: 0.145, blue: 0.112)
            }
            return Color(red: 0.105, green: 0.098, blue: 0.090)
        }
        if isSelected {
            return champagne.opacity(0.20)
        }
        if isHovered {
            return champagne.opacity(0.14)
        }
        if item.isHidden {
            return champagne.opacity(0.065)
        }
        return Color.white.opacity(0.045)
    }

    private var ringColor: Color {
        if isSelected {
            return champagneBright.opacity(0.90)
        }
        if isHovered {
            return champagneBright.opacity(0.68)
        }
        switch item.tier {
        case .alwaysHidden:
            return overflowGlow.opacity(0.72)
        case .collected:
            return champagne.opacity(0.52)
        case .pinnedVisible:
            return Color.white.opacity(0.11)
        }
    }

    private var ringLineWidth: CGFloat {
        if isSelected { return 1.4 }
        if item.tier != .pinnedVisible { return 1.1 }
        return 0.7
    }

    var body: some View {
        Button(action: onTrigger) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(cellFillColor)
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(ringColor, lineWidth: ringLineWidth)

                iconGraphic
            }
            .overlay(alignment: .topLeading) {
                if item.isFavoritePinned {
                    JadeIcon(name: .starFilled, size: 7.5, style: .engraved, material: .obsidianGold)
                        .foregroundStyle(overflowGlow)
                        .padding(3.5)
                }
            }
            .overlay(alignment: .topTrailing) {
                if item.isOverflowed {
                    Circle()
                        .fill(overflowGlow)
                        .frame(width: 5, height: 5)
                        .padding(4)
                }
            }
            .frame(width: cellSize, height: cellSize)
            .scaleEffect((isHovered && !reduceMotion) ? 1.04 : 1.0)
        }
        .buttonStyle(JadePressableStyle())
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : JadeMotion.micro) {
                isHovered = hovering
            }
        }
        .jadeTooltip(tooltipText)
        .accessibilityLabel(item.appName)
    }

    @ViewBuilder
    private var iconGraphic: some View {
        if let nsImage = MenuBarDeckIconCache.shared.appIcon(
            bundleID: item.bundleID,
            bundlePath: item.appBundlePath
        ) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 26, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                .opacity(item.isRunning ? 1.0 : 0.55)
        } else {
            JadeIcon(name: .menuBarStars, size: 15, style: .duoJade, material: .obsidianGold)
                .opacity(item.isRunning ? 1.0 : 0.55)
        }
    }
}

// MARK: - Status Filter Capsule (`MB-P3-03`)

private struct MenuBarDeckFilterPill: View {
    let title: String
    let count: Int
    let isSelected: Bool
    let champagne: Color
    let champagneBright: Color
    let secondaryInk: Color
    let obsidianGlyph: Color
    let action: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Text(title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .opacity(isSelected ? 0.85 : 0.72)
            }
            .foregroundStyle(isSelected ? obsidianGlyph : (isHovered ? champagneBright : secondaryInk))
            .padding(.horizontal, 7.5)
            .frame(height: 20)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        isSelected
                            ? champagneBright
                            : Color.white.opacity(reduceTransparency ? (isHovered ? 0.16 : 0.10) : (isHovered ? 0.11 : 0.055))
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? champagneBright
                            : (isHovered ? champagne.opacity(0.28) : Color.white.opacity(0.09)),
                        lineWidth: 0.65
                    )
            )
        }
        .buttonStyle(JadePressableStyle())
        .onHover { isHovered = $0 }
    }
}

