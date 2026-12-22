import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveDesignSystem

/// Visual iOS/macOS Control Center «Add a Control» gallery (`ADR-039`, `BKD-08` Plugin-Free).
/// Directly renders real sculpted Liquid Celadon Jade control tiles (`1×1` circular orbs, `2×1` pills,
/// `4×1` sliders, and `2×2` preview cards) with top-left emerald `+` badges instead of a plain text list.
struct ShellControlCenterEditLibraryView: View {
    let controller: ApplicationController
    let pinnedControlIDs: Set<String>
    let statesByControlID: [String: ControlCenterControlState]
    var scrollable: Bool = true

    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private nonisolated static let maxViewportHeight: CGFloat = 248
    private nonisolated static let sectionSpacing: CGFloat = 14
    private nonisolated static let rowSpacing: CGFloat = 10
    private nonisolated static let sectionHeaderHeight: CGFloat = 16
    private nonisolated static let smallOrbRowHeight: CGFloat = 82
    private nonisolated static let pillRowHeight: CGFloat = 64
    private nonisolated static let sliderRowHeight: CGFloat = 64
    private nonisolated static let cardRowHeight: CGFloat = 116
    private nonisolated static let bleedY: CGFloat = 6

    private enum GalleryRowKind {
        case smallOrbs([ControlCenterControlDescriptor])
        case pills([ControlCenterControlDescriptor])
        case slider(ControlCenterControlDescriptor)
        case cards([ControlCenterControlDescriptor])

        var rowHeight: CGFloat {
            switch self {
            case .smallOrbs: ShellControlCenterEditLibraryView.smallOrbRowHeight
            case .pills: ShellControlCenterEditLibraryView.pillRowHeight
            case .slider: ShellControlCenterEditLibraryView.sliderRowHeight
            case .cards: ShellControlCenterEditLibraryView.cardRowHeight
            }
        }
    }

    private struct GalleryRow: Identifiable {
        let id: String
        let kind: GalleryRowKind
    }

    private struct LibrarySection: Identifiable {
        let id: String
        let title: String
        let rows: [GalleryRow]
    }

    private var availableUnpinnedSections: [LibrarySection] {
        let unpinned = controller.availableControlCenterDescriptors.filter {
            !pinnedControlIDs.contains($0.id)
        }
        let system = unpinned.filter { $0.pluginID == ControlCenterBuiltInID.systemPluginID }
        let builtIn = unpinned.filter {
            $0.pluginID != ControlCenterBuiltInID.systemPluginID && !controller.controlCenterIsExternalPlugin($0.pluginID)
        }
        let external = unpinned.filter { controller.controlCenterIsExternalPlugin($0.pluginID) }

        var sections: [LibrarySection] = []
        if !system.isEmpty {
            sections.append(LibrarySection(id: "system", title: controller.text("controlCenter.category.system"), rows: buildRows(for: system, prefix: "system")))
        }
        if !builtIn.isEmpty {
            sections.append(LibrarySection(id: "builtIn", title: controller.text("controlCenter.category.builtInPlugins"), rows: buildRows(for: builtIn, prefix: "builtIn")))
        }
        if !external.isEmpty {
            sections.append(LibrarySection(id: "external", title: controller.text("controlCenter.category.externalPlugins"), rows: buildRows(for: external, prefix: "external")))
        }
        return sections
    }

    private func buildRows(for controls: [ControlCenterControlDescriptor], prefix: String) -> [GalleryRow] {
        let sliders = controls.filter { $0.kind == .slider || $0.defaultSize == .bar4x1 }
        let cards = controls.filter { $0.kind == .widgetCard || $0.defaultSize == .card2x2 || $0.defaultSize == .wide4x2 }
        let pills = controls.filter {
            $0.kind != .slider && $0.kind != .widgetCard && $0.defaultSize == .pill2x1
        }
        let orbs = controls.filter {
            $0.kind != .slider && $0.kind != .widgetCard && $0.defaultSize == .small1x1
        }

        var rows: [GalleryRow] = []

        for chunkStart in stride(from: 0, to: orbs.count, by: 4) {
            let slice = Array(orbs[chunkStart..<min(chunkStart + 4, orbs.count)])
            rows.append(GalleryRow(id: "\(prefix)-orbs-\(chunkStart)", kind: .smallOrbs(slice)))
        }
        for chunkStart in stride(from: 0, to: pills.count, by: 2) {
            let slice = Array(pills[chunkStart..<min(chunkStart + 2, pills.count)])
            rows.append(GalleryRow(id: "\(prefix)-pills-\(chunkStart)", kind: .pills(slice)))
        }
        for slider in sliders {
            rows.append(GalleryRow(id: "\(prefix)-slider-\(slider.id)", kind: .slider(slider)))
        }
        for chunkStart in stride(from: 0, to: cards.count, by: 2) {
            let slice = Array(cards[chunkStart..<min(chunkStart + 2, cards.count)])
            rows.append(GalleryRow(id: "\(prefix)-cards-\(chunkStart)", kind: .cards(slice)))
        }

        return rows
    }

