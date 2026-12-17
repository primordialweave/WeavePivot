import AppKit
import SwiftUI
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif

// MARK: - Unified Artifact Surface Theme (`青玉 / 墨玉 / 乌金 三态质感色盘`)

/// Single source of truth for material colors across Golden Weft (`.obsidianGold`)
/// and Desk/Clipboard inspectors (`.celadonLight` / `.celadonDark`).
public enum WeftArtifactSurfaceTheme: Equatable, Sendable {
    case celadonLight
    case celadonDark
    case obsidianGold

    public init(colorScheme: ColorScheme, surfacePalette: JadeSurfacePalette) {
        if surfacePalette == .obsidianGold {
            self = .obsidianGold
        } else {
            self = colorScheme == .dark ? .celadonDark : .celadonLight
        }
    }

    public var isDark: Bool { self != .celadonLight }
    public var isObsidianGold: Bool { self == .obsidianGold }

    public var warmGold: Color { Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0) }
    public var brightGold: Color { Color(red: 244.0 / 255.0, green: 218.0 / 255.0, blue: 158.0 / 255.0) }
    public var deepGold: Color { Color(red: 138.0 / 255.0, green: 102.0 / 255.0, blue: 42.0 / 255.0) }
    public var cinnabar: Color { Color(red: 0.74, green: 0.24, blue: 0.20) }
    public var cinnabarDeep: Color { Color(red: 0.48, green: 0.12, blue: 0.10) }

    public var scrollSilkColors: [Color] {
        switch self {
        case .obsidianGold:
            [Color(red: 0.148, green: 0.136, blue: 0.118), Color(red: 0.088, green: 0.082, blue: 0.072)]
        case .celadonDark:
            [Color(red: 0.135, green: 0.215, blue: 0.185), Color(red: 0.086, green: 0.145, blue: 0.128)]
        case .celadonLight:
            [Color(red: 0.978, green: 0.964, blue: 0.930), Color(red: 0.928, green: 0.910, blue: 0.866)]
        }
    }

    public var scrollRodColors: [Color] {
        switch self {
        case .obsidianGold:
            [Color(red: 0.25, green: 0.22, blue: 0.18), Color(red: 0.12, green: 0.105, blue: 0.088), Color(red: 0.055, green: 0.048, blue: 0.040)]
        case .celadonDark:
            [Color(red: 0.28, green: 0.36, blue: 0.33), Color(red: 0.13, green: 0.20, blue: 0.18), Color(red: 0.06, green: 0.10, blue: 0.09)]
        case .celadonLight:
            [Color(red: 0.42, green: 0.33, blue: 0.27), Color(red: 0.26, green: 0.19, blue: 0.15), Color(red: 0.14, green: 0.10, blue: 0.08)]
        }
    }

    public var porcelainGlazeColors: [Color] {
        switch self {
        case .obsidianGold:
            [Color(red: 0.20, green: 0.225, blue: 0.205), Color(red: 0.118, green: 0.135, blue: 0.124), Color(red: 0.072, green: 0.082, blue: 0.076)]
        case .celadonDark:
            [Color(red: 0.205, green: 0.325, blue: 0.292), Color(red: 0.125, green: 0.212, blue: 0.192), Color(red: 0.078, green: 0.138, blue: 0.126)]
        case .celadonLight:
            [Color(red: 0.962, green: 0.985, blue: 0.972), Color(red: 0.875, green: 0.940, blue: 0.912), Color(red: 0.785, green: 0.878, blue: 0.842)]
        }
    }

    public var porcelainRimColor: Color {
        switch self {
        case .obsidianGold:
            warmGold.opacity(0.68)
        case .celadonDark:
            Color(red: 0.72, green: 0.92, blue: 0.86).opacity(0.42)
        case .celadonLight:
            Color.white.opacity(0.92)
        }
    }

    public var casketLidColors: [Color] {
        switch self {
        case .obsidianGold:
            [Color(red: 0.175, green: 0.158, blue: 0.135), Color(red: 0.092, green: 0.084, blue: 0.072)]
        case .celadonDark:
            [Color(red: 0.235, green: 0.205, blue: 0.155), Color(red: 0.145, green: 0.125, blue: 0.092)]
        case .celadonLight:
            [Color(red: 0.922, green: 0.885, blue: 0.805), Color(red: 0.825, green: 0.778, blue: 0.682)]
        }
    }

    public var casketRibbonColors: [Color] {
        switch self {
        case .obsidianGold:
            [Color(red: 0.66, green: 0.21, blue: 0.18), Color(red: 0.44, green: 0.12, blue: 0.10)]
        case .celadonDark:
            [Color(red: 0.56, green: 0.20, blue: 0.18), Color(red: 0.36, green: 0.11, blue: 0.10)]
        case .celadonLight:
            [Color(red: 0.68, green: 0.24, blue: 0.20), Color(red: 0.50, green: 0.15, blue: 0.13)]
        }
    }

    public var stageFillColors: [Color] {
        switch self {
        case .obsidianGold:
            [Color(red: 0.098, green: 0.094, blue: 0.088), Color(red: 0.068, green: 0.066, blue: 0.062)]
        case .celadonDark:
            [Color(red: 0.078, green: 0.122, blue: 0.112), Color(red: 0.056, green: 0.092, blue: 0.084)]
        case .celadonLight:
            [Color(red: 0.946, green: 0.968, blue: 0.958), Color(red: 0.908, green: 0.942, blue: 0.926)]
        }
    }

    public var stageBorderColor: Color {
        switch self {
        case .obsidianGold:
            warmGold.opacity(0.24)
        case .celadonDark:
            Color(red: 0.46, green: 0.74, blue: 0.66).opacity(0.20)
        case .celadonLight:
            Color(red: 0.14, green: 0.38, blue: 0.30).opacity(0.14)
        }
    }

    public var stageSpotlightColor: Color {
        switch self {
        case .obsidianGold:
            warmGold.opacity(0.10)
        case .celadonDark:
            Color(red: 0.42, green: 0.78, blue: 0.68).opacity(0.11)
        case .celadonLight:
            Color.white.opacity(0.62)
        }
    }
}

