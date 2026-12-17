import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Visual picker cards and the read-only live preview column for Appearance settings (`ADR-022`).

// MARK: - Visual Picker Cards

struct ThemeStyleCard: View {
    let mode: AppearanceThemeMode
    let title: String
    let selected: Bool
    let accent: JadeMaterial
    let backdrop: WindowBackdropStyle
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    thumbnailPreview
                        .frame(height: 68)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    selected ? accent.spec.body.opacity(0.65) : JadePalette.deep.opacity(0.14),
                                    lineWidth: selected ? 1.2 : 0.7
                                )
                        }

                    JadeCheckBadge(selected: selected, size: 18)
                        .padding(6)
                }

                Text(title)
                    .font(selected ? JadeTypography.captionMedium : JadeTypography.caption)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .jadeSurface(.inset, radius: 14, selected: selected, hovered: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.985))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("settings.appearance.theme.\(mode.rawValue)")
    }

    @ViewBuilder
    private var thumbnailPreview: some View {
        switch mode {
        case .celadonLight:
            miniThemeSurface(isDark: false)
        case .obsidianDark:
            miniThemeSurface(isDark: true)
        case .system:
            HStack(spacing: 0) {
                miniThemeSurface(isDark: false)
                Rectangle()
                    .fill(Color.white.opacity(0.32))
                    .frame(width: 1)
                miniThemeSurface(isDark: true)
            }
        }
    }

    private func miniThemeSurface(isDark: Bool) -> some View {
        JadeWallpaper(backdropOverride: backdrop, isThumbnail: true)
            .environment(\.colorScheme, isDark ? .dark : .light)
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [
                        .clear,
                        isDark ? Color.black.opacity(0.24) : JadePalette.deep.opacity(0.06)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 22)
            }
    }
}

struct BackdropStyleCard: View {
    let style: WindowBackdropStyle
    let title: String
    let selected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    JadeWallpaper(backdropOverride: style, isThumbnail: true)
                        .frame(height: 44)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(JadePalette.deep.opacity(0.14), lineWidth: 0.7)
                        }

                    JadeCheckBadge(selected: selected, size: 15)
                        .padding(4)
                }

                Text(title)
                    .font(selected ? JadeTypography.micro : JadeTypography.micro)
                    .fontWeight(selected ? .semibold : .regular)
                    .foregroundStyle(selected ? JadePalette.ink : JadePalette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .jadeSurface(.inset, radius: 12, selected: selected, hovered: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("settings.appearance.backdrop.\(style.rawValue)")
    }
}

struct AppIconStyleCard: View {
    let style: AppIconStyle
    let title: String
    let selected: Bool
    let isDark: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    iconThumbnail
                        .frame(width: 44, height: 44)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)

                    JadeCheckBadge(selected: selected, size: 15)
                }

                Text(title)
                    .font(JadeTypography.micro)
                    .fontWeight(selected ? .semibold : .regular)
                    .foregroundStyle(selected ? JadePalette.ink : JadePalette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .padding(7)
            .frame(maxWidth: .infinity)
            .jadeSurface(.inset, radius: 12, selected: selected, hovered: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("settings.appearance.icon.\(style.rawValue)")
    }

    @ViewBuilder
    private var iconThumbnail: some View {
        if style == .followTheme,
           let lightImg = JadeAppIconRenderer.image(for: .celadon, isDark: false),
           let darkImg = JadeAppIconRenderer.image(for: .obsidian, isDark: true) {
            ZStack {
                Image(nsImage: lightImg)
                    .resizable()
                    .scaledToFit()
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: 22)
                    }
                Image(nsImage: darkImg)
                    .resizable()
                    .scaledToFit()
                    .mask(alignment: .trailing) {
                        Rectangle().frame(width: 22)
                    }
            }
            .frame(width: 44, height: 44)
        } else if let img = JadeAppIconRenderer.image(for: style, isDark: isDark) {
            Image(nsImage: img)
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)
        } else {
            JadeBrandMark(styleOverride: style)
                .frame(width: 42, height: 42)
        }
    }
}

// MARK: - Pure Read-Only Live Preview Column

