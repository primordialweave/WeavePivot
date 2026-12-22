import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Direct Menu Bar Star-Vault Dropdown (`独立菜单栏下拉星匣`, Prototype Image 1 Left)

/// Translucent Song Celadon (`宋瓷青玉` Light / `玄墨青玉` Dark) standalone menu-bar dropdown drawer:
/// - Top bar: celadon gold-rimmed multi-blade Star-Gate Iris + `LIANXING // 敛星` (`STAR-VAULT · 星穹`) +
///   `ALL · ACTIVE · VEILED` 3-stop brushed-gold vernier slider + right-edge vertical diamond-knurled scan roller!
/// - Body: raised Song Celadon `VISIBLE BAR` tray separated by a full-width **draggable knurled champagne-gold
///   `MERIDIAN PARTITION BAR`** from the recessed `VEILED VAULT` (`12 VEILED APPS`) tray — drag any app medallion
///   across the gold bar to hide/unhide, or drag the gold bar vertically to rebalance the split ratio!
struct LianxingStandaloneDropdownView: View {
    let model: JadeMenuBarDeckModel
    let style: LianxingInstrumentStyle
    let hiddenCount: Int
    let viewportHeight: CGFloat
    let autoFocusOnAppear: Bool
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onActionID: (String) -> Void
    let onDismiss: (() -> Void)?

    @State private var statusFilter: JadeMenuBarDeckFilterMode = .all
    @State private var isSearchExpanded: Bool
    @State private var searchQuery: String
    @State private var searchFocusToken: UInt64 = 0
    @State private var splitRatio: CGFloat = 0.46
    @State private var dragBaseRatio: CGFloat?

    init(
        model: JadeMenuBarDeckModel,
        style: LianxingInstrumentStyle,
        hiddenCount: Int,
        viewportHeight: CGFloat,
        autoFocusOnAppear: Bool,
        reduceMotion: Bool,
        resolveText: @escaping (String) -> String,
        onActionID: @escaping (String) -> Void,
        onDismiss: (() -> Void)?
    ) {
        self.model = model
        self.style = style
        self.hiddenCount = hiddenCount
        self.viewportHeight = viewportHeight
        self.autoFocusOnAppear = autoFocusOnAppear
        self.reduceMotion = reduceMotion
        self.resolveText = resolveText
        self.onActionID = onActionID
        self.onDismiss = onDismiss
        self._isSearchExpanded = State(initialValue: autoFocusOnAppear || !model.searchQuery.isEmpty)
        self._searchQuery = State(initialValue: model.searchQuery)
    }

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredItems: [JadeMenuBarDeckAppItem] {
        let byQuery: [JadeMenuBarDeckAppItem] = trimmedQuery.isEmpty
            ? model.items
            : model.items.filter { item in
                item.appName.lowercased().contains(trimmedQuery)
                    || item.bundleID.lowercased().contains(trimmedQuery)
                    || item.searchTokens.contains(trimmedQuery)
            }
        switch statusFilter {
        case .all: return byQuery
        case .running: return byQuery.filter(\.isRunning)
        case .collected: return byQuery.filter(\.isHidden)
        }
    }

    private var visibleBarItems: [JadeMenuBarDeckAppItem] {
        filteredItems.filter { !$0.isHidden }
    }

    private var veiledVaultItems: [JadeMenuBarDeckAppItem] {
        filteredItems.filter(\.isHidden)
    }

