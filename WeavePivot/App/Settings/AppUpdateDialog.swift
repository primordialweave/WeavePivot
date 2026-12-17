import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveServices

struct AppUpdateDialog: View {
    let updater: AppUpdateCoordinator
    let localize: (String) -> String

    private var hasActions: Bool {
        switch updater.phase {
        case .installing, .restarting, .cancelling:
            false
        default:
            true
        }
    }

    var body: some View {
        JadeSheetContainer(
            title: localize("settings.update.title"),
            icon: .refresh,
            minWidth: 390,
            idealWidth: 460,
            showsFooter: hasActions
        ) {
            details
        } footer: {
            actions
        }
        .frame(width: 460)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.update.dialog")
    }

    @ViewBuilder private var details: some View {
        switch updater.phase {
        case .available:
            if let release = updater.release {
                releaseDetails(release)
            }
        case .idle, .checking:
            status("settings.update.checking", loading: true)
        case .upToDate:
            status("settings.update.upToDate", icon: .checkCircle)
        case .downloading(let fraction):
            HStack(spacing: 10) {
                JadeSpinner(size: 16)
                Text(localize("settings.update.downloading"))
                Spacer()
                if let fraction, fraction.isFinite {
                    Text(min(1, max(0, fraction)).formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                }
            }
            .font(JadeTypography.controlCompact)
        case .verifying:
            status("settings.update.verifying", loading: true)
        case .installing:
            status("settings.update.installing", loading: true)
        case .restarting:
            status("settings.update.restarting", loading: true)
        case .cancelling:
            status("settings.update.cancelling", loading: true)
        case .installerReady:
            status("settings.update.installerReady", icon: .checkCircle)
        case .failed(.check):
            status("settings.update.checkFailed", icon: .warning)
        case .failed(.transfer):
            status("settings.update.transferFailed", icon: .warning)
        }
    }

    private func releaseDetails(_ release: AppUpdateRelease) -> some View {
        let notes = release.notes.isEmpty ? localize("settings.update.noReleaseNotes") : release.notes
        return VStack(alignment: .leading, spacing: 10) {
            Text(String(format: localize("settings.update.versionAvailable"), release.version))
                .font(JadeTypography.sectionHeader)
                .accessibilityAddTraits(.isHeader)

            JadeScrollViewport {
                Text(verbatim: notes)
                    .font(JadeTypography.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: 190)
            .jadeSurface(.inset, radius: 13)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: notes))

            Text(localize(
                release.canInstallAutomatically ? "settings.update.automaticInstallHint" : "settings.update.manualInstallHint"
            ))
            .font(JadeTypography.caption)
            .foregroundStyle(JadePalette.secondaryInk)
        }
    }

    private func status(_ key: String, icon: JadeIconName? = nil, loading: Bool = false) -> some View {
        HStack(spacing: 10) {
            if loading {
                JadeSpinner(size: 16)
            } else if let icon {
                JadeGlyph(icon, size: 19)
            }
            Text(localize(key))
                .font(JadeTypography.controlCompact)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }

    @ViewBuilder private var actions: some View {
        switch updater.phase {
        case .available:
            cancelButton
            Spacer()
            JadePill(localize("settings.update.download"), icon: .download, emphasis: .prominent, height: 32) {
                updater.startDownload()
            }
            .accessibilityIdentifier("settings.update.download")
        case .downloading, .verifying:
            cancelButton
            Spacer()
            JadePill(localize("settings.update.background"), emphasis: .regular, height: 32) {
                updater.showsDialog = false
            }
            .accessibilityIdentifier("settings.update.background")
        case .installerReady(let url):
            closeButton
            Spacer()
            JadePill(localize("settings.update.openInstaller"), icon: .folderOpen, emphasis: .prominent, height: 32) {
                if FileManager.default.fileExists(atPath: url.path) && NSWorkspace.shared.open(url) {
                    updater.showsDialog = false
                } else {
                    updater.reportInstallerOpenFailure()
                    JadeToastPresenter.shared.show(
                        localize("settings.update.transferFailed"),
                        tone: .warning,
                        position: .screenBottomTrailing
                    )
                }
            }
        case .failed(let failure):
            closeButton
            Spacer()
            JadePill(localize("settings.update.retry"), icon: .refresh, emphasis: .prominent, height: 32) {
                if failure == .check { updater.beginCheck() } else { updater.startDownload() }
            }
        case .installing, .restarting, .cancelling:
            EmptyView()
        case .idle, .checking:
            cancelButton
            Spacer()
        case .upToDate:
            Spacer()
            closeButton
        }
    }

    private var cancelButton: some View {
        JadePill(localize("component.action.cancel"), emphasis: .regular, height: 32) {
            updater.cancelDialogOperation()
        }
        .keyboardShortcut(.cancelAction)
    }

    private var closeButton: some View {
        JadePill(localize("settings.update.close"), emphasis: .regular, height: 32) {
            updater.showsDialog = false
        }
        .keyboardShortcut(.cancelAction)
    }
}
