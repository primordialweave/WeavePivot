import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - App Tile

struct MenuBarDeckAppTile: View {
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
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered: Bool = false
    @State private var isToggleHovered: Bool = false
    @State private var isSubBadgeHovered: Bool = false

    var body: some View {
        let isObsidian = surfacePalette == .obsidianGold
        let resolvedAccent: JadeMaterial = accentMaterial == .obsidianGold ? .imperialEmerald : accentMaterial
        let cardRadius: CGFloat = isObsidian ? 11 : 13
        let cardShape = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)

        return HStack(spacing: isObsidian ? 6 : 7) {
            Button(action: onTrigger) {
                HStack(spacing: isObsidian ? 8 : 9) {
                    appIconView
                    HStack(spacing: 4) {
                        Text(item.appName)
                            .font(.system(size: isObsidian ? 12 : 12.5, weight: .medium))
                            .foregroundStyle(item.isRunning ? primaryInk : secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if item.isFavoritePinned {
                            JadeIcon(
                                name: .starFilled,
                                size: 9,
                                style: .engraved,
                                material: isObsidian ? .obsidianGold : .amberHoney
                            )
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
                        material: item.isHidden
                            ? (isObsidian ? .obsidianGold : resolvedAccent)
                            : (isObsidian ? .muttonFatWhite : .celadonJade),
                        monochromeColor: isObsidian
                            ? nil
                            : (item.isHidden ? champagneBright : (isToggleHovered ? champagneBright : secondaryInk))
                    )
                    Text(resolveText(tierActionTitleKey))
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(
                    item.isHidden
                        ? champagneBright
                        : (isToggleHovered ? champagneBright : secondaryInk)
                )
                .padding(.horizontal, isObsidian ? 7 : 7.5)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            item.isHidden
                                ? champagne.opacity(isToggleHovered ? 0.24 : 0.14)
                                : (isObsidian
                                    ? Color.white.opacity(isToggleHovered ? 0.14 : 0.065)
                                    : (colorScheme == .dark
                                        ? Color.white.opacity(isToggleHovered ? 0.13 : 0.07)
                                        : JadePalette.deep.opacity(isToggleHovered ? 0.12 : 0.055)))
                        )
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            item.isHidden
                                ? champagne.opacity(isObsidian ? 0.36 : 0.30)
                                : (isToggleHovered
                                    ? champagne.opacity(0.30)
                                    : (isObsidian ? Color.white.opacity(0.09) : JadePalette.deep.opacity(0.11))),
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
        .padding(.horizontal, isObsidian ? 8 : 10)
        .frame(height: isObsidian ? 40 : 44)
        .background {
            if isObsidian {
                cardShape.fill(tileFillColor)
            } else if isSelected || item.isHidden {
                JadeStoneSurface(
                    shape: cardShape,
                    spec: resolvedAccent.resolvedSoftSelectionSpec(for: colorScheme),
                    hovered: isHovered,
                    elevation: isSelected ? 0.78 : 0.66
                )
            } else {
                JadeStoneSurface(
                    shape: cardShape,
                    material: .muttonFatWhite,
                    hovered: isHovered,
                    elevation: 0.62
                )
            }
        }
        .overlay {
            if isObsidian {
                cardShape.strokeBorder(tileBorderColor, lineWidth: isSelected ? 1.2 : 0.7)
            } else if isSelected {
                cardShape.strokeBorder(champagneBright.opacity(0.85), lineWidth: 1.35)
                    .allowsHitTesting(false)
            }
        }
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
                let cursorPoint = NSEvent.mouseLocation
                let hostWindow: NSWindow? = NSApplication.shared.currentEvent?.window
                    ?? {
                        let winNum = NSWindow.windowNumber(at: cursorPoint, belowWindowWithWindowNumber: 0)
                        return winNum > 0 ? NSApplication.shared.window(withWindowNumber: winNum) : nil
                    }()
                    ?? NSApplication.shared.keyWindow
                    ?? NSApplication.shared.mainWindow
                JadeMenuPresenter.shared.presentContextMenu(
                    at: cursorPoint,
                    in: hostWindow,
                    entries: entries,
                    accentMaterial: surfacePalette == .obsidianGold ? .obsidianGold : accentMaterial,
                    surfacePalette: surfacePalette
                )
            } label: {
                HStack(spacing: 2) {
                    Text("×\(item.itemCount)")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    JadeIcon(
                        name: .chevronDown,
                        size: 7,
                        style: .engraved,
                        monochromeColor: isSubBadgeHovered ? champagneBright : secondaryInk
                    )
                }
                .foregroundStyle(isSubBadgeHovered ? champagneBright : secondaryInk)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            isSubBadgeHovered
                                ? champagne.opacity(0.18)
                                : (surfacePalette == .obsidianGold ? Color.white.opacity(0.08) : JadePalette.deep.opacity(0.07))
                        )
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
                .background(
                    Capsule().fill(surfacePalette == .obsidianGold ? Color.white.opacity(0.08) : JadePalette.deep.opacity(0.07))
                )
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
        let isObsidian = surfacePalette == .obsidianGold
        if isSelected {
            return champagne.opacity(isObsidian ? 0.16 : 0.14)
        }
        if item.isHidden {
            return isHovered
                ? champagne.opacity(0.13)
                : (isObsidian ? Color.white.opacity(0.04) : JadePalette.deep.opacity(0.05))
        }
        if isObsidian {
            return isHovered ? Color.white.opacity(0.09) : Color.white.opacity(0.042)
        }
        return isHovered ? JadePalette.deep.opacity(0.085) : JadePalette.deep.opacity(0.04)
    }

    private var tileBorderColor: Color {
        let isObsidian = surfacePalette == .obsidianGold
        if isSelected {
            return champagneBright.opacity(0.75)
        }
        if item.isHidden {
            return isHovered ? champagne.opacity(0.40) : champagne.opacity(0.22)
        }
        return isHovered
            ? champagne.opacity(0.28)
            : (isObsidian ? Color.white.opacity(0.08) : JadePalette.deep.opacity(0.12))
    }

    @ViewBuilder
    private var appIconView: some View {
        let isObsidian = surfacePalette == .obsidianGold
        let iconEdge: CGFloat = isObsidian ? 24 : 26
        let iconRadius: CGFloat = isObsidian ? 6 : 6.5
        let shadowOpacity: Double = isObsidian ? 0.32 : (colorScheme == .dark ? 0.28 : 0.14)
        if let nsImage = MenuBarDeckIconCache.shared.appIcon(
            bundleID: item.bundleID,
            bundlePath: item.appBundlePath
        ) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: iconEdge, height: iconEdge)
                .clipShape(RoundedRectangle(cornerRadius: iconRadius, style: .continuous))
                .shadow(color: Color.black.opacity(shadowOpacity), radius: 2.5, x: 0, y: 1)
                .opacity(item.isRunning ? 1.0 : 0.55)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: iconRadius, style: .continuous)
                    .fill(isObsidian ? Color.white.opacity(0.08) : JadePalette.deep.opacity(0.08))
                JadeIcon(
                    name: .menuBarStars,
                    size: 13.5,
                    style: .duoJade,
                    material: isObsidian ? .obsidianGold : accentMaterial
                )
            }
            .frame(width: iconEdge, height: iconEdge)
            .opacity(item.isRunning ? 1.0 : 0.55)
        }
    }
}