    var body: some View {
        let totalTrayHeight = max(210, viewportHeight - 130)
        let upperHeight = max(84, min(totalTrayHeight - 84, totalTrayHeight * splitRatio))
        let lowerHeight = max(84, totalTrayHeight - upperHeight)

        ZStack {
            LianxingCeladonSurface(
                style: style,
                cornerRadius: 22,
                brushedGoldOutline: false,
                showsCornerBolts: true
            )

            if model.status == .mistRedacted {
                LianxingMistShutterView(
                    style: style,
                    cornerRadius: 22,
                    mistLabel: resolveText("plugin.menubar.label.mistShielded")
                )
                .frame(height: 220)
            } else {
                VStack(spacing: 12) {
                    // TOP INSTRUMENT HEADER (`Iris` + `LIANXING // 敛星` + `ALL · ACTIVE · VEILED` + vertical knurled scan wheel)
                    HStack(alignment: .center, spacing: 12) {
                        Button {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            onActionID(model.toggleRevealActionID)
                        } label: {
                            LianxingStarGateIris(
                                isOpen: model.isTemporarilyRevealed,
                                centerCount: nil,
                                showsArmillaryChartWhenOpen: true,
                                showsGraduatedBezel: false,
                                style: style,
                                diameter: 52
                            )
                            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: model.isTemporarilyRevealed)
                        }
                        .buttonStyle(.plain)
                        .jadeCursor(.pointer)
                        .jadeTooltip(resolveText(model.isTemporarilyRevealed ? "plugin.menubar.action.rehide" : "plugin.menubar.action.reveal"))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("LIANXING // \(resolveText("plugin.menubar.widget.title"))")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .tracking(0.35)
                                .foregroundStyle(style.primaryInk)
                                .lineLimit(1)
                            Text(resolveText("plugin.menubar.label.starVaultSubtitle"))
                                .font(.system(size: 9.2, weight: .medium, design: .rounded))
                                .tracking(0.85)
                                .foregroundStyle(style.secondaryInk)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 6)

                        LianxingVernierTriSwitch(
                            selected: statusFilter,
                            labels: (
                                resolveText("plugin.menubar.filter.all").uppercased(),
                                resolveText("plugin.menubar.filter.running").uppercased(),
                                resolveText("plugin.menubar.filter.collected").uppercased()
                            ),
                            style: style,
                            labelsAbove: false,
                            compact: false,
                            reduceMotion: reduceMotion
                        ) { statusFilter = $0 }
                        .frame(width: 124)

                        LianxingKnurledCrownWheel(
                            width: 14,
                            height: 44,
                            pattern: .verticalDiamond,
                            style: style,
                            tooltip: resolveText("plugin.menubar.action.scan")
                        ) {
                            onActionID(model.scanActionID)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)

                    // Etched porcelain hairline dividing header from VISIBLE BAR (`proto-dropdown`!)
                    Rectangle()
                        .fill(style.silkRule)
                        .frame(height: 0.75)
                        .padding(.horizontal, 20)

                    // On-demand inline Song Celadon engraved search ribbon (`⌘F` / whisper search trigger)
                    if isSearchExpanded {
                        HStack(spacing: 8) {
                            JadeIcon(name: .search, size: 12, style: .engraved, monochromeColor: style.secondaryInk)
                            JadeResponderSearchField(
                                placeholder: resolveText("plugin.menubar.search.placeholder"),
                                text: $searchQuery,
                                focusToken: searchFocusToken,
                                shouldHoldFocus: isSearchExpanded,
                                accentColor: NSColor(style.goldMid),
                                accessibilityID: "lianxing.dropdown.search",
                                onRequestFocus: { searchFocusToken &+= 1 },
                                onMoveSelection: { _ in },
                                onSubmit: {
                                    if let first = filteredItems.first, let pid = first.primaryItemID {
                                        onActionID("\(model.pressActionPrefix)\(pid)")
                                        onDismiss?()
                                    }
                                },
                                onEscape: {
                                    if !searchQuery.isEmpty {
                                        searchQuery = ""
                                    } else {
                                        isSearchExpanded = false
                                    }
                                }
                            )
                            .frame(height: 22)
                            Button {
                                searchQuery = ""
                                isSearchExpanded = false
                            } label: {
                                JadeIcon(name: .xmark, size: 11, style: .engraved, monochromeColor: style.secondaryInk)
                            }
                            .buttonStyle(.plain)
                            .jadeCursor(.pointer)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(
                            Capsule(style: .continuous)
                                .fill(style.wellBottom.opacity(0.85))
                                .overlay(Capsule(style: .continuous).strokeBorder(style.bezelInner, lineWidth: 0.8))
                        )
                        .padding(.horizontal, 20)
                    }

                    if model.status == .needsAccessibility {
                        accessibilityCeladonCard
                            .padding(.horizontal, 20)
                    } else {
                        // UPPER RAISED SONG CELADON TRAY: `VISIBLE BAR`
                        celadonVisibleTray(height: upperHeight)
                            .padding(.horizontal, 18)

                        // FULL-WIDTH PROUD DRAGGABLE FLANGED KNURLED MERIDIAN PARTITION BAR (`proto-dropdown`!)
                        LianxingMeridianPartitionBar(
                            style: style,
                            barStyle: .knurledBarrel,
                            caption: resolveText("plugin.menubar.label.meridianBar"),
                            onVerticalDrag: { deltaY in
                                if dragBaseRatio == nil { dragBaseRatio = splitRatio }
                                let base = dragBaseRatio ?? splitRatio
                                let next = min(0.72, max(0.28, base + deltaY / max(120, totalTrayHeight)))
                                splitRatio = next
                            },
                            onVerticalDragEnded: {
                                dragBaseRatio = nil
                                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            }
                        )
                        .padding(.horizontal, -3)

                        // LOWER SUNKEN SONG CELADON TRAY: `VEILED VAULT` (`12 VEILED APPS`)
                        celadonVeiledTray(height: lowerHeight)
                            .padding(.horizontal, 18)
                    }

                    // ENGRAVED FOOTER BAR
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        Text(resolveText(model.engineStatusKey).uppercased())
                            .font(.system(size: 8.6, weight: .semibold, design: .rounded))
                            .tracking(0.8)
                            .foregroundStyle(style.secondaryInk.opacity(0.86))
                        Text("·")
                            .foregroundStyle(style.tertiaryInk)
                        Text("\(model.totalCount)")
                            .font(.system(size: 8.6, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(style.warmGoldInk)
                        if model.uninstalledCount > 0 {
                            Button {
                                onActionID(model.cleanupUninstalledActionID)
                            } label: {
                                JadeIcon(name: .trash, size: 10.5, style: .engraved, monochromeColor: style.warmGoldInk)
                            }
                            .buttonStyle(.plain)
                            .jadeCursor(.pointer)
                            .jadeTooltip(resolveText("plugin.menubar.action.cleanupUninstalled.tooltip"))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 14)
                }
            }
        }
        .onChange(of: model.autoFocusSearchToken) { _, newToken in
            guard newToken > 0 else { return }
            withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                isSearchExpanded = true
                searchFocusToken &+= 1
            }
        }
    }

    private func celadonVisibleTray(height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let columns = Array(repeating: GridItem(.adaptive(minimum: 40, maximum: 44), spacing: 8), count: 1)
        _ = columns

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(resolveText("plugin.menubar.label.visibleBar"))
                    .font(.system(size: 10.2, weight: .semibold, design: .rounded))
                    .tracking(0.85)
                    .foregroundStyle(style.primaryInk.opacity(0.88))
                Spacer(minLength: 0)
                Button {
                    withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                        isSearchExpanded.toggle()
                        if isSearchExpanded { searchFocusToken &+= 1 }
                    }
                } label: {
                    JadeIcon(name: .search, size: 11.5, style: .engraved, monochromeColor: isSearchExpanded ? style.warmGoldInk : style.secondaryInk)
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .jadeTooltip(resolveText("plugin.menubar.search.placeholder"))

                Button {
                    onActionID(model.toggleRevealActionID)
                } label: {
                    Text("+ / −")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(style.warmGoldInk)
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .jadeTooltip(resolveText(model.isTemporarilyRevealed ? "plugin.menubar.action.rehide" : "plugin.menubar.action.reveal"))
            }

            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 40, maximum: 44), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(visibleBarItems) { item in
                        dropdownMedallion(for: item, isSunken: false)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(
            shape
                .fill(LinearGradient(colors: [style.raisedCardTop, style.raisedCardBottom], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(shape.strokeBorder(Color.white.opacity(style.isDark ? 0.16 : 0.90), lineWidth: 1.0))
                .shadow(color: style.dropShadow.opacity(0.32), radius: 5, y: 2.5)
        )
        .dropDestination(for: String.self) { bundleIDs, _ in
            guard let first = bundleIDs.first, !first.isEmpty else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            onActionID("\(model.setTierActionPrefix)\(JadeMenuBarAppTier.pinnedVisible.rawValue):\(first)")
        }
    }

    private func celadonVeiledTray(height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(resolveText("plugin.menubar.label.veiledVault"))
                    .font(.system(size: 10.2, weight: .semibold, design: .rounded))
                    .tracking(0.85)
                    .foregroundStyle(style.primaryInk.opacity(0.82))
                Spacer(minLength: 0)
                Text(String(format: resolveText("plugin.menubar.label.veiledApps"), Int64(hiddenCount)))
                    .font(.system(size: 8.6, weight: .semibold, design: .rounded))
                    .tracking(0.55)
                    .monospacedDigit()
                    .foregroundStyle(style.secondaryInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule(style: .continuous)
                            .fill(style.wellTop.opacity(0.75))
                            .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(style.isDark ? 0.12 : 0.72), lineWidth: 0.6))
                    )
            }

            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 40, maximum: 44), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(veiledVaultItems) { item in
                        dropdownMedallion(for: item, isSunken: true)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(
            shape
                .fill(LinearGradient(colors: [style.wellTop.opacity(0.84), style.wellBottom.opacity(0.92)], startPoint: .top, endPoint: .bottom))
                // Top-edge milled porcelain recess overhang shadow so VEILED VAULT sits unmistakably deeper than VISIBLE BAR
                .overlay(alignment: .top) {
                    LinearGradient(
                        colors: [style.dropShadow.opacity(style.isDark ? 0.56 : 0.24), style.wellTop.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 14)
                    .clipShape(shape)
                }
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [style.bezelInner, Color.white.opacity(style.isDark ? 0.16 : 0.90)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.0
                    )
                )
        )
        .dropDestination(for: String.self) { bundleIDs, _ in
            guard let first = bundleIDs.first, !first.isEmpty else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            onActionID("\(model.setTierActionPrefix)\(JadeMenuBarAppTier.collected.rawValue):\(first)")
        }
    }

