import AppKit
import SwiftUI

/// SwiftUI stage rendered inside `IslandPanel` (`WEAVE_ISLAND_SPEC` sections 2–6, ADR-015, ADR-021).
///
/// Architectural highlights:
/// - **Obsidian-Celadon Native Liquid Glass**: Solid `#000000` notch hardware collar over `0...safeAreaTop`,
///   untinted native Liquid Glass + active `JadeMaterial` sheen/rim below the collar, 3-tier white hierarchy (94% / 56% / 10%).
/// - **Zero Native UI Leaks**: 100% `JadeIcon`, `.jadeTooltip`, `.jadeContextMenu`, and borderless AppKit `NSTextField`.
/// - **Single Persistent Search Field**: Mounted once outside the `compact` ↔ `expanded` branch to preserve CJK IME
///   `markedText` composition and eliminate the first-expand field-editor creation hitch.
/// - **Three Dedicated Compartments**: `Hub` (Launchpad), `Shelf` (horizontal rich preview cards + outbound drag),
///   and `Activity` (live tasks + Paste Queue controls), switched via wing pills or two-finger horizontal swipe.
/// - **SIG-05 Dual-Zone Drop Dock**: Left 60% Stage to Desk (`收入织台`), Right 40% Hang on Weft (`挂上金纬`).
/// - **Compact Live Dormant Wings**: When `dormant` with active tasks / paste queue / mist shield, exposes slim live indicators
///   flanking the notch without expanding below the collar.
struct IslandStageView: View {
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency

    @Bindable var host: IslandStageHost
    @State private var copiedShelfItemID: String?
    @State private var copiedResultFeedback = false

    private var effectiveReduceMotion: Bool {
        host.reduceMotion || envReduceMotion
    }

    private var effectiveReduceTransparency: Bool {
        host.reduceTransparency || envReduceTransparency
    }

    private var accentSpec: JadeMaterial.OpticalSpec {
        host.accentMaterial.spec
    }

    private var accentNSColor: NSColor {
        NSColor(accentSpec.crown)
    }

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
        let showLiveDormantWings = state == .dormant && host.hasLiveDormantWings && !host.isWeftVisible

