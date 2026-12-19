import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

struct IslandCompactDropHint: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics

    var body: some View {
        HStack(spacing: 8) {
            JadeIcon(name: .saveToDesk, size: 17, style: .duoJade, material: .obsidianGold)
            Text(host.text("island.drop.prompt"))
                .font(JadeTypography.islandCompact)
                .foregroundStyle(Color.white.opacity(0.70))
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .jadeSurface(.inset, radius: 13)
    }
}

// MARK: - Compartment 2: Pure Weave Desk Shelf (Kind Filter Bar + Outbound Drag, ADR-025)

struct IslandShelfCompartmentView: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics
    @Binding var copiedShelfItemID: String?
    let onCopyShelfItem: (IslandShelfItem) -> Void
    let contextMenuBuilder: (IslandShelfItem) -> [JadeMenuEntry]
    @State private var draggingShelfItemID: String?
    @State private var cascadeWave = JadeSimpleCascadeWave()

    var body: some View {
        let filtered = host.filteredDeskShelfItems
        VStack(spacing: 8) {
            if !host.recentShelfItems.isEmpty {
                HStack(spacing: 5) {
                    ForEach(IslandShelfKindFilter.allCases) { filter in
                        let selected = host.shelfKindFilter == filter
                        Button {
                            withAnimation(
                                JadeMotion.resolve(
                                    JadeCardChoreography.filterReflowAnimation,
                                    reduceMotion: host.reduceMotion
                                )
                            ) {
                                host.setShelfKindFilter(filter)
                            }
                        } label: {
                            Text(host.text(filterTitleKey(for: filter)))
                                .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? ObsidianGoldPalette.champagne : Color.white.opacity(0.70))
                                .padding(.horizontal, 10)
                                .frame(height: IslandExpandedContentMetrics.shelfFilterHeight)
                                .background {
                                    if selected {
                                        JadeSelectionLozenge(radius: 11.5, material: .obsidianGold)
                                    } else {
                                        Capsule(style: .continuous)
                                            .fill(Color.white.opacity(0.045))
                                    }
                                }
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.95))
                        .focusEffectDisabled()
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    Spacer(minLength: 4)
                    Text("\(filtered.count)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(ObsidianGoldPalette.champagne.opacity(0.68))
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 14)
            }

            if host.recentShelfItems.isEmpty {
                IslandCompactDropHint(host: host, optics: optics)
                    .padding(.horizontal, 14)
            } else if filtered.isEmpty {
                HStack(spacing: 7) {
                    JadeIcon(name: .desk, size: 17, style: .duoJade, material: .obsidianGold)
                    Text(host.text("island.shelf.filteredEmpty"))
                        .font(JadeTypography.islandCompact)
                        .foregroundStyle(Color.white.opacity(0.64))
                }
                .frame(maxWidth: .infinity, minHeight: 58)
                .jadeSurface(.inset, radius: 13)
                .padding(.horizontal, 14)
                .transition(JadeCardChoreography.filterTransition(reduceMotion: host.reduceMotion))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { index, item in
                            shelfRichCard(item)
                                .jadeCardCascade(
                                    wave: cascadeWave,
                                    index: index,
                                    columns: 4,
                                    maxItems: JadeCardChoreography.defaultIslandCascadeLimit,
                                    axis: .horizontal(distance: 10)
                                )
                                .transition(JadeCardChoreography.filterTransition(reduceMotion: host.reduceMotion))
                        }
                    }
                    .padding(.horizontal, 14)
                    .animation(
                        JadeMotion.resolve(
                            JadeCardChoreography.filterReflowAnimation,
                            reduceMotion: host.reduceMotion
                        ),
                        value: filtered.map(\.id)
                    )
                }
                .frame(height: IslandExpandedContentMetrics.shelfCardStripHeight)
            }
        }
        .animation(
            JadeMotion.resolve(JadeMotion.micro, reduceMotion: host.reduceMotion),
            value: filtered.isEmpty
        )
        .onJadeWarmTabActiveChange { active in
            if active {
                if !host.mistEnabled && host.liveMonitoringEnabled {
                    cascadeWave.trigger(isTabEntry: true, reduceMotion: host.reduceMotion)
                }
            } else {
                cascadeWave.snapSettled()
            }
        }
    }

    private func filterTitleKey(for filter: IslandShelfKindFilter) -> String {
        switch filter {
        case .all: "island.shelf.filter.all"
        case .image: "island.shelf.filter.images"
        case .document: "island.shelf.filter.docs"
        case .link: "island.shelf.filter.links"
        }
    }

    private func shelfRichCard(_ item: IslandShelfItem) -> some View {
        let _ = host.shelfThumbnailRevision
        let isCopied = copiedShelfItemID == item.id
        let displayTitle = host.mistEnabled ? MistShieldMask.fixedPlaceholder : item.title
        let parsedHexColor = host.mistEnabled ? nil : IslandShelfVisualCoding.parseHexColor(item.previewText ?? item.title)
        let fileIcon = JadeIconName.forFileName(item.filePath ?? item.title)
        let isVideo = item.kind == .file && fileIcon == .video
        let isDocumentCrop = item.kind == .file && !isVideo && fileIcon != .image

        return VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                if let thumb = host.shelfThumbnails[item.id], !host.mistEnabled {
                    Image(nsImage: thumb)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 112, height: 74, alignment: isDocumentCrop ? .top : .center)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay {
                            if isVideo {
                                JadeVideoPlayBadge(diameter: 24)
                            }
                        }
                } else if let hexColor = parsedHexColor {
                    // Mini Song Porcelain Pigment Dish (`丹青颜料碟`) cue for color values.
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(
                                RadialGradient(
                                    colors: [hexColor.opacity(0.32), Color.white.opacity(0.04)],
                                    center: .center,
                                    startRadius: 4,
                                    endRadius: 56
                                )
                            )
                        Circle()
                            .fill(hexColor)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1.0))
                            .shadow(color: hexColor.opacity(0.50), radius: 6, y: 2)
                    }
                    .frame(width: 112, height: 74)
                } else {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.white.opacity(0.045))
                        if !host.mistEnabled, let snippet = item.previewText, !snippet.isEmpty, item.kind == .text || item.kind == .link {
                            let isCode = IslandShelfVisualCoding.looksLikeCode(snippet)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(snippet)
                                    .font(isCode ? .system(size: 9.5, weight: .regular, design: .monospaced) : .system(size: 10, weight: .regular))
                                    .foregroundStyle(isCode ? optics.crown.opacity(0.90) : Color.white.opacity(0.80))
                                    .lineLimit(4)
                                    .padding(7)
                            }
                        } else {
                            JadeIcon(
                                name: host.mistEnabled ? .mistVeil : IslandShelfVisualCoding.icon(for: item.kind),
                                size: 26,
                                style: .duoJade,
                                material: .obsidianGold
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(width: 112, height: 74)
                }

                if isCopied {
                    JadeIcon(name: .checkCircle, size: 16, style: .duoJade, material: .obsidianGold, active: true)
                        .padding(5)
                } else if item.isPinned {
                    JadeIcon(name: .pinFilled, size: 13, style: .duoJade, material: .amberHoney, active: true)
                        .padding(5)
                }
            }
            .jadeSurface(.inset, radius: 9)

            Text(displayTitle)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.94))
                .lineLimit(1)

            HStack(spacing: 4) {
                if !host.mistEnabled, let sourceIcon = host.shelfSourceIcons[item.id] {
                    Image(nsImage: sourceIcon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 11, height: 11)
                        .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                }
                if !host.mistEnabled {
                    Text(item.subtitle)
                        .font(.system(size: 9.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.54))
                        .lineLimit(1)
                }
            }
        }
        .padding(7)
        .frame(width: 126, height: 136, alignment: .topLeading)
        .jadeSurface(.card, radius: 15, selected: isCopied)
        .jadeDragSourceLift(isDragging: !host.mistEnabled && draggingShelfItemID == item.id)
        .overlay {
            IslandShelfDragOverlay(
                accessibilityTitle: displayTitle,
                makeDraggingItem: { view in host.mistEnabled ? nil : host.makeDraggingItem(for: item, in: view) },
                onTap: { onCopyShelfItem(item) },
                onBeginDrag: {
                    draggingShelfItemID = item.id
                    host.beginOutboundShelfDrag()
                },
                onEndDrag: {
                    if draggingShelfItemID == item.id {
                        draggingShelfItemID = nil
                    }
                    host.endOutboundShelfDrag()
                }
            )
        }
        .jadeTooltip(
            displayTitle,
            detail: host.mistEnabled ? nil : item.sourceAppName,
            icon: host.mistEnabled ? .mistVeil : IslandShelfVisualCoding.icon(for: item.kind)
        )
        .jadeContextMenu { contextMenuBuilder(item) }
    }
}

