import SwiftUI

/// Layer 2/3 empty state canvas (DESIGN_SYSTEM.md section 8, item 10).
/// Decorative icon is strictly `.accessibilityHidden(true)`.
public struct EmptyStateView: View {
    private let title: String
    private let subtitle: String
    private let featureIcon: WeaveFeatureIcon?
    private let systemIcon: WeaveSystemIcon?
    private let actionTitle: String?
    private let onAction: (@MainActor () -> Void)?

    public init(
        title: String,
        subtitle: String,
        featureIcon: WeaveFeatureIcon? = nil,
        systemIcon: WeaveSystemIcon? = nil,
        actionTitle: String? = nil,
        onAction: (@MainActor () -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.featureIcon = featureIcon
        self.systemIcon = systemIcon
        self.actionTitle = actionTitle
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: CGFloat(WeaveSpacing.md.rawValue)) {
            Group {
                if let featureIcon {
                    WeaveIcons.feature(featureIcon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 40, height: 40)
                } else if let systemIcon {
                    WeaveIcons.system(systemIcon)
                        .font(.system(size: 36, weight: .regular))
                }
            }
            .foregroundStyle(WeaveColorToken.jadeDeep.color.opacity(0.8))
            .accessibilityHidden(true)

            VStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                Text(title)
                    .font(WeaveTypography.sectionTitle.font)
                    .foregroundStyle(WeaveColorToken.textInkAccent.color)
                    .multilineTextAlignment(.center)

                Text(subtitle)
                    .font(WeaveTypography.body.font)
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            if let actionTitle, let onAction {
                JadeButton(actionTitle, variant: .primary, action: onAction)
            }
        }
        .padding(CGFloat(WeaveSpacing.xl.rawValue))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

public struct PermissionExplainerModel: Equatable, Sendable {
    public let permissionTitle: String
    public let purposeText: String
    public let dataScopeText: String
    public let state: PermissionState

    public init(
        permissionTitle: String,
        purposeText: String,
        dataScopeText: String,
        state: PermissionState
    ) {
        self.permissionTitle = permissionTitle
        self.purposeText = purposeText
        self.dataScopeText = dataScopeText
        self.state = state
    }

    public var allowsDirectPrompt: Bool {
        state == .notDetermined
    }

    public var badgeKind: StatusBadge.Kind {
        switch state {
        case .granted: .succeeded
        case .notDetermined: .info
        case .denied, .revoked: .warning
        }
    }
}

/// Solid high-readability permission recovery card (DESIGN_SYSTEM.md section 8, item 11).
public struct PermissionExplainer: View {
    private let model: PermissionExplainerModel
    private let statusText: String
    private let requestTitle: String
    private let openSettingsTitle: String
    private let recheckTitle: String
    private let onRequestPermission: @MainActor () -> Void
    private let onOpenSystemSettings: @MainActor () -> Void
    private let onRecheck: @MainActor () -> Void

    public init(
        model: PermissionExplainerModel,
        statusText: String,
        requestTitle: String,
        openSettingsTitle: String,
        recheckTitle: String,
        onRequestPermission: @escaping @MainActor () -> Void,
        onOpenSystemSettings: @escaping @MainActor () -> Void,
        onRecheck: @escaping @MainActor () -> Void
    ) {
        self.model = model
        self.statusText = statusText
        self.requestTitle = requestTitle
        self.openSettingsTitle = openSettingsTitle
        self.recheckTitle = recheckTitle
        self.onRequestPermission = onRequestPermission
        self.onOpenSystemSettings = onOpenSystemSettings
        self.onRecheck = onRecheck
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.md.rawValue)) {
            HStack {
                Text(model.permissionTitle)
                    .font(WeaveTypography.sectionTitle.font)
                    .foregroundStyle(WeaveColorToken.textPrimary.color)
                Spacer()
                StatusBadge(kind: model.badgeKind, text: statusText)
            }

            Text(model.purposeText)
                .font(WeaveTypography.body.font)
                .foregroundStyle(WeaveColorToken.textPrimary.color)

            Text(model.dataScopeText)
                .font(WeaveTypography.caption.font)
                .foregroundStyle(WeaveColorToken.textSecondary.color)

            HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                if model.allowsDirectPrompt {
                    JadeButton(requestTitle, systemIcon: .captureStart, variant: .primary, action: onRequestPermission)
                } else {
                    JadeButton(openSettingsTitle, variant: .primary, action: onOpenSystemSettings)
                }
                JadeButton(recheckTitle, systemIcon: .flowRepeat, variant: .secondary, action: onRecheck)
            }
        }
        .padding(CGFloat(WeaveSpacing.lg.rawValue))
        .weaveSolidCard(radius: .lg, selected: false)
    }
}

public struct ConfirmSheetModel: Equatable, Sendable {
    public let title: String
    public let scopeSummary: String
    public let externalFilesNotice: String
    public let confirmTitle: String
    public let cancelTitle: String

    public init(
        title: String,
        scopeSummary: String,
        externalFilesNotice: String,
        confirmTitle: String,
        cancelTitle: String
    ) {
        self.title = title
        self.scopeSummary = scopeSummary
        self.externalFilesNotice = externalFilesNotice
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
    }
}

/// Native destructive confirmation sheet (DESIGN_SYSTEM.md section 8, item 12).
/// Explicitly states that external user files will never be deleted (ADR-009).
public struct ConfirmSheet: View {
    private let model: ConfirmSheetModel
    private let onCancel: @MainActor () -> Void
    private let onConfirm: @MainActor () -> Void

    public init(
        model: ConfirmSheetModel,
        onCancel: @escaping @MainActor () -> Void,
        onConfirm: @escaping @MainActor () -> Void
    ) {
        self.model = model
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.md.rawValue)) {
            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                WeaveIcons.system(.flowFailure)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(WeaveColorToken.stateError.color)
                Text(model.title)
                    .font(WeaveTypography.sectionTitle.font)
                    .foregroundStyle(WeaveColorToken.textPrimary.color)
            }

            Text(model.scopeSummary)
                .font(WeaveTypography.body.font)
                .foregroundStyle(WeaveColorToken.textPrimary.color)

            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                WeaveIcons.system(.fileOpen)
                    .font(.system(size: 12))
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                Text(model.externalFilesNotice)
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
            }
            .padding(CGFloat(WeaveSpacing.sm.rawValue))
            .frame(maxWidth: .infinity, alignment: .leading)
            .weaveSolidCard(radius: .sm, selected: false, surface: .surfacePanelSubtle)

            HStack {
                Spacer()
                JadeButton(model.cancelTitle, variant: .secondary, action: onCancel)
                JadeButton(model.confirmTitle, systemIcon: .clipboardClear, variant: .destructive, action: onConfirm)
            }
        }
        .padding(CGFloat(WeaveSpacing.lg.rawValue))
        .frame(minWidth: 380, maxWidth: 460)
        .weaveSolidCard(radius: .lg, selected: false)
    }
}
