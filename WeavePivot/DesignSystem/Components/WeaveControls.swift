import SwiftUI

/// Primary / secondary / quiet / destructive native button (DESIGN_SYSTEM.md section 8, item 1).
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
    private let variant: Variant
    private let surfaceStyle: SurfaceStyle
    private let isLoading: Bool
    private let action: @MainActor () -> Void

    @Environment(\.isEnabled) private var isEnabled

    public init(
        _ title: String,
        systemIcon: WeaveSystemIcon? = nil,
        variant: Variant = .secondary,
        surfaceStyle: SurfaceStyle = .solid,
        isLoading: Bool = false,
        action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.systemIcon = systemIcon
        self.variant = variant
        self.surfaceStyle = surfaceStyle
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else if let systemIcon {
                    WeaveIcons.system(systemIcon)
                        .font(.system(size: 13, weight: .medium))
                }
                Text(title)
                    .font(WeaveTypography.caption.font.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, CGFloat(WeaveSpacing.sm.rawValue))
            .frame(minWidth: 28, minHeight: 28)
            .background(backgroundView)
            .opacity(isEnabled && !isLoading ? 1.0 : 0.55)
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
    }

    private var foregroundColor: Color {
        switch variant {
        case .primary:
            WeaveColorToken.textInkAccent.color
        case .secondary:
            WeaveColorToken.textPrimary.color
        case .quiet:
            WeaveColorToken.jadeDeep.color
        case .destructive:
            WeaveColorToken.stateError.color
        }
    }

    @ViewBuilder
    private var backgroundView: some View {
        let shape = RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.xs.value), style: .continuous)
        if surfaceStyle == .glass {
            Color.clear
                .weaveGlassSurface(in: shape, tinted: variant == .primary, interactive: true)
        } else {
            switch variant {
            case .primary:
                shape.fill(WeaveColorToken.jadePrimary.color)
            case .secondary:
                shape
                    .fill(WeaveColorToken.surfacePanelSubtle.color)
                    .overlay(shape.strokeBorder(WeaveColorToken.borderSoft.color, lineWidth: 1))
            case .quiet:
                shape.fill(Color.clear)
            case .destructive:
                shape
                    .fill(WeaveColorToken.surfaceCard.color)
                    .overlay(shape.strokeBorder(WeaveColorToken.stateError.color.opacity(0.6), lineWidth: 1))
            }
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
        HStack(spacing: CGFloat(WeaveSpacing.xxs.rawValue)) {
            WeaveIcons.system(kind.symbolName, fallback: kind.fallbackSymbolName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(kind.colorToken.color)
            Text(text)
                .font(WeaveTypography.compactLabel.monospacedDigitFont)
                .foregroundStyle(WeaveColorToken.textPrimary.color)
                .lineLimit(1)
        }
        .padding(.horizontal, CGFloat(WeaveSpacing.xs.rawValue))
        .padding(.vertical, CGFloat(WeaveSpacing.xxs.rawValue))
        .background(WeaveColorToken.surfacePanelSubtle.color, in: Capsule())
        .overlay(Capsule().strokeBorder(WeaveColorToken.borderSoft.color, lineWidth: 1))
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

/// Layer 1 horizontal Liquid Glass capsule filter group (DESIGN_SYSTEM.md section 8, item 2).
public struct FilterChipBar<ID: Hashable & Sendable>: View {
    private let items: [FilterChipItem<ID>]
    @Binding private var selection: ID

    public init(items: [FilterChipItem<ID>], selection: Binding<ID>) {
        self.items = items
        self._selection = selection
    }

    public var body: some View {
        WeaveGlassGroup(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                ForEach(items) { item in
                    let isSelected = (item.id == selection)
                    Button {
                        selection = item.id
                    } label: {
                        HStack(spacing: CGFloat(WeaveSpacing.xxs.rawValue)) {
                            if isSelected {
                                WeaveIcons.system(.flowSuccess)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                            }
                            Text(item.title)
                                .font(WeaveTypography.caption.font.weight(isSelected ? .semibold : .regular))
                                .foregroundStyle(WeaveColorToken.textPrimary.color)
                                .lineLimit(1)
                            if let count = item.count {
                                Text("\(count)")
                                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
                                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                            }
                        }
                        .padding(.horizontal, CGFloat(WeaveSpacing.sm.rawValue))
                        .frame(minHeight: 28)
                        .weaveGlassSurface(in: Capsule(), tinted: isSelected, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }
}
