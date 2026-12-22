import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Sculpted 3D Rounded Cabochon Jade Tile Surface (`ADR-039`, `ADR-015` Zero Glass-on-Glass)

/// 5-layer 3D rounded cabochon Jade button surface (`JadeStoneSurface` / `JadeGemSurface`)
/// for Control Center tiles (`1×1`, `2×1`, `2×2`, `4×1`, `4×2`) resting inside the single-layer
/// `L1 .floatingGlass` Liquid Celadon Control Center shell (`ADR-015` zero glass-on-glass).
public struct JadeControlTileSurface<TileShape: InsettableShape>: View {
    public let shape: TileShape
    public let isActive: Bool
    /// When `true`, an active tile shifts its 3D stone surface to the active Jade accent (e.g. active `1×1` circles or Mist Shield).
    /// When `false` (default for calm `2×1` pills), the tile stays luminous mutton-fat / smoked nephrite Jade while its left `38 pt` icon orb lights up.
    public let tintShellWhenActive: Bool
    /// Uses prominent `JadeGemSurface` (for active `1×1` circles with white foreground icon) instead of soft selection stone.
    public let prominentActiveGem: Bool
    public let activeMaterial: JadeMaterial
    public let isHovered: Bool
    public let isPressed: Bool
    public let elevation: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(
        shape: TileShape,
        isActive: Bool = false,
        tintShellWhenActive: Bool = false,
        prominentActiveGem: Bool = false,
        activeMaterial: JadeMaterial = .imperialEmerald,
        isHovered: Bool = false,
        isPressed: Bool = false,
        elevation: CGFloat = 0.72
    ) {
        self.shape = shape
        self.isActive = isActive
        self.tintShellWhenActive = tintShellWhenActive
        self.prominentActiveGem = prominentActiveGem
        self.activeMaterial = activeMaterial
        self.isHovered = isHovered
        self.isPressed = isPressed
        self.elevation = elevation
    }

    public var body: some View {
        let palette = JadeInstrumentPalette.celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        let activeHighlight = isActive && (tintShellWhenActive || prominentActiveGem)
        JadeInstrumentCeladonShell(
            shape: shape,
            palette: palette,
            isHighlighted: isHovered || activeHighlight,
            brushedGoldOutline: activeHighlight || isHovered,
            rimThickness: 4.0
        )
        .scaleEffect(isPressed ? 0.985 : 1.0)
    }
}

// MARK: - Circular Song Celadon Icon Medallion (`38 pt` inside `2×1` pills)

public struct JadeControlIconOrb: View {
    public let iconName: JadeIconName
    public let isActive: Bool
    public let material: JadeMaterial
    public let diameter: CGFloat
    public let iconSize: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(
        iconName: JadeIconName,
        isActive: Bool,
        material: JadeMaterial? = nil,
        diameter: CGFloat = 38,
        iconSize: CGFloat = 17.5
    ) {
        self.iconName = iconName
        self.isActive = isActive
        self.material = material ?? .imperialEmerald
        self.diameter = diameter
        self.iconSize = iconSize
    }

    public var body: some View {
        let palette = JadeInstrumentPalette.celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)

        ZStack {
            if isActive {
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: palette.goldCream, location: 0.00),
                                .init(color: palette.goldLight, location: 0.45),
                                .init(color: palette.goldMid, location: 0.85),
                                .init(color: palette.goldDeep, location: 1.00)
                            ],
                            center: UnitPoint(x: 0.30, y: 0.25),
                            startRadius: 1,
                            endRadius: diameter * 0.62
                        )
                    )
                    .overlay(Circle().strokeBorder(palette.goldBronzeShadow.opacity(0.65), lineWidth: 0.8))
                    .shadow(color: palette.dropShadow.opacity(0.50), radius: 3.0, y: 1.5)
            } else {
                JadeInstrumentRecessedWell(shape: Circle(), palette: palette, overhangHeight: 5)
            }

            JadeIcon(
                name: iconName,
                size: iconSize,
                style: .engraved,
                monochromeColor: isActive
                    ? Color(red: 0.14, green: 0.10, blue: 0.04)
                    : (palette.isDark ? palette.primaryInk.opacity(0.90) : palette.primaryInk.opacity(0.84)),
                active: isActive
            )
        }
        .frame(width: diameter, height: diameter)
    }
}

