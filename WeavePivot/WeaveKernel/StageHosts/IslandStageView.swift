import SwiftUI

/// SwiftUI stage rendered inside `IslandPanel` (`WEAVE_ISLAND_SPEC` section 3).
/// Enforces camera-cutout avoidance (`cameraExclusionRect`), solid `#000000` collar,
/// `SIG-01`/`SIG-03`/`SIG-04`/`SIG-07` visual layers, animated transitions, and live Recent Staging Shelf.
struct IslandStageView: View {
    @Bindable var host: IslandStageHost
    @FocusState private var compactSearchFocused: Bool
    @FocusState private var expandedSearchFocused: Bool
    @State private var copiedShelfItemID: String?

    var body: some View {
        let _ = host.localizationGeneration
        let layout = host.layout
        let state = host.context.state
        let islandShape = NotchIslandShape(
            midX: layout.islandRect.midX,
            width: layout.islandRect.width,
            height: layout.islandRect.height,
            earRadius: layout.earRadius,
            bottomRadius: layout.bottomRadius,
            isNotchFused: layout.mode == .notchFused
        )
        let rippleOrigin = CGPoint(x: layout.islandRect.midX, y: layout.islandRect.maxY - 6)

        ZStack(alignment: .topLeading) {
            IslandObsidianSurface(
                shape: islandShape,
                bloomAmount: host.bloomAmount,
                safeAreaTop: layout.safeAreaTop,
                canvasHeight: layout.panelFrame.height,
                showSheen: state != .dormant,
                showDormantGoldRim: state == .dormant && host.goldRimStyle != .hidden && !host.isWeftVisible,
                goldShimmerPhase: host.goldShimmerPhase,
                goldShimmerIntensity: host.goldShimmerIntensity,
                reduceMotion: host.reduceMotion,
                reduceTransparency: host.reduceTransparency
            )
            .weaveJadeRipple(
                in: islandShape,
                origin: rippleOrigin,
                progress: host.rippleProgress,
                safeTop: layout.mode == .notchFused ? layout.safeAreaTop : 0,
                maxRadius: max(layout.islandRect.width * 0.65, 180),
                reduceMotion: host.reduceMotion
            )
            .contentShape(islandShape)
            .onTapGesture {
                host.handleIslandTap()
            }

            if state != .dormant {
                islandContent(layout: layout, state: state)
                    .frame(width: layout.islandRect.width, height: layout.islandRect.height, alignment: .top)
                    .clipShape(
                        NotchIslandShape(
                            midX: layout.islandRect.width / 2,
                            width: layout.islandRect.width,
                            height: layout.islandRect.height,
                            earRadius: layout.earRadius,
                            bottomRadius: layout.bottomRadius,
                            isNotchFused: layout.mode == .notchFused
                        )
                    )
                    .offset(x: layout.islandRect.minX, y: layout.islandRect.minY)
                    .transition(
                        host.reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
                    )
            }

            if host.context.activeTasks > 0 && state != .dormant {
                WeaveProgressGlowView(
                    activeTasks: host.context.activeTasks,
                    reduceMotion: host.reduceMotion
                )
                .frame(width: max(60, layout.islandRect.width - 48))
                .position(x: layout.islandRect.midX, y: layout.islandRect.maxY - 2)
            }
        }
        .frame(width: layout.panelFrame.width, height: layout.panelFrame.height, alignment: .topLeading)
        .ignoresSafeArea()
        .onChange(of: host.focusToken) { _, _ in
            guard host.context.holdsKey else { return }
            if host.context.state == .compact {
                compactSearchFocused = true
            } else if host.context.state == .expanded {
                expandedSearchFocused = true
            }
        }
        .onChange(of: host.context.state) { _, nextState in
            if nextState == .expanded && host.context.holdsKey {
                expandedSearchFocused = true
            } else if nextState == .dormant {
                compactSearchFocused = false
                expandedSearchFocused = false
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func islandContent(layout: IslandLayout, state: IslandDisplayState) -> some View {
        VStack(spacing: 0) {
            if layout.mode == .notchFused {
                notchWingHeader(layout: layout, state: state)
            }

            Group {
                switch state {
                case .dormant:
                    EmptyView()
                case .awake:
                    awakeBody(layout: layout)
                case .compact:
                    compactBody
                case .result:
                    resultBody(layout: layout)
                case .expanded:
                    expandedBody
                case .error:
                    errorBody
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    @ViewBuilder
    private func notchWingHeader(layout: IslandLayout, state: IslandDisplayState) -> some View {
        let exclusionWidth = layout.cameraExclusionRect?.width ?? 0
        HStack(spacing: 0) {
            leftWingContent(state: state)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 16)

            if exclusionWidth > 0 {
                Spacer()
                    .frame(width: exclusionWidth + 12)
            }

            rightWingContent(state: state)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 16)
        }
        .frame(height: max(28, layout.safeAreaTop))
    }

    @ViewBuilder
    private func leftWingContent(state: IslandDisplayState) -> some View {
        if state == .result {
            HStack(spacing: 5) {
                resultIcon
                Text(host.text("island.result.collected"))
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
            }
        } else if let claim = host.wingResult.activeLeft, state != .error {
            HStack(spacing: 5) {
                Image(systemName: claim.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.jadePrimary.color)
                Text(claim.label)
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
            }
        } else if state == .error {
            HStack(spacing: 5) {
                WeaveIcons.system(.flowFailure)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.stateError.color)
                Text(host.text("app.name"))
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
            }
        } else {
            HStack(spacing: 6) {
                WeaveIcons.feature(.islandHub)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 13, height: 13)
                    .foregroundStyle(WeaveColorToken.jadePrimary.color)

                if state == .compact || state == .expanded {
                    Text(host.text("app.name"))
                        .font(WeaveTypography.compactLabel.font.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.94))
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private func rightWingContent(state: IslandDisplayState) -> some View {
        if state == .result {
            resultOpenButton
        } else if let claim = host.wingResult.activeRight, state != .error {
            HStack(spacing: 5) {
                Text(claim.label)
                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
                    .foregroundStyle(Color.white.opacity(0.88))
                    .lineLimit(1)
                Image(systemName: claim.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.jadePrimary.color)
            }
        } else if host.context.activeTasks > 0 {
            HStack(spacing: 5) {
                Circle()
                    .fill(WeaveColorToken.jadePrimary.color)
                    .frame(width: 6, height: 6)
                Text("\(host.context.activeTasks)")
                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
                    .foregroundStyle(WeaveColorToken.jadePrimary.color)
            }
        } else if state == .expanded || state == .compact {
            HStack(spacing: 6) {
                Button {
                    host.handleEscape()
                } label: {
                    WeaveKeycapBadge("⎋ Esc", tone: .onDark)
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))

                if state == .expanded {
                    Button {
                        host.openSettingsFromIsland()
                    } label: {
                        WeaveIcons.system("gearshape", fallback: "gear")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.76))
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                    .accessibilityLabel(host.text("settings.title"))
                }
            }
        } else if state == .awake {
            Circle()
                .fill(host.context.isDragMagnetActive ? WeaveColorToken.jadePrimary.color : WeaveColorToken.jadeHover.color)
                .frame(width: 6, height: 6)
        }
    }

    @ViewBuilder
    private func awakeBody(layout: IslandLayout) -> some View {
        if host.context.isDragMagnetActive {
            HStack(spacing: 8) {
                WeaveIcons.system(.fileImport)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.jadePrimary.color)
                Text(host.text("island.drop.prompt"))
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white.opacity(host.context.isDropHovered ? 1.0 : 0.85))
            }
            .padding(.top, layout.mode == .notchFused ? 0 : 8)
            .padding(.horizontal, 12)
        } else if layout.mode == .detachedCapsule {
            HStack(spacing: 6) {
                WeaveIcons.feature(.islandHub)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 13, height: 13)
                    .foregroundStyle(WeaveColorToken.jadePrimary.color)
                Text(host.text("app.name"))
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white.opacity(0.9))
            }
            .frame(maxHeight: .infinity)
        } else {
            EmptyView()
        }
    }

