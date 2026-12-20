import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveServices

struct AppUpdateDialog: View {
    let updater: AppUpdateCoordinator
    let localize: (String) -> String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var showsReleaseContent: Bool {
        guard updater.release != nil else { return false }
        switch updater.phase {
        case .available, .downloading, .verifying, .installing, .restarting, .cancelling, .installerReady, .failed(.transfer):
            return true
        case .idle, .checking, .upToDate, .failed(.check):
            return false
        }
    }

    var body: some View {
        JadeSheetContainer(
            title: localize("settings.update.title"),
            icon: .refresh,
            minWidth: 420,
            idealWidth: 480,
            showsFooter: true,
            headerTrailing: { headerBadge }
        ) {
            details
        } footer: {
            actions
        }
        .frame(width: 480)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.update.dialog")
    }

    @ViewBuilder private var headerBadge: some View {
        if showsReleaseContent, let release = updater.release {
            let accentColor = accent.resolvedSpec(for: colorScheme).body
            HStack(spacing: 6) {
                Text("v\(release.version)")
                    .font(JadeTypography.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(accentColor)
                if release.downloadSize > 0 {
                    Text("·")
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk.opacity(0.6))
                    Text(Self.formattedSize(release.downloadSize))
                        .font(JadeTypography.caption.monospacedDigit())
                        .foregroundStyle(JadePalette.secondaryInk)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(accentColor.opacity(colorScheme == .dark ? 0.16 : 0.10))
            )
            .overlay(
                Capsule()
                    .strokeBorder(accentColor.opacity(colorScheme == .dark ? 0.34 : 0.24), lineWidth: 0.75)
            )
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var details: some View {
        if showsReleaseContent, let release = updater.release {
            releaseDetails(release)
        } else {
            switch updater.phase {
            case .idle, .checking:
                statusCard("settings.update.checking", loading: true)
            case .upToDate:
                statusCard("settings.update.upToDate", icon: .checkCircle)
            case .failed(.check):
                statusCard("settings.update.checkFailed", icon: .warning, iconMaterial: .amberHoney)
            case .failed(.transfer):
                statusCard("settings.update.transferFailed", icon: .warning, iconMaterial: .amberHoney)
            case .installerReady:
                statusCard("settings.update.installerReady", icon: .checkCircle)
            case .downloading(let fraction):
                transferProgressCard(key: "settings.update.downloading", fraction: fraction)
            case .verifying:
                transferProgressCard(key: "settings.update.verifying", fraction: 1)
            case .installing:
                transferProgressCard(key: "settings.update.installing", fraction: 1)
            case .restarting:
                transferProgressCard(key: "settings.update.restarting", fraction: 1)
            case .cancelling:
                transferProgressCard(key: "settings.update.cancelling", fraction: nil, showsPercentage: false)
            case .available:
                statusCard("settings.update.checking", loading: true)
            }
        }
    }

    private func releaseDetails(_ release: AppUpdateRelease) -> some View {
        let notes = release.notes.isEmpty ? localize("settings.update.noReleaseNotes") : release.notes
        return VStack(alignment: .leading, spacing: 12) {
            Text(String(format: localize("settings.update.versionAvailable"), release.version))
                .font(JadeTypography.sectionHeader)
                .foregroundStyle(JadePalette.ink)
                .accessibilityAddTraits(.isHeader)

            JadeScrollViewport {
                Text(verbatim: notes)
                    .font(JadeTypography.body)
                    .lineSpacing(4)
                    .foregroundStyle(JadePalette.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            .frame(height: 204)
            .jadeSurface(.inset, radius: 13)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: notes))

            releaseTransferFooter(for: release)
        }
    }

    @ViewBuilder
    private func releaseTransferFooter(for release: AppUpdateRelease) -> some View {
        switch updater.phase {
        case .available:
            HStack(spacing: 7) {
                JadeGlyph(release.canInstallAutomatically ? .refresh : .folderOpen, size: 14)
                Text(localize(
                    release.canInstallAutomatically
                        ? "settings.update.automaticInstallHint"
                        : "settings.update.manualInstallHint"
                ))
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            }
        case .downloading(let fraction):
            transferProgressCard(key: "settings.update.downloading", fraction: fraction)
        case .verifying:
            transferProgressCard(key: "settings.update.verifying", fraction: 1)
        case .installing:
            transferProgressCard(key: "settings.update.installing", fraction: 1)
        case .restarting:
            transferProgressCard(key: "settings.update.restarting", fraction: 1)
        case .cancelling:
            transferProgressCard(key: "settings.update.cancelling", fraction: nil, showsPercentage: false)
        case .installerReady:
            statusCard("settings.update.installerReady", icon: .checkCircle)
        case .failed(.transfer):
            statusCard("settings.update.transferFailed", icon: .warning, iconMaterial: .amberHoney)
        case .idle, .checking, .upToDate, .failed(.check):
            EmptyView()
        }
    }

    private func transferProgressCard(
        key: String,
        fraction: Double?,
        showsPercentage: Bool = true
    ) -> some View {
        let accentColor = accent.resolvedSpec(for: colorScheme).body
        let clamped: Double? = if let fraction, fraction.isFinite {
            min(1, max(0, fraction))
        } else {
            nil
        }
        let percentageText: String? = if showsPercentage, let clamped {
            clamped.formatted(.percent.precision(.fractionLength(0)))
        } else {
            nil
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeSpinner(size: 14, lineWidth: 1.8)
                Text(localize(key))
                    .font(JadeTypography.controlCompact)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let percentageText {
                    Text(percentageText)
                        .font(JadeTypography.controlCompact.weight(.semibold).monospacedDigit())
                        .foregroundStyle(accentColor)
                }
            }

            GeometryReader { geometry in
                let width = max(0, geometry.size.width)
                let fillWidth: CGFloat = if let clamped {
                    clamped > 0 ? max(8, width * clamped) : 0
                } else {
                    0
                }
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(JadePalette.divider.opacity(colorScheme == .dark ? 0.55 : 0.65))
                    if clamped != nil, fillWidth > 0 {
                        if reduceTransparency {
                            Capsule()
                                .fill(accentColor)
                                .frame(width: fillWidth)
                        } else {
                            JadeGemSurface(shape: Capsule())
                                .frame(width: fillWidth)
                        }
                    } else if clamped == nil && showsPercentage {
                        Capsule()
                            .fill(accentColor.opacity(colorScheme == .dark ? 0.36 : 0.28))
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: clamped)
            }
            .frame(height: 7)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityLabel(Text(localize(key)))
            .accessibilityValue(Text(percentageText ?? ""))
            .accessibilityIdentifier("settings.update.progressBar")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .jadeSurface(.inset, radius: 12)
    }

    private func statusCard(
        _ key: String,
        icon: JadeIconName? = nil,
        iconMaterial: JadeMaterial = .celadonJade,
        loading: Bool = false
    ) -> some View {
        HStack(spacing: 10) {
            if loading {
                JadeSpinner(size: 16)
            } else if let icon {
                JadeGlyph(icon, size: 19, material: iconMaterial)
            }
            Text(localize(key))
                .font(JadeTypography.controlCompact)
                .foregroundStyle(JadePalette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .jadeSurface(.inset, radius: 12)
    }

    @ViewBuilder private var actions: some View {
        switch updater.phase {
        case .available:
            cancelButton
            Spacer()
            JadePill(
                localize(
                    updater.release?.canInstallAutomatically == true
                        ? "settings.update.downloadAndRestart"
                        : "settings.update.download"
                ),
                icon: .download,
                emphasis: .prominent,
                height: 32
            ) {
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
            JadePill(localize("component.action.cancel"), emphasis: .regular, height: 32) {}
                .disabled(true)
                .opacity(0.4)
            Spacer()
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

    private static func formattedSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
