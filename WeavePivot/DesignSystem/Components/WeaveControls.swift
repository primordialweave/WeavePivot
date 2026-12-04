import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Tactile press-scale button style following Emil Kowalski's craft rules and ADR-012:
/// - Scales cleanly to `0.97` over `120 ms` `easeOut` when pressed and enabled.
/// - Degrades to subtle opacity dim under Reduce Motion; never animates disabled controls.
public struct WeavePressableButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    private let pressedScale: CGFloat

    public init(pressedScale: CGFloat = 0.97) {
        self.pressedScale = pressedScale
    }

    public func makeBody(configuration: Configuration) -> some View {
        let shouldScale = isEnabled && !reduceMotion && configuration.isPressed
        let shouldDim = isEnabled && reduceMotion && configuration.isPressed
        configuration.label
            .scaleEffect(shouldScale ? pressedScale : 1.0)
            .opacity(shouldDim ? 0.84 : 1.0)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.12),
                value: configuration.isPressed
            )
    }
}

/// Crisp monospaced keycap badge (`⌘F`, `⇧⌘6`, `⌘1`, `⎋`) matching `PROTO-DESK-01` / `PROTO-ISL-01`.
public struct WeaveKeycapBadge: View {
    public enum Tone: Sendable {
        case standard
        case onPrimary
        case onDark
        case onSolidPrimary
    }

    private let text: String
    private let tone: Tone

    public init(_ text: String, tone: Tone = .standard) {
        self.text = text
        self.tone = tone
    }

    public var body: some View {
        let fg: Color = switch tone {
        case .standard: Color.secondary
        case .onPrimary: Color.primary.opacity(0.72)
        case .onDark: Color.white.opacity(0.75)
        case .onSolidPrimary: WeaveColorToken.surfaceCanvas.color
        }
        let bg: Color = switch tone {
        case .standard: Color.primary.opacity(0.05)
        case .onPrimary: Color.primary.opacity(0.08)
        case .onDark: Color.white.opacity(0.11)
        case .onSolidPrimary: WeaveColorToken.surfaceCanvas.color.opacity(0.13)
        }
        let stroke: Color = switch tone {
        case .standard: Color.primary.opacity(0.10)
        case .onPrimary: Color.primary.opacity(0.12)
        case .onDark: Color.white.opacity(0.16)
        case .onSolidPrimary: WeaveColorToken.surfaceCanvas.color.opacity(0.19)
        }
        Text(text)
            .font(WeaveTypography.compactLabel.monospacedDigitFont)
            .foregroundStyle(fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(stroke, lineWidth: 0.5)
            )
            .lineLimit(1)
    }
}

/// Capsule actions sculpted in the Liquid Celadon Jade stone system (`primary` / `secondary` / `quiet` / `destructive`).
public struct JadeButton: View {
    public enum Variant: Sendable, CaseIterable {
        case primary
        case secondary
        case quiet
        case destructive
    }

    public enum SurfaceStyle: Sendable {
        case solid
        case glass
    }

    private let title: String
    private let iconName: JadeIconName?
    private let shortcutHint: String?
    private let variant: Variant
    private let surfaceStyle: SurfaceStyle
    private let isLoading: Bool
    private let action: @MainActor () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @State private var isHovering = false

    public init(
        _ title: String,
        systemIcon: WeaveSystemIcon? = nil,
        shortcutHint: String? = nil,
        variant: Variant = .secondary,
        surfaceStyle: SurfaceStyle = .solid,
        isLoading: Bool = false,
        action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.iconName = systemIcon?.jadeIcon
        self.shortcutHint = shortcutHint
        self.variant = variant
        self.surfaceStyle = surfaceStyle
        self.isLoading = isLoading
        self.action = action
    }

    init(
        _ title: String,
        jadeIcon: JadeIconName,
        shortcutHint: String? = nil,
        variant: Variant = .secondary,
        surfaceStyle: SurfaceStyle = .solid,
        isLoading: Bool = false,
        action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.iconName = jadeIcon
        self.shortcutHint = shortcutHint
        self.variant = variant
        self.surfaceStyle = surfaceStyle
        self.isLoading = isLoading
        self.action = action
    }

    private var isSolidCabochon: Bool {
        (variant == .primary && surfaceStyle == .solid) || variant == .destructive
    }