// MARK: - Sculpted Song Artifact Shapes

/// Sculpted 8-petal Song mallow / lotus porcelain saucer (`宋瓷八瓣葵口丹青碟`).
/// Continuous sinusoidal radial curve sampled smoothly across 96 vertices for crisp porcelain lobes.
public struct WeftLotusSaucerShape: InsettableShape {
    public var petalCount: Int = 8
    public var petalDepth: CGFloat = 0.065
    public var insetAmount: CGFloat = 0

    public init(petalCount: Int = 8, petalDepth: CGFloat = 0.065, insetAmount: CGFloat = 0) {
        self.petalCount = petalCount
        self.petalDepth = petalDepth
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> WeftLotusSaucerShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let side = min(r.width, r.height)
        guard side > 4 else { return Path(ellipseIn: r) }

        let center = CGPoint(x: r.midX, y: r.midY)
        let maxRadius = side * 0.5
        let amplitude = maxRadius * petalDepth
        let baseRadius = maxRadius - amplitude
        let petals = Double(max(4, petalCount))
        let steps = 96

        var path = Path()
        for step in 0...steps {
            let theta = (Double(step) / Double(steps)) * (.pi * 2.0) - (.pi / 2.0)
            // Raised soft mallow petals (`|cos(nθ/2)|^0.68` gives authentic gentle Song ceramic notches)
            let wave = pow(abs(cos(theta * petals * 0.5)), 0.68)
            let radius = baseRadius + amplitude * CGFloat(wave)
            let point = CGPoint(
                x: center.x + cos(theta) * radius,
                y: center.y + sin(theta) * radius
            )
            if step == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }
}

/// Sculpted chamfered octagonal seal (`八角火漆玉封`) used on archive caskets.
public struct WeftOctagonalSealShape: InsettableShape {
    public var insetAmount: CGFloat = 0

    public init(insetAmount: CGFloat = 0) {
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> WeftOctagonalSealShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 4, r.height > 4 else { return Path(r) }

        let cutX = r.width * 0.27
        let cutY = r.height * 0.27
        var p = Path()
        p.move(to: CGPoint(x: r.minX + cutX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - cutX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + cutY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cutY))
        p.addLine(to: CGPoint(x: r.maxX - cutX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + cutX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - cutY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + cutY))
        p.closeSubpath()
        return p
    }
}

/// Static serene Song auspicious cloud veil lines (`云纱素屏祥云纹`).
/// Pure static vector arcs with zero animation or content leakage.
public struct WeftCloudVeilArcShape: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        guard w > 24, h > 24 else { return Path() }