// MARK: - Header Controls

struct MenuBarDeckHeaderPill: View {
    let title: String
    let icon: JadeIconName
    let highlighted: Bool
    let champagne: Color
    let champagneBright: Color
    let obsidianGlyph: Color
    let action: () -> Void

    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @State private var isHovered: Bool = false

    var body: some View {
        let isObsidian = surfacePalette == .obsidianGold
        let resolvedAccent: JadeMaterial = accentMaterial == .obsidianGold ? .imperialEmerald : accentMaterial
        Button(action: action) {
            HStack(spacing: 4.5) {
                JadeIcon(
                    name: icon,
                    size: 11.5,
                    style: .engraved,
                    material: highlighted
                        ? (isObsidian ? .obsidianGold : resolvedAccent)
                        : (isObsidian ? .muttonFatWhite : resolvedAccent),
                    monochromeColor: isObsidian ? nil : (highlighted ? obsidianGlyph : champagneBright)
                )
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(highlighted ? obsidianGlyph : champagneBright)
            .padding(.horizontal, isObsidian ? 9 : 10.5)
            .frame(height: isObsidian ? 26 : 28)
            .background {
                if isObsidian {
                    Capsule(style: .continuous)
                        .fill(
                            highlighted
                                ? champagneBright
                                : champagne.opacity(isHovered ? 0.22 : 0.13)
                        )
                } else if highlighted {
                    JadeGemSurface(shape: Capsule(style: .continuous), material: resolvedAccent, hovered: isHovered)
                } else {
                    JadeStoneSurface(
                        shape: Capsule(style: .continuous),
                        material: .muttonFatWhite,
                        hovered: isHovered,
                        elevation: 0.56
                    )
                }
            }
            .overlay {
                if isObsidian {
                    Capsule(style: .continuous)
                        .strokeBorder(
                            highlighted ? champagneBright : champagne.opacity(0.32),
                            lineWidth: 0.7
                        )
                }
            }
        }
        .buttonStyle(JadePressableStyle())
        .onHover { isHovered = $0 }
    }
}

struct MenuBarDeckIconControl: View {
    let icon: JadeIconName
    let tooltip: String
    let champagne: Color
    let action: () -> Void

    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @State private var isHovered: Bool = false