    private var compactBody: some View {
        ZStack(alignment: .leading) {
            TextField("", text: $host.queryText)
                .textFieldStyle(.plain)
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .focused($compactSearchFocused)
                .onSubmit { host.submitCurrentSearchSelection() }
                .onKeyPress(.escape) {
                    _ = host.handleEscape()
                    return .handled
                }
                .accessibilityHidden(true)

            HStack(spacing: 8) {
                compactShortcutChip(
                    title: host.text("island.action.clipboard"),
                    shortcut: host.shortcutHint(for: .showClipboard),
                    icon: .clipboardHistory,
                    isPrimary: false
                ) {
                    host.triggerShortcut(.showClipboard)
                }
                compactShortcutChip(
                    title: host.text("island.action.capture"),
                    shortcut: host.shortcutHint(for: .captureRegion),
                    icon: .captureRegion,
                    isPrimary: false
                ) {
                    host.triggerShortcut(.captureRegion)
                }
                compactShortcutChip(
                    title: host.text("island.action.desk"),
                    shortcut: host.shortcutHint(for: .openHub),
                    icon: .fileOpen,
                    isPrimary: true
                ) {
                    host.triggerShortcut(.openHub)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private func compactShortcutChip(
        title: String,
        shortcut: String?,
        icon: WeaveSystemIcon,
        isPrimary: Bool,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        let darkInk = Color(red: 11.0 / 255.0, green: 34.0 / 255.0, blue: 28.0 / 255.0)
        return Button(action: action) {
            HStack(spacing: 5) {
                WeaveIcons.system(icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isPrimary ? darkInk : WeaveColorToken.jadePrimary.color)
                Text(title)
                    .font(WeaveTypography.compactLabel.font.weight(isPrimary ? .semibold : .medium))
                    .foregroundStyle(isPrimary ? darkInk : Color.white.opacity(0.95))
                    .lineLimit(1)
                if let shortcut {
                    WeaveKeycapBadge(shortcut, tone: isPrimary ? .onPrimary : .onDark)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                isPrimary
                    ? AnyShapeStyle(WeaveColorToken.jadePrimary.color)
                    : AnyShapeStyle(Color.white.opacity(0.085)),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    isPrimary ? Color.white.opacity(0.18) : Color.white.opacity(0.12),
                    lineWidth: 0.75
                )
            )
        }
        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
    }

    private var expandedBody: some View {
        VStack(spacing: 8) {
            WeaveSearchField(
                query: $host.queryText,
                placeholder: host.text("island.search.placeholder"),
                clearAccessibilityLabel: host.text("component.search.clear"),
                darkObsidian: true,
                focus: $expandedSearchFocused
            )
            .onSubmit { host.submitCurrentSearchSelection() }
            .onKeyPress(.upArrow) {
                host.moveSearchSelection(delta: -1)
                return .handled
            }
            .onKeyPress(.downArrow) {
                host.moveSearchSelection(delta: 1)
                return .handled
            }
            .onKeyPress(.escape) {
                _ = host.handleEscape()
                return .handled
            }

            if host.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(spacing: 8) {
                    IslandActionTile(
                        title: host.text("island.action.clipboard"),
                        systemIcon: .clipboardHistory,
                        shortcutHint: host.shortcutHint(for: .showClipboard),
                        badgeText: host.clipboardTotalCount > 0 ? "\(host.clipboardTotalCount)" : nil
                    ) {
                        host.triggerShortcut(.showClipboard)
                    }
                    IslandActionTile(
                        title: host.text("island.action.capture"),
                        featureIcon: .captureToDesk,
                        shortcutHint: host.shortcutHint(for: .captureRegion)
                    ) {
                        host.triggerShortcut(.captureRegion)
                    }
                    IslandActionTile(
                        title: host.text("desk.action.pasteToDesk"),
                        featureIcon: .quickCollect
                    ) {
                        host.requestPasteToDesk()
                    }
                    IslandActionTile(
                        title: host.text("island.action.desk"),
                        featureIcon: .weaveDesk,
                        shortcutHint: host.shortcutHint(for: .openHub),
                        badgeText: host.deskTotalCount > 0 ? "\(host.deskTotalCount)" : nil
                    ) {
                        host.triggerShortcut(.openHub)
                    }
                }

                if !host.recentShelfItems.isEmpty {
                    recentShelfRow
                }

                dropStrip(compactHeight: host.recentShelfItems.isEmpty ? 54 : 36)
            } else {
                searchResultsList
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var recentShelfRow: some View {
        HStack(spacing: 8) {
            ForEach(host.recentShelfItems.prefix(3)) { item in
                let isCopied = copiedShelfItemID == item.id
                Button {
                    host.selectShelfItem(item)
                    copiedShelfItemID = item.id
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(0.9))
                        if copiedShelfItemID == item.id {
                            copiedShelfItemID = nil
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if let thumb = host.shelfThumbnails[item.id], !host.mistEnabled {
                            Image(nsImage: thumb)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 24, height: 24)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
                                )
                        } else {
                            WeaveIcons.system(isCopied ? .flowSuccess : shelfIcon(for: item.kind))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(isCopied ? WeaveColorToken.stateSuccess.color : WeaveColorToken.jadePrimary.color)
                                .frame(width: 24, height: 24)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            Text(host.mistEnabled ? MistShieldMask.fixedPlaceholder : item.title)
                                .font(WeaveTypography.compactLabel.font.weight(.medium))
                                .foregroundStyle(Color.white.opacity(0.92))
                                .lineLimit(1)
                            Text(item.subtitle)
                                .font(.system(size: 9.5, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.54))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                isCopied ? WeaveColorToken.stateSuccess.color.opacity(0.7) : Color.white.opacity(0.10),
                                lineWidth: 0.75
                            )
                    )
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
            }
        }
    }

    private func dropStrip(compactHeight: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
        return shape
            .strokeBorder(
                host.context.isDropHovered
                    ? WeaveColorToken.jadePrimary.color
                    : Color.white.opacity(0.20),
                style: StrokeStyle(lineWidth: host.context.isDropHovered ? 1.5 : 1.0, dash: [5, 4])
            )
            .background(
                shape.fill(host.context.isDropHovered ? WeaveColorToken.jadePrimary.color.opacity(0.16) : Color.white.opacity(0.04))
            )
            .overlay {
                HStack(spacing: 8) {
                    WeaveIcons.feature(.quickCollect)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 14, height: 14)
                        .foregroundStyle(WeaveColorToken.jadePrimary.color)
                    Text(host.text("island.drop.prompt"))
                        .font(WeaveTypography.compactLabel.font)
                        .foregroundStyle(Color.white.opacity(0.84))
                }
            }
            .frame(height: compactHeight)
            .scaleEffect(host.context.isDropHovered && !host.reduceMotion ? 1.01 : 1.0)
            .animation(host.reduceMotion ? nil : .easeOut(duration: 0.14), value: host.context.isDropHovered)
    }

    @ViewBuilder
    private var searchResultsList: some View {
        if host.searchHits.isEmpty {
            Text(host.text("island.search.noMatches"))
                .font(WeaveTypography.caption.font)
                .foregroundStyle(Color.white.opacity(0.70))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 12)
                .padding(.top, 8)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        // The same asset can appear under both Clipboard and Desk.
                        ForEach(Array(host.searchHits.enumerated()), id: \.offset) { index, hit in
                            searchResultRow(hit, selected: index == host.searchSelection)
                        }
                    }
                }
                .onChange(of: host.searchSelection, initial: true) { _, index in
                    proxy.scrollTo(index)
                }
                .onChange(of: host.queryText) { _, _ in
                    proxy.scrollTo(host.searchSelection)
                }
            }
        }
    }

    private func searchResultRow(_ hit: IslandSearchHit, selected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Button {
            host.executeSearchHit(hit)
        } label: {
            HStack(spacing: 8) {
                WeaveIcons.system(iconForGroup(hit.group))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WeaveColorToken.jadePrimary.color)
                Text(hit.isRedacted ? MistShieldMask.maskedSummary(for: hit.displayTitle) : hit.displayTitle)
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Spacer()
                if !hit.detailLabel.isEmpty {
                    Text(hit.detailLabel)
                        .font(WeaveTypography.compactLabel.monospacedDigitFont)
                        .foregroundStyle(Color.white.opacity(0.62))
                        .lineLimit(1)
                }
                if selected {
                    WeaveKeycapBadge("⏎", tone: .onDark)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selected ? WeaveColorToken.jadePrimary.color.opacity(0.24) : Color.white.opacity(0.05), in: shape)
            .overlay {
                shape.strokeBorder(selected ? WeaveColorToken.jadePrimary.color.opacity(0.55) : Color.clear, lineWidth: 0.75)
            }
        }
        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.98))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func iconForGroup(_ group: IslandSearchGroup) -> WeaveSystemIcon {
        switch group {
        case .clipboard: .clipboardPaste
        case .desk: .fileOpen
        case .command: .flowStart
        }
    }

    private func shelfIcon(for kind: AssetKind) -> WeaveSystemIcon {
        switch kind {
        case .text: .clipboardPaste
        case .image: .capturePreview
        case .file: .fileOpen
        case .link: .fileLink
        }
    }

    @ViewBuilder
    private func resultBody(layout: IslandLayout) -> some View {
        let status = host.text("island.result.collected")
        let summary = host.mistEnabled ? nil : host.context.resultSummary
        if layout.mode == .notchFused {
            if let summary, summary != status {
                Text(summary)
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white.opacity(0.78))
                    .lineLimit(1)
                    .padding(.horizontal, 24)
            }
        } else {
            HStack(spacing: 8) {
                resultIcon
                Text(summary ?? status)
                    .font(WeaveTypography.caption.font.weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)
                Spacer(minLength: 4)
                resultOpenButton
            }
            .padding(.horizontal, 12)
            .frame(maxHeight: .infinity)
        }
    }

    private var resultIcon: some View {
        WeaveIcons.system(.flowSuccess)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(WeaveColorToken.stateSuccess.color)
            .accessibilityHidden(true)
    }

    private var resultOpenButton: some View {
        let darkInk = Color(red: 11.0 / 255.0, green: 34.0 / 255.0, blue: 28.0 / 255.0)
        return Button {
            host.openHubFromIsland()
        } label: {
            Text(host.text("island.result.open"))
                .font(WeaveTypography.compactLabel.font.weight(.semibold))
                .foregroundStyle(darkInk)
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background(WeaveColorToken.jadePrimary.color, in: Capsule())
        }
        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
    }

    private var errorBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(host.context.errorMessage ?? "")
                .font(WeaveTypography.caption.font)
                .foregroundStyle(Color.white.opacity(0.9))
                .lineLimit(2)

            HStack(spacing: 8) {
                Spacer()
                JadeButton(host.text("component.permission.openSettings"), variant: .secondary) {
                    host.openSettingsFromIsland()
                }
                JadeButton(host.text("component.action.cancel"), variant: .quiet) {
                    host.handleEscape()
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }
}
