import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Notch-Fused Independent Lianxing Compartment (`独立敛星舱 · State 01 收星闭门态 ↔ State 02 展星暗匣态`, Prototype Image 2)

/// Dedicated notch-fused Obsidian Gold horological compartment for **敛星 (Lianxing)**:
/// - **State 01 · Veiled Vault (`~144 pt`)**: Double-gold-rimmed stadium cockpit housing the closed 8-blade
///   Star-Gate Iris + engraved `12 VEILED` + emerald status jewel on the left, and a silent graduated calibration
///   dial + horizontal brushed-brass pull latch on the right.
/// - **State 02 · Expanded Constellation (`~342 pt`, default on open per Decision A2)**: Clicking the Star-Gate Iris
///   or pulling the brass latch blooms the 8-blade iris open to reveal the warm-gold Armillary Star-Chart (`浑天星图`),
///   while a staggered lower double-row Star-Vault drawer mechanically slides out beneath the cockpit with circular
///   gold-rimmed star medallions split by a full-width knurled `VISIBLE | VEILED` meridian bar & right-edge scan thumbwheel!
/// - **Decision A4**: Resting layout is 100% pure Prototype Image 2; pressing `⌘F` or clicking the whisper search icon
///   inside the lower drawer smoothly unfolds an engraved obsidian search ribbon without cluttering the header.
struct LianxingCompartmentDeckView: View {
    let model: JadeMenuBarDeckModel
    let style: LianxingInstrumentStyle
    let hiddenCount: Int
    let autoFocusOnAppear: Bool
    let initialExpandedDrawer: Bool?
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onActionID: (String) -> Void
    let onDismiss: (() -> Void)?

    @State private var isDrawerExpanded: Bool
    @State private var isSearchExpanded: Bool = false
    @State private var searchQuery: String = ""
    @State private var searchFocusToken: UInt64 = 0

    init(
        model: JadeMenuBarDeckModel,
        style: LianxingInstrumentStyle,
        hiddenCount: Int,
        autoFocusOnAppear: Bool,
        initialExpandedDrawer: Bool?,
        reduceMotion: Bool,
        resolveText: @escaping (String) -> String,
        onActionID: @escaping (String) -> Void,
        onDismiss: (() -> Void)?
    ) {
        self.model = model
        self.style = style
        self.hiddenCount = hiddenCount
        self.autoFocusOnAppear = autoFocusOnAppear
        self.initialExpandedDrawer = initialExpandedDrawer
        self.reduceMotion = reduceMotion
        self.resolveText = resolveText
        self.onActionID = onActionID
        self.onDismiss = onDismiss
        // Decision A2: default open to State 02 Expanded Constellation so users reach all hidden apps in 1 tap!
        self._isDrawerExpanded = State(initialValue: initialExpandedDrawer ?? true)
        self._isSearchExpanded = State(initialValue: autoFocusOnAppear || !model.searchQuery.isEmpty)
        self._searchQuery = State(initialValue: model.searchQuery)
    }

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var matchingItems: [JadeMenuBarDeckAppItem] {
        guard !trimmedQuery.isEmpty else { return model.items }
        return model.items.filter { item in
            item.appName.lowercased().contains(trimmedQuery)
                || item.bundleID.lowercased().contains(trimmedQuery)
                || item.searchTokens.contains(trimmedQuery)
        }
    }

    private var visibleRowItems: [JadeMenuBarDeckAppItem] {
        matchingItems.filter { !$0.isHidden }
    }

    private var veiledRowItems: [JadeMenuBarDeckAppItem] {
        matchingItems.filter(\.isHidden)
    }

    private var isIrisOpen: Bool {
        isDrawerExpanded || model.isTemporarilyRevealed
    }

    var body: some View {
        let anim = JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)

