import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import WeaveDesignSystem
@testable import WeavePluginKit
@testable import WeaveServices

@MainActor
final class AppUpdateCoordinatorTests: XCTestCase {
    func testAutomaticChecksAreOptInAndPersistInGeneralPreferences() throws {
        let legacy = try JSONDecoder().decode(GeneralPreferences.self, from: Data("{}".utf8))
        XCTAssertFalse(legacy.automaticallyChecksForUpdates)
        var enabled = legacy
        enabled.automaticallyChecksForUpdates = true
        let stored = try JSONEncoder().encode(enabled)
        XCTAssertTrue(try JSONDecoder().decode(GeneralPreferences.self, from: stored).automaticallyChecksForUpdates)
    }

    func testManualCheckReportsCurrentVersionInAboutDialog() async {
        let probe = CheckProbe()
        let updater = makeCoordinator(probe: probe)
        XCTAssertTrue(probe.versions.isEmpty)
        updater.openDialog()
        let checked = await waitUntil { updater.phase == .upToDate }
        XCTAssertTrue(checked)
        XCTAssertTrue(updater.showsDialog)
        XCTAssertEqual(probe.versions, ["0.1.1"])
        XCTAssertEqual(probe.notifications, 0)
        updater.cancelDialogOperation()
        XCTAssertFalse(updater.showsDialog)
        updater.stop()
    }

    func testDisablingAutomaticChecksDiscardsAnInFlightResponse() async {
        let probe = CheckProbe()
        probe.suspends = true
        let updater = makeCoordinator(probe: probe)
        updater.setAutomaticChecksEnabled(false)
        XCTAssertTrue(probe.versions.isEmpty)

        updater.setAutomaticChecksEnabled(true)
        let started = await waitUntil { probe.pending != nil }
        XCTAssertTrue(started)
        XCTAssertFalse(updater.showsDialog)

        updater.setAutomaticChecksEnabled(false)
        probe.resume()
        let responseDelivered = await waitUntil { probe.completed }
        XCTAssertTrue(responseDelivered)
        XCTAssertEqual(updater.phase, .idle)
        XCTAssertEqual(probe.versions, ["0.1.1"])
        XCTAssertEqual(probe.notifications, 0)
        updater.stop()
    }

    func testAutomaticCheckShowsNoticeAndManualDialogKeepsTheRelease() async throws {
        let release = try makeRelease()
        var notifiedVersion: String?
        let updater = AppUpdateCoordinator(
            currentVersion: "0.1.1",
            check: { _ in release },
            transfer: { _, _ in
                XCTFail("An automatic check must wait for the user to start downloading.")
                throw CancellationError()
            },
            notify: { notice in
                if case .available(let version) = notice { notifiedVersion = version }
            },
            restart: { XCTFail("An automatic check must wait for the user to start downloading.") }
        )
        defer { updater.stop() }
        updater.setAutomaticChecksEnabled(true)
        let announced = await waitUntil { notifiedVersion != nil }
        XCTAssertTrue(announced)
        XCTAssertEqual(notifiedVersion, release.version)
        XCTAssertFalse(updater.showsDialog)
        updater.openDialog()
        XCTAssertEqual(updater.phase, .available)
        XCTAssertEqual(updater.release?.notes, release.notes)
        XCTAssertTrue(updater.showsDialog)
    }

    func testDownloadKeepsRunningInBackgroundAndRestartsAfterCommit() async throws {
        let release = try makeRelease()
        var completion: CheckedContinuation<AppUpdateResult, Never>?
        var restarts = 0
        let updater = AppUpdateCoordinator(
            currentVersion: "0.1.1",
            check: { _ in release },
            transfer: { selected, progress in
                XCTAssertEqual(selected, release)
                progress(.downloading(0.5))
                return await withCheckedContinuation { completion = $0 }
            },
            notify: { _ in },
            restart: { restarts += 1 }
        )
        defer { updater.stop() }
        updater.openDialog()
        let found = await waitUntil { updater.phase == .available }
        XCTAssertTrue(found)
        updater.startDownload()
        let downloading = await waitUntil { updater.phase == .downloading(0.5) && completion != nil }
        XCTAssertTrue(downloading)
        updater.showsDialog = false
        let transfer = try XCTUnwrap(completion)
        transfer.resume(returning: .restartScheduled)
        let restarted = await waitUntil { updater.phase == .restarting }
        XCTAssertTrue(restarted)
        XCTAssertFalse(updater.showsDialog)
        XCTAssertEqual(restarts, 1)
    }

