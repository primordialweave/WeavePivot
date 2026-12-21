import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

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
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(model.permissionTitle)
                        .font(JadeTypography.cardTitle)
                        .foregroundStyle(JadePalette.ink)
                    Spacer(minLength: 6)
                    StatusBadge(kind: model.badgeKind, text: statusText)
                }
                Text(model.purposeText)
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.dataScopeText)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { compactActions }
                    VStack(alignment: .leading, spacing: 8) { compactActions }
                }
                .padding(.top, 2)
            }
            .padding(14)
            .jadeSurface(.inset, radius: 14)
        } else {
            standard
        }
    }

    @ViewBuilder private var compactActions: some View {
        if model.state == .notDetermined {
            JadePill(requestTitle, icon: .permissionKey, emphasis: .prominent, height: 32, horizontalPadding: 13, action: onRequestPermission)
        } else if model.state != .granted {
            JadePill(openSettingsTitle, icon: .settings, emphasis: .soft, height: 32, horizontalPadding: 13, action: onOpenSystemSettings)
        }
        JadePill(recheckTitle, icon: .refresh, emphasis: .regular, height: 32, horizontalPadding: 13, action: onRecheck)
    }

    private var standard: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            HStack {
                Text(model.permissionTitle)
                    .font(JadeTypography.sectionHeader)
                    .foregroundStyle(JadePalette.ink)
                Spacer()
                StatusBadge(kind: model.badgeKind, text: statusText)
            }

            Text(model.purposeText)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
                .fixedSize(horizontal: false, vertical: true)

            Text(model.dataScopeText)
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: JadeSpacing.sm) {
                if model.allowsDirectPrompt {
                    JadePill(requestTitle, icon: .permissionKey, emphasis: .prominent, height: 34, action: onRequestPermission)
                } else if model.state != .granted {
                    JadePill(openSettingsTitle, icon: .settings, emphasis: .prominent, height: 34, action: onOpenSystemSettings)
                }
                JadePill(recheckTitle, icon: .refresh, emphasis: .regular, height: 34, action: onRecheck)
            }
        }
        .padding(JadeSpacing.lg)
        .jadeSurface(.card, radius: 18)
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

    @ViewBuilder
    private var sheetContent: some View {
        let isCancelFocused = cancelFocused
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                JadeGlyph(.warning, size: 36, material: .cinnabarRed)
                Text(model.title)
                    .font(JadeTypography.sectionHeader)
                    .foregroundStyle(JadePalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(model.scopeSummary)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 8) {
                JadeIcon(name: .shield, size: 17, style: .relief, material: .imperialEmerald)
                    .padding(.top, 1)
                Text(model.externalFilesNotice)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jadeSurface(.inset, radius: 12)

            HStack(spacing: 10) {
                Spacer()
                if safeCancelFocus {
                    JadeButton(model.cancelTitle, variant: .secondary, action: onCancel)
                        .focusable()
                        .focused($cancelFocused)
                        .jadeFocusRing(isCancelFocused, in: Capsule())
                        .keyboardShortcut(.defaultAction)
                } else {
                    JadeButton(model.cancelTitle, variant: .secondary, action: onCancel)
                }
                JadeButton(model.confirmTitle, jadeIcon: .trash, variant: .destructive, action: onConfirm)
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(minWidth: 400, maxWidth: 460)
        .foregroundStyle(JadePalette.ink)
        .background(JadePalette.milky)
    }
}
