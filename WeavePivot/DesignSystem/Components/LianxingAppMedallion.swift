import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Horological App Star Medallion (`凹槽星宿铭扣` — Squircle & Circular)

enum LianxingMedallionShape: Equatable {
    case squircle(cornerRadius: CGFloat)
    case circular
}

/// Tactile beveled star medallion hosting a discovered macOS menu-bar app:
/// - **Decision A1**: Renders the real macOS `.app` bundle icon via `MenuBarDeckIconCache` framed inside
///   a chamfered champagne-gold obsidian or Song Celadon socket (raised & crisp when in `VISIBLE BAR`,
///   sunken & subtly desaturated when veiled inside `VEILED VAULT`); preview/missing icons fall back
///   to crisp monochrome-gold `JadeIcon` glyphs.
/// - **Decision A4**: Click invokes live `AXPress` (or opens `×N` sub-items via `JadeMenu`), dragging across
///   the Meridian Partition Bar transfers `VISIBLE BAR ↔ VEILED VAULT`, and right-click preserves all 3-tier
///   controls (`常驻顶栏 / 敛入星匣 / 始终隐藏 / 置顶星标 / 上移下移`).
struct LianxingAppMedallion: View {
    let item: JadeMenuBarDeckAppItem
    let style: LianxingInstrumentStyle
    let shapeStyle: LianxingMedallionShape
    let size: CGFloat
    let isSunkenVeiled: Bool
    let isSelected: Bool
    let isDraggable: Bool
    let resolveText: (String) -> String
    let onTrigger: () -> Void
    let onTriggerSubItem: (String) -> Void
    let onToggleHide: () -> Void
    let onSetTier: (JadeMenuBarAppTier) -> Void
    let onTogglePin: () -> Void
    let onMoveUp: (() -> Void)?
    let onMoveDown: (() -> Void)?

    @State private var isHovered = false
    @State private var isPressed = false

    private var iconImage: NSImage? {
        MenuBarDeckIconCache.shared.appIcon(bundleID: item.bundleID, bundlePath: item.appBundlePath)
    }

