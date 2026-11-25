import SwiftUI

/// SwiftUI stage rendered inside `IslandPanel` (`WEAVE_ISLAND_SPEC` section 3).
/// Enforces camera-cutout avoidance (`cameraExclusionRect`), solid `#000000` collar,
/// `SIG-01`/`SIG-03`/`SIG-04`/`SIG-07` visual layers, and clean spatial minimalism.
struct IslandStageView: View {
    @Bindable var host: IslandStageHost
    @FocusState private var compactSearchFocused: Bool
    @FocusState private var expandedSearchFocused: Bool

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
                    .transition(.identity)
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
                    resultBody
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
        if let claim = host.wingResult.activeLeft, state != .error {
            HStack(spacing: 5) {
                Image(systemName: claim.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.jadePrimary.color)
                Text(claim.label)
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
            }
        } else if state == .result {
            HStack(spacing: 5) {
                WeaveIcons.system(.flowSuccess)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.stateSuccess.color)
                Text(host.text("island.result.collected"))
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white)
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
                        .font(WeaveTypography.compactLabel.font)
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private func rightWingContent(state: IslandDisplayState) -> some View {
        if let claim = host.wingResult.activeRight, state != .error {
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
            Button {
                host.handleEscape()
            } label: {
                Text("⎋ Esc")
                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
                    .foregroundStyle(Color.white.opacity(0.70))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.10), in: Capsule())
            }
            .buttonStyle(.plain)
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
        HStack(spacing: 8) {
            // Unobtrusive keyboard-first input for SIG-03; typing any character expands immediately.
            HStack(spacing: 6) {
                WeaveIcons.system(.clipboardSearch)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(WeaveColorToken.jadePrimary.color.opacity(0.85))
                TextField(host.text("island.search.placeholder"), text: $host.queryText)
                    .textFieldStyle(.plain)
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(Color.white)
                    .focused($compactSearchFocused)
                    .onSubmit { host.submitCurrentSearchSelection() }
                    .onKeyPress(.escape) {
                        _ = host.handleEscape()
                        return .handled
                    }
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Color.white.opacity(0.08), in: Capsule())

            compactShortcutChip(
                title: host.text("island.action.clipboard"),
                shortcut: "⇧⌘V",
                icon: .clipboardHistory
            ) {
                host.triggerShortcut(.showClipboard)
            }
            compactShortcutChip(
                title: host.text("island.action.capture"),
                shortcut: "⇧⌘6",
                icon: .captureRegion
            ) {
                host.triggerShortcut(.captureRegion)
            }
            compactShortcutChip(
                title: host.text("island.action.desk"),
                shortcut: "⇧⌘D",
                icon: .fileOpen
            ) {
                host.triggerShortcut(.openHub)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private func compactShortcutChip(
        title: String,
        shortcut: String,
        icon: WeaveSystemIcon,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                WeaveIcons.system(icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(WeaveColorToken.jadePrimary.color)
                Text(title)
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Text(shortcut)
                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
                    .foregroundStyle(Color.white.opacity(0.55))
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(Color.white.opacity(0.10), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var expandedBody: some View {
        VStack(spacing: 10) {
            WeaveSearchField(
                query: $host.queryText,
                placeholder: host.text("island.search.placeholder"),
                clearAccessibilityLabel: host.text("component.search.clear"),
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
                HStack(spacing: 10) {
                    IslandActionTile(
                        title: host.text("island.action.clipboard"),
                        systemIcon: .clipboardHistory,
                        shortcutHint: "⇧⌘V"
                    ) {
                        host.triggerShortcut(.showClipboard)
                    }
                    IslandActionTile(
                        title: host.text("island.action.capture"),
                        featureIcon: .captureToDesk,
                        shortcutHint: "⇧⌘6"
                    ) {
                        host.triggerShortcut(.captureRegion)
                    }
                    IslandActionTile(
                        title: host.text("island.action.desk"),
                        featureIcon: .weaveDesk,
                        shortcutHint: "⇧⌘D"
                    ) {
                        host.triggerShortcut(.openHub)
                    }
                    IslandActionTile(
                        title: host.text("island.action.mist"),
                        systemIcon: host.mistEnabled ? .archiveEncrypted : .capturePreview,
                        shortcutHint: host.mistEnabled ? "ON" : "OFF"
                    ) {
                        host.setMistEnabled(!host.mistEnabled)
                    }
                }

                RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
                    .strokeBorder(
                        host.context.isDropHovered
                            ? WeaveColorToken.jadePrimary.color
                            : Color.white.opacity(0.18),
                        style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
                    )
                    .background(
                        RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
                            .fill(host.context.isDropHovered ? WeaveColorToken.jadePrimary.color.opacity(0.14) : Color.white.opacity(0.04))
                    )
                    .overlay {
                        HStack(spacing: 8) {
                            WeaveIcons.feature(.quickCollect)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 15, height: 15)
                                .foregroundStyle(WeaveColorToken.jadePrimary.color)
                            Text(host.text("island.drop.prompt"))
                                .font(WeaveTypography.caption.font)
                                .foregroundStyle(Color.white.opacity(0.82))
                        }
                    }
                    .frame(height: 62)
            } else {
                searchResultsList
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var searchResultsList: some View {
        if host.searchHits.isEmpty {
            Spacer()
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(host.searchHits.enumerated()), id: \.element.id) { index, hit in
                        let selected = index == host.searchSelection
                        Button {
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
                                Text(hit.detailLabel)
                                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
                                    .foregroundStyle(Color.white.opacity(0.62))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(selected ? WeaveColorToken.jadePrimary.color.opacity(0.22) : Color.white.opacity(0.05))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func iconForGroup(_ group: IslandSearchGroup) -> WeaveSystemIcon {
        switch group {
        case .clipboard: .clipboardPaste
        case .desk: .fileOpen
        case .command: .flowStart
        }
    }

    private var resultBody: some View {
        HStack(spacing: 10) {
            if host.layout.mode == .detachedCapsule {
                WeaveIcons.system(.flowSuccess)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.stateSuccess.color)
            }
            Text(host.context.resultSummary ?? host.text("island.result.collected"))
                .font(WeaveTypography.caption.font)
                .foregroundStyle(Color.white.opacity(0.9))
                .lineLimit(1)
            Spacer()
            Button {
                host.openHubFromIsland()
            } label: {
                Text(host.text("island.result.open"))
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(WeaveColorToken.jadePrimary.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.10), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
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