    private func dropdownMedallion(for item: JadeMenuBarDeckAppItem, isSunken: Bool) -> some View {
        LianxingAppMedallion(
            item: item,
            style: style,
            shapeStyle: .squircle(cornerRadius: 10),
            size: 40,
            isSunkenVeiled: isSunken,
            isSelected: false,
            isDraggable: true,
            resolveText: resolveText,
            onTrigger: {
                if let pid = item.primaryItemID {
                    onActionID("\(model.pressActionPrefix)\(pid)")
                    onDismiss?()
                } else {
                    onActionID("\(model.toggleHideActionPrefix)\(item.bundleID)")
                }
            },
            onTriggerSubItem: { subID in
                onActionID("\(model.pressActionPrefix)\(subID)")
                onDismiss?()
            },
            onToggleHide: {
                onActionID("\(model.toggleHideActionPrefix)\(item.bundleID)")
            },
            onSetTier: { tier in
                onActionID("\(model.setTierActionPrefix)\(tier.rawValue):\(item.bundleID)")
            },
            onTogglePin: {
                onActionID("\(model.togglePinFavoriteActionPrefix)\(item.bundleID)")
            },
            onMoveUp: item.isFavoritePinned ? { onActionID("\(model.moveFavoriteUpActionPrefix)\(item.bundleID)") } : nil,
            onMoveDown: item.isFavoritePinned ? { onActionID("\(model.moveFavoriteDownActionPrefix)\(item.bundleID)") } : nil
        )
    }