    func testUpdateNoticeUsesTheScreenCornerInsteadOfTheHostWindowCenter() {
        let screen = CGRect(x: -1440, y: -120, width: 1440, height: 860)
        let toast = CGSize(width: 280, height: 52)
        let origin = JadeToastPlacement.computeOrigin(
            toastSize: toast,
            hostFrame: CGRect(x: -1200, y: 280, width: 520, height: 400),
            visibleScreenFrame: screen,
            position: .screenBottomTrailing
        )
        XCTAssertEqual(origin, CGPoint(
            x: screen.maxX - JadeToastPlacement.defaultScreenMargin - toast.width,
            y: screen.minY + JadeToastPlacement.defaultBottomInset
        ))
    }

    func testDownloadedInstallerSurvivesRecheckUntilANewerReleaseAppears() async throws {
        let installer = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([0]).write(to: installer)
        defer { try? FileManager.default.removeItem(at: installer) }
        let first = try makeRelease()
        let second = try makeRelease(version: "0.1.3")
        var latest = first
        var notices: [String] = []
        let updater = AppUpdateCoordinator(
            currentVersion: "0.1.1",
            check: { _ in latest },
            transfer: { _, _ in .downloadedInstaller(installer) },
            notify: { if case .available(let version) = $0 { notices.append(version) } },
            restart: { XCTFail("A community installer requires manual installation.") }
        )
        defer { updater.stop() }
        updater.openDialog()
        let firstFound = await waitUntil { updater.phase == .available }
        XCTAssertTrue(firstFound)
        updater.startDownload()
        let ready = await waitUntil { updater.phase == .installerReady(installer) }
        XCTAssertTrue(ready)

        updater.showsDialog = false
        updater.openDialog()
        XCTAssertEqual(updater.phase, .checking)
        let retained = await waitUntil { updater.phase == .installerReady(installer) }
        XCTAssertTrue(retained)
        updater.showsDialog = false
        latest = second
        updater.setAutomaticChecksEnabled(true)
        let updated = await waitUntil { notices == [second.version] }
        XCTAssertTrue(updated)
        XCTAssertEqual(updater.release, second)
        XCTAssertEqual(updater.phase, .available)
        XCTAssertFalse(updater.showsDialog)
    }

    func testFailedCheckAndFailedBackgroundTransferCanBeRetried() async throws {
        let release = try makeRelease()
        var checks = 0
        var transfers = 0
        var failures = 0
        var restarts = 0
        let updater = AppUpdateCoordinator(
            currentVersion: "0.1.1",
            check: { _ in
                checks += 1
                if checks == 1 { throw URLError(.notConnectedToInternet) }
                return release
            },
            transfer: { _, _ in
                transfers += 1
                if transfers == 1 { throw URLError(.networkConnectionLost) }
                return .restartScheduled
            },
            notify: { if case .transferFailed = $0 { failures += 1 } },
            restart: { restarts += 1 }
        )
        defer { updater.stop() }
        updater.openDialog()
        let checkFailed = await waitUntil { updater.phase == .failed(.check) }
        XCTAssertTrue(checkFailed)
        updater.beginCheck()
        let available = await waitUntil { updater.phase == .available }
        XCTAssertTrue(available)
        updater.startDownload()
        updater.showsDialog = false
        let transferFailed = await waitUntil { updater.phase == .failed(.transfer) && failures == 1 }
        XCTAssertTrue(transferFailed)
        updater.openDialog()
        updater.startDownload()
        let restarted = await waitUntil { restarts == 1 }
        XCTAssertTrue(restarted)
        XCTAssertEqual(transfers, 2)
        XCTAssertEqual(checks, 2)
    }

    private func makeCoordinator(probe: CheckProbe) -> AppUpdateCoordinator {
        AppUpdateCoordinator(
            currentVersion: "0.1.1",
            check: { await probe.check($0) },
            transfer: { _, _ in XCTFail("Version checking must not start a download."); throw CancellationError() },
            notify: { _ in probe.notifications += 1 },
            restart: { XCTFail("Version checking must not restart the app.") }
        )
    }

    @MainActor
    private final class CheckProbe {
        var versions: [String] = []
        var notifications = 0
        var suspends = false
        var completed = false
        var pending: CheckedContinuation<Void, Never>?

        func check(_ version: String) async -> AppUpdateRelease? {
            versions.append(version)
            if suspends {
                await withCheckedContinuation { pending = $0 }
            }
            completed = true
            return nil
        }

        func resume() {
            let continuation = pending
            pending = nil
            continuation?.resume()
        }
    }
}