    var body: some View {
        let isObsidian = surfacePalette == .obsidianGold
        let edge: CGFloat = isObsidian ? 26 : 28
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: isObsidian ? 12 : 12.5,
                style: .engraved,
                material: .muttonFatWhite,
                monochromeColor: isObsidian ? nil : (isHovered ? champagne : JadePalette.secondaryInk)
            )
            .opacity(isObsidian ? (isHovered ? 0.96 : 0.78) : 1.0)
            .frame(width: edge, height: edge)
            .background {
                if isObsidian {
                    Circle()
                        .fill(Color.white.opacity(isHovered ? 0.12 : 0.06))
                } else {
                    JadeStoneSurface(
                        shape: Circle(),
                        material: .muttonFatWhite,
                        hovered: isHovered,
                        elevation: 0.56
                    )
                }
            }
            .overlay {
                if isObsidian {
                    Circle()
                        .strokeBorder(
                            isHovered ? champagne.opacity(0.30) : Color.white.opacity(0.09),
                            lineWidth: 0.7
                        )
                }
            }
        }
        .buttonStyle(JadePressableStyle())
        .onHover { isHovered = $0 }
        .jadeTooltip(tooltip)
    }
}

// MARK: - Compact Obsidian Gold Star-Grid Cell (`MB-P3-01`)