        var p = Path()
        // Upper drifting cloud ribbon
        p.move(to: CGPoint(x: w * 0.10, y: h * 0.30))
        p.addCurve(
            to: CGPoint(x: w * 0.54, y: h * 0.24),
            control1: CGPoint(x: w * 0.24, y: h * 0.18),
            control2: CGPoint(x: w * 0.40, y: h * 0.34)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.88, y: h * 0.28),
            control1: CGPoint(x: w * 0.66, y: h * 0.16),
            control2: CGPoint(x: w * 0.78, y: h * 0.24)
        )
        // Lower counter-drifting cloud ribbon
        p.move(to: CGPoint(x: w * 0.14, y: h * 0.74))
        p.addCurve(
            to: CGPoint(x: w * 0.50, y: h * 0.69),
            control1: CGPoint(x: w * 0.26, y: h * 0.82),
            control2: CGPoint(x: w * 0.38, y: h * 0.63)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.86, y: h * 0.72),
            control1: CGPoint(x: w * 0.64, y: h * 0.76),
            control2: CGPoint(x: w * 0.76, y: h * 0.66)
        )
        return p
    }
}

// MARK: - Inspector Recessed Showcase Stage (`雅案展台`)

/// L4 recessed celadon/obsidian showcase stage that lets sculptural artifacts
/// (scrolls, lotus pigment dishes, jade plaques, octagonal caskets, film reels, vinyl discs)
/// rest in authentic proportions inside right-hand inspectors instead of stretching edge-to-edge.
public struct JadeArtifactDisplayStage<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public let cornerRadius: CGFloat
    public let contentPadding: EdgeInsets
    @ViewBuilder public let content: () -> Content

    public init(
        cornerRadius: CGFloat = 12,
        contentPadding: EdgeInsets = EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12),
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.contentPadding = contentPadding
        self.content = content
    }

    public var body: some View {
        let theme = WeftArtifactSurfaceTheme(colorScheme: colorScheme, surfacePalette: surfacePalette)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            if reduceTransparency {
                shape.fill(theme.stageFillColors[1])
            } else {
                shape.fill(
                    LinearGradient(
                        colors: theme.stageFillColors,
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay {
                    RadialGradient(
                        colors: [theme.stageSpotlightColor, .clear],
                        center: UnitPoint(x: 0.5, y: 0.44),
                        startRadius: 4,
                        endRadius: 128
                    )
                    .clipShape(shape)
                    .allowsHitTesting(false)
                }
            }

            content()
                .padding(contentPadding)
        }
        .overlay {
            shape.strokeBorder(theme.stageBorderColor, lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.black.opacity(theme.isDark ? 0.24 : 0.06),
                            .clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 8)
                .clipShape(shape)
                .allowsHitTesting(false)
        }
        .clipShape(shape)
    }
}

// MARK: - Vertical Handscroll Dowel (`宋画手卷立轴杆`)

/// Vertical carved roller dowel used on left/right edges of landscape handscrolls (`手卷`).
public struct WeftSongHandscrollDowel: View {
    public let theme: WeftArtifactSurfaceTheme
    public var scale: CGFloat = 1.0

    public init(theme: WeftArtifactSurfaceTheme, scale: CGFloat = 1.0) {
        self.theme = theme
        self.scale = scale
    }

