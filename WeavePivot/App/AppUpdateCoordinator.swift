import Foundation
import Observation
import WeaveServices

@MainActor
@Observable
final class AppUpdateCoordinator {
    enum Failure: Equatable {
        case check, transfer
    }

    enum Phase: Equatable {
        case idle, checking, available, upToDate
        case downloading(Double?), verifying, installing, cancelling, restarting
        case installerReady(URL)
        case failed(Failure)
    }

    enum Notice {
        case available(String)
        case installerReady
        case transferFailed
    }

    typealias ReleaseCheck = @MainActor (String) async throws -> AppUpdateRelease?
    typealias ReleaseTransfer = @MainActor (
        AppUpdateRelease, @escaping @Sendable (AppUpdateProgress) -> Void
    ) async throws -> AppUpdateResult

    private(set) var phase: Phase = .idle
    private(set) var release: AppUpdateRelease?
    var showsDialog = false

    private let currentVersion: String
    private let checkRelease: ReleaseCheck
    private let transferRelease: ReleaseTransfer
    private let notify: @MainActor (Notice) -> Void
    private let restart: @MainActor () -> Void
    @ObservationIgnored private var automaticEnabled = false
    @ObservationIgnored private var automaticTask: Task<Void, Never>?
    @ObservationIgnored private var checkTask: Task<Void, Never>?
    @ObservationIgnored private var checkID: UUID?
    @ObservationIgnored private var checkWasAutomatic = false
    @ObservationIgnored private var installerBeforeCheck: URL?
    @ObservationIgnored private var transferTask: Task<Void, Never>?
    @ObservationIgnored private var transferID: UUID?
    @ObservationIgnored private var isTransferCancelRequested = false
    @ObservationIgnored private var lastAnnouncedReleaseID: String?

    init(
        currentVersion: String,
        check: @escaping ReleaseCheck,
        transfer: @escaping ReleaseTransfer,
        notify: @escaping @MainActor (Notice) -> Void,
        restart: @escaping @MainActor () -> Void
    ) {
        self.currentVersion = currentVersion
        self.checkRelease = check
        self.transferRelease = transfer
        self.notify = notify
        self.restart = restart
    }

    isolated deinit {
        automaticTask?.cancel()
        checkTask?.cancel()
        transferTask?.cancel()
    }