    var body: some View {
        let base = Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            if NSEvent.modifierFlags.contains(.option) {
                onToggleHide()
            } else if item.itemCount > 1 && !item.subItems.isEmpty {
                onTrigger()
            } else {
                onTrigger()
            }
        } label: {
            ZStack {
                socketBackground
                medallionGlyph
                cornerBadges
            }
            .frame(width: size, height: size)
            .scaleEffect(isPressed ? 0.94 : (isHovered ? 1.04 : 1.0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(item.primaryItemID == nil && !item.isHidden)
        .jadeCursor(.pointer)
        .jadeTooltip(tooltipText)
        .accessibilityLabel(item.appName)
        .accessibilityHint(resolveText(item.isHidden ? "plugin.menubar.action.unhide" : "plugin.menubar.action.collect"))
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
        .jadeContextMenu { contextEntries }

        if isDraggable {
            base.draggable(item.bundleID)
        } else {
            base
        }
    }

    @ViewBuilder
    private var socketBackground: some View {
        switch shapeStyle {
        case .squircle(let cr):
            let s = RoundedRectangle(cornerRadius: cr, style: .continuous)
            if style.isCeladon {
                s
                    .fill(
                        LinearGradient(
                            colors: isSunkenVeiled
                                ? [style.wellTop.opacity(0.96), style.wellBottom.opacity(0.92)]
                                : [style.raisedCardTop, style.raisedCardBottom],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    // Subtle top-cast inner lip depth for sunken veiled pockets vs bright porcelain rim for visible keys
                    .overlay {
                        if isSunkenVeiled {
                            s.fill(
                                LinearGradient(
                                    colors: [style.dropShadow.opacity(style.isDark ? 0.45 : 0.22), style.wellBottom.opacity(0.0)],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                        } else {
                            RoundedRectangle(cornerRadius: max(2, cr - 1.5), style: .continuous)
                                .strokeBorder(style.goldMid.opacity(style.isDark ? 0.22 : 0.28), lineWidth: 0.55)
                                .padding(1.6)
                        }
                    }
                    .overlay(
                        s.strokeBorder(
                            LinearGradient(
                                colors: isSelected || isHovered
                                    ? [style.goldCream, style.goldMid]
                                    : (isSunkenVeiled
                                        ? [style.bezelInner, Color.white.opacity(style.isDark ? 0.14 : 0.88)]
                                        : [Color.white.opacity(style.isDark ? 0.24 : 0.96), style.bezelInner]),
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: isSelected || isHovered ? 1.2 : 0.90
                        )
                    )
                    .shadow(
                        color: style.dropShadow.opacity(isSunkenVeiled ? 0.12 : 0.48),
                        radius: isSunkenVeiled ? 0.6 : 2.8,
                        y: isSunkenVeiled ? 0.3 : 1.8
                    )
            } else {
                // Machined beveled obsidian squircle key (`proto-bento`: gleaming gold frame when visible, deeply recessed gunmetal when veiled!)
                ZStack {
                    s
                        .fill(
                            LinearGradient(
                                colors: isSunkenVeiled
                                    ? [Color(red: 0.028, green: 0.032, blue: 0.040), Color(red: 0.056, green: 0.060, blue: 0.072)]
                                    : [Color(red: 0.175, green: 0.180, blue: 0.198), Color(red: 0.078, green: 0.082, blue: 0.095)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    // Crisp inner CNC step chamfer inside raised visible obsidian keys
                    if !isSunkenVeiled {
                        RoundedRectangle(cornerRadius: max(2, cr - 1.8), style: .continuous)
                            .strokeBorder(Color.black.opacity(0.82), lineWidth: 1.0)
                            .padding(1.5)
                    }
                }
                .overlay(
                    s.strokeBorder(
                        LinearGradient(
                            colors: isSelected || isHovered
                                ? [style.goldCream, style.goldLight]
                                : (isSunkenVeiled
                                    ? [Color.black.opacity(0.92), style.goldMid.opacity(0.24)]
                                    : [style.goldCream.opacity(0.86), style.goldMid.opacity(0.74), style.goldDeep.opacity(0.82)]),
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isSelected || isHovered ? 1.25 : (isSunkenVeiled ? 0.78 : 1.15)
                    )
                )
                .shadow(
                    color: Color.black.opacity(isSunkenVeiled ? 0.50 : 0.88),
                    radius: isSunkenVeiled ? 0.8 : 2.6,
                    y: isSunkenVeiled ? 0.4 : 1.7
                )
            }

        case .circular:
            if style.isCeladon {
                // Concave Longquan Song Celadon porcelain dish medallion (`proto-cc STAR-TRAY`)
                Circle()
                    .fill(
                        LinearGradient(
                            colors: isSunkenVeiled
                                ? [style.wellTop, style.wellBottom]
                                : [style.wellBottom.opacity(0.95), style.raisedCardTop],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: isHovered || isSelected
                                        ? [style.goldCream, style.goldMid]
                                        : [style.bezelInner, Color.white.opacity(style.isDark ? 0.22 : 0.96)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: isHovered || isSelected ? 1.2 : 0.95
                            )
                    )
                    .shadow(color: style.dropShadow.opacity(0.42), radius: 2.2, y: 1.3)
            } else {
                // Compartment State 02 3-step CNC circular watchmaker medallion (dark outer trench -> thick turned gold collet -> concave obsidian dish!)
                ZStack {
                    // Recessed milled dark seat
                    Circle()
                        .fill(Color.black.opacity(0.92))
                        .padding(-1.2)
                    // Concave obsidian medallion dish
                    Circle()
                        .fill(
                            RadialGradient(
                                stops: isSunkenVeiled
                                    ? [
                                        .init(color: Color(red: 0.048, green: 0.052, blue: 0.064), location: 0.00),
                                        .init(color: Color(red: 0.022, green: 0.025, blue: 0.032), location: 1.00)
                                    ]
                                    : [
                                        .init(color: Color(red: 0.160, green: 0.166, blue: 0.184), location: 0.00),
                                        .init(color: Color(red: 0.062, green: 0.066, blue: 0.078), location: 0.82),
                                        .init(color: Color(red: 0.028, green: 0.030, blue: 0.038), location: 1.00)
                                    ],
                                center: UnitPoint(x: 0.34, y: 0.28),
                                startRadius: 1,
                                endRadius: size * 0.56
                            )
                        )
                    // Inner dark hairline bevel inside the gold collet
                    Circle()
                        .strokeBorder(Color.black.opacity(0.88), lineWidth: 1.1)
                        .padding(1.6)
                    // Sculpted conic champagne-gold watchmaker bezel collet
                    Circle()
                        .strokeBorder(
                            AngularGradient(
                                colors: isHovered || isSelected
                                    ? [style.goldCream, style.goldLight, style.goldCream]
                                    : (isSunkenVeiled
                                        ? [style.goldMid.opacity(0.74), style.goldDeep.opacity(0.54), style.goldLight.opacity(0.68), style.goldDeep.opacity(0.50), style.goldMid.opacity(0.74)]
                                        : [style.goldCream, style.goldDeep, style.goldLight, style.goldBronzeShadow, style.goldCream]),
                                center: .center,
                                angle: .degrees(-42)
                            ),
                            lineWidth: isHovered || isSelected ? 1.85 : (isSunkenVeiled ? 1.35 : 1.70)
                        )
                }
                .shadow(color: Color.black.opacity(0.88), radius: 2.6, y: 1.6)
            }
        }
    }

    @ViewBuilder
    private var medallionGlyph: some View {
        let glyphEdge = max(13, size * 0.54)
        if let iconImage {
            Image(nsImage: iconImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: glyphEdge, height: glyphEdge)
                .clipShape(RoundedRectangle(cornerRadius: glyphEdge * 0.22, style: .continuous))
                .saturation(isSunkenVeiled && !isHovered ? 0.65 : 1.0)
                .opacity(!item.isRunning ? 0.45 : (isSunkenVeiled && !isHovered ? 0.78 : 1.0))
        } else {
            // Crisp horological monochrome-gold JadeIcon fallback for preview fixtures & unbundled daemons
            JadeIcon(
                name: fallbackJadeIcon(for: item),
                size: max(12, size * 0.48),
                style: .engraved,
                monochromeColor: style.isCeladon
                    ? (isSunkenVeiled ? style.secondaryInk : style.primaryInk)
                    : (isSunkenVeiled ? style.secondaryInk.opacity(0.82) : style.goldCream)
            )
            .opacity(item.isRunning ? 1.0 : 0.48)
        }
    }

    @ViewBuilder
    private var cornerBadges: some View {
        if item.isFavoritePinned {
            VStack {
                HStack {
                    Spacer(minLength: 0)
                    Circle()
                        .fill(style.goldCream)
                        .frame(width: 4.5, height: 4.5)
                        .shadow(color: style.amberMid.opacity(0.75), radius: 2)
                }
                Spacer(minLength: 0)
            }
            .padding(3.5)
        }

        if item.itemCount > 1 {
            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    Text("×\(item.itemCount)")
                        .font(.system(size: 6.8, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color(red: 0.14, green: 0.10, blue: 0.04))
                        .padding(.horizontal, 3)
                        .padding(.vertical, 0.5)
                        .background(Capsule(style: .continuous).fill(style.goldCream))
                }
            }
            .padding(2)
        }
    }

    private var tooltipText: String {
        let tierKey: String = switch item.tier {
        case .pinnedVisible: "plugin.menubar.tier.pinnedVisible"
        case .collected: "plugin.menubar.tier.collected"
        case .alwaysHidden: "plugin.menubar.tier.alwaysHidden"
        }
        return "\(item.appName) · \(resolveText(tierKey))"
    }

    private var contextEntries: [JadeMenuEntry] {
        var entries: [JadeMenuEntry] = []
        if item.primaryItemID != nil {
            entries.append(.item(resolveText("plugin.menubar.action.open"), id: "open.\(item.bundleID)", icon: .arrowRight) {
                onTrigger()
            })
        }
        if item.itemCount > 1 && !item.subItems.isEmpty {
            let subEntries = item.subItems.map { sub in
                JadeMenuEntry.item(sub.title, id: "sub.\(sub.id)", icon: .menuBarStars) {
                    onTriggerSubItem(sub.id)
                }
            }
            entries.append(.submenu(resolveText("plugin.menubar.action.subItems"), id: "subs.\(item.bundleID)", icon: .menuBarStars, items: subEntries))
        }
        entries.append(.divider(id: "div.tier.\(item.bundleID)"))
        entries.append(.item(
            resolveText("plugin.menubar.tier.pinnedVisible"),
            id: "tier.visible.\(item.bundleID)",
            icon: .eye,
            selected: item.tier == .pinnedVisible
        ) { onSetTier(.pinnedVisible) })
        entries.append(.item(
            resolveText("plugin.menubar.tier.collected"),
            id: "tier.collected.\(item.bundleID)",
            icon: .menuBarStars,
            selected: item.tier == .collected
        ) { onSetTier(.collected) })
        entries.append(.item(
            resolveText("plugin.menubar.tier.alwaysHidden"),
            id: "tier.hidden.\(item.bundleID)",
            icon: .mistVeil,
            selected: item.tier == .alwaysHidden
        ) { onSetTier(.alwaysHidden) })
        entries.append(.divider(id: "div.pin.\(item.bundleID)"))
        entries.append(.item(
            resolveText(item.isFavoritePinned ? "plugin.menubar.action.unpin" : "plugin.menubar.action.pin"),
            id: "pin.\(item.bundleID)",
            icon: item.isFavoritePinned ? .starFilled : .star
        ) { onTogglePin() })
        if let onMoveUp {
            entries.append(.item(resolveText("plugin.menubar.action.moveUp"), id: "up.\(item.bundleID)", icon: .arrowUp) { onMoveUp() })
        }
        if let onMoveDown {
            entries.append(.item(resolveText("plugin.menubar.action.moveDown"), id: "down.\(item.bundleID)", icon: .arrowDown) { onMoveDown() })
        }
        return entries
    }

    private func fallbackJadeIcon(for item: JadeMenuBarDeckAppItem) -> JadeIconName {
        let lower = (item.appName + " " + item.bundleID).lowercased()
        if lower.contains("wifi") || lower.contains("network") || lower.contains("clash") || lower.contains("surge") {
            return .cloudSync
        }
        if lower.contains("vpn") || lower.contains("shield") || lower.contains("tailscale") || lower.contains("lock") || lower.contains("1password") {
            return .shield
        }
        if lower.contains("audio") || lower.contains("sound") || lower.contains("volume") || lower.contains("music") {
            return .volume
        }
        if lower.contains("battery") || lower.contains("power") || lower.contains("aldente") {
            return .bolt
        }
        if lower.contains("calendar") || lower.contains("fantastical") || lower.contains("dato") {
            return .calendar
        }
        if lower.contains("term") || lower.contains("code") || lower.contains("git") || lower.contains("docker") {
            return .code
        }
        if lower.contains("clip") || lower.contains("paste") || lower.contains("note") {
            return .clipboard
        }
        if lower.contains("setting") || lower.contains("pref") || lower.contains("raycast") {
            return .settings
        }
        if lower.contains("sync") || lower.contains("drive") || lower.contains("dropbox") || lower.contains("icloud") {
            return .refresh
        }
        if lower.contains("focus") || lower.contains("moon") || lower.contains("night") {
            return .star
        }
        let palette: [JadeIconName] = [.menuBarStars, .permissionKey, .externalDrive, .sliders, .headphones, .bell, .shield, .settings]
        let idx = abs(item.bundleID.hashValue) % palette.count
        return palette[idx]
    }
}