    private func estimatedContentHeight(for sections: [LibrarySection]) -> CGFloat {
        guard !sections.isEmpty else { return 48 }
        var total: CGFloat = Self.bleedY * 2
        for (sectionIndex, section) in sections.enumerated() {
            if sectionIndex > 0 { total += Self.sectionSpacing }
            total += Self.sectionHeaderHeight + 6
            for (rowIndex, row) in section.rows.enumerated() {
                if rowIndex > 0 { total += Self.rowSpacing }
                total += row.kind.rowHeight
            }
        }
        return total
    }

    var body: some View {
        let sections = availableUnpinnedSections
        let contentHeight = estimatedContentHeight(for: sections)
        let needsScroll = scrollable && contentHeight > Self.maxViewportHeight
        let resolvedAccent = accentMaterial
        let isReduceMotion = reduceMotion

        VStack(alignment: .leading, spacing: 6) {
            if scrollable {
                HStack(spacing: 6) {
                    Text(controller.text("controlCenter.edit.addLibrary"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer(minLength: 0)
                }
            }

            if sections.isEmpty {
                Text(controller.text("controlCenter.edit.allAdded"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .frame(maxWidth: .infinity, minHeight: 42)
            } else if needsScroll {
                JadeScrollViewport {
                    gallerySectionsStack(
                        sections,
                        accentMaterial: resolvedAccent,
                        reduceMotion: isReduceMotion
                    )
                    .padding(.leading, 6)
                    .padding(.trailing, 2)
                    .padding(.vertical, Self.bleedY)
                }
                .frame(height: Self.maxViewportHeight)
                .padding(.leading, -6)
                .padding(.trailing, -11)
            } else {
                gallerySectionsStack(
                    sections,
                    accentMaterial: resolvedAccent,
                    reduceMotion: isReduceMotion
                )
                .padding(.vertical, Self.bleedY)
            }
        }
    }

    private func gallerySectionsStack(
        _ sections: [LibrarySection],
        accentMaterial: JadeMaterial,
        reduceMotion: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: Self.sectionSpacing) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(JadePalette.muted)
                        .frame(height: Self.sectionHeaderHeight, alignment: .leading)
                        .padding(.horizontal, 2)

                    VStack(alignment: .leading, spacing: Self.rowSpacing) {
                        ForEach(section.rows) { row in
                            galleryRowView(
                                row,
                                accentMaterial: accentMaterial,
                                reduceMotion: reduceMotion
                            )
                        }
                    }
                }
            }
        }
        .frame(width: CGFloat(ControlCenterGridSolver.gridContentWidth), alignment: .topLeading)
    }