    private var accessibilityCeladonCard: some View {
        Button {
            onActionID(model.requestAccessibilityActionID)
        } label: {
            VStack(spacing: 8) {
                JadeIcon(name: .permissionKey, size: 22, style: .engraved, monochromeColor: style.warmGoldInk)
                Text(resolveText("plugin.menubar.empty.subtitle"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(style.primaryInk)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(style.raisedCardTop)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(style.bezelInner, lineWidth: 0.9))
            )
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
    }
}

// MARK: - Control Center `4×2` STAR-TRAY // 星盘 & `2×2` Card (`ADR-039`, Prototype Image 1 Right Middle)

struct LianxingControlCenterDeckView: View {
    let model: JadeMenuBarDeckModel
    let tileSize: ControlCenterTileSize
    let style: LianxingInstrumentStyle
    let hiddenCount: Int
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onActionID: (String) -> Void

    var body: some View {
        ZStack {
            if model.status == .mistRedacted {
                LianxingMistShutterView(
                    style: style,
                    cornerRadius: 20,
                    mistLabel: resolveText("plugin.menubar.label.mistShielded")
                )
            } else if tileSize == .card2x2 {
                compact2x2StarTrayCard
            } else {
                wide4x2StarTrayWithBrassHingeCard
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var wide4x2StarTrayWithBrassHingeCard: some View {
        let displayItems = Array(model.items.prefix(12))

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let w = max(220, proxy.size.width)
                    let h = max(104, proxy.size.height)
                    let trayW = max(180, w - 12)
                    let cellD = max(25, min(34, (trayW - 64) / 6.0))

                    ZStack(alignment: .trailing) {
                        // Main Song Celadon Star-Tray body
                        ZStack {
                            LianxingCeladonSurface(style: style, cornerRadius: 20, brushedGoldOutline: false)

                            VStack(alignment: .leading, spacing: 7) {
                                Text(resolveText("plugin.menubar.label.starTray"))
                                    .font(.system(size: 10.0, weight: .bold, design: .rounded))
                                    .tracking(0.65)
                                    .foregroundStyle(style.primaryInk.opacity(0.92))
                                    .lineLimit(1)

                                if displayItems.isEmpty {
                                    HStack {
                                        Text(resolveText("plugin.menubar.empty.title"))
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(style.secondaryInk)
                                        Spacer()
                                    }
                                    .frame(maxHeight: .infinity)
                                } else {
                                    let cols = Array(repeating: GridItem(.flexible(), spacing: 6), count: 6)
                                    LazyVGrid(columns: cols, alignment: .center, spacing: 7) {
                                        ForEach(displayItems) { item in
                                            LianxingAppMedallion(
                                                item: item,
                                                style: style,
                                                shapeStyle: .circular,
                                                size: cellD,
                                                isSunkenVeiled: item.isHidden,
                                                isSelected: false,
                                                isDraggable: false,
                                                resolveText: resolveText,
                                                onTrigger: {
                                                    if let pid = item.primaryItemID {
                                                        onActionID("\(model.pressActionPrefix)\(pid)")
                                                    } else {
                                                        onActionID("\(model.toggleHideActionPrefix)\(item.bundleID)")
                                                    }
                                                },
                                                onTriggerSubItem: { onActionID("\(model.pressActionPrefix)\($0)") },
                                                onToggleHide: { onActionID("\(model.toggleHideActionPrefix)\(item.bundleID)") },
                                                onSetTier: { onActionID("\(model.setTierActionPrefix)\($0.rawValue):\(item.bundleID)") },
                                                onTogglePin: { onActionID("\(model.togglePinFavoriteActionPrefix)\(item.bundleID)") },
                                                onMoveUp: nil,
                                                onMoveDown: nil
                                            )
                                        }
                                    }
                                }
                            }
                            .padding(.leading, 14)
                            .padding(.trailing, 26)
                            .padding(.vertical, 12)
                        }
                        .frame(width: trayW, height: h)
                        .frame(maxWidth: .infinity, alignment: .leading)

                        // Right-edge physical 3D brushed-brass hinged pull tab -> opens Direct Menu Bar Star-Vault Dropdown (Decision A3!)
                        Button {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            onActionID(model.openDropdownActionID ?? "menubar.openDropdown")
                        } label: {
                            brassHingedPullTab
                        }
                        .buttonStyle(.plain)
                        .jadeCursor(.pointer)
                        .jadeTooltip(resolveText("plugin.menubar.label.openDropdown"))
                        .accessibilityLabel(resolveText("plugin.menubar.label.openDropdown"))
                    }
                    .frame(width: w, height: h)
                }
            }
    }

    /// 3-knuckle watchmaker cylindrical brushed-brass hinge + beveled U-bracket finger pull (`proto-cc 4×2`!).
    private var brassHingedPullTab: some View {
        HStack(spacing: -2.2) {
            // Curved beveled solid-brass finger-pull U-bracket with deep shadow aperture
            ZStack {
                RoundedRectangle(cornerRadius: 5.0, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: style.goldCream, location: 0.00),
                                .init(color: style.goldLight, location: 0.26),
                                .init(color: style.goldMid, location: 0.68),
                                .init(color: style.goldDeep, location: 1.00)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 21, height: 34)
                    .overlay(
                        RoundedRectangle(cornerRadius: 5.0, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.78), style.goldBronzeShadow.opacity(0.82)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.85
                            )
                    )
                    .shadow(color: style.dropShadow.opacity(0.72), radius: 3.0, x: -1.5, y: 1.8)

                // Recessed celadon/shadow finger-hook aperture inside the brass U-bracket
                RoundedRectangle(cornerRadius: 2.6, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [style.dropShadow.opacity(style.isDark ? 0.85 : 0.45), style.wellTop.opacity(0.85)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 8.5, height: 19)
                    .overlay(
                        RoundedRectangle(cornerRadius: 2.6, style: .continuous)
                            .strokeBorder(style.goldBronzeShadow.opacity(0.78), lineWidth: 0.65)
                    )
                    .offset(x: 1.0)
            }

            // 3-knuckle interlocking cylindrical vertical brass hinge barrel with turned top/bottom pins
            VStack(spacing: 0.5) {
                // Top turned hinge pin cap
                Capsule(style: .continuous)
                    .fill(LinearGradient(colors: [style.goldBronzeShadow, style.goldCream, style.goldMid], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 5.4, height: 3.2)

                ForEach(0..<3, id: \.self) { idx in
                    RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: style.goldBronzeShadow, location: 0.00),
                                    .init(color: style.goldLight, location: 0.24),
                                    .init(color: style.goldCream, location: 0.42),
                                    .init(color: style.goldMid, location: 0.72),
                                    .init(color: style.goldDeep, location: 1.00)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 8.0, height: idx == 1 ? 15.0 : 10.2)
                        .overlay(
                            RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                                .strokeBorder(style.goldBronzeShadow.opacity(0.78), lineWidth: 0.6)
                        )
                }

                // Bottom turned hinge pin cap
                Capsule(style: .continuous)
                    .fill(LinearGradient(colors: [style.goldBronzeShadow, style.goldCream, style.goldMid], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 5.4, height: 3.2)
            }
            .shadow(color: style.dropShadow.opacity(0.74), radius: 2.6, y: 1.6)
        }
    }

    private var compact2x2StarTrayCard: some View {
        let displayItems = Array(model.items.prefix(6))

        return ZStack {
            LianxingCeladonSurface(style: style, cornerRadius: 20, brushedGoldOutline: false)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    LianxingStarGateIris(
                        isOpen: model.isTemporarilyRevealed,
                        centerCount: nil,
                        showsArmillaryChartWhenOpen: true,
                        showsGraduatedBezel: false,
                        style: style,
                        diameter: 28
                    )
                    Text(resolveText("plugin.menubar.widget.title"))
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(style.primaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button {
                        onActionID(model.openDropdownActionID ?? "menubar.openDropdown")
                    } label: {
                        JadeIcon(name: .arrowRight, size: 11, style: .engraved, monochromeColor: style.warmGoldInk)
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                    .jadeTooltip(resolveText("plugin.menubar.label.openDropdown"))
                }

                LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 7), count: 3), spacing: 7) {
                    ForEach(displayItems) { item in
                        LianxingAppMedallion(
                            item: item,
                            style: style,
                            shapeStyle: .circular,
                            size: 32,
                            isSunkenVeiled: item.isHidden,
                            isSelected: false,
                            isDraggable: false,
                            resolveText: resolveText,
                            onTrigger: {
                                if let pid = item.primaryItemID {
                                    onActionID("\(model.pressActionPrefix)\(pid)")
                                } else {
                                    onActionID("\(model.toggleHideActionPrefix)\(item.bundleID)")
                                }
                            },
                            onTriggerSubItem: { onActionID("\(model.pressActionPrefix)\($0)") },
                            onToggleHide: { onActionID("\(model.toggleHideActionPrefix)\(item.bundleID)") },
                            onSetTier: { onActionID("\(model.setTierActionPrefix)\($0.rawValue):\(item.bundleID)") },
                            onTogglePin: { onActionID("\(model.togglePinFavoriteActionPrefix)\(item.bundleID)") },
                            onMoveUp: nil,
                            onMoveDown: nil
                        )
                    }
                }
            }
            .padding(12)
        }
    }
}

