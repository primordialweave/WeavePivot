import SwiftUI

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

/// Capsule actions use solid surfaces by default. Floating toolbars can opt into Liquid Glass.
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
    private let systemIcon: WeaveSystemIcon?
    private let shortcutHint: String?
    private let variant: Variant
    private let surfaceStyle: SurfaceStyle
    private let isLoading: Bool
    private let action: @MainActor () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        self.systemIcon = systemIcon
        self.shortcutHint = shortcutHint
        self.variant = variant
        self.surfaceStyle = surfaceStyle
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            styledLabel {
                HStack(spacing: 6) {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else if let systemIcon {
                        WeaveIcons.system(systemIcon)
                            .font(.system(size: 12.5, weight: variant == .primary ? .semibold : .medium))
                    }
                    if !title.isEmpty {
                        Text(title)
                            .font(WeaveTypography.caption.font.weight(variant == .primary ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    if let shortcutHint, !shortcutHint.isEmpty {
                        WeaveKeycapBadge(shortcutHint, tone: shortcutTone)
                    }
                }
                .foregroundStyle(foregroundColor)
                .padding(.horizontal, title.isEmpty ? 9 : 13)
                .frame(minWidth: 30, minHeight: 32)
                .opacity(isEnabled && !isLoading ? 1 : 0.48)
            }
        }
        .buttonStyle(WeavePressableButtonStyle())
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
            surfaceStyle == .solid ? WeaveColorToken.surfaceCanvas.color : Color.primary
        case .secondary:
            Color.primary
        case .quiet:
            isHovering && isEnabled ? Color.primary : Color.secondary
        case .destructive:
            isEnabled ? WeaveColorToken.accentSeal.color : Color.secondary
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

        if variant == .quiet {
            label()
                .background(highlighted ? Color.primary.opacity(0.07) : .clear, in: shape)
                .contentShape(shape)
        } else if surfaceStyle == .glass {
            label()
                .weaveGlassSurface(in: shape, tinted: variant == .primary, interactive: true)
        } else if variant == .primary {
            label()
                .background(WeaveColorToken.jadeDeep.color.opacity(highlighted ? 0.88 : 1), in: shape)
        } else {
            label()
                .background(
                    highlighted ? WeaveColorToken.surfacePanelSubtle.color : WeaveColorToken.surfaceCard.color,
                    in: shape
                )
                .overlay(shape.strokeBorder(WeaveColorToken.borderSoft.color, lineWidth: 1).allowsHitTesting(false))
        }
    }
}

/// Dual-encoded semantic status badge (DESIGN_SYSTEM.md section 8, item 9).
/// Never communicates status by colour alone: every kind pairs a verified SF Symbol with text.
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
    }

    private let kind: Kind
    private let text: String

    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }

    public var body: some View {
        HStack(spacing: 5) {
            WeaveIcons.system(kind.symbolName, fallback: kind.fallbackSymbolName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(kind == .info ? Color.secondary : kind.colorToken.color)
            Text(text)
                .font(WeaveTypography.compactLabel.monospacedDigitFont)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 3.5)
        .weaveGlassSurface(in: Capsule(), tinted: false, interactive: false)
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