    @ViewBuilder
    private func galleryRowView(
        _ row: GalleryRow,
        accentMaterial: JadeMaterial,
        reduceMotion: Bool
    ) -> some View {
        let spacing = CGFloat(ControlCenterGridSolver.spacing)
        let unitW = CGFloat(ControlCenterGridSolver.unitCellWidth)
        let halfW = unitW * 2 + spacing
        let fullW = CGFloat(ControlCenterGridSolver.gridContentWidth)

        switch row.kind {
        case .smallOrbs(let items):
            HStack(alignment: .top, spacing: spacing) {
                ForEach(items) { descriptor in
                    galleryTileWrapper(descriptor: descriptor, isCircle: true, reduceMotion: reduceMotion) {
                        smallOrbPreview(descriptor, accentMaterial: accentMaterial)
                    }
                    .frame(width: unitW, height: Self.smallOrbRowHeight, alignment: .top)
                }
                if items.count < 4 {
                    Spacer(minLength: 0)
                }
            }
            .frame(width: fullW, alignment: .leading)

        case .pills(let items):
            HStack(spacing: spacing) {
                ForEach(items) { descriptor in
                    galleryTileWrapper(descriptor: descriptor, isCircle: false, reduceMotion: reduceMotion) {
                        pillPreview(descriptor, accentMaterial: accentMaterial)
                    }
                    .frame(width: halfW, height: Self.pillRowHeight)
                }
                if items.count < 2 {
                    Spacer(minLength: 0)
                }
            }
            .frame(width: fullW, alignment: .leading)

        case .slider(let descriptor):
            galleryTileWrapper(descriptor: descriptor, isCircle: false, reduceMotion: reduceMotion) {
                sliderPreview(descriptor, accentMaterial: accentMaterial)
            }
            .frame(width: fullW, height: Self.sliderRowHeight)

        case .cards(let items):
            HStack(spacing: spacing) {
                ForEach(items) { descriptor in
                    galleryTileWrapper(descriptor: descriptor, isCircle: false, reduceMotion: reduceMotion) {
                        cardPreview(descriptor, accentMaterial: accentMaterial)
                    }
                    .frame(width: halfW, height: Self.cardRowHeight)
                }
                if items.count < 2 {
                    Spacer(minLength: 0)
                }
            }
            .frame(width: fullW, alignment: .leading)
        }
    }

