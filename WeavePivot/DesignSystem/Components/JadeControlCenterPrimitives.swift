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
        let resolvedMaterial: JadeMaterial = activeMaterial == .obsidianGold ? .imperialEmerald : activeMaterial
        if isActive && tintShellWhenActive {
            if prominentActiveGem {
                JadeGemSurface(
                    shape: shape,
                    material: resolvedMaterial,
                    hovered: isHovered,
                    pressed: isPressed
                )
            } else {
                JadeStoneSurface(
                    shape: shape,
                    spec: resolvedMaterial.resolvedSoftSelectionSpec(for: colorScheme),
                    hovered: isHovered,
                    pressed: isPressed,
                    elevation: elevation + 0.08
                )
            }
        } else {
            JadeStoneSurface(
                shape: shape,
                material: .muttonFatWhite,
                hovered: isHovered,
                pressed: isPressed,
                elevation: elevation
            )
        }
    }
}

// MARK: - Circular Jade Icon Orb (`38 pt` inside `2×1` pills)

public struct JadeControlIconOrb: View {
    public let iconName: JadeIconName
    public let isActive: Bool
    public let material: JadeMaterial
    public let diameter: CGFloat
    public let iconSize: CGFloat

    @Environment(\.colorScheme) private var colorScheme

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
        let resolvedMaterial: JadeMaterial = material == .obsidianGold ? .imperialEmerald : material
        let isDark = colorScheme == .dark
        let activeSpec = resolvedMaterial.resolvedSpec(for: colorScheme)

        ZStack {
            if isActive {
                JadeGemSurface(shape: Circle(), material: resolvedMaterial)
                    .shadow(color: activeSpec.body.opacity(isDark ? 0.34 : 0.22), radius: 4, y: 1.5)
            } else {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: isDark
                                ? [Color.white.opacity(0.11), Color.white.opacity(0.055)]
                                : [JadePalette.deep.opacity(0.10), JadePalette.deep.opacity(0.055)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                isDark ? Color.white.opacity(0.12) : JadePalette.deep.opacity(0.14),
                                lineWidth: 0.75
                            )
                    )
            }