// MARK: - Modular Control Tiles (`1×1` Pure Sculpted Orb & `2×1` Control Pill)

public struct JadeControlTileButton: View {
    public let title: String
    public let subtitle: String?
    public let iconName: JadeIconName
    public let size: ControlCenterTileSize
    public let isActive: Bool
    public let tintShellWhenActive: Bool
    public let isEnabled: Bool
    public let showsChevron: Bool
    public let isMistRedacted: Bool
    public let activeMaterial: JadeMaterial
    public let action: @MainActor () -> Void
    public let onDrillDown: (@MainActor () -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var isPressed = false
    @State private var isOrbHovered = false

    public init(
        title: String,
        subtitle: String? = nil,
        iconName: JadeIconName,
        size: ControlCenterTileSize,
        isActive: Bool = false,
        tintShellWhenActive: Bool = false,
        isEnabled: Bool = true,
        showsChevron: Bool = false,
        isMistRedacted: Bool = false,
        activeMaterial: JadeMaterial = .imperialEmerald,
        action: @escaping @MainActor () -> Void,
        onDrillDown: (@MainActor () -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.size = size
        self.isActive = isActive
        self.tintShellWhenActive = tintShellWhenActive
        self.isEnabled = isEnabled
        self.showsChevron = showsChevron
        self.isMistRedacted = isMistRedacted
        self.activeMaterial = activeMaterial
        self.action = action
        self.onDrillDown = onDrillDown
    }

    public var body: some View {
        Group {
            if size == .small1x1 {
                compact1x1Tile
            } else {
                pill2x1Tile
            }
        }
        .opacity(isEnabled ? 1.0 : 0.54)
        .scaleEffect(isPressed ? 0.97 : 1.0)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isPressed)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isActive)
        .environment(\.jadeIconHovered, isHovered)
        .environment(\.jadeIconSuppressLocalHover, true)
    }