    private func galleryTileWrapper<Content: View>(
        descriptor: ControlCenterControlDescriptor,
        isCircle: Bool,
        reduceMotion: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let title = controller.controlCenterTitle(for: descriptor)
        let addTooltip = "\(controller.text("controlCenter.edit.add")) · \(title)"
        return ControlGalleryAddableTile(
            tooltip: addTooltip,
            isCircle: isCircle,
            reduceMotion: reduceMotion,
            onAdd: {
                withAnimation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion)) {
                    controller.addControlCenterControl(descriptor)
                }
            },
            content: content
        )
    }

    // MARK: - Live Visual Control Previews (Zero Inner Filigree)

    private func smallOrbPreview(
        _ descriptor: ControlCenterControlDescriptor,
        accentMaterial: JadeMaterial
    ) -> some View {
        let state = statesByControlID[descriptor.id] ?? ControlCenterControlState(controlID: descriptor.id)
        let title = state.titleOverride ?? controller.controlCenterTitle(for: descriptor)
        let icon = JadeIconName.resolve(state.iconOverride ?? descriptor.iconName, fallback: .plugins)
        let material = (state.accentToneOverride ?? descriptor.accentTone).resolvedJadeMaterial(fallbackAccent: accentMaterial)
        let mistRedacted = state.isMistRedacted || (controller.clipboardStore.mistEnabled && descriptor.isSensitive)

        let zhiweiToggleKind: ZhiweiControlCenterToggleKind? = {
            guard descriptor.kind == .toggle, !mistRedacted else { return nil }
            switch descriptor.id {
            case ControlCenterBuiltInID.zhiweiMicMute: return .micMute
            case ControlCenterBuiltInID.zhiweiFocusQuiet: return .focusQuiet
            case ControlCenterBuiltInID.zhiweiTimer: return .pomodoro
            default: return nil
            }
        }()

        let lianxingTileKind: LianxingControlCenterTileKind? = {
            guard !mistRedacted else { return nil }
            switch descriptor.id {
            case ControlCenterBuiltInID.menuBarReveal: return .revealIris
            case ControlCenterBuiltInID.menuBarScan: return .scanDial
            default: return nil
            }
        }()

        let systemInstrumentKind: JadeSystemMicroInstrumentKind? = {
            switch descriptor.id {
            case ControlCenterBuiltInID.mistShield: return .mistShield
            case ControlCenterBuiltInID.themeToggle: return .themeToggle
            case ControlCenterBuiltInID.island: return .island
            case ControlCenterBuiltInID.weft: return .weft
            case ControlCenterBuiltInID.openDesk: return .openDesk
            case ControlCenterBuiltInID.workspaceProfile: return .workspaceProfile
            default: return nil
            }
        }()

        let pluginInstrumentKind: JadePluginMicroInstrumentKind? = {
            switch descriptor.id {
            case ControlCenterBuiltInID.captureModule: return .captureAperture
            case ControlCenterBuiltInID.captureScroll: return .captureScroll
            case ControlCenterBuiltInID.captureRecord: return .captureRecord
            case ControlCenterBuiltInID.clipboardModule: return .clipboardLedger
            case ControlCenterBuiltInID.clipboardSkipNext: return .clipboardSkipNext
            case ControlCenterBuiltInID.toolboxOpen: return .toolboxCasket
            case ControlCenterBuiltInID.toolboxOCR: return .toolboxOCR
            default: return nil
            }
        }()

        return VStack(spacing: 4) {
            Group {
                let visibleSubtitle: String? = mistRedacted ? nil : state.subtitle
                if let systemInstrumentKind {
                    JadeSystemControlInstrumentTile(
                        kind: systemInstrumentKind,
                        title: title,
                        subtitle: visibleSubtitle,
                        iconOverride: state.iconOverride,
                        size: .small1x1,
                        isActive: state.isActive && !mistRedacted,
                        isEnabled: true,
                        action: {}
                    )
                } else if let pluginInstrumentKind {
                    JadePluginControlCenterInstrumentTile(
                        kind: pluginInstrumentKind,
                        title: title,
                        subtitle: visibleSubtitle,
                        size: .small1x1,
                        isActive: state.isActive && !mistRedacted,
                        isEnabled: true,
                        isMistRedacted: mistRedacted,
                        action: {}
                    )
                } else if let zhiweiToggleKind {
                    ZhiweiControlCenterToggleTile(
                        kind: zhiweiToggleKind,
                        title: title,
                        subtitle: visibleSubtitle,
                        size: .small1x1,
                        isActive: state.isActive && !mistRedacted,
                        isEnabled: true,
                        action: {}
                    )
                } else if let lianxingTileKind {
                    LianxingControlCenterTile(
                        kind: lianxingTileKind,
                        title: title,
                        subtitle: visibleSubtitle,
                        size: .small1x1,
                        isActive: state.isActive && !mistRedacted,
                        isEnabled: true,
                        action: {}
                    )
                } else if descriptor.id == ControlCenterBuiltInID.flowQuickRun {
                    ZhiliuControlCenterTile(
                        title: title,
                        subtitle: visibleSubtitle,
                        size: .small1x1,
                        isActive: state.isActive && !mistRedacted,
                        isEnabled: true,
                        isMistRedacted: mistRedacted,
                        action: {}
                    )
                } else if descriptor.id == ControlCenterBuiltInID.translateQuick {
                    YishuControlCenterTile(
                        title: title,
                        subtitle: visibleSubtitle,
                        engineIconName: state.iconOverride ?? descriptor.iconName,
                        size: .small1x1,
                        isActive: state.isActive && !mistRedacted,
                        isEnabled: true,
                        isMistRedacted: mistRedacted,
                        action: {}
                    )
                } else {
                    JadeControlTileButton(
                        title: title,
                        subtitle: nil,
                        iconName: icon,
                        size: .small1x1,
                        isActive: state.isActive && !mistRedacted,
                        isEnabled: true,
                        showsChevron: false,
                        isMistRedacted: mistRedacted,
                        activeMaterial: material,
                        action: {}
                    )
                }
            }
            .frame(width: 64, height: 64)
            .allowsHitTesting(false)

            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(JadePalette.secondaryInk)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity)
        }
    }

    private func pillPreview(
        _ descriptor: ControlCenterControlDescriptor,
        accentMaterial: JadeMaterial
    ) -> some View {
        let state = statesByControlID[descriptor.id] ?? ControlCenterControlState(controlID: descriptor.id)
        let title = state.titleOverride ?? controller.controlCenterTitle(for: descriptor)
        let icon = JadeIconName.resolve(state.iconOverride ?? descriptor.iconName, fallback: .plugins)
        let material = (state.accentToneOverride ?? descriptor.accentTone).resolvedJadeMaterial(fallbackAccent: accentMaterial)
        let mistRedacted = state.isMistRedacted || (controller.clipboardStore.mistEnabled && descriptor.isSensitive)

        let zhiweiToggleKind: ZhiweiControlCenterToggleKind? = {
            guard descriptor.kind == .toggle, !mistRedacted else { return nil }
            switch descriptor.id {
            case ControlCenterBuiltInID.zhiweiMicMute: return .micMute
            case ControlCenterBuiltInID.zhiweiFocusQuiet: return .focusQuiet
            case ControlCenterBuiltInID.zhiweiTimer: return .pomodoro
            default: return nil
            }
        }()

        let lianxingTileKind: LianxingControlCenterTileKind? = {
            guard !mistRedacted else { return nil }
            switch descriptor.id {
            case ControlCenterBuiltInID.menuBarReveal: return .revealIris
            case ControlCenterBuiltInID.menuBarScan: return .scanDial
            default: return nil
            }
        }()

        let systemInstrumentKind: JadeSystemMicroInstrumentKind? = {
            switch descriptor.id {
            case ControlCenterBuiltInID.mistShield: return .mistShield
            case ControlCenterBuiltInID.themeToggle: return .themeToggle
            case ControlCenterBuiltInID.island: return .island
            case ControlCenterBuiltInID.weft: return .weft
            case ControlCenterBuiltInID.openDesk: return .openDesk
            case ControlCenterBuiltInID.workspaceProfile: return .workspaceProfile
            default: return nil
            }
        }()

        let pluginInstrumentKind: JadePluginMicroInstrumentKind? = {
            switch descriptor.id {
            case ControlCenterBuiltInID.captureModule: return .captureAperture
            case ControlCenterBuiltInID.captureScroll: return .captureScroll
            case ControlCenterBuiltInID.captureRecord: return .captureRecord
            case ControlCenterBuiltInID.clipboardModule: return .clipboardLedger
            case ControlCenterBuiltInID.clipboardSkipNext: return .clipboardSkipNext
            case ControlCenterBuiltInID.toolboxOpen: return .toolboxCasket
            case ControlCenterBuiltInID.toolboxOCR: return .toolboxOCR
            default: return nil
            }
        }()

        let visibleSubtitle: String? = mistRedacted ? nil : state.subtitle
        return Group {
            if let systemInstrumentKind {
                JadeSystemControlInstrumentTile(
                    kind: systemInstrumentKind,
                    title: title,
                    subtitle: visibleSubtitle,
                    iconOverride: state.iconOverride,
                    size: .pill2x1,
                    isActive: state.isActive && !mistRedacted,
                    isEnabled: true,
                    action: {},
                    onDrillDown: descriptor.kind == .menuModule ? { @MainActor in } : nil
                )
            } else if let pluginInstrumentKind {
                JadePluginControlCenterInstrumentTile(
                    kind: pluginInstrumentKind,
                    title: title,
                    subtitle: visibleSubtitle,
                    size: .pill2x1,
                    isActive: state.isActive && !mistRedacted,
                    isEnabled: true,
                    isMistRedacted: mistRedacted,
                    action: {},
                    onDrillDown: descriptor.kind == .menuModule ? { @MainActor in } : nil
                )
            } else if let zhiweiToggleKind {
                ZhiweiControlCenterToggleTile(
                    kind: zhiweiToggleKind,
                    title: title,
                    subtitle: visibleSubtitle,
                    size: .pill2x1,
                    isActive: state.isActive && !mistRedacted,
                    isEnabled: true,
                    action: {}
                )
            } else if let lianxingTileKind {
                LianxingControlCenterTile(
                    kind: lianxingTileKind,
                    title: title,
                    subtitle: visibleSubtitle,
                    size: .pill2x1,
                    isActive: state.isActive && !mistRedacted,
                    isEnabled: true,
                    action: {}
                )
            } else if descriptor.id == ControlCenterBuiltInID.flowQuickRun {
                ZhiliuControlCenterTile(
                    title: title,
                    subtitle: visibleSubtitle,
                    size: .pill2x1,
                    isActive: state.isActive && !mistRedacted,
                    isEnabled: true,
                    isMistRedacted: mistRedacted,
                    action: {}
                )
            } else if descriptor.id == ControlCenterBuiltInID.translateQuick {
                YishuControlCenterTile(
                    title: title,
                    subtitle: visibleSubtitle,
                    engineIconName: state.iconOverride ?? descriptor.iconName,
                    size: .pill2x1,
                    isActive: state.isActive && !mistRedacted,
                    isEnabled: true,
                    isMistRedacted: mistRedacted,
                    action: {}
                )
            } else {
                JadeControlTileButton(
                    title: title,
                    subtitle: mistRedacted ? controller.text("island.action.mist") : state.subtitle,
                    iconName: icon,
                    size: .pill2x1,
                    isActive: state.isActive && !mistRedacted,
                    tintShellWhenActive: descriptor.id == ControlCenterBuiltInID.mistShield,
                    isEnabled: true,
                    showsChevron: false,
                    isMistRedacted: mistRedacted,
                    activeMaterial: material,
                    action: {}
                )
            }
        }
        .allowsHitTesting(false)
    }

    private func sliderPreview(
        _ descriptor: ControlCenterControlDescriptor,
        accentMaterial: JadeMaterial
    ) -> some View {
        let state = statesByControlID[descriptor.id] ?? ControlCenterControlState(controlID: descriptor.id)
        let title = state.titleOverride ?? controller.controlCenterTitle(for: descriptor)
        let material = (state.accentToneOverride ?? descriptor.accentTone).resolvedJadeMaterial(fallbackAccent: accentMaterial)

        return JadeControlSliderTile(
            title: title,
            value: state.sliderValue ?? 0.65,
            displayValue: state.sliderDisplayValue,
            minIcon: JadeIconName.resolve(state.sliderMinIconName ?? descriptor.iconName, fallback: .volume),
            maxIcon: JadeIconName.resolve(state.sliderMaxIconName ?? descriptor.iconName, fallback: .volume),
            isEnabled: true,
            activeMaterial: material,
            onChanged: { _ in }
        )
        .allowsHitTesting(false)
    }

    private func cardPreview(
        _ descriptor: ControlCenterControlDescriptor,
        accentMaterial: JadeMaterial
    ) -> some View {
        let state = statesByControlID[descriptor.id] ?? ControlCenterControlState(controlID: descriptor.id)
        let title = state.titleOverride ?? controller.controlCenterTitle(for: descriptor)
        let owner = controller.controlCenterOwnerTitle(for: descriptor.pluginID)
        let icon = JadeIconName.resolve(state.iconOverride ?? descriptor.iconName, fallback: .plugins)
        let material = (state.accentToneOverride ?? descriptor.accentTone).resolvedJadeMaterial(fallbackAccent: accentMaterial)
        let mistRedacted = state.isMistRedacted || (controller.clipboardStore.mistEnabled && descriptor.isSensitive)
        let isHorologicalSnapshot: Bool = {
            guard let snapshot = state.cardSnapshot, snapshot.nodes.count == 1 else {
                return false
            }
            switch snapshot.nodes[0] {
            case .mediaDeck, .noteDeck, .calendarDeck, .weatherDeck, .livePulseDeck, .menuBarDeck, .flowDeck, .translateDeck:
                return true
            default:
                return false
            }
        }()
        let isYujianMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.quickNoteCard
        let isYuelingMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.calendarAgenda
        let isZhiweiMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.zhiweiLivePulse
        let isLianxingMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.menuBarDrawer
        let isZhiliuMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.flowCard
        let isYishuMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.translateCard

        return JadeControlCardContainer(
            isMistRedacted: mistRedacted && !isYujianMistShutter && !isYuelingMistShutter && !isZhiweiMistShutter && !isLianxingMistShutter && !isZhiliuMistShutter && !isYishuMistShutter,
            mistTitle: controller.text("island.action.mist")
        ) {
            if isYujianMistShutter {
                JadeObsidianNoteDeckView(
                    pluginID: descriptor.pluginID,
                    surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                    model: JadeNoteDeckModel(
                        layout: .compact1x1,
                        status: .mistRedacted,
                        title: descriptor.titleKey,
                        controlCenterTileSize: .card2x2
                    ),
                    compactControlCenterCard: true,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                    },
                    onAction: { _ in }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isYuelingMistShutter {
                JadeObsidianCalendarDeckView(
                    pluginID: descriptor.pluginID,
                    surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                    model: JadeCalendarDeckModel(
                        layout: .compact1x1,
                        status: .mistRedacted,
                        title: descriptor.titleKey,
                        todayDayNumber: "\(Calendar.current.component(.day, from: Date()))",
                        controlCenterTileSize: .card2x2
                    ),
                    compactControlCenterCard: true,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                    },
                    onAction: { _ in }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isZhiweiMistShutter {
                JadeObsidianLivePulseDeckView(
                    pluginID: descriptor.pluginID,
                    surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                    model: JadeLivePulseDeckModel(
                        layout: .compact1x1,
                        status: .mistRedacted,
                        title: descriptor.titleKey,
                        controlCenterTileSize: .card2x2
                    ),
                    compactControlCenterCard: true,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                    },
                    onAction: { _ in }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isLianxingMistShutter {
                JadeObsidianMenuBarDeckView(
                    pluginID: descriptor.pluginID,
                    surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                    model: JadeMenuBarDeckModel(
                        status: .mistRedacted,
                        titleKey: descriptor.titleKey,
                        layout: .compact1x1,
                        controlCenterTileSize: .card2x2
                    ),
                    compactControlCenterCard: true,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                    },
                    onAction: { _ in }
                )
            } else if isZhiliuMistShutter {
                JadeObsidianFlowDeckView(
                    pluginID: descriptor.pluginID,
                    surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                    model: JadeFlowDeckModel(
                        layout: .compact1x1,
                        status: .mistRedacted,
                        title: descriptor.titleKey,
                        controlCenterTileSize: .card2x2
                    ),
                    compactControlCenterCard: true,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                    },
                    onAction: { _ in }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isYishuMistShutter {
                JadeObsidianTranslateDeckView(
                    pluginID: descriptor.pluginID,
                    surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                    model: JadeTranslateDeckModel(
                        layout: .compact1x1,
                        status: .mistRedacted,
                        title: descriptor.titleKey,
                        controlCenterTileSize: .card2x2
                    ),
                    compactControlCenterCard: true,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                    },
                    onAction: { _ in }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isHorologicalSnapshot, let snapshot = state.cardSnapshot {
                JadeDeclarativeViewRenderer(
                    pluginID: descriptor.pluginID,
                    surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                    snapshot: snapshot,
                    embedDeckFrame: false,
                    resolveText: { key in
                        controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                    },
                    onAction: { _ in }
                )
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        JadeControlIconOrb(
                            iconName: icon,
                            isActive: true,
                            material: material,
                            diameter: 34,
                            iconSize: 16
                        )
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(JadePalette.ink)
                                .lineLimit(1)
                            Text(state.subtitle ?? owner)
                                .font(.system(size: 10, weight: .regular))
                                .foregroundStyle(JadePalette.secondaryInk)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }

                    Spacer(minLength: 0)

                    VStack(alignment: .leading, spacing: 5) {
                        Capsule(style: .continuous)
                            .fill(JadePalette.deep.opacity(0.14))
                            .frame(height: 6)
                        Capsule(style: .continuous)
                            .fill(JadePalette.deep.opacity(0.09))
                            .frame(width: 86, height: 6)
                    }
                }
                .padding(12)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct ControlGalleryAddableTile<Content: View>: View {
    let tooltip: String
    let isCircle: Bool
    let reduceMotion: Bool
    let onAdd: @MainActor () -> Void
    let content: Content

    @State private var isHovered = false

    init(
        tooltip: String,
        isCircle: Bool,
        reduceMotion: Bool,
        onAdd: @escaping @MainActor () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.tooltip = tooltip
        self.isCircle = isCircle
        self.reduceMotion = reduceMotion
        self.onAdd = onAdd
        self.content = content()
    }

    var body: some View {
        Button(action: onAdd) {
            ZStack(alignment: .topLeading) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                ZStack {
                    JadeGemSurface(shape: Circle(), material: .imperialEmerald, hovered: isHovered)
                    JadeIcon(name: .plus, size: 9.5, style: .engraved, monochromeColor: .white)
                }
                .frame(width: 19, height: 19)
                .offset(x: isCircle ? 2 : -3, y: -3)
            }
            .scaleEffect(isHovered ? 1.024 : 1.0)
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
        .onHover { isHovered = $0 }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .accessibilityLabel(tooltip)
    }
}