// MARK: - Dedicated Control Center `1×1` / `2×1` Horological Instruments (`menuBarReveal` Iris · `menuBarScan` Rotary Disc)

public enum LianxingControlCenterTileKind: Equatable, Sendable {
    case revealIris
    case scanDial
}

/// Bespoke Song Celadon Control Center instrument tiles matching Prototype Image 1 Right Top:
/// - **`.revealIris` (`menuBarReveal`)**: Multi-blade celadon-gold Star-Gate Iris + `12 HIDDEN` / `REVEALED` caption
/// - **`.scanDial` (`menuBarScan`)**: Radially-brushed champagne-gold rotary calibration dial with 36 micro ticks + `SCAN · ACTIVE`
public struct LianxingControlCenterTile: View {
    public let kind: LianxingControlCenterTileKind
    public let title: String
    public let subtitle: String?
    public let size: ControlCenterTileSize
    public let isActive: Bool
    public let isEnabled: Bool
    public let action: @MainActor () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var scanRotationDegrees: Double = 0
    @State private var isHovered = false

    public init(
        kind: LianxingControlCenterTileKind,
        title: String,
        subtitle: String? = nil,
        size: ControlCenterTileSize,
        isActive: Bool,
        isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.size = size
        self.isActive = isActive
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        let style = LianxingInstrumentStyle.celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        let palette = JadeInstrumentPalette.celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        let captionText = (subtitle?.isEmpty == false ? subtitle! : title).uppercased()

        Button {
            guard isEnabled else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            if kind == .scanDial {
                withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                    scanRotationDegrees += 60
                }
            }
            action()
        } label: {
            Group {
                if size == .pill2x1 {
                    HStack(spacing: 10) {
                        instrumentCore(style: style, diameter: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title)
                                .font(.system(size: 11.2, weight: .semibold, design: .rounded))
                                .foregroundStyle(palette.primaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                            Text(captionText)
                                .font(.system(size: 8.6, weight: .medium, design: .rounded))
                                .tracking(0.45)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        JadeInstrumentCeladonShell(
                            shape: Capsule(style: .continuous),
                            palette: palette,
                            isHighlighted: isHovered || isActive,
                            brushedGoldOutline: isHovered || isActive,
                            rimThickness: 4.0
                        )
                    }
                    .contentShape(Capsule(style: .continuous))
                } else {
                    // Unified `1×1` Pure Circular Song Celadon Orb (`HOROLOGY_INSTRUMENT_STANDARD`: circular, ZERO text!)
                    ZStack {
                        JadeInstrumentCeladonShell(
                            shape: Circle(),
                            palette: palette,
                            isHighlighted: isHovered || isActive,
                            brushedGoldOutline: isHovered || isActive,
                            rimThickness: 3.8
                        )
                        instrumentCore(style: style, diameter: kind == .scanDial ? 54 : 50)
                    }
                    .frame(width: 64, height: 64)
                    .contentShape(Circle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.54)
        .jadeCursor(.pointer)
        .jadeTooltip(subtitle.map { "\(title) · \($0)" } ?? title)
        .accessibilityLabel(title)
        .accessibilityValue(captionText)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }

    @ViewBuilder
    private func instrumentCore(style: LianxingInstrumentStyle, diameter: CGFloat) -> some View {
        switch kind {
        case .revealIris:
            LianxingStarGateIris(
                isOpen: isActive,
                centerCount: nil,
                showsArmillaryChartWhenOpen: true,
                showsGraduatedBezel: false,
                style: style,
                diameter: diameter
            )
            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isActive)

        case .scanDial:
            // High-contrast twin-cone sunburst 18K brushed champagne-gold lathe disc + 48 perimeter graduations (`proto-cc`!)
            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let tickOuterR = min(sz.width, sz.height) * 0.49
                let discR = tickOuterR * 0.79

                // 48 perimeter micro-ticks with distinct cardinal (12/3/6/9) graduations
                for i in 0..<48 {
                    let a = (Double(i) / 48.0) * .pi * 2.0 - .pi / 2.0
                    let isCardinal = i % 12 == 0
                    let isMaj = i % 4 == 0
                    let tickLen: CGFloat = isCardinal ? 4.4 : (isMaj ? 3.3 : 1.9)
                    var tk = Path()
                    tk.move(to: CGPoint(x: c.x + cos(a) * (discR + 1.1), y: c.y + sin(a) * (discR + 1.1)))
                    tk.addLine(to: CGPoint(x: c.x + cos(a) * (discR + 1.1 + tickLen), y: c.y + sin(a) * (discR + 1.1 + tickLen)))
                    ctx.stroke(
                        tk,
                        with: .color(isCardinal ? style.goldDeep.opacity(0.92) : (isMaj ? style.goldMid.opacity(0.86) : style.goldMid.opacity(0.42))),
                        lineWidth: isCardinal ? 1.0 : (isMaj ? 0.78 : 0.46)
                    )
                }

                // Grounded soft shadow beneath the solid gold knob
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - discR + 0.7, y: c.y - discR + 2.2, width: discR * 2, height: discR * 2)),
                    with: .color(style.dropShadow.opacity(0.65))
                )

                // Twin-cone anisotropic sunburst 18K champagne-gold lathe reflection
                let discRect = CGRect(x: c.x - discR, y: c.y - discR, width: discR * 2, height: discR * 2)
                ctx.fill(
                    Path(ellipseIn: discRect),
                    with: .conicGradient(
                        Gradient(stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: Color.white.opacity(0.96), location: 0.06),
                            .init(color: style.goldLight, location: 0.14),
                            .init(color: style.goldDeep, location: 0.28),
                            .init(color: style.goldMid, location: 0.42),
                            .init(color: Color.white.opacity(0.94), location: 0.56),
                            .init(color: style.goldLight, location: 0.66),
                            .init(color: style.goldDeep, location: 0.80),
                            .init(color: style.goldMid, location: 0.92),
                            .init(color: style.goldCream, location: 1.00)
                        ]),
                        center: c,
                        angle: .degrees(-48 + scanRotationDegrees)
                    )
                )

                // Subtle concentric lathe micro-turning rings catching specular light
                for frac in [0.28, 0.50, 0.70, 0.86] as [CGFloat] {
                    let rr = discR * frac
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                        with: .color(style.goldBronzeShadow.opacity(0.14)),
                        lineWidth: 0.45
                    )
                }

                // Stepped chamfered bronze-to-ivory perimeter bezel ring
                ctx.stroke(
                    Path(ellipseIn: discRect),
                    with: .linearGradient(
                        Gradient(colors: [Color.white.opacity(0.90), style.goldBronzeShadow.opacity(0.80)]),
                        startPoint: CGPoint(x: discRect.minX, y: discRect.minY),
                        endPoint: CGPoint(x: discRect.maxX, y: discRect.maxY)
                    ),
                    lineWidth: 1.15
                )

                // Engraved calibration index notch rotating smoothly on tap
                let notchAngle = (-90.0 + scanRotationDegrees) * .pi / 180.0
                var notch = Path()
                notch.move(to: CGPoint(x: c.x + cos(notchAngle) * (discR * 0.42), y: c.y + sin(notchAngle) * (discR * 0.42)))
                notch.addLine(to: CGPoint(x: c.x + cos(notchAngle) * (discR * 0.85), y: c.y + sin(notchAngle) * (discR * 0.85)))
                ctx.stroke(notch, with: .color(style.goldBronzeShadow.opacity(0.90)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            .frame(width: diameter, height: diameter)
        }
    }
}