    /// Pure sculpted `64 pt` icon-only Song Celadon circular orb (`HOROLOGY_INSTRUMENT_STANDARD`, ZERO text inside `1×1`).
    /// Full title and live status surface cleanly via the Jade hover tooltip and VoiceOver.
    private var compact1x1Tile: some View {
        let shape = Circle()
        let palette = JadeInstrumentPalette.celadon(colorScheme: colorScheme)
        let tooltipText: String = {
            if let subtitle, !subtitle.isEmpty {
                return "\(title) · \(subtitle)"
            }
            return title
        }()

        return ZStack {
            Button(action: {
                guard isEnabled else { return }
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                action()
            }) {
                ZStack {
                    JadeInstrumentCeladonShell(
                        shape: shape,
                        palette: palette,
                        isHighlighted: isHovered || isActive,
                        brushedGoldOutline: isActive || isHovered,
                        rimThickness: 3.8
                    )

                    // Concave recessed porcelain center dish cradling the engraved instrument glyph
                    JadeInstrumentRecessedWell(shape: Circle(), palette: palette, overhangHeight: 5)
                        .frame(width: 44, height: 44)
                        .opacity(isActive ? 0.45 : 0.85)

                    JadeIcon(
                        name: isMistRedacted ? .mistVeil : iconName,
                        size: 21,
                        style: .engraved,
                        monochromeColor: isActive
                            ? (palette.isDark ? palette.goldCream : palette.warmGoldInk)
                            : palette.primaryInk.opacity(0.86),
                        active: isActive
                    )

                    // Tactile cabochon emerald micro-jewel at 6 o'clock when active (zero text!)
                    if isActive && !isMistRedacted {
                        VStack {
                            Spacer(minLength: 0)
                            JadeInstrumentJewel(tone: .emerald, palette: palette, diameter: 5.2, lit: true, colletRing: false)
                                .padding(.bottom, 5.5)
                        }
                    }
                }
                .frame(width: 64, height: 64)
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .jadeCursor(.pointer)
            .onHover { isHovered = $0 }
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in isPressed = true }
                    .onEnded { _ in isPressed = false }
            )
            .jadeTooltip(tooltipText)
            .accessibilityLabel(title)
            .accessibilityValue(subtitle ?? "")
            .accessibilityAddTraits(isActive ? .isSelected : [])
            .overlay(alignment: .bottomTrailing) {
                if showsChevron && onDrillDown != nil && isEnabled {
                    Button(action: { onDrillDown?() }) {
                        ZStack {
                            JadeInstrumentCeladonShell(shape: Circle(), palette: palette, brushedGoldOutline: true, rimThickness: 2.0)
                            JadeIcon(
                                name: .chevronRight,
                                size: 8.5,
                                style: .engraved,
                                monochromeColor: palette.isDark ? palette.goldCream : palette.warmGoldInk
                            )
                        }
                        .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .opacity(isHovered ? 0.98 : 0.0)
                    .allowsHitTesting(isHovered)
                    .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isHovered)
                    .offset(x: 1, y: 1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Sleek `158 × 64 pt` Song Celadon capsule pill with recessed porcelain/gold circular icon medallion.
    private var pill2x1Tile: some View {
        let shape = Capsule(style: .continuous)
        let palette = JadeInstrumentPalette.celadon(colorScheme: colorScheme)
        let resolvedMaterial: JadeMaterial = activeMaterial == .obsidianGold ? .imperialEmerald : activeMaterial
        let hasBodyDrillDown = showsChevron && onDrillDown != nil

        return HStack(spacing: 9) {
            Button(action: {
                guard isEnabled else { return }
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                action()
            }) {
                JadeControlIconOrb(
                    iconName: isMistRedacted ? .mistVeil : iconName,
                    isActive: isActive,
                    material: resolvedMaterial,
                    diameter: 38,
                    iconSize: 17.5
                )
                .scaleEffect(isOrbHovered ? 1.04 : 1.0)
                .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isOrbHovered)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .jadeCursor(.pointer)
            .onHover { isOrbHovered = $0 }
            .accessibilityLabel(title)

            Button(action: {
                guard isEnabled else { return }
                if hasBodyDrillDown {
                    onDrillDown?()
                } else {
                    action()
                }
            }) {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(title)
                            .font(.system(size: 12.2, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 10.2, weight: .medium, design: .rounded))
                                .foregroundStyle(isActive ? palette.warmGoldInk : palette.secondaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    Spacer(minLength: 0)
                    if hasBodyDrillDown {
                        JadeIcon(
                            name: .chevronRight,
                            size: 9.5,
                            style: .engraved,
                            monochromeColor: isHovered ? palette.warmGoldInk : palette.secondaryInk.opacity(0.75)
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .jadeCursor(.pointer)
        }
        .padding(.leading, 10)
        .padding(.trailing, hasBodyDrillDown ? 11 : 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            JadeControlTileSurface(
                shape: shape,
                isActive: isActive,
                tintShellWhenActive: tintShellWhenActive,
                activeMaterial: resolvedMaterial,
                isHovered: isHovered,
                isPressed: isPressed,
                elevation: 0.72
            )
        }
        .onHover { isHovered = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Full-Width `4×1` Control Center Tactile Slider Tile (Volume / Brightness / Backlight)

public struct JadeControlSliderTile: View {
    public let title: String
    public let value: Double
    public let displayValue: String?
    public let minIcon: JadeIconName
    public let maxIcon: JadeIconName
    public let isEnabled: Bool
    public let activeMaterial: JadeMaterial
    public let onChanged: @MainActor (Double) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var localDragValue: Double?
    @State private var isHovered = false

    public init(
        title: String,
        value: Double,
        displayValue: String? = nil,
        minIcon: JadeIconName,
        maxIcon: JadeIconName,
        isEnabled: Bool = true,
        activeMaterial: JadeMaterial = .imperialEmerald,
        onChanged: @escaping @MainActor (Double) -> Void
    ) {
        self.title = title
        self.value = min(1.0, max(0.0, value))
        self.displayValue = displayValue
        self.minIcon = minIcon
        self.maxIcon = maxIcon
        self.isEnabled = isEnabled
        self.activeMaterial = activeMaterial
        self.onChanged = onChanged
    }

    private var effectiveValue: Double {
        min(1.0, max(0.0, localDragValue ?? value))
    }

    public var body: some View {
        let palette = JadeInstrumentPalette.celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        let percentLabel = displayValue ?? (isEnabled ? "\(Int((effectiveValue * 100).rounded()))%" : "—")

        ZStack {
            JadeInstrumentCeladonShell(
                shape: RoundedRectangle(cornerRadius: 18, style: .continuous),
                palette: palette,
                isHighlighted: isHovered,
                brushedGoldOutline: isHovered,
                rimThickness: 4.2
            )

            VStack(alignment: .leading, spacing: 3.5) {
                HStack(spacing: 6) {
                    Text(title.uppercased())
                        .font(.system(size: 9.8, weight: .semibold, design: .rounded))
                        .tracking(0.55)
                        .foregroundStyle(palette.primaryInk.opacity(0.92))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(percentLabel)
                        .font(.system(size: 9.6, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(palette.secondaryInk)
                }

                JadeInstrumentCounterweightSlider(
                    value: effectiveValue,
                    isEnabled: isEnabled,
                    palette: palette,
                    trackHeight: 11,
                    knobWidth: 34,
                    knobHeight: 16.5,
                    accessibilityLabel: title
                ) { next in
                    localDragValue = next
                    onChanged(next)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(isEnabled ? 1.0 : 0.56)
        .onHover { isHovered = $0 }
        .onChange(of: value) { _, _ in
            localDragValue = nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(percentLabel)
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            let delta: Double = direction == .increment ? 0.05 : -0.05
            onChanged(min(1.0, max(0.0, effectiveValue + delta)))
        }
    }
}

// MARK: - Rich Card Tile Container (`2×2` / `4×2`)

public struct JadeControlCardContainer<Content: View>: View {
    public let cornerRadius: CGFloat
    public let isMistRedacted: Bool
    public let mistTitle: String
    @ViewBuilder public let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @State private var isHovered = false

    public init(
        cornerRadius: CGFloat = 20,
        isMistRedacted: Bool = false,
        mistTitle: String = "",
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.isMistRedacted = isMistRedacted
        self.mistTitle = mistTitle
        self.content = content
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: cornerRadius >= 28 ? .circular : .continuous)
        let palette = JadeInstrumentPalette.celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        Color.clear
            .background {
                JadeControlTileSurface(
                    shape: shape,
                    isActive: false,
                    activeMaterial: accentMaterial,
                    isHovered: isHovered,
                    elevation: 0.74
                )
            }
            .overlay {
                Group {
                    if isMistRedacted {
                        JadeInstrumentMistShutter(
                            style: .iris,
                            palette: palette,
                            cornerRadius: cornerRadius,
                            caption: mistTitle
                        )
                    } else {
                        content()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .clipShape(shape)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onHover { isHovered = $0 }
    }
}

// MARK: - Edit Mode Overlay Chrome (Direct Drag-to-Reorder + Curved Corner Stretch)

/// Sculpted curved corner resize grip matching iOS 18 / macOS 26 Control Center edit handles (`ADR-039`).
private struct JadeCornerResizeArcShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(rect.width, rect.height) * 0.62
        let center = CGPoint(x: rect.maxX - radius - 2, y: rect.maxY - radius - 2)
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(12),
            endAngle: .degrees(78),
            clockwise: false
        )
        return path
    }
}

public struct JadeControlEditOverlay: View {
    public let currentSize: ControlCenterTileSize
    public let supportedSizes: [ControlCenterTileSize]
    public let gridCoordinateSpaceName: String
    public let isDragging: Bool
    public let isResizing: Bool
    public let canMoveBackward: Bool
    public let canMoveForward: Bool
    public let removeTooltip: String
    public let cycleSizeTooltip: String
    public let onRemove: @MainActor () -> Void
    public let onCycleSize: @MainActor () -> Void
    public let onMoveBackward: @MainActor () -> Void
    public let onMoveForward: @MainActor () -> Void
    public let onDragChanged: (@MainActor (_ startLocation: CGPoint, _ currentLocation: CGPoint) -> Void)?
    public let onDragEnded: (@MainActor () -> Void)?
    public let onResizeChanged: (@MainActor (_ startLocation: CGPoint, _ currentLocation: CGPoint) -> Void)?
    public let onResizeEnded: (@MainActor () -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isResizeHandleHovered = false

    public init(
        currentSize: ControlCenterTileSize,
        supportedSizes: [ControlCenterTileSize],
        gridCoordinateSpaceName: String = "controlCenterGrid",
        isDragging: Bool = false,
        isResizing: Bool = false,
        canMoveBackward: Bool,
        canMoveForward: Bool,
        removeTooltip: String,
        cycleSizeTooltip: String,
        onRemove: @escaping @MainActor () -> Void,
        onCycleSize: @escaping @MainActor () -> Void,
        onMoveBackward: @escaping @MainActor () -> Void,
        onMoveForward: @escaping @MainActor () -> Void,
        onDragChanged: (@MainActor (_ startLocation: CGPoint, _ currentLocation: CGPoint) -> Void)? = nil,
        onDragEnded: (@MainActor () -> Void)? = nil,
        onResizeChanged: (@MainActor (_ startLocation: CGPoint, _ currentLocation: CGPoint) -> Void)? = nil,
        onResizeEnded: (@MainActor () -> Void)? = nil
    ) {
        self.currentSize = currentSize
        self.supportedSizes = supportedSizes
        self.gridCoordinateSpaceName = gridCoordinateSpaceName
        self.isDragging = isDragging
        self.isResizing = isResizing
        self.canMoveBackward = canMoveBackward
        self.canMoveForward = canMoveForward
        self.removeTooltip = removeTooltip
        self.cycleSizeTooltip = cycleSizeTooltip
        self.onRemove = onRemove
        self.onCycleSize = onCycleSize
        self.onMoveBackward = onMoveBackward
        self.onMoveForward = onMoveForward
        self.onDragChanged = onDragChanged
        self.onDragEnded = onDragEnded
        self.onResizeChanged = onResizeChanged
        self.onResizeEnded = onResizeEnded
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let resolvedAccent: JadeMaterial = accentMaterial == .obsidianGold ? .imperialEmerald : accentMaterial
        let accentSpec = resolvedAccent.resolvedSpec(for: colorScheme)
        let chipBg = isDark
            ? Color(red: 0.14, green: 0.22, blue: 0.20).opacity(0.95)
            : Color.white.opacity(0.96)
        let isCircle = currentSize == .small1x1

        ZStack {
            // Whole-tile drag surface (sits behind remove & resize handles so body drag reorders smoothly).
            Group {
                if isCircle {
                    Circle().fill(Color.clear).frame(width: 64, height: 64)
                } else {
                    RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.clear)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .named(gridCoordinateSpaceName))
                    .onChanged { value in
                        onDragChanged?(value.startLocation, value.location)
                    }
                    .onEnded { _ in
                        onDragEnded?()
                    }
            )
            .jadeCursor(isDragging ? .grabbing : .automatic)

            // Top-left cinnabar remove badge + bottom-right curved corner stretch handle.
            VStack {
                HStack {
                    Button(action: onRemove) {
                        ZStack {
                            JadeGemSurface(shape: Circle(), material: .cinnabarRed)
                            JadeIcon(name: .minus, size: 9.0, style: .engraved, monochromeColor: .white)
                        }
                        .frame(width: 19, height: 19)
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                    .jadeTooltip(removeTooltip)
                    .offset(x: isCircle ? -1 : -3, y: -3)

                    Spacer(minLength: 0)
                }

                Spacer(minLength: 0)

                if supportedSizes.count > 1 {
                    HStack(spacing: 4) {
                        Spacer(minLength: 0)

                        if isResizing || isResizeHandleHovered {
                            Text(currentSize.shortGridLabel)
                                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(isResizing ? accentSpec.foreground : JadePalette.deep)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule().fill(isResizing ? accentSpec.body : chipBg)
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        isResizing ? accentSpec.crown.opacity(0.6) : JadePalette.deep.opacity(0.24),
                                        lineWidth: 0.75
                                    )
                                )
                                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        }

                        // Sculpted curved corner stretch handle (drag to resize live, tap to cycle size).
                        ZStack {
                            JadeCornerResizeArcShape()
                                .stroke(
                                    (isResizing || isResizeHandleHovered)
                                        ? (isDark ? accentSpec.crown : accentSpec.body)
                                        : (isDark ? Color.white.opacity(0.62) : JadePalette.deep.opacity(0.54)),
                                    style: StrokeStyle(lineWidth: isResizing ? 3.4 : 2.8, lineCap: .round)
                                )
                                .shadow(
                                    color: (isDark ? Color.black : JadePalette.deep).opacity(0.22),
                                    radius: 2,
                                    y: 1
                                )
                        }
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                        .onHover { isResizeHandleHovered = $0 }
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named(gridCoordinateSpaceName))
                                .onChanged { value in
                                    let dist = hypot(
                                        value.location.x - value.startLocation.x,
                                        value.location.y - value.startLocation.y
                                    )
                                    if dist >= 4 || isResizing {
                                        onResizeChanged?(value.startLocation, value.location)
                                    }
                                }
                                .onEnded { value in
                                    let dist = hypot(
                                        value.location.x - value.startLocation.x,
                                        value.location.y - value.startLocation.y
                                    )
                                    if dist < 4 && !isResizing {
                                        onCycleSize()
                                    } else {
                                        onResizeEnded?()
                                    }
                                }
                        )
                        .jadeTooltip(cycleSizeTooltip)
                        .offset(
                            x: isCircle ? -3 : (currentSize == .pill2x1 ? 0 : 2),
                            y: isCircle ? 2 : (currentSize == .pill2x1 ? 0 : 2)
                        )
                    }
                    .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isResizeHandleHovered)
                    .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isResizing)
                }
            }
        }
        .accessibilityAction(named: removeTooltip) { onRemove() }
        .accessibilityAction(named: cycleSizeTooltip) {
            if supportedSizes.count > 1 { onCycleSize() }
        }
        .accessibilityAction(named: "Move Backward") {
            if canMoveBackward { onMoveBackward() }
        }
        .accessibilityAction(named: "Move Forward") {
            if canMoveForward { onMoveForward() }
        }
    }
}

// MARK: - Deterministic 4-Column Control Center Grid Canvas

public struct JadeControlCenterGridCanvas<TileContent: View, TileOverlay: View>: View {
    public let solution: ControlCenterGridSolution
    public let coordinateSpaceName: String
    public let activeDraggingControlID: String?
    public let activeDraggingOffset: CGSize
    public let activeResizingControlID: String?
    public let activeResizePreviewSize: CGSize?
    public let showsTileOverlays: Bool
    @ViewBuilder public let tileContent: (ControlCenterPlacedTile, Int) -> TileContent
    @ViewBuilder public let tileOverlay: (ControlCenterPlacedTile, Int) -> TileOverlay

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        solution: ControlCenterGridSolution,
        coordinateSpaceName: String = "controlCenterGrid",
        activeDraggingControlID: String? = nil,
        activeDraggingOffset: CGSize = .zero,
        activeResizingControlID: String? = nil,
        activeResizePreviewSize: CGSize? = nil,
        showsTileOverlays: Bool = true,
        @ViewBuilder tileContent: @escaping (ControlCenterPlacedTile, Int) -> TileContent,
        @ViewBuilder tileOverlay: @escaping (ControlCenterPlacedTile, Int) -> TileOverlay
    ) {
        self.solution = solution
        self.coordinateSpaceName = coordinateSpaceName
        self.activeDraggingControlID = activeDraggingControlID
        self.activeDraggingOffset = activeDraggingOffset
        self.activeResizingControlID = activeResizingControlID
        self.activeResizePreviewSize = activeResizePreviewSize
        self.showsTileOverlays = showsTileOverlays
        self.tileContent = tileContent
        self.tileOverlay = tileOverlay
    }

    public init(
        solution: ControlCenterGridSolution,
        coordinateSpaceName: String = "controlCenterGrid",
        activeDraggingControlID: String? = nil,
        activeDraggingOffset: CGSize = .zero,
        activeResizingControlID: String? = nil,
        activeResizePreviewSize: CGSize? = nil,
        @ViewBuilder tileContent: @escaping (ControlCenterPlacedTile, Int) -> TileContent
    ) where TileOverlay == EmptyView {
        self.init(
            solution: solution,
            coordinateSpaceName: coordinateSpaceName,
            activeDraggingControlID: activeDraggingControlID,
            activeDraggingOffset: activeDraggingOffset,
            activeResizingControlID: activeResizingControlID,
            activeResizePreviewSize: activeResizePreviewSize,
            showsTileOverlays: false,
            tileContent: tileContent,
            tileOverlay: { _, _ in EmptyView() }
        )
    }

    public var body: some View {
        let resolvedAccent: JadeMaterial = accentMaterial == .obsidianGold ? .imperialEmerald : accentMaterial
        let accentSpec = resolvedAccent.resolvedSpec(for: colorScheme)
        let spatialAnim = JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion)
        let canvasWidth = CGFloat(solution.contentWidth)
        let canvasHeight = max(1, CGFloat(solution.contentHeight))

        ZStack(alignment: .topLeading) {
            // Layer 1: Sculpted 3D Jade tiles positioned deterministically on the 4-column grid.
            ZStack(alignment: .topLeading) {
                ForEach(Array(solution.tiles.enumerated()), id: \.element.id) { index, tile in
                    let isDragged = activeDraggingControlID == tile.placement.controlID
                    let isResized = activeResizingControlID == tile.placement.controlID
                    let tileWidth = CGFloat(tile.rect.width)
                    let tileHeight = CGFloat(tile.rect.height)

                    tileContent(tile, index)
                        .frame(width: tileWidth, height: tileHeight)
                        .scaleEffect(isDragged ? 1.045 : 1.0)
                        .shadow(
                            color: isDragged
                                ? (colorScheme == .dark ? Color.black.opacity(0.45) : JadePalette.deep.opacity(0.22))
                                : .clear,
                            radius: isDragged ? 14 : 0,
                            y: isDragged ? 6 : 0
                        )
                        .offset(
                            x: CGFloat(tile.rect.x) + (isDragged ? activeDraggingOffset.width : 0),
                            y: CGFloat(tile.rect.y) + (isDragged ? activeDraggingOffset.height : 0)
                        )
                        .zIndex(isDragged ? 50 : (isResized ? 40 : 1))
                        .animation(isDragged ? nil : spatialAnim, value: tile.rect)
                        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isDragged)
                }
            }
            .frame(width: canvasWidth, height: canvasHeight, alignment: .topLeading)

            // Layer 2: Edit mode chrome (`-` badge, drag hit target, curved corner stretch handle,
            // and elastic dashed resize preview) rendered cleanly above all tiles.
            if showsTileOverlays || activeResizePreviewSize != nil {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(solution.tiles.enumerated()), id: \.element.id) { index, tile in
                        let isDragged = activeDraggingControlID == tile.placement.controlID
                        let isResized = activeResizingControlID == tile.placement.controlID
                        let previewSize = isResized ? activeResizePreviewSize : nil
                        let tileWidth = CGFloat(tile.rect.width)
                        let tileHeight = CGFloat(tile.rect.height)

                        ZStack(alignment: .topLeading) {
                            if let previewSize {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(accentSpec.crown.opacity(colorScheme == .dark ? 0.14 : 0.12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .strokeBorder(
                                                accentSpec.body.opacity(0.65),
                                                style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                                            )
                                    )
                                    .frame(width: previewSize.width, height: previewSize.height)
                                    .allowsHitTesting(false)
                            }

                            if showsTileOverlays {
                                tileOverlay(tile, index)
                                    .frame(width: tileWidth, height: tileHeight)
                            }
                        }
                        .scaleEffect(isDragged ? 1.045 : 1.0)
                        .offset(
                            x: CGFloat(tile.rect.x) + (isDragged ? activeDraggingOffset.width : 0),
                            y: CGFloat(tile.rect.y) + (isDragged ? activeDraggingOffset.height : 0)
                        )
                        .zIndex(isDragged ? 50 : (isResized ? 40 : 1))
                        .animation(isDragged ? nil : spatialAnim, value: tile.rect)
                        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isDragged)
                    }
                }
                .frame(width: canvasWidth, height: canvasHeight, alignment: .topLeading)
            }
        }
        .frame(width: canvasWidth, height: canvasHeight, alignment: .topLeading)
        .coordinateSpace(name: coordinateSpaceName)
    }
}