    public var body: some View {
        Button(action: action) {
            styledLabel {
                HStack(spacing: 6) {
                    if isLoading {
                        JadeSpinner(size: 13.5, lineWidth: 1.8, tint: foregroundColor)
                    } else if let iconName {
                        JadeIcon(
                            name: iconName,
                            size: 16.5,
                            style: isSolidCabochon ? .engraved : .duoJade,
                            material: variant == .destructive ? .cinnabarRed : accentMaterial,
                            monochromeColor: isSolidCabochon ? foregroundColor : nil
                        )
                    }
                    if !title.isEmpty {
                        Text(title)
                            .font(.system(size: 14.5, weight: isSolidCabochon ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    if let shortcutHint, !shortcutHint.isEmpty {
                        WeaveKeycapBadge(shortcutHint, tone: shortcutTone)
                    }
                }
                .foregroundStyle(foregroundColor)
                .padding(.horizontal, title.isEmpty ? 10 : 14)
                .frame(minWidth: 32, minHeight: 34)
                .opacity(isEnabled && !isLoading ? 1 : 0.48)
                .environment(\.jadeIconHovered, isHovering && isEnabled)
            }
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .onHover { hovering in
            guard isEnabled else {
                isHovering = false
                return
            }
            if reduceMotion {
                isHovering = hovering
            } else {
                withAnimation(.easeOut(duration: 0.14)) {
                    isHovering = hovering
                }
            }
        }
        .disabled(isLoading)
    }

    private var foregroundColor: Color {
        switch variant {
        case .primary:
            surfaceStyle == .solid ? accentMaterial.resolvedSpec(for: colorScheme).foreground : JadePalette.ink
        case .secondary:
            JadePalette.ink
        case .quiet:
            isHovering && isEnabled ? JadePalette.ink : JadePalette.secondaryInk
        case .destructive:
            JadeMaterial.cinnabarRed.resolvedSpec(for: colorScheme).foreground
        }
    }

    private var shortcutTone: WeaveKeycapBadge.Tone {
        guard variant == .primary else { return .standard }
        return surfaceStyle == .solid ? .onSolidPrimary : .onPrimary
    }

    @ViewBuilder
    private func styledLabel<Label: View>(@ViewBuilder _ label: () -> Label) -> some View {
        let shape = Capsule()
        let highlighted = isHovering && isEnabled
        let softSpec = accentMaterial.resolvedSoftSelectionSpec(for: colorScheme)

        if variant == .quiet {
            label()
                .background(
                    highlighted ? softSpec.crown.opacity(0.65) : .clear,
                    in: shape
                )
                .overlay {
                    shape.strokeBorder(
                        highlighted ? softSpec.deepEdge.opacity(0.28) : .clear,
                        lineWidth: 0.85
                    )
                    .allowsHitTesting(false)
                }
                .contentShape(shape)
        } else if variant == .destructive {
            label()
                .background {
                    JadeStoneSurface(
                        shape: shape,
                        material: .cinnabarRed,
                        hovered: highlighted,
                        elevation: 0.92
                    )
                }
                .contentShape(shape)
        } else if surfaceStyle == .glass {
            label()
                .nativeJadeGlass(
                    in: shape,
                    tint: variant == .primary
                        ? softSpec.crown.opacity(0.55)
                        : JadePalette.milky.opacity(0.55),
                    interactive: true
                )
        } else if variant == .primary {
            label()
                .background {
                    JadeStoneSurface(
                        shape: shape,
                        material: accentMaterial,
                        hovered: highlighted,
                        elevation: 1.0
                    )
                }
                .contentShape(shape)
        } else {
            label()
                .background {
                    JadeStoneSurface(
                        shape: shape,
                        material: .muttonFatWhite,
                        hovered: highlighted,
                        elevation: 0.78
                    )
                }
                .contentShape(shape)
        }
    }
}

/// Dual-encoded semantic status badge (DESIGN_SYSTEM.md section 8, item 9).
/// Never communicates status by colour alone: every kind pairs a distinct Jade icon with text.
public struct StatusBadge: View {
    public enum Kind: String, CaseIterable, Sendable {
        case running
        case paused
        case succeeded
        case warning
        case error
        case missingSource
        case info

        public var symbolName: String {
            switch self {
            case .running: WeaveSystemIcon.flowStart.preferredSymbolName
            case .paused: WeaveSystemIcon.flowPause.preferredSymbolName
            case .succeeded: WeaveSystemIcon.flowSuccess.preferredSymbolName
            case .warning: WeaveSystemIcon.flowFailure.preferredSymbolName
            case .error: "xmark.octagon"
            case .missingSource: WeaveSystemIcon.flowFailure.preferredSymbolName
            case .info: "info.circle"
            }
        }

        public var fallbackSymbolName: String {
            switch self {
            case .running: WeaveSystemIcon.flowStart.fallbackSymbolName
            case .paused: WeaveSystemIcon.flowPause.fallbackSymbolName
            case .succeeded: WeaveSystemIcon.flowSuccess.fallbackSymbolName
            case .warning: WeaveSystemIcon.flowFailure.fallbackSymbolName
            case .error: "exclamationmark.circle"
            case .missingSource: WeaveSystemIcon.flowFailure.fallbackSymbolName
            case .info: "circle"
            }
        }

        public var colorToken: WeaveColorToken {
            switch self {
            case .running: .jadeDeep
            case .paused: .stateWarning
            case .succeeded: .stateSuccess
            case .warning, .missingSource: .stateWarning
            case .error: .stateError
            case .info: .stateInfo
            }
        }

        var jadeIcon: JadeIconName {
            switch self {
            case .running: .play
            case .paused: .pause
            case .succeeded: .checkCircle
            case .warning: .warning
            case .error: .errorCircle
            case .missingSource: .missingFile
            case .info: .info
            }
        }

        var jadeMaterial: JadeMaterial {
            switch self {
            case .running, .succeeded: .imperialEmerald
            case .paused, .warning, .missingSource: .amberHoney
            case .error: .cinnabarRed
            case .info: .blueWater
            }
        }
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    private let kind: Kind
    private let text: String

    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }

    public var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
        let soft = kind.jadeMaterial.resolvedSoftSelectionSpec(for: colorScheme)
        HStack(spacing: 5) {
            JadeIcon(name: kind.jadeIcon, size: 15, style: .relief, material: kind.jadeMaterial)
            Text(text)
                .font(JadeTypography.micro.monospacedDigit())
                .foregroundStyle(soft.foreground)
                .lineLimit(1)
        }
        .padding(.leading, 7)
        .padding(.trailing, 9.5)
        .padding(.vertical, 4)
        .background(
            Capsule().fill(flat ? soft.crown : soft.crown.opacity(0.88))
        )
        .overlay {
            Capsule()
                .strokeBorder(kind.jadeMaterial.spec.body.opacity(flat ? 0.55 : 0.28), lineWidth: 0.9)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .combine)
    }
}

public struct FilterChipItem<ID: Hashable & Sendable>: Identifiable, Equatable, Sendable {
    public let id: ID
    public let title: String
    public let count: Int?

    public init(id: ID, title: String, count: Int? = nil) {
        self.id = id
        self.title = title
        self.count = count
    }
}

/// Liquid Glass filter pill group (`GlassEffectContainer`):
/// Active chip uses celadon-tinted Liquid Glass while all text strictly follows `Color.primary` / `Color.secondary`.
public struct FilterChipBar<ID: Hashable & Sendable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var chipNamespace
    @State private var hoveredID: ID?

    private let items: [FilterChipItem<ID>]
    private let jadeStyle: Bool
    @Binding private var selection: ID

    public init(items: [FilterChipItem<ID>], selection: Binding<ID>, jadeStyle: Bool = false) {
        self.jadeStyle = jadeStyle
        self.items = items
        self._selection = selection
    }

    public var body: some View {
        HStack(spacing: 3) {
            ForEach(items) { item in
                let isSelected = (item.id == selection)
                let isHovered = (hoveredID == item.id)
                Button {
                    if reduceMotion {
                        selection = item.id
                    } else {
                        withAnimation(WeaveMotion.compactExpand.animation(reduceMotion: false)) {
                            selection = item.id
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(item.title)
                            .font(WeaveTypography.caption.font.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color.primary : (isHovered ? Color.primary : Color.secondary))
                            .lineLimit(1)
                        if let count = item.count {
                            Text("\(count)")
                                .font(WeaveTypography.compactLabel.monospacedDigitFont)
                                .foregroundStyle(Color.secondary)
                        }
                    }
                    .padding(.horizontal, 11)
                    .frame(minHeight: 28)
                    .background {
                        if isSelected {
                            Group {
                                if jadeStyle {
                                    JadeSelectionLozenge(radius: 14, hovered: isHovered)
                                } else {
                                    Capsule().fill(WeaveColorToken.surfacePanelSubtle.color)
                                }
                            }
                            .matchedGeometryEffect(id: "weave.filter.active", in: chipNamespace)
                        } else if isHovered {
                            Capsule()
                                .fill(Color.primary.opacity(0.05))
                        }
                    }
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
                .focusEffectDisabled()
                .onHover { hoveredID = $0 ? item.id : (hoveredID == item.id ? nil : hoveredID) }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(jadeStyle ? 3 : 0)
        .background {
            if jadeStyle {
                Color.clear.jadeSurface(.inset, radius: 18)
                    .accessibilityHidden(true)
            }
        }
    }
}
