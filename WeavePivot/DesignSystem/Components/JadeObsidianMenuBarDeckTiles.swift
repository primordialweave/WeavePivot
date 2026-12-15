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
    @State private var isHovered: Bool = false
    @State private var isToggleHovered: Bool = false
    @State private var isSubBadgeHovered: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onTrigger) {
                HStack(spacing: 8) {
                    appIconView
                    HStack(spacing: 4) {
                        Text(item.appName)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(item.isRunning ? primaryInk : secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if item.isFavoritePinned {
                            JadeIcon(name: .starFilled, size: 9, style: .engraved, material: .obsidianGold)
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
                        material: item.isHidden ? .obsidianGold : .muttonFatWhite
                    )
                    Text(resolveText(tierActionTitleKey))
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(
                    item.isHidden
                        ? champagneBright
                        : (isToggleHovered ? champagneBright : secondaryInk)
                )
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            item.isHidden
                                ? champagne.opacity(isToggleHovered ? 0.24 : 0.15)
                                : Color.white.opacity(isToggleHovered ? 0.14 : 0.065)
                        )
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            item.isHidden
                                ? champagne.opacity(0.36)
                                : (isToggleHovered ? champagne.opacity(0.28) : Color.white.opacity(0.09)),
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
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(tileFillColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(tileBorderColor, lineWidth: isSelected ? 1.2 : 0.7)
        )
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
                    accentMaterial: .obsidianGold,
                    surfacePalette: .obsidianGold
                )
            } label: {
                HStack(spacing: 2) {
                    Text("×\(item.itemCount)")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    JadeIcon(name: .chevronDown, size: 7, style: .engraved, material: .muttonFatWhite)
                }
                .foregroundStyle(isSubBadgeHovered ? champagneBright : secondaryInk)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSubBadgeHovered ? champagne.opacity(0.18) : Color.white.opacity(0.08))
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
                .background(Capsule().fill(Color.white.opacity(0.08)))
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
        if isSelected {
            return champagne.opacity(0.16)
        }
        if item.isHidden {
            return isHovered ? champagne.opacity(0.13) : Color.white.opacity(0.04)
        }
        return isHovered ? Color.white.opacity(0.09) : Color.white.opacity(0.042)
    }

    private var tileBorderColor: Color {
        if isSelected {
            return champagneBright.opacity(0.75)
        }
        if item.isHidden {
            return isHovered ? champagne.opacity(0.40) : champagne.opacity(0.18)
        }
        return isHovered ? champagne.opacity(0.28) : Color.white.opacity(0.08)
    }

    @ViewBuilder
    private var appIconView: some View {
        if let nsImage = MenuBarDeckIconCache.shared.appIcon(
            bundleID: item.bundleID,
            bundlePath: item.appBundlePath
        ) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: Color.black.opacity(0.32), radius: 2, x: 0, y: 1)
                .opacity(item.isRunning ? 1.0 : 0.55)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                JadeIcon(name: .menuBarStars, size: 13, style: .duoJade, material: .obsidianGold)
            }
            .frame(width: 24, height: 24)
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

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                JadeIcon(
                    name: icon,
                    size: 11,
                    style: .engraved,
                    material: highlighted ? .obsidianGold : .muttonFatWhite
                )
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(highlighted ? obsidianGlyph : champagneBright)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        highlighted
                            ? champagneBright
                            : champagne.opacity(isHovered ? 0.22 : 0.13)
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        highlighted ? champagneBright : champagne.opacity(0.32),
                        lineWidth: 0.7
                    )
            )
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

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            JadeIcon(name: icon, size: 12, style: .engraved, material: .muttonFatWhite)
                .opacity(isHovered ? 0.96 : 0.74)
                .frame(width: 26, height: 26)
                .background(
                    Circle()
                        .fill(Color.white.opacity(isHovered ? 0.12 : 0.06))
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isHovered ? champagne.opacity(0.30) : Color.white.opacity(0.09),
                            lineWidth: 0.7
                        )
                )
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
        if reduceTransparency {
            if isSelected || isHovered {
                return Color(red: 0.165, green: 0.145, blue: 0.112)
            }
            return Color(red: 0.105, green: 0.098, blue: 0.090)
        }
        if isSelected {
            return champagne.opacity(0.20)
        }
        if isHovered {
            return champagne.opacity(0.14)
        }
        if item.isHidden {
            return champagne.opacity(0.065)
        }
        return Color.white.opacity(0.045)
    }

    private var ringColor: Color {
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
            return Color.white.opacity(0.11)
        }
    }

    private var ringLineWidth: CGFloat {
        if isSelected { return 1.4 }
        if item.tier != .pinnedVisible { return 1.1 }
        return 0.7
    }

    var body: some View {
        Button(action: onTrigger) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(cellFillColor)
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(ringColor, lineWidth: ringLineWidth)

                iconGraphic
            }
            .overlay(alignment: .topLeading) {
                if item.isFavoritePinned {
                    JadeIcon(name: .starFilled, size: 7.5, style: .engraved, material: .obsidianGold)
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
                .opacity(item.isRunning ? 1.0 : 0.55)
        } else {
            JadeIcon(name: .menuBarStars, size: 15, style: .duoJade, material: .obsidianGold)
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
    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Text(title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .opacity(isSelected ? 0.85 : 0.72)
            }
            .foregroundStyle(isSelected ? obsidianGlyph : (isHovered ? champagneBright : secondaryInk))
            .padding(.horizontal, 7.5)
            .frame(height: 20)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        isSelected
                            ? champagneBright
                            : Color.white.opacity(reduceTransparency ? (isHovered ? 0.16 : 0.10) : (isHovered ? 0.11 : 0.055))
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? champagneBright
                            : (isHovered ? champagne.opacity(0.28) : Color.white.opacity(0.09)),
                        lineWidth: 0.65
                    )
            )
        }
        .buttonStyle(JadePressableStyle())
        .onHover { isHovered = $0 }
    }
}

