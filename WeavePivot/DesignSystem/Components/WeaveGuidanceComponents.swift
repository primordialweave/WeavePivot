import SwiftUI

/// Layer 2/3 empty state canvas aligned with `PROTO-DESK-01` B:
/// Left-aligned crisp typography in the high-contrast safe zone (`x = 8%–56%`) framed by
/// Batch 01/02 Eastern wash art on the right + bottom-right `pattern-ruyi-cloud` accent.
public struct EmptyStateView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private let title: String
    private let subtitle: String
    private let featureIcon: WeaveFeatureIcon?
    private let systemIcon: WeaveSystemIcon?
    private let backdropAssetName: String?
    private let actionTitle: String?
    private let onAction: (@MainActor () -> Void)?

    public init(
        title: String,
        subtitle: String,
        featureIcon: WeaveFeatureIcon? = nil,
        systemIcon: WeaveSystemIcon? = nil,
        backdropAssetName: String? = nil,
        actionTitle: String? = nil,
        onAction: (@MainActor () -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.featureIcon = featureIcon
        self.systemIcon = systemIcon
        self.backdropAssetName = backdropAssetName
        self.actionTitle = actionTitle
        self.onAction = onAction
    }

    public var body: some View {
        let hideDecorativeArt = reduceTransparency || colorSchemeContrast == .increased
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        ZStack {
            if let backdropAssetName, !hideDecorativeArt {
                GeometryReader { proxy in
                    Image(backdropAssetName)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .opacity(colorScheme == .dark ? 0.34 : 0.62)
                        .overlay {
                            RadialGradient(
                                colors: [
                                    WeaveColorToken.surfaceCanvas.color.opacity(0.92),
                                    WeaveColorToken.surfaceCanvas.color.opacity(0.72),
                                    WeaveColorToken.surfaceCanvas.color.opacity(0.28)
                                ],
                                center: .center,
                                startRadius: 30,
                                endRadius: 360
                            )
                        }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            if !hideDecorativeArt {
                JadeCornerFrame(armLength: 20, inset: 14, opacity: 0.15)
            }

            VStack(spacing: 16) {
                BegoniaMedallion(size: 62, tinted: true) {
                    Group {
                        if let featureIcon {
                            WeaveIcons.feature(featureIcon)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 26, height: 26)
                        } else if let systemIcon {
                            WeaveIcons.system(systemIcon)
                                .font(.system(size: 23, weight: .medium))
                        }
                    }
                    .foregroundStyle(Color.primary)
                }
                .accessibilityHidden(true)

                VStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Color.primary)

                    Text(subtitle)
                        .font(WeaveTypography.body.font)
                        .foregroundStyle(Color.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                }

                if !hideDecorativeArt {
                    RuyiKnotDivider()
                        .frame(width: 148)
                }

                if let actionTitle, let onAction {
                    JadeButton(actionTitle, variant: .primary, surfaceStyle: .glass, action: onAction)
                        .padding(.top, 2)
                }
            }
            .padding(32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WeaveColorToken.surfaceCard.color.opacity(hideDecorativeArt ? 0.96 : 0.72), in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(WeaveColorToken.borderSoft.color.opacity(0.7), lineWidth: 1))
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
    private let compact: Bool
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
        compact: Bool = false,
        requestTitle: String,
        openSettingsTitle: String,
        recheckTitle: String,
        onRequestPermission: @escaping @MainActor () -> Void,
        onOpenSystemSettings: @escaping @MainActor () -> Void,
        onRecheck: @escaping @MainActor () -> Void
    ) {
        self.model = model
        self.compact = compact
        self.statusText = statusText
        self.requestTitle = requestTitle
        self.openSettingsTitle = openSettingsTitle
        self.recheckTitle = recheckTitle
        self.onRequestPermission = onRequestPermission
        self.onOpenSystemSettings = onOpenSystemSettings
        self.onRecheck = onRecheck
    }

    public var body: some View {
        if compact {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(model.permissionTitle).font(JadeTypography.cardTitle)
                    Spacer()
                    JadeTagPill(title: statusText, icon: .shield)
                }
                Text(model.purposeText).font(JadeTypography.caption)
                Text(model.dataScopeText).font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk)
                ViewThatFits(in: .horizontal) {
                    HStack { compactActions }
                    VStack(alignment: .leading) { compactActions }
                }
            }
            .padding(12)
            .jadeSurface(.inset, radius: 12)
        } else {
            standard
        }
    }

    @ViewBuilder private var compactActions: some View {
        if model.state == .notDetermined {
            JadePill(requestTitle, icon: .shield, emphasis: .soft, height: 30, action: onRequestPermission)
        } else if model.state != .granted {
            JadePill(openSettingsTitle, icon: .settings, emphasis: .soft, height: 30, action: onOpenSystemSettings)
        }
        JadePill(recheckTitle, icon: .refresh, height: 30, action: onRecheck)
    }

    private var standard: some View {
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
    @FocusState private var cancelFocused: Bool
    private let safeCancelFocus: Bool
    private let onCancel: @MainActor () -> Void
    private let onConfirm: @MainActor () -> Void

    public init(
        model: ConfirmSheetModel,
        safeCancelFocus: Bool = false,
        onCancel: @escaping @MainActor () -> Void,
        onConfirm: @escaping @MainActor () -> Void
    ) {
        self.safeCancelFocus = safeCancelFocus
        self.model = model
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    public var body: some View {
        if safeCancelFocus {
            sheetContent
                .defaultFocus($cancelFocused, true)
                .onExitCommand(perform: onCancel)
                .task { await Task.yield(); cancelFocused = true }
        } else {
            sheetContent
        }
    }

    private var sheetContent: some View {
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
                    .foregroundStyle(Color.secondary)
                Text(model.externalFilesNotice)
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(Color.secondary)
            }
            .padding(CGFloat(WeaveSpacing.sm.rawValue))
            .frame(maxWidth: .infinity, alignment: .leading)
            .weaveSolidCard(radius: .sm, selected: false, surface: .surfacePanelSubtle)

            HStack {
                Spacer()
                if safeCancelFocus {
                    JadeButton(model.cancelTitle, variant: .secondary, action: onCancel)
                        .focusable()
                        .focused($cancelFocused)
                        .keyboardShortcut(.defaultAction)
                } else {
                    JadeButton(model.cancelTitle, variant: .secondary, action: onCancel)
                }
                JadeButton(model.confirmTitle, systemIcon: .clipboardClear, variant: .destructive, action: onConfirm)
            }
        }
        .padding(CGFloat(WeaveSpacing.lg.rawValue))
        .frame(minWidth: 380, maxWidth: 460)
        .weaveSolidCard(radius: .lg, selected: false)
    }
}