extension JadeDesignSystemAndIconsTests {
    func testGeneralUpdateSwitchAnnouncesANewReleaseWithoutOpeningTheDialog() async throws {
        let controller = ApplicationController(automated: true)
        let release = try makeRelease()
        let toast = JadeToastPresenter.shared
        controller.appUpdater = AppUpdateCoordinator(
            currentVersion: "0.1.1",
            check: { _ in release },
            transfer: { _, _ in XCTFail("Opting in must not start a download."); throw CancellationError() },
            notify: { [weak controller] notice in controller?.showAppUpdateNotice(notice) },
            restart: { XCTFail("Opting in must not restart the app.") }
        )
        let window = makeHostWindow(content: GeneralSettingsView(controller: controller), size: NSSize(width: 820, height: 760))
        defer {
            toast.dismiss()
            window.orderOut(nil)
            controller.cleanUp()
        }
        let content = try XCTUnwrap(window.contentView)
        let toggle = try XCTUnwrap(elements(in: content).first {
            $0.accessibilityIdentifier?() == "settings.general.automaticallyChecksForUpdates"
                && $0.accessibilityRole?() != .staticText
        })
        XCTAssertFalse(controller.currentUserSettings.general.automaticallyChecksForUpdates)
        XCTAssertEqual(toggle.accessibilityPerformPress?(), true)
        let title = String(format: controller.text("settings.update.notice.available"), release.version)
        let announced = await waitUntil { toast.isVisible && toast.currentItem?.title == title }
        XCTAssertTrue(announced)
        XCTAssertTrue(controller.currentUserSettings.general.automaticallyChecksForUpdates)
        XCTAssertFalse(controller.appUpdater.showsDialog)
        let panel = try XCTUnwrap(NSApplication.shared.windows.first { window in
            guard let screen = window.screen?.visibleFrame else { return false }
            return window is NSPanel && window.isVisible && window.ignoresMouseEvents && window.level == .statusBar
                && abs(window.frame.maxX - screen.maxX) < 28 && abs(window.frame.minY - screen.minY) < 38
        })
        XCTAssertFalse(panel.isKeyWindow)
    }

    func testAboutUpdateSheetDisplaysReleaseNotesAndEscapeCancelsTheTransfer() async throws {
        let release = try makeRelease()
        var check: CheckedContinuation<AppUpdateRelease?, Never>?
        let controller = ApplicationController(automated: true)
        let updater = AppUpdateCoordinator(
            currentVersion: "0.1.1",
            check: { _ in await withCheckedContinuation { check = $0 } },
            transfer: { _, progress in
                progress(.downloading(0.5))
                try await Task.sleep(for: .seconds(60))
                throw CancellationError()
            },
            notify: { _ in XCTFail("The foreground check should stay inside the sheet.") },
            restart: { XCTFail("An interrupted transfer must never restart the app.") }
        )
        controller.appUpdater = updater
        let window = makeHostWindow(
            content: AboutSettingsView(controller: controller, onOpenPrivacy: {}),
            size: NSSize(width: 820, height: 760)
        )
        defer {
            check?.resume(returning: nil)
            window.orderOut(nil)
            controller.cleanUp()
        }
        let about = try XCTUnwrap(window.contentView)
        let button = try XCTUnwrap(elements(in: about).first {
            $0.accessibilityIdentifier?() == "settings.about.checkForUpdates"
        })
        XCTAssertEqual(button.accessibilityPerformPress?(), true)
        let presented = await waitUntil { window.attachedSheet != nil && check != nil }
        XCTAssertTrue(presented)
        let sheet = try XCTUnwrap(window.attachedSheet)
        let content = try XCTUnwrap(sheet.contentView as? NSHostingView<AnyView>)
        let checkingHeight = sheet.frame.height
        check?.resume(returning: release)
        check = nil
        let grew = await waitUntil { sheet.frame.height > checkingHeight + 120 }
        XCTAssertTrue(grew, "The sheet must grow to show the notes and actions.")
        // The unhosted XCTest runner has no system screen reader. Enable its AX tree
        // on the sheet's independent hosting root, as makeHostWindow does for About.
        content.rootView = AnyView(content.rootView.environment(\.accessibilityEnabled, true))
        let displayed = await waitUntil {
            self.elements(in: content).contains { $0.accessibilityIdentifier?() == "settings.update.download" }
        }
        let accessibilityTextValue: (AnyObject) -> String? = { element in
            if let value = (element as? NSAccessibilityProtocol)?.accessibilityValue() as? String, !value.isEmpty {
                return value
            }
            if let description = element.accessibilityValueDescription?(), !description.isEmpty {
                return description
            }
            return nil
        }
        let actions = elements(in: content)
        XCTAssertTrue(displayed)
        XCTAssertTrue(actions.contains {
            accessibilityTextValue($0) == release.notes
                || $0.accessibilityLabel?() == release.notes || $0.accessibilityTitle?() == release.notes
        }, "Release notes must be readable by assistive technology.")
        let availableHeight = sheet.frame.height
        let download = try XCTUnwrap(actions.first { $0.accessibilityIdentifier?() == "settings.update.download" })
        XCTAssertEqual(download.accessibilityPerformPress?(), true)
        let started = await waitUntil { updater.phase == .downloading(0.5) }
        XCTAssertTrue(started)
        content.rootView = AnyView(content.rootView.environment(\.accessibilityEnabled, true))
        let hasDownloadProgress = await waitUntil {
            let nodes = self.elements(in: content)
            guard nodes.contains(where: { $0.accessibilityIdentifier?() == "settings.update.background" }),
                  let bar = nodes.first(where: { $0.accessibilityIdentifier?() == "settings.update.progressBar" })
            else {
                return false
            }
            return accessibilityTextValue(bar) == "50%"
        }
        XCTAssertTrue(hasDownloadProgress)
        let downloadingElements = elements(in: content)
        XCTAssertTrue(downloadingElements.contains {
            accessibilityTextValue($0) == release.notes
                || $0.accessibilityLabel?() == release.notes || $0.accessibilityTitle?() == release.notes
        }, "Release notes must remain visible while downloading.")
        let progressBar = try XCTUnwrap(downloadingElements.first {
            $0.accessibilityIdentifier?() == "settings.update.progressBar"
        }, "Download progress bar must be shown beneath the release notes.")
        XCTAssertEqual(accessibilityTextValue(progressBar), "50%")
        XCTAssertGreaterThanOrEqual(sheet.frame.height, availableHeight, "Sheet height must not collapse during download.")
        let background = try XCTUnwrap(downloadingElements.first {
            $0.accessibilityIdentifier?() == "settings.update.background"
        })
        XCTAssertEqual(background.accessibilityPerformPress?(), true)
        let hidden = await waitUntil { window.attachedSheet == nil }
        XCTAssertTrue(hidden)
        XCTAssertEqual(updater.phase, .downloading(0.5))
        let reopen = try XCTUnwrap(elements(in: about).first {
            $0.accessibilityIdentifier?() == "settings.about.checkForUpdates"
        })
        XCTAssertEqual(reopen.accessibilityPerformPress?(), true)
        let reopened = await waitUntil { window.attachedSheet != nil }
        XCTAssertTrue(reopened)
        try XCTUnwrap(window.attachedSheet).cancelOperation(nil)
        let cancelled = await waitUntil { updater.phase == .available && window.attachedSheet == nil }
        XCTAssertTrue(cancelled)
        XCTAssertFalse(updater.showsDialog)
    }