/// Strictly read-only live multi-specimen preview column shown exclusively on the Appearance tab (`ADR-022`).
/// Contains zero interactive controls — every specimen reflects active theme, backdrop, accent, surface,
/// typography, icon, menu bar, island, and Golden Weft preferences in real time.
struct AppearancePreviewColumn: View {
    let controller: ApplicationController
    let appearanceState: ShellAppearanceState
    @Environment(\.colorScheme) private var colorScheme

    init(
        controller: ApplicationController,
        appearanceState: ShellAppearanceState? = nil
    ) {
        self.controller = controller
        self.appearanceState = appearanceState ?? controller.appearanceState
    }

    var body: some View {
        let accent = appearanceState.accentMaterial
        let appearance = appearanceState.appearancePreferences
        let isDark = colorScheme == .dark
        let goldRimActive = appearanceState.islandGoldRimStyle != .hidden

        return VStack(alignment: .leading, spacing: 12) {
            JadeSectionHeader(appearanceState.text("settings.appearance.preview"), showsRule: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    windowAndIslandPreview(
                        accent: accent,
                        appearance: appearance,
                        goldRimActive: goldRimActive,
                        isDark: isDark
                    )
                    .frame(height: 218)

                    typographyAndSurfaceSpecimen(
                        accent: accent,
                        appearance: appearance
                    )

                    iconAndMenuBarSpecimen(
                        appearance: appearance,
                        isDark: isDark
                    )
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(false)
            .clipped()
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background {
            Color.clear.jadeSurface(.shell, radius: 21)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(appearanceState.text("settings.appearance.preview"))
    }

    private func windowAndIslandPreview(
        accent: JadeMaterial,
        appearance: AppearancePreferences,
        goldRimActive: Bool,
        isDark: Bool
    ) -> some View {
        let tint = accent.resolvedSpec(for: colorScheme).body
        let surfaceAlpha = isDark
            ? (0.64 + (appearance.surfaceTranslucency.cardOpacityFactor - 1.0) * 0.55)
            : (0.64 * appearance.surfaceTranslucency.cardOpacityFactor)
        let cardFill = isDark
            ? Color(red: 0.10, green: 0.17, blue: 0.15).opacity(min(0.94, max(0.42, surfaceAlpha)))
            : Color.white.opacity(min(0.92, max(0.42, surfaceAlpha)))
        let innerFill = isDark
            ? Color(red: 0.14, green: 0.22, blue: 0.20).opacity(min(0.88, max(0.36, surfaceAlpha * 0.9)))
            : Color.white.opacity(min(0.84, max(0.36, surfaceAlpha * 0.85)))
        let borderColor = isDark ? Color.white.opacity(0.16) : Color.white.opacity(0.76)
        let miniCorner = max(4, 8 * appearance.cornerSoftness.radiusMultiplier)
        let isCompactSidebar = appearance.sidebarStyle == .compactIcons
        let islandTrailing = appearance.detachedCapsulePosition == .trailing
        let flatWeft = appearance.weftLayoutStyle == .flat

        return ZStack(alignment: .top) {
            JadeWallpaper(isThumbnail: true)

            VStack(spacing: 4) {
                // Mini Weave Island (with left resident Wukong visor) + Ruyi Jingu Bang Golden Weft preview
                VStack(spacing: 0) {
                    HStack {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 0,
                            bottomLeadingRadius: 7,
                            bottomTrailingRadius: 7,
                            topTrailingRadius: 0,
                            style: .continuous
                        )
                        .fill(Color.black)
                        .frame(width: 78, height: 13)
                        .overlay(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0),
                                            Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(width: 9, height: 4.5)
                                .padding(.leading, 5)
                        }
                        .overlay {
                            if goldRimActive {
                                UnevenRoundedRectangle(
                                    topLeadingRadius: 0,
                                    bottomLeadingRadius: 7,
                                    bottomTrailingRadius: 7,
                                    topTrailingRadius: 0,
                                    style: .continuous
                                )
                                .stroke(
                                    LinearGradient(
                                        colors: [
                                            Color(red: 181.0 / 255.0, green: 126.0 / 255.0, blue: 34.0 / 255.0),
                                            Color(red: 216.0 / 255.0, green: 162.0 / 255.0, blue: 54.0 / 255.0),
                                            Color(red: 181.0 / 255.0, green: 126.0 / 255.0, blue: 34.0 / 255.0)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    ),
                                    lineWidth: 1.5
                                )
                                .padding(.top, -1)
                            }
                        }
                        .padding(.trailing, islandTrailing ? 14 : 0)
                    }
                    .frame(maxWidth: .infinity, alignment: islandTrailing ? .trailing : .center)

                    // Mini Ruyi Jingu Bang Golden Weft cord + dual golden end-hoops + hanging obsidian-gold charms
                    ZStack(alignment: .topLeading) {
                        Path { p in
                            p.move(to: CGPoint(x: 10, y: 2.5))
                            if flatWeft {
                                p.addLine(to: CGPoint(x: 196, y: 2.5))
                            } else {
                                p.addQuadCurve(to: CGPoint(x: 196, y: 2.5), control: CGPoint(x: 103, y: 11.5))
                            }
                        }
                        .stroke(
                            Color(red: 36.0 / 255.0, green: 30.0 / 255.0, blue: 24.0 / 255.0),
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
                        )

                        Path { p in
                            p.move(to: CGPoint(x: 10, y: 2.5))
                            if flatWeft {
                                p.addLine(to: CGPoint(x: 196, y: 2.5))
                            } else {
                                p.addQuadCurve(to: CGPoint(x: 196, y: 2.5), control: CGPoint(x: 103, y: 11.5))
                            }
                        }
                        .stroke(
                            Color(red: 232.0 / 255.0, green: 196.0 / 255.0, blue: 124.0 / 255.0).opacity(0.92),
                            style: StrokeStyle(lineWidth: 1.1, lineCap: .round)
                        )

                        // Dual Ruyi Jingu Bang golden end-hoop sleeves
                        Capsule(style: .continuous)
                            .fill(Color(red: 242.0 / 255.0, green: 210.0 / 255.0, blue: 138.0 / 255.0))
                            .frame(width: 9, height: 3.6)
                            .position(x: 14, y: 2.7)
                        Capsule(style: .continuous)
                            .fill(Color(red: 242.0 / 255.0, green: 210.0 / 255.0, blue: 138.0 / 255.0))
                            .frame(width: 9, height: 3.6)
                            .position(x: 192, y: 2.7)

                        miniWeftCharms(
                            artifactStyle: appearance.weftCardStyle == .artifact,
                            flatWeft: flatWeft,
                            isDark: isDark,
                            tint: tint
                        )
                    }
                    .frame(width: 206, height: 22)
                }

                VStack(spacing: appearance.density == .compact ? 4 : 6) {
                    HStack(spacing: 5) {
                        HStack(spacing: 3) {
                            Circle().fill(Color(red: 0.96, green: 0.37, blue: 0.34)).frame(width: 5, height: 5)
                            Circle().fill(Color(red: 0.98, green: 0.74, blue: 0.24)).frame(width: 5, height: 5)
                            Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.38)).frame(width: 5, height: 5)
                        }
                        .padding(.leading, 4)
                        Spacer(minLength: 0)
                        HStack(spacing: 4) {
                            JadeIcon(name: .mistVeil, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                            JadeIcon(name: .workspaceProfiles, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                            JadeIcon(name: .palette, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                        }
                        .padding(.horizontal, 5)
                        .frame(height: 12)
                        .background(cardFill, in: Capsule())
                    }
                    .padding(.horizontal, 2)

                    HStack(alignment: .top, spacing: 7) {
                        VStack(spacing: 3) {
                            JadeBrandMark()
                                .frame(width: isCompactSidebar ? 13 : 16, height: isCompactSidebar ? 13 : 16)
                                .padding(.vertical, 2)
                            ForEach([JadeIconName.desk, .flow, .clipboard, .capture, .toolbox], id: \.self) { icon in
                                HStack(spacing: 4) {
                                    JadeIcon(name: icon, size: 7, style: .engraved, monochromeColor: JadePalette.deep)
                                    if !isCompactSidebar {
                                        Capsule().fill(JadePalette.deep.opacity(0.32)).frame(height: 3)
                                    }
                                }
                                .padding(.horizontal, isCompactSidebar ? 0 : 4)
                                .frame(maxWidth: .infinity)
                                .frame(height: 11)
                                .background(icon == .desk ? tint.opacity(0.30) : .clear, in: .rect(cornerRadius: 3.5))
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(3)
                        .frame(width: isCompactSidebar ? 24 : 46)
                        .background(
                            RoundedRectangle(cornerRadius: miniCorner, style: .continuous)
                                .fill(cardFill)
                                .overlay {
                                    RoundedRectangle(cornerRadius: miniCorner, style: .continuous)
                                        .strokeBorder(borderColor, lineWidth: 0.7)
                                }
                        )

                        VStack(spacing: appearance.density == .compact ? 4 : 6) {
                            HStack(spacing: 5) {
                                ForEach(0..<3, id: \.self) { _ in
                                    Capsule().fill(tint.opacity(0.36)).frame(height: 9)
                                }
                            }
                            HStack(spacing: 5) {
                                ForEach([JadeIconName.desk, .sliders, .play, .clipboard], id: \.self) { icon in
                                    JadeIcon(name: icon, size: 11, style: .engraved, monochromeColor: .white)
                                        .frame(height: 20)
                                        .frame(maxWidth: .infinity)
                                        .background(tint.opacity(0.84), in: .rect(cornerRadius: max(3, miniCorner * 0.55)))
                                }
                            }
                            .padding(5)
                            .background(innerFill, in: .rect(cornerRadius: max(4, miniCorner * 0.85)))

                            VStack(alignment: .leading, spacing: 3) {
                                Capsule().fill(JadePalette.ink.opacity(0.45)).frame(width: 66, height: 3.5)
                                Capsule().fill(JadePalette.muted.opacity(0.38)).frame(height: 3)
                                Capsule().fill(JadePalette.muted.opacity(0.28)).frame(width: 84, height: 3)
                            }
                            .padding(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(innerFill, in: .rect(cornerRadius: max(4, miniCorner * 0.85)))
                        }
                        .padding(7)
                        .background(
                            RoundedRectangle(cornerRadius: miniCorner, style: .continuous)
                                .fill(cardFill)
                                .overlay {
                                    RoundedRectangle(cornerRadius: miniCorner, style: .continuous)
                                        .strokeBorder(borderColor, lineWidth: 0.7)
                                }
                        )
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .clipShape(.rect(cornerRadius: max(8, 13 * appearance.cornerSoftness.radiusMultiplier)))
        .padding(6)
        .jadeSurface(.card, radius: 17)
    }

    @ViewBuilder
    private func miniWeftCharms(
        artifactStyle: Bool,
        flatWeft: Bool,
        isDark: Bool,
        tint: Color
    ) -> some View {
        let positions: [CGFloat] = [38, 82, 124, 168]
        let gold = Color(red: 232.0 / 255.0, green: 196.0 / 255.0, blue: 124.0 / 255.0)
        let obsidian = Color(red: 19.0 / 255.0, green: 19.0 / 255.0, blue: 24.0 / 255.0)
        let obsidianWell = Color(red: 12.0 / 255.0, green: 12.0 / 255.0, blue: 16.0 / 255.0)
        ForEach(Array(positions.enumerated()), id: \.offset) { idx, x in
            let t = (x - 10) / 186
            let cordY: CGFloat = flatWeft ? 2.5 : (2.5 + 18 * t * (1 - t))
            let centerY = cordY + 8.5

            if !artifactStyle {
                // Obsidian-Gold Classic Plaque (`玄金经典笺`)
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .fill(obsidian)
                        .overlay {
                            RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                                .fill(obsidianWell)
                                .padding(2)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .strokeBorder(gold.opacity(idx == 0 ? 0.90 : 0.45), lineWidth: 0.75)
                        }
                        .frame(width: 18, height: 13)
                    Capsule(style: .continuous)
                        .fill(gold)
                        .frame(width: 4, height: 2.5)
                        .offset(y: -1.5)
                }
                .position(x: x, y: centerY)
            } else {
                Group {
                    switch idx {
                    case 0:
                        // Mini Obsidian-Gold scroll painting with top/bottom gold dowels
                        VStack(spacing: 0) {
                            Capsule().fill(gold).frame(width: 21, height: 2)
                            Rectangle()
                                .fill(obsidian)
                                .overlay {
                                    Rectangle().fill(gold.opacity(0.28)).padding(2)
                                }
                                .frame(width: 17, height: 10)
                            Capsule().fill(gold).frame(width: 21, height: 2)
                        }
                    case 1:
                        // Mini Obsidian-Gold folded note
                        WeftFoldedXuanShape(foldSize: 4.5, cornerRadius: 2)
                            .fill(obsidian)
                            .overlay {
                                WeftFoldedXuanShape(foldSize: 4.5, cornerRadius: 2)
                                    .strokeBorder(gold.opacity(0.68), lineWidth: 0.7)
                            }
                            .frame(width: 18, height: 13)
                    case 2:
                        // Mini notched Ruyi black-gold link plaque
                        WeftNotchedPlaqueShape()
                            .fill(obsidian)
                            .overlay {
                                WeftNotchedPlaqueShape()
                                    .strokeBorder(gold.opacity(0.75), lineWidth: 0.7)
                            }
                            .frame(width: 18, height: 14)
                    default:
                        // Mini obsidian-brocade folio with antique bronze-gold spine
                        HStack(spacing: 0) {
                            Rectangle()
                                .fill(Color(red: 42.0 / 255.0, green: 34.0 / 255.0, blue: 22.0 / 255.0))
                                .frame(width: 4)
                            Rectangle()
                                .fill(obsidian)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .strokeBorder(gold.opacity(0.50), lineWidth: 0.6)
                        }
                        .frame(width: 18, height: 13)
                    }
                }
                .position(x: x, y: centerY)
            }
        }
    }

    private func typographyAndSurfaceSpecimen(
        accent: JadeMaterial,
        appearance: AppearancePreferences
    ) -> some View {
        let themeName: String = switch appearance.themeMode {
        case .celadonLight: appearanceState.text("settings.appearance.theme.celadonLight")
        case .obsidianDark: appearanceState.text("settings.appearance.theme.obsidianDark")
        case .system: appearanceState.text("settings.appearance.theme.system")
        }
        let backdropName: String = switch appearance.backdropStyle {
        case .landscape: appearanceState.text("settings.appearance.backdrop.landscape")
        case .silkVeil: appearanceState.text("settings.appearance.backdrop.silkVeil")
        case .jadeRipples: appearanceState.text("settings.appearance.backdrop.jadeRipples")
        case .pureGradient: appearanceState.text("settings.appearance.backdrop.gradient")
        }

        return VStack(alignment: .leading, spacing: appearance.density == .compact ? 6 : 8) {
            HStack(spacing: 6) {
                Text(themeName)
                    .font(JadeTypography.cardTitle)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.86)
                Spacer(minLength: 4)
                Text(backdropName)
                    .font(JadeTypography.micro)
                    .foregroundStyle(JadePalette.muted)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                JadeTagPill(
                    title: appearanceState.text("jade.material.\(accent.rawValue)"),
                    material: accent
                )
                .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 15)
    }

    private func iconAndMenuBarSpecimen(
        appearance: AppearancePreferences,
        isDark: Bool
    ) -> some View {
        let dotColor = ShellMenuController.statusDotColor(
            showsDot: appearance.menuBarShowsStatusDot,
            mistEnabled: true,
            clipboardPaused: false
        )
        let menuImage = ShellMenuController.menuBarIconImage(
            style: appearance.menuBarIconStyle,
            statusDotColor: dotColor,
            accessibilityDescription: appearanceState.text("app.name")
        )

        return HStack(spacing: 10) {
            if let icon = JadeAppIconRenderer.image(for: appearance.appIconStyle, isDark: isDark) {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 42, height: 42)
            } else {
                JadeBrandMark()
                    .frame(width: 40, height: 40)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(appearanceState.text("settings.appearance.preview.iconAndBar"))
                    .font(JadeTypography.captionMedium)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    if let menuImage {
                        Image(nsImage: menuImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 18)
                    }
                    Capsule()
                        .fill(JadePalette.muted.opacity(0.34))
                        .frame(width: 28, height: 4)
                    Spacer(minLength: 0)
                    Text("09:41")
                        .font(JadeTypography.micro)
                        .foregroundStyle(JadePalette.secondaryInk)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .jadeSurface(.inset, radius: 9)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 15)
    }
}