    public var body: some View {
        VStack(spacing: 0) {
            finial
            collar
            Rectangle()
                .fill(LinearGradient(colors: theme.scrollRodColors, startPoint: .leading, endPoint: .trailing))
                .frame(width: 4.6 * scale)
                .frame(maxHeight: .infinity)
            collar
            finial
        }
        .frame(width: 6.2 * scale)
        .shadow(color: .black.opacity(theme.isDark ? 0.38 : 0.20), radius: 1.4 * scale, x: 0.6 * scale, y: 0.4 * scale)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var finial: some View {
        Capsule()
            .fill(LinearGradient(
                colors: [theme.brightGold, theme.warmGold, theme.deepGold],
                startPoint: .leading,
                endPoint: .trailing
            ))
            .frame(width: 6.2 * scale, height: 5.8 * scale)
    }

    private var collar: some View {
        Rectangle()
            .fill(LinearGradient(
                colors: [theme.brightGold, theme.deepGold],
                startPoint: .leading,
                endPoint: .trailing
            ))
            .frame(width: 5.2 * scale, height: 1.5 * scale)
    }
}

// MARK: - Song Porcelain Crackle & Jingyan Ribbons

/// Subtle static Song Ge-kiln celadon crackle hairlines (`哥窑开片冰裂纹`) clipped inside the saucer rim.
public struct WeftPorcelainCrackleOverlay: View {
    public let theme: WeftArtifactSurfaceTheme

    public init(theme: WeftArtifactSurfaceTheme) {
        self.theme = theme
    }

