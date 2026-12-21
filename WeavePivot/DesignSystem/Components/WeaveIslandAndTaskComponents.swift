import Foundation
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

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
    private let dismissTitle: String?
    private let onCancel: (@MainActor () -> Void)?
    private let onRetry: (@MainActor () -> Void)?
    private let onDismiss: (@MainActor () -> Void)?

    public init(
        model: TaskProgressDisplayModel,
        statusText: String,
        cancelTitle: String,
        retryTitle: String,
        onCancel: @escaping @MainActor () -> Void = {},
        onRetry: @escaping @MainActor () -> Void = {},
        dismissTitle: String? = nil,
        onDismiss: (@MainActor () -> Void)? = nil
    ) {
        self.model = model
        self.statusText = statusText
        self.cancelTitle = cancelTitle
        self.retryTitle = retryTitle
        self.dismissTitle = dismissTitle
        self.onCancel = onCancel
        self.onRetry = onRetry
        self.onDismiss = onDismiss
    }

    /// Actions are rendered only when the host can actually perform them.
    public init(
        model: TaskProgressDisplayModel, statusText: String, cancelTitle: String, retryTitle: String,
        cancelAction: (@MainActor () -> Void)?, retryAction: (@MainActor () -> Void)?,
        dismissTitle: String? = nil, dismissAction: (@MainActor () -> Void)? = nil
    ) {
        self.model = model
        self.statusText = statusText
        self.cancelTitle = cancelTitle
        self.retryTitle = retryTitle
        self.dismissTitle = dismissTitle
        self.onCancel = cancelAction
        self.onRetry = retryAction
        self.onDismiss = dismissAction
    }

    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
        let spec = accentMaterial.spec

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(model.title)
                    .font(JadeTypography.control)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)

                Spacer(minLength: 6)

                if let percentageText = model.percentageText {
                    Text(percentageText)
                        .font(JadeTypography.captionMedium.monospacedDigit())
                        .foregroundStyle(JadePalette.secondaryInk)
                }

                StatusBadge(kind: model.badgeKind, text: statusText)

                if model.state.isTerminal, let onDismiss {
                    JadeIconButton(
                        icon: .xmark,
                        title: dismissTitle ?? cancelTitle,
                        size: 24,
                        standAlone: false,
                        action: onDismiss
                    )
                }
            }

            if !model.state.isTerminal {
                if let progress = model.progress {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(flat ? JadePalette.celadonMist : JadePalette.recessedWell.opacity(0.92))
                                .overlay {
                                    Capsule().strokeBorder(JadePalette.deep.opacity(flat ? 0.35 : 0.14), lineWidth: 0.7)
                                }
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [spec.crown, spec.body, spec.deepEdge],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(width: max(8, proxy.size.width * CGFloat(progress)))
                                .shadow(color: spec.castShadow.opacity(flat ? 0 : 0.24), radius: 3, y: 1)
                        }
                    }
                    .frame(height: 8)
                    .accessibilityHidden(true)
                } else {
                    JadeSkeleton(height: 8, cornerRadius: 4)
                        .accessibilityHidden(true)
                }
            }

            if let errorSummary = model.errorSummary, model.state == .failed {
                HStack(alignment: .top, spacing: 6) {
                    JadeIcon(name: .errorCircle, size: 15, style: .relief, material: .cinnabarRed)
                        .padding(.top, 1)
                    Text(errorSummary)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadeMaterial.cinnabarRed.spec.deepEdge)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if (model.showsCancelButton && onCancel != nil) || (model.showsRetryButton && onRetry != nil) {
                HStack(spacing: 8) {
                    Spacer()
                    if model.showsCancelButton, let onCancel {
                        JadeButton(cancelTitle, variant: .quiet, action: onCancel)
                    }
                    if model.showsRetryButton, let onRetry {
                        JadeButton(retryTitle, jadeIcon: .refresh, variant: .secondary, action: onRetry)
                    }
                }
            }
        }
        .padding(13)
        .jadeSurface(.inset, radius: 14)
    }
}