        ZStack(alignment: .topLeading) {
            IslandObsidianSurface(
                shape: islandShape,
                bloomAmount: host.bloomAmount,
                safeAreaTop: layout.safeAreaTop,
                canvasHeight: layout.panelFrame.height,
                showSheen: state != .dormant,
                showDormantGoldRim: state == .dormant && host.goldRimStyle != .hidden && !host.isWeftVisible,
                useGPUAmbientGoldRim: host.usesGPUGoldRim,
                goldRimAmbientActive: host.goldRimAmbientActive,
                goldRimPulseToken: host.goldRimPulseToken,
                reduceMotion: effectiveReduceMotion,
                reduceTransparency: effectiveReduceTransparency,
                accentColor: accentSpec.body,
                accentHighlightColor: accentSpec.crown
            )
            .weaveJadeRipple(
                in: islandShape,
                origin: rippleOrigin,
                progress: host.rippleProgress,
                safeTop: layout.mode == .notchFused ? layout.safeAreaTop : 0,
                maxRadius: max(layout.islandRect.width * 0.65, 180),
                reduceMotion: effectiveReduceMotion
            )
            .contentShape(islandShape)
            .onTapGesture {
                host.handleIslandTap()
            }

            if state != .dormant || showLiveDormantWings {
                islandContent(layout: layout, state: state, showLiveDormantWings: showLiveDormantWings)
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
                    .allowsHitTesting(!showLiveDormantWings && (state != .awake || host.context.isDragMagnetActive))
                    .transition(
                        effectiveReduceMotion
                            ? .opacity
                            : .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
                    )
            }

            if host.context.activeTasks > 0 && state != .dormant {
                WeaveProgressGlowView(
                    activeTasks: host.context.activeTasks,
                    reduceMotion: effectiveReduceMotion
                )
                .frame(width: max(60, layout.islandRect.width - 48))
                .position(x: layout.islandRect.midX, y: layout.islandRect.maxY - 2)
            }
        }
        .frame(width: layout.panelFrame.width, height: layout.panelFrame.height, alignment: .topLeading)
        .ignoresSafeArea()
        .environment(\.jadeTooltipActiveAlways, true)
        .environment(\.jadeAccentMaterial, host.accentMaterial)
        .preferredColorScheme(.dark)
    }

    // MARK: - Root Layout

    @ViewBuilder
    private func islandContent(
        layout: IslandLayout,
        state: IslandDisplayState,
        showLiveDormantWings: Bool
    ) -> some View {
        VStack(spacing: 0) {
            if layout.mode == .notchFused {
                notchWingHeader(layout: layout, state: state, showLiveDormantWings: showLiveDormantWings)
            } else if showLiveDormantWings {
                detachedDormantLiveBar
            }

            if state == .compact || state == .expanded {
                // Single persistent search capsule mounted outside the compact/expanded switch
                // so the underlying AppKit NSTextField preserves CJK IME markedText across state transitions.
                searchAndQuickBar(state: state)
                    .padding(.horizontal, 14)
                    .padding(.top, layout.mode == .notchFused ? 6 : 8)
                    .padding(.bottom, state == .compact ? 6 : 8)
            }

            Group {
                switch state {
                case .dormant:
                    EmptyView()
                case .awake:
                    awakeBody(layout: layout)
                case .compact:
                    EmptyView()
                case .result:
                    resultBody(layout: layout)
                case .expanded:
                    expandedCompartmentBody
                case .error:
                    errorBody
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    // MARK: - Top Collar Wings (Protected Around Hardware Camera Cutout)

    @ViewBuilder
    private func notchWingHeader(
        layout: IslandLayout,
        state: IslandDisplayState,
        showLiveDormantWings: Bool
    ) -> some View {
        let exclusionWidth = layout.cameraExclusionRect?.width ?? 0
        HStack(spacing: 0) {
            leftWingContent(state: state, showLiveDormantWings: showLiveDormantWings)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)

            if exclusionWidth > 0 {
                Spacer()
                    .frame(width: exclusionWidth + 10)
            }

            rightWingContent(state: state, showLiveDormantWings: showLiveDormantWings)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 14)
        }
        .frame(height: max(28, layout.safeAreaTop))
    }

    @ViewBuilder
    private func leftWingContent(state: IslandDisplayState, showLiveDormantWings: Bool) -> some View {
        if showLiveDormantWings {
            HStack(spacing: 5) {
                if host.mistEnabled {
                    JadeIcon(name: .mistVeil, size: 12, style: .engraved, monochromeColor: accentSpec.crown)
                } else {
                    JadeIcon(name: .brand, size: 12, style: .engraved, monochromeColor: accentSpec.crown)
                }
                if host.pasteQueueActive {
                    Text("\(host.pasteQueueCount)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.92))
                }
            }
        } else if state == .expanded {
            compartmentWingSwitcher
        } else if state == .result {
            let destKey = host.latestResultPreview?.destination == .weft
                ? "island.result.hungToWeft"
                : "island.result.collected"
            HStack(spacing: 5) {
                JadeIcon(name: .checkCircle, size: 13, style: .engraved, monochromeColor: accentSpec.crown)
                Text(host.text(destKey))
                    .font(WeaveTypography.compactLabel.font.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)
            }
        } else if state == .awake && host.context.isDragMagnetActive {
            HStack(spacing: 5) {
                JadeIcon(name: .download, size: 13, style: .engraved, monochromeColor: accentSpec.crown)
                Text(host.text("island.drop.deskZone"))
                    .font(WeaveTypography.compactLabel.font.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(host.context.hoveredDropZone == .desk ? 0.96 : 0.72))
                    .lineLimit(1)
            }
        } else if let claim = host.wingResult.activeLeft, state != .error {
            HStack(spacing: 5) {
                JadeIcon(
                    name: JadeIconName.fromLegacySymbol(claim.symbolName),
                    size: 12,
                    style: .engraved,
                    monochromeColor: accentSpec.crown
                )
                Text(claim.label)
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
            }
        } else if state == .error {
            HStack(spacing: 5) {
                JadeIcon(name: .errorCircle, size: 13, style: .engraved, monochromeColor: JadeMaterial.cinnabarRed.spec.crown)
                Text(host.text("app.name"))
                    .font(WeaveTypography.compactLabel.font.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)
            }
        } else {
            HStack(spacing: 6) {
                JadeIcon(name: .brand, size: 13, style: .engraved, monochromeColor: accentSpec.crown)
                if state == .compact {
                    Text(host.text("app.name"))
                        .font(WeaveTypography.compactLabel.font.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.94))
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private func rightWingContent(state: IslandDisplayState, showLiveDormantWings: Bool) -> some View {
        if showLiveDormantWings {
            HStack(spacing: 5) {
                if host.context.activeTasks > 0 {
                    Circle()
                        .fill(accentSpec.crown)
                        .frame(width: 5, height: 5)
                    Text("\(host.context.activeTasks)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(accentSpec.crown)
                } else if host.pasteQueueActive {
                    JadeIcon(name: .queue, size: 11, style: .engraved, monochromeColor: JadeMaterial.amberHoney.spec.crown)
                }
            }
        } else if state == .awake && host.context.isDragMagnetActive {
            HStack(spacing: 5) {
                Text(host.text("island.drop.weftZone"))
                    .font(WeaveTypography.compactLabel.font.weight(.semibold))
                    .foregroundStyle(
                        host.context.hoveredDropZone == .weft
                            ? Color(red: 245.0 / 255.0, green: 214.0 / 255.0, blue: 146.0 / 255.0)
                            : Color.white.opacity(0.68)
                    )
                    .lineLimit(1)
                JadeIcon(
                    name: .bookmark,
                    size: 12,
                    style: .engraved,
                    monochromeColor: Color(red: 235.0 / 255.0, green: 196.0 / 255.0, blue: 114.0 / 255.0)
                )
            }
        } else if state == .result {
            resultOpenButton
        } else if state == .expanded || state == .compact {
            HStack(spacing: 6) {
                if host.context.activeTasks > 0 {
                    Button {
                        host.selectCompartment(.activity)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(accentSpec.crown)
                                .frame(width: 5, height: 5)
                            Text("\(host.context.activeTasks)")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(accentSpec.crown)
                        }
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(accentSpec.body.opacity(0.20), in: Capsule())
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                    .focusEffectDisabled()
                    .jadeTooltip(host.text("island.compartment.activity"), icon: .bolt)
                    .accessibilityLabel("\(host.text("island.compartment.activity")), \(host.context.activeTasks)")
                }

                if state == .compact {
                    Button {
                        host.selectCompartment(.hub)
                    } label: {
                        JadeIcon(name: .expand, size: 11, style: .engraved, monochromeColor: Color.white.opacity(0.80))
                            .frame(width: 20, height: 20)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                    .focusEffectDisabled()
                    .jadeTooltip(host.text("island.compartment.hub"), icon: .expand)
                    .accessibilityLabel(host.text("island.compartment.hub"))
                }

                Button {
                    host.triggerShortcut(.toggleMist)
                } label: {
                    JadeIcon(
                        name: .mistVeil,
                        size: 11,
                        style: .engraved,
                        monochromeColor: host.mistEnabled ? accentSpec.crown : Color.white.opacity(0.70)
                    )
                    .frame(width: 20, height: 20)
                    .background(
                        host.mistEnabled ? accentSpec.body.opacity(0.28) : Color.white.opacity(0.08),
                        in: Circle()
                    )
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                .focusEffectDisabled()
                .jadeTooltip(host.text("island.action.mist"), icon: .mistVeil, shortcut: host.shortcutHint(for: .toggleMist))
                .accessibilityLabel(host.text("island.action.mist"))

                if state == .expanded {
                    Button {
                        host.openSettingsFromIsland()
                    } label: {
                        JadeIcon(name: .settings, size: 11, style: .engraved, monochromeColor: Color.white.opacity(0.76))
                            .frame(width: 20, height: 20)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                    .focusEffectDisabled()
                    .jadeTooltip(host.text("settings.title"), icon: .settings, shortcut: "⌘,")
                    .accessibilityLabel(host.text("settings.title"))
                }
            }
        } else if let claim = host.wingResult.activeRight, state != .error {
            HStack(spacing: 5) {
                Text(claim.label)
                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
                    .foregroundStyle(Color.white.opacity(0.88))
                    .lineLimit(1)
                JadeIcon(
                    name: JadeIconName.fromLegacySymbol(claim.symbolName),
                    size: 11,
                    style: .engraved,
                    monochromeColor: accentSpec.crown
                )
            }
        } else if state == .awake {
            Circle()
                .fill(accentSpec.crown)
                .frame(width: 6, height: 6)
        }
    }

    private var detachedDormantLiveBar: some View {
        HStack(spacing: 8) {
            JadeIcon(
                name: host.mistEnabled ? .mistVeil : .brand,
                size: 12,
                style: .engraved,
                monochromeColor: accentSpec.crown
            )
            if host.context.activeTasks > 0 {
                HStack(spacing: 4) {
                    Circle().fill(accentSpec.crown).frame(width: 5, height: 5)
                    Text("\(host.context.activeTasks)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.92))
                }
            }
            if host.pasteQueueActive {
                HStack(spacing: 3) {
                    JadeIcon(name: .queue, size: 11, style: .engraved, monochromeColor: JadeMaterial.amberHoney.spec.crown)
                    Text("\(host.pasteQueueCount)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.92))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Compartment Wing Pills

    private var compartmentWingSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(IslandCompartment.allCases) { compartment in
                let active = host.context.activeCompartment == compartment
                Button {
                    host.selectCompartment(compartment)
                } label: {
                    HStack(spacing: 4) {
                        JadeIcon(
                            name: icon(for: compartment),
                            size: 11,
                            style: .engraved,
                            monochromeColor: active ? accentSpec.crown : Color.white.opacity(0.62)
                        )
                        if active {
                            Text(host.text(titleKey(for: compartment)))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.94))
                                .lineLimit(1)
                        }
                        if compartment == .activity && host.shouldShowActivityBadge && !active {
                            Circle()
                                .fill(accentSpec.crown)
                                .frame(width: 5, height: 5)
                        }
                    }
                    .padding(.horizontal, active ? 7 : 5)
                    .frame(height: 20)
                    .background(
                        active ? accentSpec.body.opacity(0.28) : Color.white.opacity(0.06),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            active ? accentSpec.crown.opacity(0.55) : Color.white.opacity(0.08),
                            lineWidth: 0.75
                        )
                    )
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                .focusEffectDisabled()
                .jadeTooltip(host.text(titleKey(for: compartment)), icon: icon(for: compartment))
                .accessibilityLabel(host.text(titleKey(for: compartment)))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .animation(effectiveReduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08), value: host.context.activeCompartment)
    }

    // MARK: - Persistent Compact / Expanded Search & Quick Action Bar

    private func searchAndQuickBar(state: IslandDisplayState) -> some View {
        let capsuleShape = Capsule(style: .continuous)
        return HStack(spacing: 8) {
            HStack(spacing: 7) {
                JadeIcon(
                    name: .search,
                    size: 13,
                    style: .engraved,
                    monochromeColor: host.context.holdsKey ? accentSpec.crown : Color.white.opacity(0.56)
                )

                IslandSearchTextField(
                    placeholder: host.text("island.search.placeholder"),
                    text: $host.queryText,
                    focusToken: host.focusToken,
                    shouldHoldFocus: host.context.holdsKey && (state == .compact || state == .expanded),
                    accentColor: accentNSColor,
                    onMoveSelection: { delta in host.moveSearchSelection(delta: delta) },
                    onSubmit: { host.submitCurrentSearchSelection() },
                    onEscape: { _ = host.handleEscape() }
                )
                .frame(height: 20)

                if !host.queryText.isEmpty {
                    Button {
                        host.queryText = ""
                    } label: {
                        JadeIcon(name: .xmark, size: 10, style: .engraved, monochromeColor: Color.white.opacity(0.72))
                            .frame(width: 18, height: 18)
                            .background(Color.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.92))
                    .focusEffectDisabled()
                    .accessibilityLabel(host.text("component.search.clear"))
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Color.white.opacity(0.08), in: capsuleShape)
            .overlay(
                capsuleShape.strokeBorder(
                    host.context.holdsKey ? accentSpec.crown.opacity(0.45) : Color.white.opacity(0.10),
                    lineWidth: 0.85
                )
            )
            .clipShape(capsuleShape)

            if state == .compact {
                HStack(spacing: 5) {
                    compactIconButton(
                        icon: .clipboard,
                        title: host.text("island.action.clipboard"),
                        shortcut: host.shortcutHint(for: .showClipboard)
                    ) {
                        host.triggerShortcut(.showClipboard)
                    }
                    compactIconButton(
                        icon: .capture,
                        title: host.text("island.action.capture"),
                        shortcut: host.shortcutHint(for: .captureRegion)
                    ) {
                        host.triggerShortcut(.captureRegion)
                    }
                    compactIconButton(
                        icon: .desk,
                        title: host.text("island.action.desk"),
                        shortcut: host.shortcutHint(for: .openHub),
                        prominent: true
                    ) {
                        host.triggerShortcut(.openHub)
                    }
                }
            }
        }
    }

    private func compactIconButton(
        icon: JadeIconName,
        title: String,
        shortcut: String?,
        prominent: Bool = false,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: 13,
                style: .engraved,
                monochromeColor: prominent ? accentSpec.foreground : Color.white.opacity(0.90)
            )
            .frame(width: 30, height: 30)
            .background(
                prominent
                    ? AnyShapeStyle(LinearGradient(colors: [accentSpec.crown, accentSpec.body], startPoint: .top, endPoint: .bottom))
                    : AnyShapeStyle(Color.white.opacity(0.08)),
                in: Circle()
            )
            .overlay(
                Circle().strokeBorder(
                    prominent ? Color.white.opacity(0.24) : Color.white.opacity(0.10),
                    lineWidth: 0.75
                )
            )
        }
        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
        .focusEffectDisabled()
        .jadeTooltip(title, icon: icon, shortcut: shortcut)
        .accessibilityLabel(title)
    }

    // MARK: - Awake & Dual-Zone Drop Dock (SIG-05)

    @ViewBuilder
    private func awakeBody(layout: IslandLayout) -> some View {
        if host.context.isDragMagnetActive {
            dualZoneDropDock(layout: layout)
        } else if layout.mode == .detachedCapsule {
            HStack(spacing: 6) {
                JadeIcon(name: .brand, size: 13, style: .engraved, monochromeColor: accentSpec.crown)
                Text(host.text("app.name"))
                    .font(WeaveTypography.compactLabel.font.weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.92))
            }
            .frame(maxHeight: .infinity)
        } else {
            EmptyView()
        }
    }

    private func dualZoneDropDock(layout: IslandLayout) -> some View {
        let deskActive = host.context.hoveredDropZone == .desk
            || (host.context.isDropHovered && host.context.hoveredDropZone == nil)
        let weftActive = host.context.hoveredDropZone == .weft
        let goldAccent = Color(red: 235.0 / 255.0, green: 196.0 / 255.0, blue: 114.0 / 255.0)

        return GeometryReader { geo in
            let spacing: CGFloat = 8
            let topPad: CGFloat = layout.mode == .notchFused ? 4 : 8
            let bottomPad: CGFloat = 10
            let usableWidth = max(120, geo.size.width - 28 - spacing)
            let cardHeight = max(56, geo.size.height - topPad - bottomPad)
            let deskWidth = usableWidth * 0.60
            let weftWidth = usableWidth - deskWidth

            HStack(spacing: spacing) {
                dropZoneCard(
                    title: host.text("island.drop.deskZone"),
                    icon: .desk,
                    accent: accentSpec.crown,
                    isActive: deskActive
                )
                .frame(width: deskWidth, height: cardHeight)

                dropZoneCard(
                    title: host.text("island.drop.weftZone"),
                    icon: .bookmark,
                    accent: goldAccent,
                    isActive: weftActive
                )
                .frame(width: weftWidth, height: cardHeight)
            }
            .padding(.horizontal, 14)
            .padding(.top, topPad)
            .padding(.bottom, bottomPad)
        }
    }

    private func dropZoneCard(
        title: String,
        icon: JadeIconName,
        accent: Color,
        isActive: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(spacing: 6) {
            JadeIcon(
                name: icon,
                size: 20,
                style: .engraved,
                monochromeColor: isActive ? accent : Color.white.opacity(0.78)
            )
            Text(title)
                .font(WeaveTypography.compactLabel.font.weight(.semibold))
                .foregroundStyle(Color.white.opacity(isActive ? 0.96 : 0.72))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            shape.fill(isActive ? accent.opacity(0.18) : Color.white.opacity(0.05))
        )
        .overlay(
            shape.strokeBorder(
                isActive ? accent.opacity(0.85) : Color.white.opacity(0.16),
                style: StrokeStyle(lineWidth: isActive ? 1.5 : 1.0, dash: isActive ? [] : [5, 4])
            )
        )
        .scaleEffect(isActive && !effectiveReduceMotion ? 1.015 : 1.0)
        .animation(effectiveReduceMotion ? nil : .spring(duration: 0.18, bounce: 0.12), value: isActive)
    }

    // MARK: - Expanded Compartments (Hub / Shelf / Activity) + Search Results

    @ViewBuilder
    private var expandedCompartmentBody: some View {
        if !host.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            searchResultsList
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
        } else {
            VStack(spacing: 8) {
                if host.layout.mode == .detachedCapsule {
                    HStack {
                        compartmentWingSwitcher
                        Spacer()
                        Button {
                            host.openSettingsFromIsland()
                        } label: {
                            JadeIcon(name: .settings, size: 12, style: .engraved, monochromeColor: Color.white.opacity(0.72))
                                .frame(width: 22, height: 22)
                                .background(Color.white.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                        .focusEffectDisabled()
                        .jadeTooltip(host.text("settings.title"), icon: .settings, shortcut: "⌘,")
                        .accessibilityLabel(host.text("settings.title"))
                    }
                    .padding(.horizontal, 14)
                }

                Group {
                    switch host.context.activeCompartment {
                    case .hub:
                        hubCompartmentView
                    case .shelf:
                        shelfCompartmentView
                    case .activity:
                        activityCompartmentView
                    }
                }
                .id(host.context.activeCompartment)
                .transition(.opacity)
            }
            .animation(effectiveReduceMotion ? nil : .easeOut(duration: 0.16), value: host.context.activeCompartment)
            .padding(.bottom, 12)
        }
    }

    // MARK: Compartment 1 — Hub (Launchpad)

    private var hubCompartmentView: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                IslandActionTile(
                    title: host.text("island.action.clipboard"),
                    jadeIcon: .clipboard,
                    shortcutHint: host.shortcutHint(for: .showClipboard),
                    badgeText: host.clipboardTotalCount > 0 ? "\(host.clipboardTotalCount)" : nil
                ) {
                    host.triggerShortcut(.showClipboard)
                }
                IslandActionTile(
                    title: host.text("island.action.capture"),
                    jadeIcon: .capture,
                    shortcutHint: host.shortcutHint(for: .captureRegion)
                ) {
                    host.triggerShortcut(.captureRegion)
                }
                IslandActionTile(
                    title: host.text("desk.action.pasteToDesk"),
                    jadeIcon: .download
                ) {
                    host.requestPasteToDesk()
                }
                IslandActionTile(
                    title: host.text("island.action.desk"),
                    jadeIcon: .desk,
                    shortcutHint: host.shortcutHint(for: .openHub),
                    badgeText: host.deskTotalCount > 0 ? "\(host.deskTotalCount)" : nil
                ) {
                    host.triggerShortcut(.openHub)
                }
            }

            if !host.recentShelfItems.isEmpty {
                shelfPreviewStrip(maxItems: 4)
            } else {
                compactDropHint
            }
        }
        .padding(.horizontal, 14)
    }

    private func shelfPreviewStrip(maxItems: Int) -> some View {
        HStack(spacing: 8) {
            ForEach(host.recentShelfItems.prefix(maxItems)) { item in
                shelfMiniCard(item)
            }
            if host.recentShelfItems.count > maxItems {
                Button {
                    host.selectCompartment(.shelf)
                } label: {
                    VStack(spacing: 4) {
                        JadeIcon(name: .chevronRight, size: 13, style: .engraved, monochromeColor: accentSpec.crown)
                        Text("+\(host.recentShelfItems.count - maxItems)")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.62))
                    }
                    .frame(width: 44, height: 68)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
                    )
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.95))
                .focusEffectDisabled()
                .jadeTooltip(host.text("island.compartment.shelf"), icon: .files)
                .accessibilityLabel(host.text("island.compartment.shelf"))
            }
        }
    }

    private func shelfMiniCard(_ item: IslandShelfItem) -> some View {
        let isCopied = copiedShelfItemID == item.id
        let displayTitle = host.mistEnabled ? MistShieldMask.fixedPlaceholder : item.title
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return ZStack(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    shelfThumbnailGlyph(for: item, size: 26, isCopied: isCopied)
                    Spacer(minLength: 0)
                    if item.isPinned {
                        JadeIcon(name: .pinFilled, size: 10, style: .engraved, monochromeColor: JadeMaterial.amberHoney.spec.crown)
                    }
                }

                Text(displayTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)

                if !host.mistEnabled {
                    Text(item.subtitle)
                        .font(.system(size: 9.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.54))
                        .lineLimit(1)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 68, maxHeight: 68, alignment: .topLeading)
            .background(Color.white.opacity(0.06), in: shape)
            .overlay(
                shape.strokeBorder(
                    isCopied ? accentSpec.crown.opacity(0.75) : Color.white.opacity(0.10),
                    lineWidth: 0.85
                )
            )
            .overlay {
                IslandShelfDragOverlay(
                    accessibilityTitle: displayTitle,
                    makeDraggingItem: { view in host.makeDraggingItem(for: item, in: view) },
                    onTap: { triggerShelfItemCopy(item) },
                    onBeginDrag: { host.beginOutboundShelfDrag() },
                    onEndDrag: { host.endOutboundShelfDrag() }
                )
            }
        }
        .jadeTooltip(displayTitle, detail: host.mistEnabled ? nil : item.sourceAppName, icon: shelfJadeIcon(for: item.kind))
        .jadeContextMenu { shelfContextMenu(for: item) }
    }

    private var compactDropHint: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(spacing: 8) {
            JadeIcon(name: .download, size: 14, style: .engraved, monochromeColor: accentSpec.crown)
            Text(host.text("island.drop.prompt"))
                .font(WeaveTypography.compactLabel.font)
                .foregroundStyle(Color.white.opacity(0.68))
        }
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(Color.white.opacity(0.04), in: shape)
        .overlay(
            shape.strokeBorder(
                Color.white.opacity(0.14),
                style: StrokeStyle(lineWidth: 1, dash: [5, 4])
            )
        )
    }

    // MARK: Compartment 2 — Shelf (Horizontal Rich Staging Cards + Outbound Drag)

    private var shelfCompartmentView: some View {
        Group {
            if host.recentShelfItems.isEmpty {
                compactDropHint
                    .padding(.horizontal, 14)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(host.recentShelfItems) { item in
                            shelfRichCard(item)
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .frame(height: 146)
            }
        }
    }

    private func shelfRichCard(_ item: IslandShelfItem) -> some View {
        let isCopied = copiedShelfItemID == item.id
        let displayTitle = host.mistEnabled ? MistShieldMask.fixedPlaceholder : item.title
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                if let thumb = host.shelfThumbnails[item.id], !host.mistEnabled {
                    Image(nsImage: thumb)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 112, height: 74)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                } else {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.white.opacity(0.05))
                        if !host.mistEnabled, let snippet = item.previewText, !snippet.isEmpty, item.kind == .text || item.kind == .link {
                            Text(snippet)
                                .font(.system(size: 10, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.76))
                                .lineLimit(4)
                                .padding(7)
                        } else {
                            JadeIcon(
                                name: host.mistEnabled ? .mistVeil : shelfJadeIcon(for: item.kind),
                                size: 24,
                                style: .duoJade,
                                material: host.accentMaterial
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(width: 112, height: 74)
                }

                if isCopied {
                    JadeIcon(name: .checkCircle, size: 14, style: .engraved, monochromeColor: accentSpec.crown)
                        .padding(5)
                        .background(Color.black.opacity(0.65), in: Circle())
                        .padding(4)
                } else if item.isPinned {
                    JadeIcon(name: .pinFilled, size: 11, style: .engraved, monochromeColor: JadeMaterial.amberHoney.spec.crown)
                        .padding(4)
                        .background(Color.black.opacity(0.55), in: Circle())
                        .padding(4)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
            )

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
                        .foregroundStyle(Color.white.opacity(0.56))
                        .lineLimit(1)
                }
            }
        }
        .padding(7)
        .frame(width: 126, height: 140, alignment: .topLeading)
        .background(Color.white.opacity(0.06), in: shape)
        .overlay(
            shape.strokeBorder(
                isCopied ? accentSpec.crown.opacity(0.75) : Color.white.opacity(0.10),
                lineWidth: 0.9
            )
        )
        .overlay {
            IslandShelfDragOverlay(
                accessibilityTitle: displayTitle,
                makeDraggingItem: { view in host.makeDraggingItem(for: item, in: view) },
                onTap: { triggerShelfItemCopy(item) },
                onBeginDrag: { host.beginOutboundShelfDrag() },
                onEndDrag: { host.endOutboundShelfDrag() }
            )
        }
        .jadeTooltip(displayTitle, detail: host.mistEnabled ? nil : item.sourceAppName, icon: shelfJadeIcon(for: item.kind))
        .jadeContextMenu { shelfContextMenu(for: item) }
    }

    private func shelfContextMenu(for item: IslandShelfItem) -> [JadeMenuEntry] {
        var entries: [JadeMenuEntry] = [
            .item(host.text("capture.action.copy"), icon: .copy) {
                triggerShelfItemCopy(item)
            }
        ]
        if item.assetUUID != nil {
            entries.append(
                .item(
                    host.text(item.isPinned ? "island.shelf.unpin" : "island.shelf.pin"),
                    icon: item.isPinned ? .pinFilled : .pin
                ) {
                    host.togglePinShelfItem(item)
                }
            )
            entries.append(
                .item(host.text("island.action.desk"), icon: .desk) {
                    host.promoteShelfItemToDesk(item)
                }
            )
            if !host.mistEnabled {
                entries.append(
                    .item(host.text("island.result.open"), icon: .eye) {
                        host.quickLookShelfItem(item)
                    }
                )
            }
            entries.append(.divider())
            entries.append(
                .item(host.text("island.shelf.remove"), icon: .trash, role: .destructive) {
                    host.removeShelfItem(item)
                }
            )
        }
        return entries
    }

    private func triggerShelfItemCopy(_ item: IslandShelfItem) {
        host.selectShelfItem(item)
        copiedShelfItemID = item.id
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.9))
            if copiedShelfItemID == item.id {
                copiedShelfItemID = nil
            }
        }
    }

    @ViewBuilder
    private func shelfThumbnailGlyph(for item: IslandShelfItem, size: CGFloat, isCopied: Bool) -> some View {
        if isCopied {
            JadeIcon(name: .checkCircle, size: 14, style: .engraved, monochromeColor: accentSpec.crown)
                .frame(width: size, height: size)
                .background(accentSpec.body.opacity(0.22), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else if let thumb = host.shelfThumbnails[item.id], !host.mistEnabled {
            Image(nsImage: thumb)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
                )
        } else {
            JadeIcon(
                name: host.mistEnabled ? .mistVeil : shelfJadeIcon(for: item.kind),
                size: 14,
                style: .engraved,
                monochromeColor: accentSpec.crown
            )
            .frame(width: size, height: size)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    // MARK: Compartment 3 — Activity (Live Tasks & Paste Queue)

    private var activityCompartmentView: some View {
        VStack(spacing: 8) {
            pasteQueueControlCard

            if host.activeTaskModels.isEmpty {
                HStack(spacing: 8) {
                    JadeIcon(name: .checkCircle, size: 15, style: .engraved, monochromeColor: accentSpec.crown.opacity(0.82))
                    Text(host.text("island.activity.idle"))
                        .font(WeaveTypography.compactLabel.font)
                        .foregroundStyle(Color.white.opacity(0.56))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(host.activeTaskModels) { task in
                            darkTaskProgressRow(task)
                        }
                    }
                }
                .frame(maxHeight: 88)
            }
        }
        .padding(.horizontal, 14)
    }

    private var pasteQueueControlCard: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let queueAccent = JadeMaterial.amberHoney.spec.crown
        return HStack(spacing: 8) {
            JadeIcon(
                name: .queue,
                size: 16,
                style: .engraved,
                monochromeColor: host.pasteQueueActive ? queueAccent : Color.white.opacity(0.62)
            )
            .frame(width: 28, height: 28)
            .background(
                host.pasteQueueActive ? queueAccent.opacity(0.18) : Color.white.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )

            HStack(spacing: 6) {
                Text(host.text("clipboard.queue.title"))
                    .font(WeaveTypography.compactLabel.font.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                Text("\(host.pasteQueueCount)")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(host.pasteQueueActive ? queueAccent : Color.white.opacity(0.56))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }

            Spacer(minLength: 4)

            if host.pasteQueueActive && host.pasteQueueCount > 0 {
                Button {
                    host.popPasteQueueNext()
                } label: {
                    Text(host.text("clipboard.queue.popNext"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accentSpec.foreground)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(accentSpec.body, in: Capsule())
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.95))
                .focusEffectDisabled()
            }

            Button {
                host.togglePasteQueue()
            } label: {
                JadeIcon(
                    name: host.pasteQueueActive ? .pause : .play,
                    size: 11,
                    style: .engraved,
                    monochromeColor: Color.white.opacity(0.88)
                )
                .frame(width: 24, height: 24)
                .background(Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
            .focusEffectDisabled()
            .jadeTooltip(host.text("clipboard.queue.toggle"), icon: host.pasteQueueActive ? .pause : .play)
            .accessibilityLabel(host.text("clipboard.queue.toggle"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.06), in: shape)
        .overlay(
            shape.strokeBorder(
                host.pasteQueueActive ? queueAccent.opacity(0.38) : Color.white.opacity(0.10),
                lineWidth: 0.85
            )
        )
    }

    private func darkTaskProgressRow(_ task: TaskProgressDisplayModel) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                JadeIcon(
                    name: task.state == .failed ? .errorCircle : .bolt,
                    size: 13,
                    style: .engraved,
                    monochromeColor: task.state == .failed ? JadeMaterial.cinnabarRed.spec.crown : accentSpec.crown
                )
                Text(task.title)
                    .font(WeaveTypography.compactLabel.font.weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let pct = task.percentageText {
                    Text(pct)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.62))
                }

                if task.showsCancelButton {
                    Button {
                        host.cancelTask(id: task.id)
                    } label: {
                        JadeIcon(name: .xmark, size: 10, style: .engraved, monochromeColor: Color.white.opacity(0.75))
                            .frame(width: 18, height: 18)
                            .background(Color.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.92))
                    .focusEffectDisabled()
                    .jadeTooltip(host.text("island.task.cancel"), icon: .stop)
                    .accessibilityLabel(host.text("island.task.cancel"))
                }
            }

            if !task.state.isTerminal {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        if let progress = task.progress {
                            Capsule()
                                .fill(LinearGradient(colors: [accentSpec.crown, accentSpec.body], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(8, proxy.size.width * CGFloat(min(max(progress, 0), 1))))
                        } else {
                            Capsule()
                                .fill(LinearGradient(colors: [accentSpec.crown.opacity(0.35), accentSpec.crown, accentSpec.body.opacity(0.35)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: proxy.size.width * 0.45)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.06), in: shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75))
    }

    // MARK: - Search Results List (SIG-03)

    @ViewBuilder
    private var searchResultsList: some View {
        if host.searchHits.isEmpty {
            HStack(spacing: 7) {
                JadeIcon(name: .search, size: 13, style: .engraved, monochromeColor: Color.white.opacity(0.45))
                Text(host.text("island.search.noMatches"))
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(Color.white.opacity(0.62))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 8)
            .padding(.top, 8)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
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
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button {
            host.executeSearchHit(hit)
        } label: {
            HStack(spacing: 8) {
                JadeIcon(
                    name: jadeIconForGroup(hit.group),
                    size: 13,
                    style: .engraved,
                    monochromeColor: selected ? accentSpec.crown : Color.white.opacity(0.70)
                )
                Text(hit.isRedacted ? "\(hit.displayTitle) · \(MistShieldMask.fixedPlaceholder)" : hit.displayTitle)
                    .font(WeaveTypography.caption.font.weight(selected ? .medium : .regular))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)
                Spacer()
                if !hit.detailLabel.isEmpty {
                    Text(hit.detailLabel)
                        .font(WeaveTypography.compactLabel.monospacedDigitFont)
                        .foregroundStyle(Color.white.opacity(0.56))
                        .lineLimit(1)
                }
                if selected {
                    WeaveKeycapBadge("⏎", tone: .onDark)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selected ? accentSpec.body.opacity(0.26) : Color.white.opacity(0.05), in: shape)
            .overlay {
                shape.strokeBorder(selected ? accentSpec.crown.opacity(0.55) : Color.clear, lineWidth: 0.75)
            }
        }
        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.98))
        .focusEffectDisabled()
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Result Strip (Thumbnail + Copy / Pin / Open)

    @ViewBuilder
    private func resultBody(layout: IslandLayout) -> some View {
        let preview = host.latestResultPreview
        let statusKey = preview?.destination == .weft ? "island.result.hungToWeft" : "island.result.collected"
        let status = host.text(statusKey)
        let summary = host.mistEnabled ? MistShieldMask.fixedPlaceholder : (host.context.resultSummary ?? status)

        HStack(spacing: 8) {
            if let thumb = host.latestResultThumbnail, !host.mistEnabled {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
                    )
            } else {
                JadeIcon(
                    name: host.mistEnabled ? .mistVeil : shelfJadeIcon(for: preview?.kind ?? .file),
                    size: 14,
                    style: .engraved,
                    monochromeColor: accentSpec.crown
                )
                .frame(width: 28, height: 28)
                .background(accentSpec.body.opacity(0.18), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            Text(summary)
                .font(WeaveTypography.compactLabel.font.weight(.medium))
                .foregroundStyle(Color.white.opacity(0.94))
                .lineLimit(1)

            Spacer(minLength: 4)

            if preview?.assetUUID != nil {
                Button {
                    host.copyLatestResult()
                    copiedResultFeedback = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(0.9))
                        copiedResultFeedback = false
                    }
                } label: {
                    JadeIcon(
                        name: copiedResultFeedback ? .checkCircle : .copy,
                        size: 12,
                        style: .engraved,
                        monochromeColor: copiedResultFeedback ? accentSpec.crown : Color.white.opacity(0.84)
                    )
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                .focusEffectDisabled()
                .jadeTooltip(host.text("capture.action.copy"), icon: .copy)
                .accessibilityLabel(host.text("capture.action.copy"))

                Button {
                    host.togglePinLatestResult()
                } label: {
                    JadeIcon(
                        name: preview?.isPinned == true ? .pinFilled : .pin,
                        size: 12,
                        style: .engraved,
                        monochromeColor: preview?.isPinned == true ? JadeMaterial.amberHoney.spec.crown : Color.white.opacity(0.84)
                    )
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                .focusEffectDisabled()
                .jadeTooltip(
                    host.text(preview?.isPinned == true ? "island.shelf.unpin" : "island.shelf.pin"),
                    icon: preview?.isPinned == true ? .pinFilled : .pin
                )
                .accessibilityLabel(host.text(preview?.isPinned == true ? "island.shelf.unpin" : "island.shelf.pin"))
            }

            if layout.mode == .detachedCapsule {
                resultOpenButton
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(maxHeight: .infinity)
    }

    private var resultOpenButton: some View {
        Button {
            host.openHubFromIsland()
        } label: {
            Text(host.text("island.result.open"))
                .font(WeaveTypography.compactLabel.font.weight(.semibold))
                .foregroundStyle(accentSpec.foreground)
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background(
                    LinearGradient(colors: [accentSpec.crown, accentSpec.body], startPoint: .top, endPoint: .bottom),
                    in: Capsule()
                )
        }
        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
        .focusEffectDisabled()
    }

    // MARK: - Error Body

    private var errorBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(host.context.errorMessage ?? "")
                .font(WeaveTypography.caption.font)
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(2)

            HStack(spacing: 8) {
                Spacer()
                Button {
                    host.openSettingsFromIsland()
                } label: {
                    Text(host.text("component.permission.openSettings"))
                        .font(WeaveTypography.compactLabel.font.weight(.semibold))
                        .foregroundStyle(accentSpec.foreground)
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(
                            LinearGradient(colors: [accentSpec.crown, accentSpec.body], startPoint: .top, endPoint: .bottom),
                            in: Capsule()
                        )
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
                .focusEffectDisabled()

                Button {
                    host.handleEscape()
                } label: {
                    Text(host.text("component.action.cancel"))
                        .font(WeaveTypography.compactLabel.font.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(Color.white.opacity(0.10), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
                .focusEffectDisabled()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    // MARK: - Icon & Copy Helpers

    private func icon(for compartment: IslandCompartment) -> JadeIconName {
        switch compartment {
        case .hub: .brand
        case .shelf: .files
        case .activity: .bolt
        }
    }

    private func titleKey(for compartment: IslandCompartment) -> String {
        switch compartment {
        case .hub: "island.compartment.hub"
        case .shelf: "island.compartment.shelf"
        case .activity: "island.compartment.activity"
        }
    }

    private func jadeIconForGroup(_ group: IslandSearchGroup) -> JadeIconName {
        switch group {
        case .clipboard: .clipboard
        case .desk: .desk
        case .command: .command
        }
    }

    private func shelfJadeIcon(for kind: AssetKind) -> JadeIconName {
        switch kind {
        case .text: .text
        case .image: .image
        case .file: .document
        case .link: .link
        }
    }
}