struct MenuBarDeckStarCell: View {
    let item: JadeMenuBarDeckAppItem
    let isSelected: Bool
    let resolveText: (String) -> String
    let champagne: Color
    let champagneBright: Color
    let overflowGlow: Color
    let onTrigger: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.colorScheme) private var colorScheme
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
        let isObsidian = surfacePalette == .obsidianGold
        if reduceTransparency {
            if isObsidian {
                return (isSelected || isHovered) ? JadeObsidianPalette.controlBody : JadeObsidianPalette.tile
            }
            return (isSelected || isHovered) ? JadePalette.selectionTop : JadePalette.pearl
        }
        if isSelected {
            return champagne.opacity(0.20)
        }
        if isHovered {
            return champagne.opacity(0.14)
        }
        if item.isHidden {
            return champagne.opacity(0.075)
        }
        return isObsidian ? Color.white.opacity(0.045) : JadePalette.deep.opacity(0.045)
    }

    private var ringColor: Color {
        let isObsidian = surfacePalette == .obsidianGold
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
            return isObsidian ? Color.white.opacity(0.11) : JadePalette.deep.opacity(0.14)
        }
    }

    private var ringLineWidth: CGFloat {
        if isSelected { return 1.4 }
        if item.tier != .pinnedVisible { return 1.1 }
        return 0.7
    }

    var body: some View {
        let isObsidian = surfacePalette == .obsidianGold
        let resolvedAccent: JadeMaterial = accentMaterial == .obsidianGold ? .imperialEmerald : accentMaterial
        let cellShape = RoundedRectangle(cornerRadius: isObsidian ? 11 : 12, style: .continuous)

        return Button(action: onTrigger) {
            ZStack {
                if isObsidian {
                    cellShape.fill(cellFillColor)
                    cellShape.strokeBorder(ringColor, lineWidth: ringLineWidth)
                } else {
                    if isSelected || item.tier == .collected {
                        JadeStoneSurface(
                            shape: cellShape,
                            spec: resolvedAccent.resolvedSoftSelectionSpec(for: colorScheme),
                            hovered: isHovered,
                            elevation: isSelected ? 0.76 : 0.64
                        )
                    } else if item.tier == .alwaysHidden {
                        JadeStoneSurface(
                            shape: cellShape,
                            spec: JadeMaterial.amberHoney.resolvedSoftSelectionSpec(for: colorScheme),
                            hovered: isHovered,
                            elevation: 0.64
                        )
                    } else {
                        JadeStoneSurface(
                            shape: cellShape,
                            material: .muttonFatWhite,
                            hovered: isHovered,
                            elevation: 0.60
                        )
                    }
                    if isSelected {
                        cellShape.strokeBorder(champagneBright.opacity(0.88), lineWidth: 1.4)
                    }
                }

                iconGraphic
            }
            .overlay(alignment: .topLeading) {
                if item.isFavoritePinned {
                    JadeIcon(
                        name: .starFilled,
                        size: 7.5,
                        style: .engraved,
                        material: isObsidian ? .obsidianGold : .amberHoney
                    )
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
        let isObsidian = surfacePalette == .obsidianGold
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
                .shadow(
                    color: Color.black.opacity(isObsidian ? 0.0 : (colorScheme == .dark ? 0.28 : 0.14)),
                    radius: isObsidian ? 0 : 2,
                    x: 0,
                    y: isObsidian ? 0 : 1
                )
                .opacity(item.isRunning ? 1.0 : 0.55)
        } else {
            JadeIcon(
                name: .menuBarStars,
                size: 15,
                style: .duoJade,
                material: isObsidian ? .obsidianGold : accentMaterial
            )
                .opacity(item.isRunning ? 1.0 : 0.55)
        }
    }
}

// MARK: - Status Filter Capsule (`MB-P3-03`)

struct MenuBarDeckFilterPill: View {
    let title: String
    let count: Int
    let isSelected: Bool
    let champagne: Color
    let champagneBright: Color
    let secondaryInk: Color
    let obsidianGlyph: Color
    let action: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @State private var isHovered: Bool = false

    var body: some View {
        let isObsidian = surfacePalette == .obsidianGold
        let resolvedAccent: JadeMaterial = accentMaterial == .obsidianGold ? .imperialEmerald : accentMaterial
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: isObsidian ? 10.5 : 11, weight: isSelected ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: isObsidian ? 9.5 : 10, weight: .semibold).monospacedDigit())
                    .opacity(isSelected ? 0.88 : 0.72)
            }
            .foregroundStyle(isSelected ? obsidianGlyph : (isHovered ? champagneBright : secondaryInk))
            .padding(.horizontal, isObsidian ? 7.5 : 10)
            .frame(height: isObsidian ? 20 : 25)
            .background {
                if isObsidian {
                    JadeObsidianSculptedSurface(
                        shape: Capsule(style: .continuous),
                        tone: isSelected ? .prominent : .regular,
                        hovered: isHovered,
                        elevation: isSelected ? 0.82 : 0.50
                    )
                } else if isSelected {
                    JadeGemSurface(shape: Capsule(style: .continuous), material: resolvedAccent, hovered: isHovered)
                } else {
                    JadeStoneSurface(
                        shape: Capsule(style: .continuous),
                        material: .muttonFatWhite,
                        hovered: isHovered,
                        elevation: 0.50
                    )
                }
            }
        }
        .buttonStyle(JadePressableStyle())
        .onHover { isHovered = $0 }
    }
}