            JadeIcon(
                name: iconName,
                size: iconSize,
                style: isActive ? .engraved : .duoJade,
                material: resolvedMaterial,
                monochromeColor: isActive ? activeSpec.foreground : nil,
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

    /// Pure sculpted `64 pt` icon-only Liquid Celadon circle (`方案 A`, matching macOS 26 Control Center).
    /// Full title and live status surface cleanly via the Jade hover tooltip and VoiceOver.
    private var compact1x1Tile: some View {
        let shape = Circle()
        let resolvedMaterial: JadeMaterial = activeMaterial == .obsidianGold ? .imperialEmerald : activeMaterial
        let activeSpec = resolvedMaterial.resolvedSpec(for: colorScheme)
        let isDark = colorScheme == .dark
        let tooltipText: String = {
            if let subtitle, !subtitle.isEmpty {
                return "\(title) · \(subtitle)"
            }
            return title
        }()

        return ZStack {
            Button(action: {
                guard isEnabled else { return }
                action()
            }) {
                ZStack {
                    JadeControlTileSurface(
                        shape: shape,
                        isActive: isActive,
                        tintShellWhenActive: true,
                        prominentActiveGem: true,
                        activeMaterial: resolvedMaterial,
                        isHovered: isHovered,
                        isPressed: isPressed,
                        elevation: 0.72
                    )

                    JadeIcon(
                        name: isMistRedacted ? .mistVeil : iconName,
                        size: 24,
                        style: isActive ? .engraved : .duoJade,
                        material: resolvedMaterial,
                        monochromeColor: isActive ? activeSpec.foreground : nil,
                        active: isActive
                    )
                }
                .frame(width: 64, height: 64)
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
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
                            JadeStoneSurface(shape: Circle(), material: .muttonFatWhite, elevation: 0.45)
                            JadeIcon(
                                name: .chevronRight,
                                size: 8.5,
                                style: .engraved,
                                monochromeColor: isDark ? JadePalette.ink : JadePalette.deep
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

    /// Sleek `158 × 64 pt` Liquid Celadon capsule pill.
    /// When `showsChevron` + `onDrillDown` are present, tapping the left circular orb runs the instant primary action
    /// while tapping the text area smoothly opens the inline drill-down sub-panel (maximizing readable text width).
    private var pill2x1Tile: some View {
        let shape = Capsule(style: .continuous)
        let resolvedMaterial: JadeMaterial = activeMaterial == .obsidianGold ? .imperialEmerald : activeMaterial
        let isDark = colorScheme == .dark
        let hasBodyDrillDown = showsChevron && onDrillDown != nil

        return HStack(spacing: 9) {
            Button(action: {
                guard isEnabled else { return }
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
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(JadePalette.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 10.5, weight: .regular))
                                .foregroundStyle(isActive ? JadePalette.deep : JadePalette.secondaryInk)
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
                            monochromeColor: isHovered
                                ? (isDark ? JadePalette.ink : JadePalette.deep)
                                : JadePalette.muted.opacity(0.75)
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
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
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let isDark = colorScheme == .dark
        let resolvedMaterial: JadeMaterial = activeMaterial == .obsidianGold ? .imperialEmerald : activeMaterial
        let activeSpec = resolvedMaterial.resolvedSpec(for: colorScheme)
        let percentLabel = displayValue ?? "\(Int((effectiveValue * 100).rounded()))%"

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(percentLabel)
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(JadePalette.secondaryInk)
            }

            GeometryReader { proxy in
                let trackHeight: CGFloat = 22
                let width = max(trackHeight, proxy.size.width)
                let fillWidth = max(trackHeight, width * CGFloat(effectiveValue))
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(
                            isDark
                                ? Color.black.opacity(reduceTransparency ? 0.55 : 0.34)
                                : JadePalette.deep.opacity(0.11)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    isDark ? Color.white.opacity(0.10) : JadePalette.deep.opacity(0.14),
                                    lineWidth: 0.7
                                )
                        )

                    JadeGemSurface(shape: Capsule(style: .continuous), material: resolvedMaterial)
                        .frame(width: fillWidth, height: trackHeight)

                    // Sculpted mutton-fat jade cabochon thumb anchored at fill edge
                    Circle()
                        .fill(Color.white.opacity(isDark ? 0.94 : 0.99))
                        .overlay(Circle().strokeBorder(JadePalette.deep.opacity(0.16), lineWidth: 0.6))
                        .shadow(color: Color.black.opacity(0.18), radius: 2, y: 1)
                        .frame(width: trackHeight - 4, height: trackHeight - 4)
                        .offset(x: fillWidth - trackHeight + 2)

                    HStack {
                        JadeIcon(
                            name: minIcon,
                            size: 11.5,
                            style: .engraved,
                            monochromeColor: effectiveValue > 0.14 ? activeSpec.foreground : JadePalette.secondaryInk
                        )
                        .padding(.leading, 6.5)
                        Spacer(minLength: 0)
                        JadeIcon(
                            name: maxIcon,
                            size: 11.5,
                            style: .engraved,
                            monochromeColor: effectiveValue > 0.86 ? activeSpec.foreground : JadePalette.secondaryInk
                        )
                        .padding(.trailing, 6.5)
                    }
                    .allowsHitTesting(false)
                }
                .frame(height: trackHeight)
                .contentShape(Capsule(style: .continuous))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            guard isEnabled else { return }
                            let fraction = min(1.0, max(0.0, Double(gesture.location.x / width)))
                            localDragValue = fraction
                            onChanged(fraction)
                        }
                        .onEnded { gesture in
                            guard isEnabled else { return }
                            let fraction = min(1.0, max(0.0, Double(gesture.location.x / width)))
                            localDragValue = nil
                            onChanged(fraction)
                        }
                )
            }
            .frame(height: 22)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            JadeControlTileSurface(
                shape: shape,
                isActive: false,
                activeMaterial: resolvedMaterial,
                isHovered: isHovered,
                elevation: 0.72
            )
        }
        .opacity(isEnabled ? 1.0 : 0.54)
        .onHover { isHovered = $0 }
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
    public let isMistRedacted: Bool
    public let mistTitle: String
    @ViewBuilder public let content: () -> Content

    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @State private var isHovered = false

    public init(
        isMistRedacted: Bool = false,
        mistTitle: String = "",
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.isMistRedacted = isMistRedacted
        self.mistTitle = mistTitle
        self.content = content
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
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
                        VStack(spacing: 6) {
                            JadeIcon(name: .mistVeil, size: 22, style: .duoJade, material: .blueWater)
                            if !mistTitle.isEmpty {
                                Text(mistTitle)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(JadePalette.secondaryInk)
                                    .lineLimit(1)
                            }
                        }
                        .padding(12)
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
