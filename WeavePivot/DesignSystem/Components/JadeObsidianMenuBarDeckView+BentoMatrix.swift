import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Island 4-Size Obsidian Gold Bento Matrix (`1×1 · 2×1 · 1×2 · 2×2` · Prototype Image 3)

extension JadeObsidianMenuBarDeckView {
    @ViewBuilder
    func bentoMatrixSurface(layout: JadeMenuBarDeckLayout) -> some View {
        switch layout {
        case .compact1x1:
            compact1x1PocketStarGateIrisCard
        case .wide2x1:
            wide2x1HorizontalStarTrayCard
        case .tall1x2:
            tall1x2VerticalStarVaultCard
        default:
            canvas2x2MasterStarVaultConsoleCard
        }
    }

    // MARK: - 1×1 Pocket Star-Gate Iris (`掌中星门` · `136 × 136 pt`)

    private var compact1x1PocketStarGateIrisCard: some View {
        let style = obsidianStyle

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                if model.status == .mistRedacted {
                    LianxingMistShutterView(
                        style: style,
                        cornerRadius: 20,
                        mistLabel: resolveText("plugin.menubar.label.mistShielded")
                    )
                } else {
                    GeometryReader { proxy in
                        let side = max(92, min(proxy.size.width, proxy.size.height))
                        let dialD = min(side - 20, side * 0.84)

                        ZStack {
                            LianxingObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                            // Central 8-blade obsidian-gold mechanical Star-Gate Iris (`12` centered when closed)
                            Button {
                                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                if model.status == .needsAccessibility {
                                    fire(model.requestAccessibilityActionID)
                                } else {
                                    fire(model.toggleRevealActionID)
                                }
                            } label: {
                                LianxingStarGateIris(
                                    isOpen: model.isTemporarilyRevealed,
                                    centerCount: model.status == .needsAccessibility ? nil : effectiveHiddenCount,
                                    showsArmillaryChartWhenOpen: true,
                                    showsGraduatedBezel: true,
                                    style: style,
                                    diameter: dialD
                                )
                                .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: model.isTemporarilyRevealed)
                            }
                            .buttonStyle(.plain)
                            .jadeCursor(.pointer)
                            .jadeTooltip(resolveText(model.isTemporarilyRevealed ? "plugin.menubar.action.rehide" : "plugin.menubar.action.reveal"))

                            // Top-right emerald status jewel nestled right on the 45° bezel shoulder inside the corner screw (`proto-bento 1×1`!)
                            VStack {
                                HStack {
                                    Spacer(minLength: 0)
                                    LianxingEmeraldJewel(
                                        lit: model.status == .active,
                                        diameter: max(6.8, side * 0.068),
                                        style: style
                                    )
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.top, 14)
                            .padding(.trailing, 14)
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                }
            }
    }

    // MARK: - 2×1 Horizontal Star-Tray (`星匣横轨` · `284 × 136 pt`)

    private var wide2x1HorizontalStarTrayCard: some View {
        let style = obsidianStyle

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                if model.status == .mistRedacted {
                    LianxingMistShutterView(
                        style: style,
                        cornerRadius: 20,
                        mistLabel: resolveText("plugin.menubar.label.mistShielded")
                    )
                } else {
                    GeometryReader { proxy in
                        let w = max(210, proxy.size.width)
                        let h = max(84, proxy.size.height)
                        let dialD = max(62, min(h - 24, w * 0.34))
                        let trayItems = Array((veiledVaultItems.isEmpty ? filteredItems : veiledVaultItems).prefix(6))
                        let cellEdge = max(24, min(32, (h - 40) * 0.48))

                        ZStack {
                            LianxingObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                            HStack(spacing: 0) {
                                // Left Star-Gate Iris trigger
                                Button {
                                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                    fire(model.status == .needsAccessibility ? model.requestAccessibilityActionID : model.toggleRevealActionID)
                                } label: {
                                    LianxingStarGateIris(
                                        isOpen: model.isTemporarilyRevealed,
                                        centerCount: nil,
                                        showsArmillaryChartWhenOpen: true,
                                        showsGraduatedBezel: true,
                                        style: style,
                                        diameter: dialD
                                    )
                                    .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: model.isTemporarilyRevealed)
                                }
                                .buttonStyle(.plain)
                                .jadeCursor(.pointer)
                                .jadeTooltip(resolveText(model.isTemporarilyRevealed ? "plugin.menubar.action.rehide" : "plugin.menubar.action.reveal"))
                                .frame(width: max(dialD + 16, w * 0.38))

                                // Solid full-height vertical brushed champagne-gold meridian bridge anchored flush into top/bottom chassis rails (`proto-bento 2×1`!)
                                ZStack {
                                    RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                stops: [
                                                    .init(color: style.goldCream, location: 0.00),
                                                    .init(color: style.goldLight, location: 0.28),
                                                    .init(color: style.goldMid, location: 0.68),
                                                    .init(color: style.goldDeep, location: 1.00)
                                                ],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(width: 8.2, height: max(48, h - 5))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                                                .strokeBorder(style.goldBronzeShadow.opacity(0.75), lineWidth: 0.65)
                                        )
                                        .shadow(color: Color.black.opacity(0.88), radius: 2.8, x: 1.2, y: 0.5)

                                    VStack {
                                        LianxingCornerScrew(style: style, diameter: 3.8, slotAngle: -25)
                                            .padding(.top, 6)
                                        Spacer(minLength: 0)
                                        LianxingCornerScrew(style: style, diameter: 3.8, slotAngle: 35)
                                            .padding(.bottom, 6)
                                    }
                                    .frame(height: max(48, h - 5))
                                }

                                // Right deeply recessed CNC obsidian star tray housing up to 6 one-tap star medallions
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                stops: [
                                                    .init(color: Color(red: 0.018, green: 0.020, blue: 0.026), location: 0.00),
                                                    .init(color: Color(red: 0.040, green: 0.044, blue: 0.052), location: 0.25),
                                                    .init(color: Color(red: 0.056, green: 0.060, blue: 0.070), location: 1.00)
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(
                                                    LinearGradient(
                                                        colors: [Color.black.opacity(0.96), style.goldMid.opacity(0.32)],
                                                        startPoint: .top,
                                                        endPoint: .bottom
                                                    ),
                                                    lineWidth: 0.95
                                                )
                                        )

                                    if model.status == .needsAccessibility {
                                        accessibilityCompactPrompt(style: style)
                                    } else if trayItems.isEmpty {
                                        Text(resolveText("plugin.menubar.empty.title"))
                                            .font(.system(size: 9.2, weight: .medium))
                                            .foregroundStyle(style.secondaryInk)
                                            .lineLimit(1)
                                    } else {
                                        let cols = Array(repeating: GridItem(.fixed(cellEdge), spacing: 6), count: 3)
                                        LazyVGrid(columns: cols, alignment: .leading, spacing: 6) {
                                            ForEach(trayItems) { item in
                                                makeMedallion(
                                                    for: item,
                                                    style: style,
                                                    shape: .squircle(cornerRadius: 6.5),
                                                    size: cellEdge,
                                                    isSunken: false,
                                                    isDraggable: false
                                                )
                                            }
                                        }
                                        .padding(8)
                                    }
                                }
                                .padding(.leading, 9)
                                .padding(.trailing, 13)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .frame(width: w, height: h)
                    }
                }
            }
    }

    // MARK: - 1×2 Vertical Star-Vault (`竖式星宿暗匣` · `136 × 284 pt`)

    private var tall1x2VerticalStarVaultCard: some View {
        let style = obsidianStyle

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                if model.status == .mistRedacted {
                    LianxingMistShutterView(
                        style: style,
                        cornerRadius: 20,
                        mistLabel: resolveText("plugin.menubar.label.mistShielded")
                    )
                } else {
                    GeometryReader { proxy in
                        let w = max(112, proxy.size.width)
                        let h = max(200, proxy.size.height)
                        let dialD = min(w - 34, h * 0.30)
                        let cellEdge = max(28, min(36, (w - 44) * 0.46))
                        let gridItems = Array(filteredItems.prefix(6))

                        ZStack {
                            // Top-right chamfered CNC chassis + protruding angled knurled brass scan crown!
                            LianxingObsidianChassis(
                                style: style,
                                cornerRadius: 20,
                                chamferTopRight: 24,
                                showsCornerScrews: true
                            )

                            VStack {
                                HStack {
                                    Spacer(minLength: 0)
                                    LianxingKnurledCrownWheel(
                                        width: 17,
                                        height: 9.0,
                                        pattern: .verticalRibs,
                                        showsStemCollar: true,
                                        style: style,
                                        tooltip: resolveText("plugin.menubar.action.scan")
                                    ) {
                                        fire(model.scanActionID)
                                    }
                                    .rotationEffect(.degrees(45))
                                    .offset(x: 1.4, y: -1.4)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.top, 5)
                            .padding(.trailing, 5)

                            VStack(spacing: 10) {
                                // Top Star-Gate Iris
                                Button {
                                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                    fire(model.status == .needsAccessibility ? model.requestAccessibilityActionID : model.toggleRevealActionID)
                                } label: {
                                    LianxingStarGateIris(
                                        isOpen: model.isTemporarilyRevealed,
                                        centerCount: nil,
                                        showsArmillaryChartWhenOpen: true,
                                        showsGraduatedBezel: true,
                                        style: style,
                                        diameter: dialD
                                    )
                                    .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: model.isTemporarilyRevealed)
                                }
                                .buttonStyle(.plain)
                                .jadeCursor(.pointer)
                                .jadeTooltip(resolveText(model.isTemporarilyRevealed ? "plugin.menubar.action.rehide" : "plugin.menubar.action.reveal"))
                                .padding(.top, 10)

                                // Center dual-column recessed obsidian star vault
                                ZStack {
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(Color(red: 0.032, green: 0.036, blue: 0.044))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                .strokeBorder(
                                                    LinearGradient(
                                                        colors: [Color.black.opacity(0.92), style.goldMid.opacity(0.26)],
                                                        startPoint: .top,
                                                        endPoint: .bottom
                                                    ),
                                                    lineWidth: 0.85
                                                )
                                        )

                                    if model.status == .needsAccessibility {
                                        accessibilityCompactPrompt(style: style)
                                    } else {
                                        let cols = [GridItem(.fixed(cellEdge), spacing: 8), GridItem(.fixed(cellEdge), spacing: 8)]
                                        LazyVGrid(columns: cols, spacing: 8) {
                                            ForEach(gridItems) { item in
                                                makeMedallion(
                                                    for: item,
                                                    style: style,
                                                    shape: .squircle(cornerRadius: 7.5),
                                                    size: cellEdge,
                                                    isSunken: item.isHidden,
                                                    isDraggable: false
                                                )
                                            }
                                        }
                                        .padding(.vertical, 8)
                                        .padding(.horizontal, 6)
                                    }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)

                                // Bottom 3-stop mechanical vernier filter (`ALL · RUN · HIDDEN`)
                                LianxingVernierTriSwitch(
                                    selected: statusFilter,
                                    labels: (
                                        resolveText("plugin.menubar.filter.all").uppercased(),
                                        resolveText("plugin.menubar.filter.running").uppercased(),
                                        resolveText("plugin.menubar.filter.collected").uppercased()
                                    ),
                                    style: style,
                                    labelsAbove: true,
                                    compact: true,
                                    showsGraduationScale: true,
                                    reduceMotion: reduceMotion
                                ) { statusFilter = $0 }
                                .padding(.horizontal, 6)
                                .padding(.bottom, 6)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                        }
                        .frame(width: w, height: h)
                    }
                }
            }
    }

    // MARK: - 2×2 Master Star-Vault Console (`浑天星匣总台` · `284 × 284 pt`)

    private var canvas2x2MasterStarVaultConsoleCard: some View {
        let style = obsidianStyle

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                if model.status == .mistRedacted {
                    LianxingMistShutterView(
                        style: style,
                        cornerRadius: 20,
                        mistLabel: resolveText("plugin.menubar.label.mistShielded")
                    )
                } else {
                    GeometryReader { proxy in
                        let w = max(220, proxy.size.width)
                        let h = max(210, proxy.size.height)
                        let dialD = min(64, max(48, h * 0.22))
                        let tileEdge = max(28, min(36, (w - 64) / 5.2))
                        let visRow = Array(visibleBarItems.prefix(5))
                        let veilRow = Array(veiledVaultItems.prefix(5))

                        ZStack {
                            LianxingObsidianChassis(
                                style: style,
                                cornerRadius: 20,
                                chamferTopRight: 26,
                                showsCornerScrews: true
                            )

                            // Top-right angled chamfered knurled brass scan crown
                            VStack {
                                HStack {
                                    Spacer(minLength: 0)
                                    LianxingKnurledCrownWheel(
                                        width: 19,
                                        height: 9.8,
                                        pattern: .verticalRibs,
                                        showsStemCollar: true,
                                        style: style,
                                        tooltip: resolveText("plugin.menubar.action.scan")
                                    ) {
                                        fire(model.scanActionID)
                                    }
                                    .rotationEffect(.degrees(45))
                                    .offset(x: 1.4, y: -1.4)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.top, 5)
                            .padding(.trailing, 5)

                            VStack(spacing: 8) {
                                // TOP BAR: Horizontal brass linkage arm + Star-Gate Iris + 3-stop `ALL / ACTIVE / VEILED` vernier
                                HStack(alignment: .center, spacing: 8) {
                                    // Machined solid brushed-gold dogbone linkage bridge merging tangentially into the Star-Gate Iris (`proto-bento 2×2`!)
                                    HStack(spacing: -8) {
                                        ZStack(alignment: .leading) {
                                            Capsule(style: .continuous)
                                                .fill(
                                                    LinearGradient(
                                                        stops: [
                                                            .init(color: style.goldCream, location: 0.00),
                                                            .init(color: style.goldLight, location: 0.34),
                                                            .init(color: style.goldMid, location: 0.72),
                                                            .init(color: style.goldDeep, location: 1.00)
                                                        ],
                                                        startPoint: .top,
                                                        endPoint: .bottom
                                                    )
                                                )
                                                .frame(width: 70, height: 11.5)
                                                .overlay(
                                                    Capsule(style: .continuous)
                                                        .strokeBorder(style.goldBronzeShadow.opacity(0.80), lineWidth: 0.7)
                                                )
                                                .shadow(color: Color.black.opacity(0.85), radius: 2.2, y: 1.4)

                                            // Deep milled obsidian caliper slot along the center of the brass linkage bridge
                                            Capsule(style: .continuous)
                                                .fill(Color(red: 0.020, green: 0.022, blue: 0.028))
                                                .frame(width: 44, height: 4.2)
                                                .overlay(Capsule(style: .continuous).strokeBorder(style.goldBronzeShadow.opacity(0.85), lineWidth: 0.6))
                                                .padding(.leading, 16)

                                            // Left domed pivot boss housing a recessed brass retaining screw
                                            Circle()
                                                .fill(
                                                    RadialGradient(
                                                        colors: [style.goldCream, style.goldMid, style.goldDeep],
                                                        center: UnitPoint(x: 0.32, y: 0.28),
                                                        startRadius: 0.5,
                                                        endRadius: 8
                                                    )
                                                )
                                                .frame(width: 14.5, height: 14.5)
                                                .overlay(Circle().strokeBorder(style.goldBronzeShadow.opacity(0.82), lineWidth: 0.7))
                                                .overlay {
                                                    LianxingCornerScrew(style: style, diameter: 8.6, slotAngle: -18)
                                                }
                                                .shadow(color: Color.black.opacity(0.82), radius: 2.0, y: 1.2)
                                        }

                                        Button {
                                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                            fire(model.status == .needsAccessibility ? model.requestAccessibilityActionID : model.toggleRevealActionID)
                                        } label: {
                                            LianxingStarGateIris(
                                                isOpen: model.isTemporarilyRevealed,
                                                centerCount: nil,
                                                showsArmillaryChartWhenOpen: true,
                                                showsGraduatedBezel: true,
                                                style: style,
                                                diameter: dialD
                                            )
                                            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: model.isTemporarilyRevealed)
                                        }
                                        .buttonStyle(.plain)
                                        .jadeCursor(.pointer)
                                        .jadeTooltip(resolveText(model.isTemporarilyRevealed ? "plugin.menubar.action.rehide" : "plugin.menubar.action.reveal"))
                                    }

                                    Spacer(minLength: 4)

                                    LianxingVernierTriSwitch(
                                        selected: statusFilter,
                                        labels: (
                                            resolveText("plugin.menubar.filter.all").uppercased(),
                                            resolveText("plugin.menubar.filter.running").uppercased(),
                                            resolveText("plugin.menubar.filter.collected").uppercased()
                                        ),
                                        style: style,
                                        labelsAbove: true,
                                        compact: true,
                                        showsGraduationScale: true,
                                        reduceMotion: reduceMotion
                                    ) { statusFilter = $0 }
                                    .frame(width: min(104, w * 0.36))
                                    .padding(.trailing, 14)
                                }
                                .padding(.top, 4)

                                // MAIN VAULT CHAMBER: Raised `VISIBLE BAR` | Draggable Knurled Gold Meridian Bar | Sunken `HIDDEN VAULT`
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Color(red: 0.036, green: 0.040, blue: 0.048))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(
                                                    LinearGradient(
                                                        colors: [Color.black.opacity(0.95), style.goldMid.opacity(0.30)],
                                                        startPoint: .top,
                                                        endPoint: .bottom
                                                    ),
                                                    lineWidth: 0.9
                                                )
                                        )

                                    if model.status == .needsAccessibility {
                                        accessibilityCompactPrompt(style: style)
                                    } else {
                                        VStack(spacing: 6) {
                                            // UPPER TRAY: VISIBLE BAR (bright gold-rimmed raised medallions; drop target -> pinnedVisible!)
                                            VStack(spacing: 5) {
                                                silkSectionRule(
                                                    title: resolveText("plugin.menubar.label.visibleBar"),
                                                    color: style.warmGoldInk.opacity(0.88),
                                                    ruleColor: style.goldMid.opacity(0.28)
                                                )
                                                HStack(spacing: 6) {
                                                    ForEach(visRow) { item in
                                                        makeMedallion(
                                                            for: item,
                                                            style: style,
                                                            shape: .squircle(cornerRadius: 7.5),
                                                            size: tileEdge,
                                                            isSunken: false,
                                                            isDraggable: true
                                                        )
                                                    }
                                                    if visRow.isEmpty {
                                                        Text("—")
                                                            .font(.system(size: 10))
                                                            .foregroundStyle(style.tertiaryInk)
                                                    }
                                                }
                                            }
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            .contentShape(Rectangle())
                                            .dropDestination(for: String.self) { bundleIDs, _ in
                                                handleTierDrop(bundleIDs, to: .pinnedVisible)
                                            }

                                            // FULL-WIDTH DRAGGABLE KNURLED CHAMPAGNE-GOLD MERIDIAN PARTITION BAR (edge-to-edge!)
                                            LianxingMeridianPartitionBar(
                                                style: style,
                                                barStyle: .knurledBarrel
                                            )
                                            .padding(.horizontal, -20)

                                            // LOWER TRAY: HIDDEN VAULT (sunken dark recessed medallions; drop target -> collected!)
                                            VStack(spacing: 5) {
                                                silkSectionRule(
                                                    title: resolveText("plugin.menubar.label.hiddenVault"),
                                                    color: style.secondaryInk.opacity(0.78),
                                                    ruleColor: style.goldMid.opacity(0.18)
                                                )
                                                HStack(spacing: 6) {
                                                    ForEach(veilRow) { item in
                                                        makeMedallion(
                                                            for: item,
                                                            style: style,
                                                            shape: .squircle(cornerRadius: 7.5),
                                                            size: tileEdge,
                                                            isSunken: true,
                                                            isDraggable: true
                                                        )
                                                    }
                                                    if veilRow.isEmpty {
                                                        Text("—")
                                                            .font(.system(size: 10))
                                                            .foregroundStyle(style.tertiaryInk)
                                                    }
                                                }
                                            }
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            .contentShape(Rectangle())
                                            .dropDestination(for: String.self) { bundleIDs, _ in
                                                handleTierDrop(bundleIDs, to: .collected)
                                            }
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                    }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                        }
                        .frame(width: w, height: h)
                    }
                }
            }
    }

    private func silkSectionRule(title: String, color: Color, ruleColor: Color) -> some View {
        HStack(spacing: 6) {
            Rectangle().fill(ruleColor).frame(height: 0.65)
            Text(title)
                .font(.system(size: 7.2, weight: .semibold, design: .rounded))
                .tracking(0.85)
                .foregroundStyle(color)
                .fixedSize(horizontal: true, vertical: false)
            Rectangle().fill(ruleColor).frame(height: 0.65)
        }
        .padding(.horizontal, 4)
    }

    private func accessibilityCompactPrompt(style: LianxingInstrumentStyle) -> some View {
        Button {
            fire(model.requestAccessibilityActionID)
        } label: {
            VStack(spacing: 4) {
                JadeIcon(name: .permissionKey, size: 15, style: .engraved, monochromeColor: style.goldCream)
                Text(resolveText("plugin.menubar.action.open"))
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(style.warmGoldInk)
                    .lineLimit(1)
            }
            .padding(8)
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
    }
}