// MARK: - Mist Privacy Star-Gate Iris Shutter (`敛星迷雾星门闭闸`)

struct LianxingMistShutterView: View {
    let style: LianxingInstrumentStyle
    let cornerRadius: CGFloat
    let mistLabel: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        GeometryReader { proxy in
            let minSide = max(64, min(proxy.size.width, proxy.size.height))
            let irisD = max(38, min(84, minSide * 0.56))
            let showCaption = proxy.size.height >= 88

            ZStack {
                if style.isCeladon {
                    LianxingCeladonSurface(style: style, cornerRadius: cornerRadius, brushedGoldOutline: true)
                } else {
                    LianxingObsidianChassis(style: style, cornerRadius: cornerRadius, showsCornerScrews: true)
                }

                VStack(spacing: showCaption ? 5 : 0) {
                    ZStack {
                        LianxingStarGateIris(
                            isOpen: false,
                            centerCount: nil,
                            showsArmillaryChartWhenOpen: false,
                            showsGraduatedBezel: false,
                            style: style,
                            diameter: irisD
                        )
                        JadeIcon(
                            name: .mistVeil,
                            size: max(10.5, irisD * 0.22),
                            style: .engraved,
                            monochromeColor: style.isCeladon ? (style.isDark ? style.goldCream : style.primaryInk) : style.goldCream
                        )
                    }
                    if showCaption {
                        Text(mistLabel)
                            .font(.system(size: 8.6, weight: .semibold, design: .rounded))
                            .tracking(0.55)
                            .foregroundStyle(style.isCeladon ? style.secondaryInk : style.warmGoldInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                .padding(8)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(shape)
        }
        .accessibilityLabel(mistLabel)
    }
}
