import Foundation
import SwiftUI

/// Obsidian-celadon quick-action tile inside Weave Island (`PROTO-ISL-01` ⑤).
/// Uses crisp translucent obsidian surfaces (never light `.glassEffect` haze on top of `#0B1714`).
public struct IslandActionTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    private let title: String
    private let systemIcon: WeaveSystemIcon?
    private let featureIcon: WeaveFeatureIcon?
    private let shortcutHint: String?
    private let badgeText: String?
    private let action: @MainActor () -> Void

    public init(
        title: String,
        systemIcon: WeaveSystemIcon? = nil,
        featureIcon: WeaveFeatureIcon? = nil,
        shortcutHint: String? = nil,
        badgeText: String? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.systemIcon = systemIcon
        self.featureIcon = featureIcon
        self.shortcutHint = shortcutHint
        self.badgeText = badgeText
        self.action = action
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
        let sublabel = badgeText ?? shortcutHint
        Button(action: action) {
            HStack(spacing: 8) {
                Group {
                    if let featureIcon {
                        WeaveIcons.feature(featureIcon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 16, height: 16)
                    } else if let systemIcon {
                        WeaveIcons.system(systemIcon)
                            .font(.system(size: 15, weight: .medium))
                    }
                }
                .foregroundStyle(WeaveColorToken.jadePrimary.color)
                .frame(width: 24, height: 24)
                .background(WeaveColorToken.jadePrimary.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(WeaveTypography.compactLabel.font.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.95))
                        .lineLimit(1)

                    if let sublabel, !sublabel.isEmpty {
                        Text(sublabel)
                            .font(.system(size: 10, weight: .regular).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.56))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background(
                shape.fill(
                    isHovering
                        ? WeaveColorToken.jadePrimary.color.opacity(0.16)
                        : Color.white.opacity(0.065)
                )
            )
            .overlay(
                shape.strokeBorder(
                    isHovering
                        ? WeaveColorToken.jadePrimary.color.opacity(0.55)
                        : Color.white.opacity(0.10),
                    lineWidth: 1
                )
            )
        }
        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
        .onHover { hovering in
            if reduceMotion {
                isHovering = hovering
            } else {
                withAnimation(.easeOut(duration: 0.14)) {
                    isHovering = hovering
                }
            }
        }
    }
}

public struct TaskProgressDisplayModel: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let state: TaskState
    /// Clamped to `0...1` when present; `nil` represents an indeterminate progress bar.
    public let progress: Double?
    public let isCancellable: Bool
    public let errorSummary: String?

    public init(
        id: UUID,
        title: String,
        state: TaskState,
        progress: Double? = nil,
        isCancellable: Bool = true,
        errorSummary: String? = nil
    ) {
        self.id = id
        self.title = title
        self.state = state
        self.progress = progress.map { min(1.0, max(0.0, $0)) }
        self.isCancellable = isCancellable
        self.errorSummary = errorSummary
    }

    public init(record: TaskRecord, title: String) {
        self.init(
            id: record.id,
            title: title,
            state: record.state,
            progress: record.progress,
            isCancellable: record.isCancellable,
            errorSummary: record.errorSummary
        )
    }

    public var percentageText: String? {
        guard let progress else { return nil }
        return "\(Int((progress * 100).rounded()))%"
    }

    public var showsCancelButton: Bool {
        !state.isTerminal && isCancellable
    }

    public var showsRetryButton: Bool {
        state == .failed
    }

    public var badgeKind: StatusBadge.Kind {
        switch state {
        case .queued, .running: .running
        case .succeeded: .succeeded
        case .failed: .error
        case .cancelled: .paused
        }
    }
}

/// Task progress row (`TaskProgressRow`, DESIGN_SYSTEM.md section 8, item 8).
public struct TaskProgressRow: View {
    private let model: TaskProgressDisplayModel
    private let statusText: String
    private let cancelTitle: String
    private let retryTitle: String
    private let onCancel: (@MainActor () -> Void)?
    private let onRetry: (@MainActor () -> Void)?

    public init(
        model: TaskProgressDisplayModel,
        statusText: String,
        cancelTitle: String,
        retryTitle: String,
        onCancel: @escaping @MainActor () -> Void = {},
        onRetry: @escaping @MainActor () -> Void = {}
    ) {
        self.model = model
        self.statusText = statusText
        self.cancelTitle = cancelTitle
        self.retryTitle = retryTitle
        self.onCancel = onCancel
        self.onRetry = onRetry
    }

    /// Actions are rendered only when the host can actually perform them.
    public init(
        model: TaskProgressDisplayModel, statusText: String, cancelTitle: String, retryTitle: String,
        cancelAction: (@MainActor () -> Void)?, retryAction: (@MainActor () -> Void)?
    ) {
        self.model = model
        self.statusText = statusText
        self.cancelTitle = cancelTitle
        self.retryTitle = retryTitle
        self.onCancel = cancelAction
        self.onRetry = retryAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                Text(model.title)
                    .font(WeaveTypography.body.font.weight(.medium))
                    .foregroundStyle(WeaveColorToken.textPrimary.color)
                    .lineLimit(1)

                Spacer()

                if let percentageText = model.percentageText {
                    Text(percentageText)
                        .font(WeaveTypography.compactLabel.monospacedDigitFont)
                        .foregroundStyle(WeaveColorToken.textSecondary.color)
                }

                StatusBadge(kind: model.badgeKind, text: statusText)
            }

            if !model.state.isTerminal {
                if let progress = model.progress {
                    ProgressView(value: progress, total: 1.0)
                        .tint(WeaveColorToken.jadePrimary.color)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(WeaveColorToken.jadePrimary.color)
                }
            }

            if let errorSummary = model.errorSummary, model.state == .failed {
                Text(errorSummary)
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(WeaveColorToken.stateError.color)
            }

            if (model.showsCancelButton && onCancel != nil) || (model.showsRetryButton && onRetry != nil) {
                HStack {
                    Spacer()
                    if model.showsCancelButton, let onCancel {
                        JadeButton(cancelTitle, variant: .quiet, action: onCancel)
                    }
                    if model.showsRetryButton, let onRetry {
                        JadeButton(retryTitle, systemIcon: .flowRepeat, variant: .secondary, action: onRetry)
                    }
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.sm.rawValue))
        .weaveSolidCard(radius: .sm, selected: false)
    }
}
