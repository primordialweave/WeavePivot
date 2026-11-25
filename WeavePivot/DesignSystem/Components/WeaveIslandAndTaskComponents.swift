import Foundation
import SwiftUI

/// Layer 1 compact quick-action tile inside Weave Island (`IslandActionTile`, item 7).
/// Enforces pointer target >= 36 x 36 pt (DESIGN_SYSTEM.md section 5.3).
public struct IslandActionTile: View {
    private let title: String
    private let systemIcon: WeaveSystemIcon?
    private let featureIcon: WeaveFeatureIcon?
    private let shortcutHint: String?
    private let action: @MainActor () -> Void

    public init(
        title: String,
        systemIcon: WeaveSystemIcon? = nil,
        featureIcon: WeaveFeatureIcon? = nil,
        shortcutHint: String? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.systemIcon = systemIcon
        self.featureIcon = featureIcon
        self.shortcutHint = shortcutHint
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            VStack(spacing: CGFloat(WeaveSpacing.xxs.rawValue)) {
                Group {
                    if let featureIcon {
                        WeaveIcons.feature(featureIcon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 18, height: 18)
                    } else if let systemIcon {
                        WeaveIcons.system(systemIcon)
                            .font(.system(size: 16, weight: .medium))
                    }
                }
                .foregroundStyle(WeaveColorToken.jadePrimary.color)

                Text(title)
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)

                if let shortcutHint {
                    Text(shortcutHint)
                        .font(WeaveTypography.compactLabel.monospacedDigitFont)
                        .foregroundStyle(WeaveColorToken.jadePrimary.color.opacity(0.85))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, CGFloat(WeaveSpacing.xs.rawValue))
            .padding(.vertical, CGFloat(WeaveSpacing.xs.rawValue))
            .frame(minWidth: 64, minHeight: 52)
            .weaveGlassSurface(
                in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous),
                tinted: true,
                interactive: true
            )
        }
        .buttonStyle(.plain)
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
    private let onCancel: @MainActor () -> Void
    private let onRetry: @MainActor () -> Void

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

            if model.showsCancelButton || model.showsRetryButton {
                HStack {
                    Spacer()
                    if model.showsCancelButton {
                        JadeButton(cancelTitle, variant: .quiet, action: onCancel)
                    }
                    if model.showsRetryButton {
                        JadeButton(retryTitle, systemIcon: .flowRepeat, variant: .secondary, action: onRetry)
                    }
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.sm.rawValue))
        .weaveSolidCard(radius: .sm, selected: false)
    }
}