    public var body: some View {
        let crackColor = theme.isObsidianGold
            ? theme.warmGold.opacity(0.22)
            : (theme.isDark ? Color(red: 0.72, green: 0.90, blue: 0.84).opacity(0.14) : Color(red: 0.30, green: 0.46, blue: 0.40).opacity(0.16))

        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { p in
                p.move(to: CGPoint(x: w * 0.16, y: h * 0.24))
                p.addLine(to: CGPoint(x: w * 0.25, y: h * 0.30))
                p.addLine(to: CGPoint(x: w * 0.21, y: h * 0.39))

                p.move(to: CGPoint(x: w * 0.78, y: h * 0.20))
                p.addLine(to: CGPoint(x: w * 0.73, y: h * 0.31))

                p.move(to: CGPoint(x: w * 0.74, y: h * 0.75))
                p.addLine(to: CGPoint(x: w * 0.67, y: h * 0.71))
                p.addLine(to: CGPoint(x: w * 0.70, y: h * 0.84))

                p.move(to: CGPoint(x: w * 0.24, y: h * 0.78))
                p.addLine(to: CGPoint(x: w * 0.30, y: h * 0.73))
            }
            .stroke(crackColor, style: StrokeStyle(lineWidth: 0.55, lineCap: .round, lineJoin: .round))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Twin subtle Song mounting vertical bands (`惊燕带`) suspended from the upper scroll bar.
public struct WeftJingyanBandsOverlay: View {
    public let theme: WeftArtifactSurfaceTheme
    public var length: CGFloat = 14
    public var width: CGFloat = 3.2
    public var spacingRatio: CGFloat = 0.34

    public init(theme: WeftArtifactSurfaceTheme, length: CGFloat = 14, width: CGFloat = 3.2, spacingRatio: CGFloat = 0.34) {
        self.theme = theme
        self.length = length
        self.width = width
        self.spacingRatio = spacingRatio
    }

    public var body: some View {
        let bandColor = theme.isObsidianGold
            ? theme.warmGold.opacity(0.46)
            : (theme.isDark ? theme.warmGold.opacity(0.36) : Color(red: 0.74, green: 0.64, blue: 0.45).opacity(0.42))

        GeometryReader { geo in
            let insetX = max(10, geo.size.width * (0.5 - spacingRatio * 0.5))
            ZStack(alignment: .topLeading) {
                band(color: bandColor)
                    .offset(x: insetX - width * 0.5, y: 0)
                band(color: bandColor)
                    .offset(x: geo.size.width - insetX - width * 0.5, y: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func band(color: Color) -> some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [color, color.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: width, height: length)
    }
}

// MARK: - Media Artifact Views (`影戏胶片光匣` & `律吕黑胶玉盘`)

/// Sculpted cinema reel light-box (`影戏胶片光匣`) for video assets in Golden Weft and inspectors.
public struct WeftFilmReelArtifactView: View {
    public let thumbnail: NSImage?
    public let extensionLabel: String
    public let title: String
    public let isCompact: Bool
    public let theme: WeftArtifactSurfaceTheme
    public let reduceTransparency: Bool

    public init(
        thumbnail: NSImage?,
        extensionLabel: String,
        title: String,
        isCompact: Bool,
        theme: WeftArtifactSurfaceTheme,
        reduceTransparency: Bool
    ) {
        self.thumbnail = thumbnail
        self.extensionLabel = extensionLabel
        self.title = title
        self.isCompact = isCompact
        self.theme = theme
        self.reduceTransparency = reduceTransparency
    }

    public var body: some View {
        let frameShape = RoundedRectangle(cornerRadius: isCompact ? 8 : 10, style: .continuous)
        let filmBodyTop = theme.isObsidianGold
            ? Color(red: 0.145, green: 0.135, blue: 0.122)
            : (theme.isDark ? Color(red: 0.095, green: 0.145, blue: 0.135) : Color(red: 0.16, green: 0.21, blue: 0.195))
        let filmBodyBottom = theme.isObsidianGold
            ? Color(red: 0.075, green: 0.070, blue: 0.064)
            : (theme.isDark ? Color(red: 0.058, green: 0.092, blue: 0.085) : Color(red: 0.10, green: 0.145, blue: 0.135))
        let sprocketCount = isCompact ? 7 : 10
        let railHeight: CGFloat = isCompact ? 11 : 14

        VStack(spacing: 0) {
            sprocketRail(count: sprocketCount, height: railHeight)

            ZStack {
                if let thumbnail {
                    Color.clear
                        .overlay {
                            Image(nsImage: thumbnail)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFill()
                        }
                        .clipped()
                } else {
                    LinearGradient(
                        colors: [
                            theme.isObsidianGold ? Color(red: 0.12, green: 0.11, blue: 0.098) : Color(red: 0.10, green: 0.165, blue: 0.150),
                            Color(red: 0.055, green: 0.068, blue: 0.065)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .overlay {
                        VStack(spacing: isCompact ? 3 : 5) {
                            Spacer(minLength: 0)
                            if !isCompact {
                                Text(title)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(Color(red: 0.94, green: 0.91, blue: 0.84).opacity(0.86))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 6)
                            }
                        }
                    }
                }

                // Subtle lens vignette + carved play medallion
                RadialGradient(
                    colors: [.clear, Color.black.opacity(0.32)],
                    center: .center,
                    startRadius: isCompact ? 18 : 34,
                    endRadius: isCompact ? 78 : 130
                )
                .allowsHitTesting(false)

                JadeVideoPlayBadge(diameter: isCompact ? 24 : 30)

                // Top-right film stock format engraving (`MP4` / `MOV`)
                VStack {
                    HStack {
                        Spacer(minLength: 0)
                        Text(extensionLabel)
                            .font(.system(size: isCompact ? 7.5 : 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.brightGold)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(Color.black.opacity(0.58))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(theme.warmGold.opacity(0.52), lineWidth: 0.55)
                            )
                    }
                    Spacer(minLength: 0)
                }
                .padding(isCompact ? 5 : 7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .strokeBorder(theme.warmGold.opacity(0.36), lineWidth: 0.65)
            }
            .padding(.horizontal, isCompact ? 6 : 8)

            sprocketRail(count: sprocketCount, height: railHeight)
        }
        .background {
            if reduceTransparency {
                frameShape.fill(filmBodyBottom)
            } else {
                frameShape.fill(
                    LinearGradient(colors: [filmBodyTop, filmBodyBottom], startPoint: .top, endPoint: .bottom)
                )
            }
        }
        .clipShape(frameShape)
        .overlay {
            frameShape.strokeBorder(
                theme.warmGold.opacity(theme.isObsidianGold ? 0.54 : 0.42),
                lineWidth: 0.9
            )
        }
    }

    private func sprocketRail(count: Int, height: CGFloat) -> some View {
        let holeColor = theme.isObsidianGold
            ? theme.warmGold.opacity(0.44)
            : Color(red: 0.88, green: 0.84, blue: 0.74).opacity(0.42)
        return HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(holeColor)
                    .frame(width: isCompact ? 6.5 : 8.0, height: isCompact ? 4.2 : 5.2)
                if index < count - 1 {
                    Spacer(minLength: 2)
                }
            }
        }
        .padding(.horizontal, isCompact ? 8 : 10)
        .frame(height: height)
        .allowsHitTesting(false)
    }
}

/// Sculpted acoustic obsidian/jade vinyl disc (`律吕黑胶玉盘`) for audio assets.
public struct WeftAcousticJadeDiscView: View {
    public let extensionLabel: String
    public let title: String
    public let isCompact: Bool
    public let theme: WeftArtifactSurfaceTheme
    public let reduceTransparency: Bool

    public init(
        extensionLabel: String,
        title: String,
        isCompact: Bool,
        theme: WeftArtifactSurfaceTheme,
        reduceTransparency: Bool
    ) {
        self.extensionLabel = extensionLabel
        self.title = title
        self.isCompact = isCompact
        self.theme = theme
        self.reduceTransparency = reduceTransparency
    }

    public var body: some View {
        let discEdge = theme.isObsidianGold
            ? Color(red: 0.065, green: 0.062, blue: 0.058)
            : (theme.isDark ? Color(red: 0.052, green: 0.095, blue: 0.088) : Color(red: 0.092, green: 0.148, blue: 0.136))
        let discMid = theme.isObsidianGold
            ? Color(red: 0.145, green: 0.136, blue: 0.122)
            : (theme.isDark ? Color(red: 0.108, green: 0.185, blue: 0.168) : Color(red: 0.155, green: 0.245, blue: 0.222))
        let sheenColor = theme.isObsidianGold
            ? theme.brightGold.opacity(0.24)
            : Color(red: 0.64, green: 0.92, blue: 0.84).opacity(0.22)
        let grooveColor = theme.isObsidianGold
            ? theme.warmGold.opacity(0.20)
            : Color.white.opacity(0.14)
        let labelTop = theme.isObsidianGold
            ? Color(red: 0.26, green: 0.20, blue: 0.12)
            : Color(red: 0.18, green: 0.42, blue: 0.35)
        let labelBottom = theme.isObsidianGold
            ? Color(red: 0.14, green: 0.105, blue: 0.062)
            : Color(red: 0.10, green: 0.26, blue: 0.22)

        GeometryReader { geo in
            let discDiameter = min(geo.size.width, geo.size.height - (isCompact ? 4 : 26))
            let clampedDiameter = max(48, discDiameter)
            let labelDiameter = clampedDiameter * 0.40

            VStack(spacing: isCompact ? 2 : 7) {
                ZStack {
                    // Main obsidian/ink-jade record body
                    Circle()
                        .fill(
                            reduceTransparency
                                ? AnyShapeStyle(discEdge)
                                : AnyShapeStyle(
                                    RadialGradient(
                                        colors: [discMid, discEdge, discMid.opacity(0.92), discEdge],
                                        center: .center,
                                        startRadius: labelDiameter * 0.45,
                                        endRadius: clampedDiameter * 0.52
                                    )
                                )
                        )

                    // Static diagonal vinyl specular highlight
                    if !reduceTransparency {
                        AngularGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: sheenColor, location: 0.11),
                                .init(color: .clear, location: 0.24),
                                .init(color: .clear, location: 0.50),
                                .init(color: sheenColor.opacity(0.85), location: 0.62),
                                .init(color: .clear, location: 0.75),
                                .init(color: .clear, location: 1.0)
                            ],
                            center: .center
                        )
                        .clipShape(Circle())
                    }

                    // Concentric etched acoustic grooves (`音律细纹`)
                    ForEach([0.86, 0.74, 0.62], id: \.self) { ratio in
                        Circle()
                            .strokeBorder(grooveColor, lineWidth: 0.6)
                            .frame(width: clampedDiameter * ratio, height: clampedDiameter * ratio)
                    }

                    // Central Song-gold / celadon spindle label (`律吕心签`)
                    Circle()
                        .fill(LinearGradient(colors: [labelTop, labelBottom], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: labelDiameter, height: labelDiameter)
                        .overlay {
                            Circle()
                                .strokeBorder(theme.warmGold.opacity(0.76), lineWidth: 0.9)
                        }
                        .overlay {
                            VStack(spacing: 1) {
                                Text(extensionLabel)
                                    .font(.system(size: isCompact ? 7.2 : 8.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(theme.brightGold)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .offset(y: -labelDiameter * 0.14)
                                // Miniature acoustic wave bars
                                HStack(spacing: 1.6) {
                                    ForEach([0.42, 0.85, 0.62, 1.0, 0.54], id: \.self) { level in
                                        Capsule()
                                            .fill(theme.warmGold.opacity(0.82))
                                            .frame(width: 1.4, height: (isCompact ? 4.5 : 6.0) * level)
                                    }
                                }
                                .offset(y: labelDiameter * 0.12)
                            }
                        }

                    // Center spindle hole
                    Circle()
                        .fill(Color.black.opacity(0.86))
                        .frame(width: max(4.5, clampedDiameter * 0.065), height: max(4.5, clampedDiameter * 0.065))
                        .overlay {
                            Circle()
                                .strokeBorder(theme.brightGold.opacity(0.72), lineWidth: 0.7)
                        }
                }
                .frame(width: clampedDiameter, height: clampedDiameter)
                .overlay {
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [theme.warmGold.opacity(0.62), theme.deepGold.opacity(0.32)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.0
                        )
                }
                .shadow(color: .black.opacity(theme.isDark ? 0.42 : 0.20), radius: isCompact ? 3 : 6, y: isCompact ? 1.5 : 3)

                if !isCompact {
                    JadeAssetTitlePlaque(title: title, size: .compact, maxWidth: min(220, geo.size.width - 12))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Lightweight Pure-Swift Syntax Highlighter (`竹简词法点墨着色`)

/// Zero-dependency, single-pass linear lexical tinting for bamboo code slips.
/// Strictly bounded in character & line count to guarantee zero main-thread jank.
public enum WeftCodeSyntaxHighlighter {
    private static let keywords: Set<String> = [
        // Swift / Kotlin / Rust / Go / JS / TS / Python / SQL / Shell
        "func", "struct", "class", "enum", "protocol", "extension", "actor", "let", "var",
        "return", "import", "if", "else", "guard", "switch", "case", "default", "for", "while",
        "in", "async", "await", "try", "catch", "throw", "throws", "public", "private", "internal",
        "static", "final", "self", "true", "false", "nil", "null", "none", "None", "True", "False",
        "def", "from", "as", "with", "yield", "lambda", "pass", "const", "function", "export",
        "interface", "type", "new", "fn", "pub", "impl", "use", "mod", "match", "mut",
        "package", "defer", "go", "chan", "select", "SELECT", "FROM", "WHERE", "INSERT", "INTO",
        "UPDATE", "DELETE", "CREATE", "TABLE", "JOIN", "ORDER", "BY", "GROUP", "LIMIT", "VALUES"
    ]

    public static func highlight(
        _ source: String,
        languageTag: String,
        theme: WeftArtifactSurfaceTheme,
        maxLines: Int = 12,
        maxCharacters: Int = 1_400
    ) -> AttributedString {
        let clipped = clipSource(source, maxLines: maxLines, maxCharacters: maxCharacters)
        guard !clipped.isEmpty else { return AttributedString("") }

        let baseInk: Color
        let keywordInk: Color
        let stringInk: Color
        let commentInk: Color
        let numberInk: Color

        switch theme {
        case .obsidianGold:
            baseInk = Color(red: 0.90, green: 0.87, blue: 0.80)
            keywordInk = Color(red: 0.95, green: 0.80, blue: 0.48)
            stringInk = Color(red: 0.62, green: 0.86, blue: 0.74)
            commentInk = Color(red: 0.58, green: 0.61, blue: 0.56)
            numberInk = Color(red: 0.92, green: 0.58, blue: 0.48)
        case .celadonDark:
            baseInk = Color(red: 0.84, green: 0.93, blue: 0.90)
            keywordInk = Color(red: 0.94, green: 0.82, blue: 0.54)
            stringInk = Color(red: 0.52, green: 0.88, blue: 0.74)
            commentInk = Color(red: 0.50, green: 0.66, blue: 0.61)
            numberInk = Color(red: 0.94, green: 0.62, blue: 0.52)
        case .celadonLight:
            baseInk = Color(red: 0.11, green: 0.24, blue: 0.20)
            keywordInk = Color(red: 0.08, green: 0.42, blue: 0.32)
            stringInk = Color(red: 0.58, green: 0.36, blue: 0.14)
            commentInk = Color(red: 0.42, green: 0.54, blue: 0.50)
            numberInk = Color(red: 0.68, green: 0.24, blue: 0.20)
        }

        let isJSON = languageTag.uppercased() == "JSON"
        let isHashCommentLang = ["PY", "SH", "YAML", "YML", "TOML", "RB", "BASH", "ZSH"].contains(languageTag.uppercased())
        let isSQL = languageTag.uppercased() == "SQL"

        var result = AttributedString()
        let chars = Array(clipped)
        let count = chars.count
        var i = 0

        func appendRun(_ start: Int, _ end: Int, color: Color, bold: Bool = false) {
            guard end > start else { return }
            var piece = AttributedString(String(chars[start..<end]))
            piece.foregroundColor = color
            if bold {
                piece.inlinePresentationIntent = .stronglyEmphasized
            }
            result.append(piece)
        }

        while i < count {
            let ch = chars[i]

            // Line comments: //, # (for Python/Shell/YAML), -- (for SQL)
            if (ch == "/" && i + 1 < count && chars[i + 1] == "/")
                || (isHashCommentLang && ch == "#")
                || (isSQL && ch == "-" && i + 1 < count && chars[i + 1] == "-") {
                let start = i
                while i < count && chars[i] != "\n" && chars[i] != "\r" {
                    i += 1
                }
                appendRun(start, i, color: commentInk)
                continue
            }

            // Block comments: /* ... */
            if ch == "/" && i + 1 < count && chars[i + 1] == "*" {
                let start = i
                i += 2
                while i + 1 < count && !(chars[i] == "*" && chars[i + 1] == "/") {
                    i += 1
                }
                i = min(count, i + 2)
                appendRun(start, i, color: commentInk)
                continue
            }

            // Quoted string literal
            if ch == "\"" || ch == "'" {
                let quote = ch
                let start = i
                i += 1
                while i < count {
                    if chars[i] == "\\" && i + 1 < count {
                        i += 2
                        continue
                    }
                    let current = chars[i]
                    i += 1
                    if current == quote || current == "\n" {
                        break
                    }
                }
                // JSON object keys (`"key":`) get keyword ink for effortless scanability
                var isJSONKey = false
                if isJSON && quote == "\"" {
                    var look = i
                    while look < count && (chars[look] == " " || chars[look] == "\t") {
                        look += 1
                    }
                    if look < count && chars[look] == ":" {
                        isJSONKey = true
                    }
                }
                appendRun(start, i, color: isJSONKey ? keywordInk : stringInk, bold: isJSONKey)
                continue
            }

            // Numbers
            if ch.isNumber && (i == 0 || !(chars[i - 1].isLetter || chars[i - 1] == "_")) {
                let start = i
                i += 1
                while i < count && (chars[i].isHexDigit || chars[i] == "." || chars[i] == "_" || chars[i] == "x" || chars[i] == "X") {
                    i += 1
                }
                appendRun(start, i, color: numberInk)
                continue
            }

            // Identifiers & @attributes
            if ch.isLetter || ch == "_" || ch == "@" {
                let start = i
                i += 1
                while i < count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_") {
                    i += 1
                }
                let word = String(chars[start..<i])
                if ch == "@" || keywords.contains(word) {
                    appendRun(start, i, color: keywordInk, bold: !isJSON)
                } else {
                    appendRun(start, i, color: baseInk)
                }
                continue
            }

            // Plain punctuation / whitespace run
            let start = i
            i += 1
            while i < count {
                let c = chars[i]
                if c.isLetter || c.isNumber || c == "_" || c == "@" || c == "\"" || c == "'" || c == "/" || c == "#" || c == "-" {
                    break
                }
                i += 1
            }
            appendRun(start, i, color: baseInk)
        }

        return result
    }

    private static func clipSource(_ source: String, maxLines: Int, maxCharacters: Int) -> String {
        var lineCount = 1
        var charCount = 0
        var endIndex = source.startIndex
        for idx in source.indices {
            let ch = source[idx]
            if ch == "\n" {
                lineCount += 1
                if lineCount > maxLines {
                    break
                }
            }
            charCount += 1
            endIndex = source.index(after: idx)
            if charCount >= maxCharacters {
                break
            }
        }
        return String(source[..<endIndex])
    }
}