    func testGeneralCheckForUpdatesButtonOpensUpdateDialog() async throws {
        var checkCount = 0
        let controller = ApplicationController(automated: true)
        let updater = AppUpdateCoordinator(
            currentVersion: "0.1.1",
            check: { _ in
                checkCount += 1
                return nil
            },
            transfer: { _, _ in throw CancellationError() },
            notify: { _ in XCTFail("Foreground check should stay inside the sheet.") },
            restart: { XCTFail("Check must not restart the app.") }
        )
        controller.appUpdater = updater
        let window = makeHostWindow(
            content: GeneralSettingsView(controller: controller),
            size: NSSize(width: 820, height: 960)
        )
        defer {
            window.orderOut(nil)
            controller.cleanUp()
        }
        let content = try XCTUnwrap(window.contentView)
        let button = try XCTUnwrap(elements(in: content).first {
            $0.accessibilityIdentifier?() == "settings.general.checkForUpdates"
        })
        XCTAssertEqual(button.accessibilityPerformPress?(), true)
        let presented = await waitUntil { window.attachedSheet != nil && updater.phase == .upToDate }
        XCTAssertTrue(presented)
        XCTAssertEqual(checkCount, 1)
    }
}

private func makeRelease(version: String = "0.1.2") throws -> AppUpdateRelease {
    let name = "WeavePivot-arm64.dmg"
    let url = try XCTUnwrap(URL(string: "https://github.com/primordialweave/WeavePivot/releases/download/v\(version)/\(name)"))
    return AppUpdateRelease(
        version: version, notes: "Release notes", downloadSize: 16, canInstallAutomatically: true,
        asset: AppUpdateAsset(name: name, size: 16, digest: nil, url: url), sha256: String(repeating: "a", count: 64)
    )
}

@MainActor
private func waitUntil(_ satisfies: @MainActor () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(2))
    while !satisfies() && clock.now < deadline {
        try? await Task.sleep(for: .milliseconds(5))
    }
    return satisfies()
}