        VStack(spacing: 0) {
            if model.status == .mistRedacted {
                LianxingMistShutterView(
                    style: style,
                    cornerRadius: 24,
                    mistLabel: resolveText("plugin.menubar.label.mistShielded")
                )
                .frame(height: 152)
            } else {
                // UPPER STADIUM COCKPIT (`State 01` body — always anchored directly to the notch!)
                upperStadiumCockpit
                    .zIndex(2)

                // STATE 02 PHYSICAL DEFORMATION: Staggered Lower Star-Vault Drawer mechanically sliding out from underneath!
                if isDrawerExpanded {
                    staggeredLowerStarVaultDrawer
                        .padding(.horizontal, 26)
                        .padding(.top, -10)
                        .zIndex(1)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .animation(anim, value: isDrawerExpanded)
        .animation(anim, value: isSearchExpanded)
        .onChange(of: model.autoFocusSearchToken) { _, newToken in
            guard newToken > 0 else { return }
            withAnimation(anim) {
                isDrawerExpanded = true
                isSearchExpanded = true
                searchFocusToken &+= 1
            }
        }
        .onAppear {
            if autoFocusOnAppear {
                isDrawerExpanded = true
                isSearchExpanded = true
                searchFocusToken &+= 1
            }
        }
    }

    // MARK: - Upper Stadium Cockpit (`142 pt` tall — Star-Gate Iris + `12 VEILED` | Graduated Silent Dial + Brass Pull Latch)

    private var upperStadiumCockpit: some View {
        HStack(spacing: 0) {
            // LEFT WING: Star-Gate Iris + `12 VEILED` + Emerald Jewel
            HStack(alignment: .center, spacing: 14) {
                ZStack(alignment: .bottomTrailing) {
                    Button {
                        toggleDrawerAndReveal()
                    } label: {
                        LianxingStarGateIris(
                            isOpen: isIrisOpen,
                            centerCount: nil,
                            showsArmillaryChartWhenOpen: true,
                            showsGraduatedBezel: false,
                            style: style,
                            diameter: 102
                        )
                        .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isIrisOpen)
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                    .jadeTooltip(resolveText(isDrawerExpanded ? "plugin.menubar.action.rehide" : "plugin.menubar.action.reveal"))

                    LianxingEmeraldJewel(
                        lit: model.status == .active,
                        diameter: 9.0,
                        style: style
                    )
                    .offset(x: 8, y: 2)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: resolveText("plugin.menubar.label.veiledCount"), Int64(hiddenCount)))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .tracking(0.95)
                        .monospacedDigit()
                        .foregroundStyle(style.warmGoldInk)
                        .lineLimit(1)

                    if model.isTemporarilyRevealed {
                        Text(resolveText("controlCenter.menubar.revealed").uppercased())
                            .font(.system(size: 8.2, weight: .medium, design: .rounded))
                            .tracking(0.6)
                            .foregroundStyle(style.emeraldHighlight.opacity(0.88))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, 14)
            .frame(maxWidth: .infinity, alignment: .leading)

            // Center fine machined gold vertical seam spanning cleanly top-to-bottom of the inner bevel
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [style.goldMid.opacity(0.18), style.goldMid.opacity(0.45), style.goldMid.opacity(0.18)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 0.9, height: 124)

            // RIGHT WING: Silent Graduated Calibration Ring Dial + Horizontal Brushed-Brass Pull Latch
            HStack(alignment: .center, spacing: 18) {
                silentGraduatedCalibrationDial
                    .onTapGesture {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        onActionID(model.scanActionID)
                    }
                    .jadeCursor(.pointer)
                    .jadeTooltip(resolveText("plugin.menubar.action.scan"))

                LianxingBrassPullLatch(
                    isOpen: isDrawerExpanded,
                    style: style,
                    width: 46,
                    height: 24,
                    tooltip: resolveText(isDrawerExpanded ? "plugin.menubar.action.rehide" : "plugin.menubar.action.reveal"),
                    reduceMotion: reduceMotion
                ) {
                    toggleDrawerAndReveal()
                }
            }
            .padding(.horizontal, 22)
        }
        .frame(height: 142)
        .background {
            // Double-gold stadium obsidian chassis strictly inside `.background` (zero greedy vertical expansion!)
            LianxingObsidianChassis(
                style: style,
                cornerRadius: 71,
                showsCornerScrews: false,
                doubleGoldRim: true
            )
            .shadow(color: Color.black.opacity(0.84), radius: 10, y: 4)
        }
    }

    private var silentGraduatedCalibrationDial: some View {
        Canvas { ctx, sz in
            let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
            let r = min(sz.width, sz.height) * 0.455
            let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)

            // Recessed milled bevel trench framing the calibration dial (`proto-comp` right wing!)
            let trenchRect = rect.insetBy(dx: -2.0, dy: -2.0)
            ctx.stroke(
                Path(ellipseIn: trenchRect),
                with: .linearGradient(
                    Gradient(colors: [Color.black.opacity(0.95), style.goldCream.opacity(0.30)]),
                    startPoint: CGPoint(x: trenchRect.minX, y: trenchRect.minY),
                    endPoint: CGPoint(x: trenchRect.maxX, y: trenchRect.maxY)
                ),
                lineWidth: 2.2
            )

            // Concave satin obsidian dial floor catching soft off-axis radial sheen
            ctx.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: Color(red: 0.132, green: 0.138, blue: 0.154), location: 0.00),
                        .init(color: Color(red: 0.068, green: 0.072, blue: 0.084), location: 0.55),
                        .init(color: Color(red: 0.024, green: 0.026, blue: 0.034), location: 1.00)
                    ]),
                    center: CGPoint(x: c.x - r * 0.16, y: c.y - r * 0.16),
                    startRadius: 2,
                    endRadius: r * 1.12
                )
            )
            // Inner gold chamfer ring
            ctx.stroke(
                Path(ellipseIn: rect),
                with: .linearGradient(
                    Gradient(colors: [style.goldBronzeShadow.opacity(0.85), style.goldCream.opacity(0.56)]),
                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                ),
                lineWidth: 1.05
            )
            // 48 needle-fine brushed-gold radial graduations
            for i in 0..<48 {
                let a = (Double(i) / 48.0) * .pi * 2.0 - .pi / 2.0
                let isCardinal = i % 12 == 0
                let isMaj = i % 4 == 0
                let len: CGFloat = isCardinal ? 6.2 : (isMaj ? 4.8 : 2.4)
                var tk = Path()
                tk.move(to: CGPoint(x: c.x + cos(a) * (r - 1.6 - len), y: c.y + sin(a) * (r - 1.6 - len)))
                tk.addLine(to: CGPoint(x: c.x + cos(a) * (r - 1.6), y: c.y + sin(a) * (r - 1.6)))
                ctx.stroke(
                    tk,
                    with: .color(isCardinal ? style.goldCream.opacity(0.92) : (isMaj ? style.goldCream.opacity(0.76) : style.goldMid.opacity(0.36))),
                    lineWidth: isCardinal ? 0.90 : (isMaj ? 0.72 : 0.42)
                )
            }
        }
        .frame(width: 84, height: 84)
    }

    // MARK: - State 02 Staggered Lower Star-Vault Drawer (`双排圆扣星宿暗匣 + VISIBLE | VEILED 鎏金界尺 + 右侧滚花旋钮`)

    private var staggeredLowerStarVaultDrawer: some View {
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                // On-demand engraved search ribbon (Decision A4: zero clutter at rest; unfolds on ⌘F or search icon)
                if isSearchExpanded {
                    HStack(spacing: 6) {
                        JadeIcon(name: .search, size: 11, style: .engraved, monochromeColor: style.warmGoldInk)
                        JadeResponderSearchField(
                            placeholder: resolveText("plugin.menubar.search.placeholder"),
                            text: $searchQuery,
                            focusToken: searchFocusToken,
                            shouldHoldFocus: isSearchExpanded,
                            accentColor: NSColor(style.goldLight),
                            accessibilityID: "lianxing.compartment.search",
                            onRequestFocus: { searchFocusToken &+= 1 },
                            onMoveSelection: { _ in },
                            onSubmit: {
                                if let first = matchingItems.first, let pid = first.primaryItemID {
                                    onActionID("\(model.pressActionPrefix)\(pid)")
                                    onDismiss?()
                                }
                            },
                            onEscape: {
                                searchQuery = ""
                                isSearchExpanded = false
                            }
                        )
                        .frame(height: 22)
                        Button {
                            searchQuery = ""
                            isSearchExpanded = false
                        } label: {
                            JadeIcon(name: .xmark, size: 10, style: .engraved, monochromeColor: style.secondaryInk)
                        }
                        .buttonStyle(.plain)
                        .jadeCursor(.pointer)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color(red: 0.035, green: 0.038, blue: 0.048))
                            .overlay(Capsule(style: .continuous).strokeBorder(style.goldMid.opacity(0.45), lineWidth: 0.75))
                    )
                    .padding(.top, 6)
                }

                if model.status == .needsAccessibility {
                    Button {
                        onActionID(model.requestAccessibilityActionID)
                    } label: {
                        HStack(spacing: 8) {
                            JadeIcon(name: .permissionKey, size: 14, style: .engraved, monochromeColor: style.goldCream)
                            Text(resolveText("plugin.menubar.action.open"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(style.goldCream)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                    .frame(height: 150)
                } else {
                    // UPPER VAULT ROW: VISIBLE BAR (circular gold-rimmed raised medallions; horizontal scroll for >7 apps)
                    vaultMedallionRow(items: visibleRowItems, isSunken: false, targetTier: .pinnedVisible)

                    // CENTER ENGRAVED MERIDIAN BAR (`VISIBLE | VEILED`) + whisper search icon
                    HStack(spacing: 8) {
                        LianxingMeridianPartitionBar(
                            style: style,
                            barStyle: .engravedPlaque(resolveText("plugin.menubar.label.visibleVeiledShort"))
                        )
                        Button {
                            withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                                isSearchExpanded.toggle()
                                if isSearchExpanded { searchFocusToken &+= 1 }
                            }
                        } label: {
                            JadeIcon(
                                name: .search,
                                size: 10.5,
                                style: .engraved,
                                monochromeColor: isSearchExpanded ? style.goldCream : style.secondaryInk.opacity(0.75)
                            )
                            .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .jadeCursor(.pointer)
                        .jadeTooltip(resolveText("plugin.menubar.search.placeholder"))
                    }

                    // LOWER VAULT ROW: VEILED VAULT (circular gold-rimmed recessed medallions; drop here to hide!)
                    vaultMedallionRow(items: veiledRowItems, isSunken: true, targetTier: .collected)
                }
            }
            .padding(.top, 18)
            .padding(.bottom, 14)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background {
                let drawerShape = UnevenRoundedRectangle(
                    topLeadingRadius: 8,
                    bottomLeadingRadius: 20,
                    bottomTrailingRadius: 20,
                    topTrailingRadius: 8,
                    style: .continuous
                )
                drawerShape
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.072, green: 0.076, blue: 0.088), Color(red: 0.032, green: 0.036, blue: 0.044)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    // Deep contact shadow cast downward by the upper stadium cockpit onto the slid-out drawer (`proto-comp State 02`!)
                    .overlay(alignment: .top) {
                        LinearGradient(
                            colors: [Color.black.opacity(0.88), Color.black.opacity(0.38), Color.black.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 18)
                        .clipShape(drawerShape)
                    }
                    .overlay(
                        drawerShape
                            .strokeBorder(
                                LinearGradient(
                                    colors: [style.goldMid.opacity(0.36), style.goldCream.opacity(0.68), style.goldDeep.opacity(0.52)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.15
                            )
                    )
                    .shadow(color: Color.black.opacity(0.90), radius: 11, y: 6)
            }

            // Right-edge protruding vertical knurled brass scan thumbwheel anchored by a milled flange seat (`proto-comp.png` State 02!)
            LianxingKnurledCrownWheel(
                width: 10.5,
                height: 36,
                pattern: .horizontalRibs,
                showsStemCollar: true,
                style: style,
                tooltip: resolveText("plugin.menubar.action.scan")
            ) {
                onActionID(model.scanActionID)
            }
            .offset(x: -1.8, y: 4)
        }
    }

    private func vaultMedallionRow(
        items: [JadeMenuBarDeckAppItem],
        isSunken: Bool,
        targetTier: JadeMenuBarAppTier
    ) -> some View {
        Group {
            if items.isEmpty {
                Text("—")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(style.tertiaryInk)
                    .frame(maxWidth: .infinity, minHeight: 46)
            } else if items.count <= 6 {
                // Symmetrical centered 6-slot constellation row (matches Prototype Image 2 State 02 exact cadence!)
                HStack(spacing: 0) {
                    ForEach(items) { item in
                        compartmentMedallion(for: item, isSunken: isSunken)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(items) { item in
                            compartmentMedallion(for: item, isSunken: isSunken)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
            }
        }
        .frame(height: 62)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSunken ? Color(red: 0.025, green: 0.028, blue: 0.036) : Color(red: 0.048, green: 0.052, blue: 0.062))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(style.goldMid.opacity(isSunken ? 0.16 : 0.24), lineWidth: 0.75)
                )
        )
        .dropDestination(for: String.self) { bundleIDs, _ in
            guard let first = bundleIDs.first, !first.isEmpty else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            onActionID("\(model.setTierActionPrefix)\(targetTier.rawValue):\(first)")
        }
    }

    private func compartmentMedallion(for item: JadeMenuBarDeckAppItem, isSunken: Bool) -> some View {
        LianxingAppMedallion(
            item: item,
            style: style,
            shapeStyle: .circular,
            size: 46,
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

    private func toggleDrawerAndReveal() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
            isDrawerExpanded.toggle()
        }
    }
}
