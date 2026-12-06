import Foundation
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Obsidian-celadon quick-action tile inside Weave Island (`PROTO-ISL-01` ⑤).
/// Uses crisp translucent obsidian surfaces with `JadeIcon` & active `jadeAccentMaterial`
/// (never light `.glassEffect` haze on top of `#0B1714`).
public struct IslandActionTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @State private var isHovering = false

    private let title: String
    #if DEBUG || WEAVE_DEV_UI
    private let systemIcon: WeaveSystemIcon?
    #endif
    private let jadeIconOverride: JadeIconName?
    private let shortcutHint: String?
    private let badgeText: String?
    private let action: @MainActor () -> Void

    #if DEBUG || WEAVE_DEV_UI
    public init(
        title: String,
        systemIcon: WeaveSystemIcon? = nil,
        shortcutHint: String? = nil,
        badgeText: String? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.systemIcon = systemIcon
        self.jadeIconOverride = nil
        self.shortcutHint = shortcutHint
        self.badgeText = badgeText
        self.action = action
    }
    #endif

    public init(
        title: String,
        jadeIcon: JadeIconName,
        shortcutHint: String? = nil,
        badgeText: String? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        #if DEBUG || WEAVE_DEV_UI
        self.systemIcon = nil
        #endif
        self.jadeIconOverride = jadeIcon
        self.shortcutHint = shortcutHint
        self.badgeText = badgeText
        self.action = action
    }

    private var resolvedJadeIcon: JadeIconName {
        if let jadeIconOverride { return jadeIconOverride }
        #if DEBUG || WEAVE_DEV_UI
        if let systemIcon { return systemIcon.jadeIcon }
        #endif
        return .brand
    }

    public var body: some View {
        let optics = IslandAccentOptics.resolve(for: accentMaterial)
        let sublabel = badgeText ?? shortcutHint
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    JadeIcon(
                        name: resolvedJadeIcon,
                        size: 13.5,
                        style: .duoJade,
                        material: accentMaterial,
                        active: isHovering
                    )
                    .frame(width: 22, height: 22)
                    .background(
                        LinearGradient(
                            colors: [
                                optics.crown.opacity(isHovering ? 0.30 : 0.18),
                                optics.body.opacity(isHovering ? 0.18 : 0.09)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .strokeBorder(optics.crown.opacity(isHovering ? 0.56 : 0.22), lineWidth: 0.7)
                    )
                    .offset(y: isHovering && !reduceMotion ? -1.2 : 0)

                    Spacer(minLength: 0)

                    if let sublabel, !sublabel.isEmpty {
                        Text(sublabel)
                            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(isHovering ? optics.crown.opacity(0.92) : Color.white.opacity(0.56))
                            .contentTransition(.numericText())
                            .lineLimit(1)
                    }
                }

                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(isHovering ? 0.98 : 0.92))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .background {
                IslandObsidianSlotBackground(
                    cornerRadius: 11,
                    accentColor: optics.body,
                    accentHighlight: optics.crown,
                    isHighlighted: isHovering
                )
            }
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .jadeTooltip(title, icon: resolvedJadeIcon, shortcut: shortcutHint)
        .onHover { hovering in
            if reduceMotion {
                isHovering = hovering
            } else {
                withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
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