    func setAutomaticChecksEnabled(_ enabled: Bool) {
        guard enabled != automaticEnabled else { return }
        automaticEnabled = enabled
        automaticTask?.cancel()
        automaticTask = nil
        guard enabled else {
            if checkWasAutomatic { cancelCheck() }
            return
        }
        automaticTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.beginCheck(automatic: true)
                do {
                    try await Task.sleep(for: .seconds(24 * 60 * 60))
                } catch {
                    return
                }
            }
        }
    }

    func openDialog() {
        showsDialog = true
        switch phase {
        case .checking:
            checkWasAutomatic = false
        case .idle, .upToDate, .installerReady, .failed(.check):
            beginCheck(automatic: false)
        default:
            break
        }
    }

    func beginCheck(automatic: Bool = false) {
        guard checkTask == nil, transferTask == nil, phase != .restarting else { return }
        if automatic && showsDialog { return }
        if case .installerReady(let url) = phase { installerBeforeCheck = url }
        let ticket = UUID()
        checkID = ticket
        checkWasAutomatic = automatic
        phase = .checking
        checkTask = Task { @MainActor [weak self, checkRelease, currentVersion] in
            do {
                let found = try await checkRelease(currentVersion)
                guard let self, !Task.isCancelled, self.checkID == ticket else { return }
                if let found {
                    self.phase = found == self.release ? self.cachedReleasePhase : .available
                } else {
                    self.phase = .upToDate
                }
                self.release = found
                if let found, self.phase == .available, self.checkWasAutomatic,
                   self.lastAnnouncedReleaseID != found.id, !self.showsDialog {
                    self.lastAnnouncedReleaseID = found.id
                    self.notify(.available(found.version))
                }
                self.finishCheck()
            } catch {
                guard let self, self.checkID == ticket else { return }
                if Task.isCancelled || self.checkWasAutomatic || self.installerBeforeCheck != nil {
                    self.phase = self.cachedReleasePhase
                } else {
                    self.phase = .failed(.check)
                }
                self.finishCheck()
            }
        }
    }

    func startDownload() {
        guard let release, checkTask == nil, transferTask == nil,
              phase == .available || phase == .failed(.transfer) else { return }
        let ticket = UUID()
        transferID = ticket
        isTransferCancelRequested = false
        phase = .downloading(nil)
        transferTask = Task { @MainActor [weak self, transferRelease] in
            do {
                let result = try await transferRelease(release) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.applyProgress(progress, ticket: ticket)
                    }
                }
                guard let self, self.transferID == ticket else { return }
                let wasCancelled = self.isTransferCancelRequested || self.phase == .cancelling || Task.isCancelled
                self.finishTransfer()
                if wasCancelled {
                    self.phase = .available
                    self.showsDialog = false
                    return
                }
                switch result {
                case .restartScheduled:
                    self.phase = .restarting
                    self.restart()
                case .downloadedInstaller(let url):
                    self.phase = .installerReady(url)
                    if !self.showsDialog { self.notify(.installerReady) }
                }
            } catch {
                guard let self, self.transferID == ticket else { return }
                let wasCancelled = self.isTransferCancelRequested
                    || self.phase == .cancelling
                    || Task.isCancelled
                    || error is CancellationError
                self.finishTransfer()
                if wasCancelled {
                    self.phase = .available
                    self.showsDialog = false
                } else {
                    self.phase = .failed(.transfer)
                    if !self.showsDialog { self.notify(.transferFailed) }
                }
            }
        }
    }

    func cancelDialogOperation() {
        switch phase {
        case .checking:
            cancelCheck()
        case .available:
            release = nil
            phase = .idle
        case .downloading, .verifying:
            isTransferCancelRequested = true
            phase = .cancelling
            if let task = transferTask {
                task.cancel()
                return
            }
            isTransferCancelRequested = false
            phase = .available
        case .installing, .restarting, .cancelling:
            return
        default:
            break
        }
        showsDialog = false
    }

    func reportInstallerOpenFailure() {
        guard case .installerReady = phase else { return }
        installerBeforeCheck = nil
        phase = .failed(.transfer)
    }

    func stop() {
        setAutomaticChecksEnabled(false)
        cancelCheck()
        if transferTask != nil {
            isTransferCancelRequested = true
            transferTask?.cancel()
        }
    }

    private func applyProgress(_ progress: AppUpdateProgress, ticket: UUID) {
        guard transferID == ticket, !isTransferCancelRequested, phase != .cancelling else { return }
        switch progress {
        case .downloading(let fraction):
            guard case .downloading = phase else { return }
            phase = .downloading(fraction)
        case .verifying:
            guard case .downloading = phase else { return }
            phase = .verifying
        case .installing:
            if case .downloading = phase {
                phase = .installing
            } else if phase == .verifying {
                phase = .installing
            }
        }
    }

    private func cancelCheck() {
        guard checkTask != nil else { return }
        checkTask?.cancel()
        phase = cachedReleasePhase
        finishCheck()
    }

    private var cachedReleasePhase: Phase {
        if let url = installerBeforeCheck, FileManager.default.isReadableFile(atPath: url.path) {
            return .installerReady(url)
        }
        return release == nil ? .idle : .available
    }

    private func finishCheck() {
        checkTask = nil
        checkID = nil
        checkWasAutomatic = false
        installerBeforeCheck = nil
    }

    private func finishTransfer() {
        transferTask = nil
        transferID = nil
        isTransferCancelRequested = false
    }
}