// MARK: - Compartment 3: Activity (Paste Queue & Live Tasks)

struct IslandActivityCompartmentView: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics

    var body: some View {
        VStack(spacing: 8) {
            pasteQueueControlCard

            if host.activeTaskModels.isEmpty {
                HStack(spacing: 8) {
                    JadeIcon(name: .checkCircle, size: 14, style: .engraved, monochromeColor: optics.crown.opacity(0.84))
                    Text(host.text("island.activity.idle"))
                        .font(JadeTypography.islandCompact)
                        .foregroundStyle(Color.white.opacity(0.58))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    IslandObsidianSlotBackground(
                        cornerRadius: 11,
                        accentColor: optics.body,
                        accentHighlight: optics.crown
                    )
                }
            } else {
                JadeScrollViewport {
                    VStack(spacing: IslandExpandedContentMetrics.activityRowSpacing) {
                        ForEach(host.activeTaskModels) { task in
                            darkTaskProgressRow(task)
                        }
                    }
                }
                .frame(maxHeight: IslandExpandedContentMetrics.activityViewportHeight(taskCount: host.activeTaskModels.count))
            }
        }
        .padding(.horizontal, 14)
    }

    private var pasteQueueControlCard: some View {
        let queueAccent = JadeMaterial.amberHoney.spec.crown
        return HStack(spacing: 9) {
            JadeIcon(
                name: .queue,
                size: 20,
                style: .duoJade,
                material: .obsidianGold,
                active: host.pasteQueueActive
            )

            HStack(spacing: 6) {
                Text(host.text("clipboard.queue.title"))
                    .font(JadeTypography.islandCompact.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                Text("\(host.pasteQueueCount)")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(host.pasteQueueActive ? queueAccent : ObsidianGoldPalette.champagne.opacity(0.75))
                    .contentTransition(.numericText())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.06), in: Capsule())
            }

            Spacer(minLength: 4)

            if host.pasteQueueActive && host.pasteQueueCount > 0 {
                Button {
                    host.popPasteQueueNext()
                } label: {
                    Text(host.text("clipboard.queue.popNext"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(optics.buttonForeground)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(
                            LinearGradient(colors: [optics.crown, optics.body], startPoint: .top, endPoint: .bottom),
                            in: Capsule()
                        )
                }
                .buttonStyle(JadePressableStyle(scale: 0.95))
                .focusEffectDisabled()
            }

            IslandBareJadeIconButton(
                icon: host.pasteQueueActive ? .pause : .play,
                title: host.text("clipboard.queue.toggle"),
                iconSize: 18,
                hitSize: 26,
                isActive: host.pasteQueueActive
            ) {
                host.togglePasteQueue()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .jadeSurface(.card, radius: 15, selected: host.pasteQueueActive)
    }

    private func darkTaskProgressRow(_ task: TaskProgressDisplayModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                JadeIcon(
                    name: task.state == .failed ? .errorCircle : .activityPulse,
                    size: 16,
                    style: .duoJade,
                    material: task.state == .failed ? .cinnabarRed : .obsidianGold,
                    active: true
                )
                Text(host.mistEnabled ? MistShieldMask.fixedPlaceholder : task.title)
                    .font(JadeTypography.islandCompact.weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let pct = task.percentageText {
                    Text(pct)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.64))
                        .contentTransition(.numericText())
                }

                if task.showsCancelButton {
                    IslandBareJadeIconButton(
                        icon: .stop,
                        title: host.text("island.task.cancel"),
                        iconSize: 16,
                        hitSize: 22,
                        material: .cinnabarRed
                    ) {
                        host.cancelTask(id: task.id)
                    }
                }
            }

            if !task.state.isTerminal {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        if let progress = task.progress {
                            Capsule()
                                .fill(LinearGradient(colors: [optics.crown, optics.body], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(8, proxy.size.width * CGFloat(min(max(progress, 0), 1))))
                        } else {
                            Capsule()
                                .fill(LinearGradient(colors: [optics.crown.opacity(0.30), optics.crown, optics.body.opacity(0.30)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: proxy.size.width * 0.45)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(height: IslandExpandedContentMetrics.activityRowHeight)
        .jadeSurface(.card, radius: 13)
    }
}

// MARK: - Search Results List (SIG-03)

struct IslandSearchResultsView: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics

    var body: some View {
        if host.searchHits.isEmpty {
            HStack(spacing: 7) {
                JadeIcon(name: .search, size: 13, style: .engraved, monochromeColor: Color.white.opacity(0.45))
                Text(host.text("island.search.noMatches"))
                    .font(JadeTypography.islandCaption)
                    .foregroundStyle(Color.white.opacity(0.62))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 8)
            .padding(.top, 6)
        } else {
            let selectedHitID = host.searchHits.indices.contains(host.searchSelection)
                ? host.searchHits[host.searchSelection].id
                : nil
            ScrollViewReader { proxy in
                JadeScrollViewport {
                    VStack(alignment: .leading, spacing: IslandExpandedContentMetrics.searchRowSpacing) {
                        ForEach(Array(host.searchHits.enumerated()), id: \.element.id) { index, hit in
                            searchResultRow(hit, selected: index == host.searchSelection)
                                .jadeGlidingSelectionItem(hit.id, in: "island-search-rail")
                                .id(hit.id)
                                .transition(JadeCardChoreography.filterTransition(reduceMotion: host.reduceMotion))
                        }
                    }
                    .jadeGlidingSelectionRail(
                        selection: selectedHitID,
                        in: "island-search-rail",
                        animation: JadeMotion.interactive,
                        fadeAnimation: JadeMotion.hover
                    ) { _ in
                        IslandObsidianSlotBackground(
                            cornerRadius: 9,
                            accentColor: optics.body,
                            accentHighlight: optics.crown,
                            isHighlighted: true
                        )
                    }
                    .animation(
                        JadeMotion.resolve(
                            JadeCardChoreography.filterReflowAnimation,
                            reduceMotion: host.reduceMotion
                        ),
                        value: host.searchHits.map(\.id)
                    )
                }
                .onChange(of: host.searchSelection, initial: true) { _, index in
                    if host.searchHits.indices.contains(index) {
                        proxy.scrollTo(host.searchHits[index].id)
                    }
                }
                .onChange(of: host.queryText) { _, _ in
                    if host.searchHits.indices.contains(host.searchSelection) {
                        proxy.scrollTo(host.searchHits[host.searchSelection].id)
                    }
                }
            }
        }
    }

    private func searchResultRow(_ hit: IslandSearchHit, selected: Bool) -> some View {
        Button {
            host.executeSearchHit(hit)
        } label: {
            HStack(spacing: 8) {
                JadeIcon(
                    name: jadeIconForGroup(hit.group),
                    size: 13,
                    style: .engraved,
                    monochromeColor: selected ? optics.crown : Color.white.opacity(0.68)
                )
                Text(hit.isRedacted ? "\(hit.displayTitle) · \(MistShieldMask.fixedPlaceholder)" : hit.displayTitle)
                    .font(JadeTypography.islandCaption.weight(selected ? .medium : .regular))
                    .foregroundStyle(Color.white.opacity(0.95))
                    .lineLimit(1)
                Spacer()
                if !hit.detailLabel.isEmpty {
                    Text(hit.detailLabel)
                        .font(JadeTypography.islandCompactDigits)
                        .foregroundStyle(Color.white.opacity(0.54))
                        .lineLimit(1)
                }
                if selected {
                    JadeKeycapBadge("⏎", tone: .onDark)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: IslandExpandedContentMetrics.searchRowHeight)
            .background {
                if !selected {
                    IslandObsidianSlotBackground(
                        cornerRadius: 9,
                        accentColor: optics.body,
                        accentHighlight: optics.crown,
                        isHighlighted: false
                    )
                }
            }
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .focusEffectDisabled()
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func jadeIconForGroup(_ group: IslandSearchGroup) -> JadeIconName {
        switch group {
        case .clipboard: .clipboard
        case .desk: .desk
        case .command: .command
        }
    }
}

// MARK: - Result Strip & Sneak Peek Tag + Error Body

struct IslandResultBodyView: View {
    @Bindable var host: IslandStageHost
    let layout: IslandLayout
    let optics: IslandAccentOptics
    @Binding var copiedResultFeedback: Bool

    var body: some View {
        if layout.mode == .notchFused && host.context.resultPresentation == .inlineWings {
            EmptyView()
        } else {
        let preview = host.latestResultPreview
        let isSlim = host.context.resultPresentation == .sneakPeekSlim || host.context.resultPresentation == .inlineWings
        let statusKey: String = {
            switch preview?.destination {
            case .weft: return "island.result.hungToWeft"
            case .flow: return "island.result.flowStarted"
            case .desk, .none: return "island.result.collected"
            }
        }()
        let status = host.text(statusKey)
        let summary = host.mistEnabled ? MistShieldMask.fixedPlaceholder : (host.context.resultSummary ?? status)
        let thumbSide: CGFloat = isSlim ? 22 : 28

        HStack(spacing: 8) {
            if let thumb = host.latestResultThumbnail, !host.mistEnabled {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: thumbSide, height: thumbSide)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(optics.crown.opacity(0.36), lineWidth: 0.65)
                    )
            } else {
                JadeIcon(
                    name: host.mistEnabled ? .mistVeil : IslandShelfVisualCoding.icon(for: preview?.kind ?? .file),
                    size: isSlim ? 12 : 14,
                    style: .engraved,
                    monochromeColor: optics.crown
                )
                .frame(width: thumbSide, height: thumbSide)
                .background(optics.body.opacity(0.20), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            Text(summary)
                .font(JadeTypography.islandCompact.weight(.medium))
                .foregroundStyle(Color.white.opacity(0.94))
                .lineLimit(1)

            Spacer(minLength: 4)

            if isSlim {
                Text(status)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(optics.crown.opacity(0.92))
                    .lineLimit(1)
            } else {
                if preview?.assetUUID != nil {
                    IslandBareJadeIconButton(
                        icon: copiedResultFeedback ? .checkCircle : .copy,
                        title: host.text("capture.action.copy"),
                        iconSize: 18,
                        hitSize: 26,
                        isActive: copiedResultFeedback
                    ) {
                        host.copyLatestResult()
                        copiedResultFeedback = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(0.9))
                            copiedResultFeedback = false
                        }
                    }

                    IslandBareJadeIconButton(
                        icon: preview?.isPinned == true ? .pinFilled : .pin,
                        title: host.text(preview?.isPinned == true ? "island.shelf.unpin" : "island.shelf.pin"),
                        iconSize: 18,
                        hitSize: 26,
                        material: preview?.isPinned == true ? .amberHoney : .obsidianGold,
                        isActive: preview?.isPinned == true
                    ) {
                        host.togglePinLatestResult()
                    }
                }

                if layout.mode == .detachedCapsule {
                    IslandResultOpenButton(host: host, optics: optics)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isSlim ? 4 : 6)
        .frame(maxHeight: .infinity)
        }
    }
}

struct IslandResultOpenButton: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics

    var body: some View {
        Button {
            host.openHubFromIsland()
        } label: {
            Text(host.text("island.result.open"))
                .font(JadeTypography.islandCompact.weight(.semibold))
                .foregroundStyle(optics.buttonForeground)
                .padding(.horizontal, 11)
                .frame(height: 23)
                .background(
                    LinearGradient(colors: [optics.crown, optics.body], startPoint: .top, endPoint: .bottom),
                    in: Capsule()
                )
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .focusEffectDisabled()
    }
}

struct IslandErrorBodyView: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(host.context.errorMessage ?? "")
                .font(JadeTypography.islandCaption)
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(2)

            HStack(spacing: 8) {
                Spacer()
                Button {
                    host.openSettingsFromIsland()
                } label: {
                    Text(host.text("component.permission.openSettings"))
                        .font(JadeTypography.islandCompact.weight(.semibold))
                        .foregroundStyle(optics.buttonForeground)
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(
                            LinearGradient(colors: [optics.crown, optics.body], startPoint: .top, endPoint: .bottom),
                            in: Capsule()
                        )
                }
                .buttonStyle(JadePressableStyle(scale: 0.96))
                .focusEffectDisabled()

                Button {
                    host.handleEscape()
                } label: {
                    Text(host.text("component.action.cancel"))
                        .font(JadeTypography.islandCompact.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(Color.white.opacity(0.10), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                }
                .buttonStyle(JadePressableStyle(scale: 0.96))
                .focusEffectDisabled()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }
}

// MARK: - Lightweight Visual Coding Helpers

enum IslandShelfVisualCoding {
    static func icon(for kind: AssetKind) -> JadeIconName {
        switch kind {
        case .text: .text
        case .image: .image
        case .file: .document
        case .link: .link
        }
    }

    static func looksLikeCode(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") || trimmed.hasPrefix("import ") || trimmed.hasPrefix("func ") || trimmed.hasPrefix("struct ") || trimmed.hasPrefix("const ") {
            return true
        }
        return trimmed.contains("() {") || trimmed.contains("=>") || trimmed.contains("->")
    }

    static func parseHexColor(_ raw: String) -> Color? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#"), trimmed.count == 7 || trimmed.count == 4 else { return nil }
        let hex = String(trimmed.dropFirst())
        guard hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        let normalized: String
        if hex.count == 3 {
            normalized = hex.map { "\($0)\($0)" }.joined()
        } else {
            normalized = hex
        }
        guard let value = UInt32(normalized, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
