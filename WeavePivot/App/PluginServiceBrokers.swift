import AppKit
import CoreLocation
import Foundation
import MapKit
import os
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveArchiveConvertPlugin
import WeaveCalendarPlugin
import WeaveCapturePlugin
import WeaveClipboardPlugin
import WeaveDeskPlugin
import WeaveFlowPlugin
import WeaveMediaControlPlugin
import WeaveMenuBarPlugin
import WeaveQuickNotePlugin
import WeaveZhiweiPlugin

// MARK: - Capability-Gated Plugin Service Brokers (`PLUGIN_ARCHITECTURE.md §6`, `ADR-016`, `ADR-022`)

/// Concrete capability-gated asset bus broker injected only when `.assetStoreReadWrite` is granted.
private final class LivePluginAssetBroker: @unchecked Sendable, PluginAssetBroker {
    private let pluginID: String
    private let isBuiltInCore: Bool
    private weak var controller: ApplicationController?

    init(pluginID: String, isBuiltInCore: Bool, controller: ApplicationController) {
        self.pluginID = pluginID
        self.isBuiltInCore = isBuiltInCore
        self.controller = controller
    }

    func query(_ filter: AssetQuery) async throws -> [WeaveAsset] {
        let state = await MainActor.run(body: {
            (repo: self.controller?.clipboardStore.deskRepository, mistEnabled: self.controller?.clipboardStore.mistEnabled ?? false)
        })
        if !isBuiltInCore && state.mistEnabled {
            return []
        }
        guard let repo = state.repo else {
            return []
        }
        return try await repo.query(filter)
    }

    func upsert(_ asset: WeaveAsset) async throws -> WeaveAsset {
        guard let repo = await MainActor.run(body: { self.controller?.clipboardStore.deskRepository }) else {
            return asset
        }
        let stored = try await repo.upsert(asset)
        await MainActor.run {
            guard let controller = self.controller else { return }
            Task { @MainActor in
                await controller.deskStore.reload()
                controller.syncIslandShelf()
                controller.syncWeftAssets()
            }
        }
        await controller?.kernelEventBus.publish(
            .assetCollected(assetID: stored.id, kind: stored.kind, scopes: stored.scopes)
        )
        return stored
    }

    func saveTextToDesk(
        _ text: String,
        alias: String?,
        tags: [String],
        triggerReturnFlight: Bool
    ) async throws -> WeaveAsset {
        let now = Date()
        let digest = ManagedBlobStore.sha256Hex(of: Data(text.utf8))
        let asset = WeaveAsset(
            id: UUID(),
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText(text),
            contentFingerprint: "plugin-\(pluginID)-text:\(digest)",
            sourceBundleID: Bundle.main.bundleIdentifier,
            isPinned: false,
            sourceAvailability: .available,
            byteCount: Int64(text.utf8.count),
            createdAt: now,
            updatedAt: now,
            customAlias: alias,
            tags: tags
        )
        let saved = try await upsert(asset)
        if triggerReturnFlight {
            await MainActor.run {
                self.controller?.islandHost.triggerDeliberateCollect(
                    summary: saved.defaultDisplayTitle,
                    sourcePoint: nil,
                    sourceScreenID: nil,
                    assetUUID: saved.id,
                    kind: saved.kind,
                    thumbnail: nil,
                    isPinned: saved.isPinnedInDesk
                )
            }
        }
        return saved
    }

    func saveManagedBlobToDesk(
        data: Data,
        fileExtension: String,
        kind: AssetKind,
        plainText: String?,
        alias: String?,
        tags: [String],
        triggerReturnFlight: Bool
    ) async throws -> WeaveAsset {
        guard let repo = await MainActor.run(body: { self.controller?.clipboardStore.deskRepository }) else {
            throw CapabilityGateError.capabilityNotGranted(pluginID: pluginID, capability: .assetStoreReadWrite)
        }
        let ext = ManagedBlobStore.sanitizeExtension(fileExtension)
        let finalExt = ext.isEmpty ? "dat" : ext
        let blobID = UUID()
        let now = Date()
        let digest = ManagedBlobStore.sha256Hex(of: data)
        let asset = WeaveAsset(
            id: UUID(),
            kind: kind,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: finalExt),
            plainText: plainText,
            contentFingerprint: "plugin-\(pluginID)-\(kind.rawValue):\(digest)",
            sourceBundleID: Bundle.main.bundleIdentifier,
            isPinned: false,
            sourceAvailability: .available,
            byteCount: Int64(data.count),
            createdAt: now,
            updatedAt: now,
            customAlias: alias,
            tags: tags
        )
        let published = try await repo.publishManagedAssets([
            .init(
                asset: asset,
                title: alias ?? asset.defaultDisplayTitle,
                searchText: plainText ?? alias ?? asset.defaultDisplayTitle,
                blobData: data
            )
        ])
        let finalAsset = published.first ?? asset
        await MainActor.run {
            guard let controller = self.controller else { return }
            Task { @MainActor in
                await controller.deskStore.reload()
                controller.syncIslandShelf()
                controller.syncWeftAssets()
            }
            if triggerReturnFlight {
                controller.islandHost.triggerDeliberateCollect(
                    summary: finalAsset.defaultDisplayTitle,
                    sourcePoint: nil,
                    sourceScreenID: nil,
                    assetUUID: finalAsset.id,
                    kind: finalAsset.kind,
                    thumbnail: nil,
                    isPinned: finalAsset.isPinnedInDesk
                )
            }
        }
        await controller?.kernelEventBus.publish(
            .assetCollected(assetID: finalAsset.id, kind: finalAsset.kind, scopes: finalAsset.scopes)
        )
        return finalAsset
    }

    func readManagedBlob(id: UUID, fileExtension: String) async throws -> Data {
        let state = await MainActor.run(body: {
            (repo: self.controller?.clipboardStore.deskRepository, mistEnabled: self.controller?.clipboardStore.mistEnabled ?? false)
        })
        if !isBuiltInCore && state.mistEnabled {
            throw CapabilityGateError.capabilityNotGranted(pluginID: pluginID, capability: .assetStoreReadWrite)
        }
        guard let repo = state.repo else {
            throw CapabilityGateError.capabilityNotGranted(pluginID: pluginID, capability: .assetStoreReadWrite)
        }
        return try await repo.readManagedBlob(id: id, fileExtension: fileExtension)
    }

    func remove(ids: Set<UUID>) async throws {
        guard let repo = await MainActor.run(body: { self.controller?.clipboardStore.deskRepository }) else { return }
        try await repo.remove(ids: ids)
        await MainActor.run {
            guard let controller = self.controller else { return }
            Task { @MainActor in
                await controller.deskStore.reload()
                controller.syncIslandShelf()
                controller.syncWeftAssets()
            }
        }
        await controller?.kernelEventBus.publish(.assetsRemoved(assetIDs: ids))
    }
}

/// Concrete task broker binding `pluginID` + localized title metadata + completion feedback onto `TaskEngine`.
private final class LivePluginTaskBroker: @unchecked Sendable, PluginTaskBroker {
    private let pluginID: String
    private let engine: TaskEngine

    init(pluginID: String, engine: TaskEngine) {
        self.pluginID = pluginID
        self.engine = engine
    }

    func submit(
        kind: String,
        titleKey: String?,
        titleFallback: String?,
        inputAssetIDs: [UUID],
        isCancellable: Bool,
        feedbackPolicy: PluginTaskFeedbackPolicy
    ) async -> UUID {
        await engine.submit(TaskSubmission(
            kind: kind,
            pluginID: pluginID,
            titleKey: titleKey,
            titleFallback: titleFallback,
            feedbackPolicy: feedbackPolicy,
            inputAssetIDs: inputAssetIDs,
            isCancellable: isCancellable
        ))
    }

    func run(
        kind: String,
        titleKey: String?,
        titleFallback: String?,
        inputAssetIDs: [UUID],
        isCancellable: Bool,
        feedbackPolicy: PluginTaskFeedbackPolicy,
        work: @escaping @Sendable (UUID, @escaping @Sendable (Double) async -> Void) async throws -> [UUID]
    ) async -> UUID {
        await engine.run(
            TaskSubmission(
                kind: kind,
                pluginID: pluginID,
                titleKey: titleKey,
                titleFallback: titleFallback,
                feedbackPolicy: feedbackPolicy,
                inputAssetIDs: inputAssetIDs,
                isCancellable: isCancellable
            ),
            work: work
        )
    }

    func cancel(id: UUID) async {
        await engine.cancel(id: id)
    }

    func record(id: UUID) async -> TaskRecord? {
        await engine.record(id: id)
    }
}

/// Passive status & explicit user-action OS permission broker (`ADR-022`, zero unsolicited prompts).
private final class LivePluginPermissionBroker: @unchecked Sendable, PluginPermissionBroker {
    private weak var controller: ApplicationController?

    init(controller: ApplicationController) {
        self.controller = controller
    }

    func status(for permission: OSPermissionKind) async -> PermissionState {
        await MainActor.run {
            guard let controller = self.controller else { return .notDetermined }
            switch permission {
            case .screenRecording:
                return controller.isScreenRecordingGranted() ? .granted : .notDetermined
            case .accessibility:
                return controller.clipboardStore.directPasteService.isAccessibilityTrusted ? .granted : .notDetermined
            case .pasteboardRead:
                switch controller.clipboardStore.captureState {
                case .recording, .paused, .skippingNextCopy: return .granted
                case .systemAccessRestricted(.denied): return .denied
                case .systemAccessRestricted(.notDetermined), .inactive: return .notDetermined
                case .systemAccessRestricted: return .denied
                }
            case .folderBookmark:
                return .granted
            case .calendars:
                return controller.calendarPermissionState()
            case .automation:
                return controller.automationPermissionState()
            }
        }
    }

    func requestExplicitAccess(for permission: OSPermissionKind) async -> Bool {
        let controller: ApplicationController? = await MainActor.run { self.controller }
        guard let controller else { return false }
        let isAutomated = await MainActor.run { controller.automated }
        guard !isAutomated else { return false }
        switch permission {
        case .screenRecording:
            return await MainActor.run { controller.requestScreenRecordingPermission() }
        case .accessibility:
            return await MainActor.run { controller.clipboardStore.directPasteService.requestAccessibilityPermission() }
        case .pasteboardRead:
            return await MainActor.run {
                let state = controller.clipboardStore.requestInitialSystemAccess()
                return !state.isAccessRestricted
            }
        case .folderBookmark:
            await MainActor.run { controller.openSystemPrivacySettings(for: .folderBookmark) }
            return false
        case .calendars:
            return await controller.requestCalendarPermission()
        case .automation:
            await MainActor.run { controller.openSystemPrivacySettings(for: .automation) }
            return false
        }
    }

    func openSystemSettings(for permission: OSPermissionKind) async {
        await MainActor.run {
            self.controller?.presentPermissionCenter(focusing: permission, openSystemSettings: true)
        }
    }
}

/// Capability-gated pasteboard broker enforcing `.pasteboardObserve` / `.pasteboardWrite`, Mist Shield, and self-suppression.
private final class LivePluginPasteboardBroker: @unchecked Sendable, PluginPasteboardBroker {
    private let allowRead: Bool
    private let allowWrite: Bool
    private weak var controller: ApplicationController?

    init(allowRead: Bool, allowWrite: Bool, controller: ApplicationController) {
        self.allowRead = allowRead
        self.allowWrite = allowWrite
        self.controller = controller
    }

    func readCurrentText() async -> String? {
        guard allowRead else { return nil }
        return await MainActor.run {
            guard let controller = self.controller, !controller.clipboardStore.mistEnabled else { return nil }
            if let latest = controller.clipboardStore.items.first?.readableText, !latest.isEmpty {
                return latest
            }
            guard !controller.automated else { return nil }
            return controller.clipboardStore.broker.board.string(forType: .string)
        }
    }

    func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
        guard allowWrite else { return false }
        return await MainActor.run {
            guard let controller = self.controller else { return false }
            controller.writeSuppressedTextToPasteboard(text, currentHostOnly: currentHostOnly)
            return true
        }
    }

    func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool {
        guard allowWrite,
              let image = NSImage(data: pngData),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return false
        }
        return await MainActor.run {
            guard let controller = self.controller else { return false }
            return controller.writeSuppressedImageToPasteboard(pngData: pngData, cgImage: cgImage, currentHostOnly: currentHostOnly)
        }
    }
}

/// Feedback broker automatically respecting Mist Shield redaction and Reduce Motion.
private final class LivePluginFeedbackBroker: @unchecked Sendable, PluginFeedbackBroker {
    private weak var controller: ApplicationController?
    private let haptics = SystemHapticsPerformer()

    init(controller: ApplicationController) {
        self.controller = controller
    }

    func showToast(message: String, tone: PluginFeedbackTone) async {
        await MainActor.run {
            guard let controller = self.controller, !controller.automated else { return }
            let visible = controller.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : message
            let mapped: JadeNoticeTone = switch tone {
            case .info: .info
            case .success: .success
            case .warning: .warning
            case .error: .error
            }
            JadeToastPresenter.shared.show(visible, tone: mapped)
        }
    }

    func announceVoiceOver(_ message: String) async {
        await MainActor.run {
            guard let controller = self.controller else { return }
            let visible = controller.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : message
            _ = controller.voiceOverAnnouncer.announce(visible)
        }
    }

    func performHaptic(_ cue: PluginHapticCue) async {
        await MainActor.run {
            guard let controller = self.controller, !controller.automated else { return }
            let style = controller.currentUserSettings.general.hapticFeedbackStyle
            guard style != .off else { return }
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let kind: WeaveHapticKind = (cue == .alignment) ? .alignment : .confirmation
            self.haptics.perform(kind, style: style, reduceMotion: reduceMotion)
        }
    }

    func triggerReturnFlight(summary: String, assetID: UUID?) async {
        await MainActor.run {
            guard let controller = self.controller else { return }
            let visible = controller.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : summary
            controller.islandHost.triggerDeliberateCollect(
                summary: visible,
                sourcePoint: nil,
                sourceScreenID: nil,
                assetUUID: assetID,
                kind: .file,
                thumbnail: nil,
                isPinned: false
            )
        }
    }
}

/// Island wing arbitration broker routing plugin wing presence claims into `IslandWingArbitrator`.
private final class LivePluginWingBroker: @unchecked Sendable, PluginWingBroker {
    private let pluginID: String
    private weak var controller: ApplicationController?

    init(pluginID: String, controller: ApplicationController) {
        self.pluginID = pluginID
        self.controller = controller
    }

    func submitClaim(_ claim: PluginWingClaim) async {
        await MainActor.run {
            guard let controller = self.controller else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let side: IslandWingSide = (claim.side == .left) ? .left : .right
            let priority: IslandWingPriority = switch claim.priority {
            case .ambient: .ambient
            case .task: .task
            case .result: .result
            case .error: .error
            }
            let expiresAt = claim.durationSeconds.map { now + max(0.2, $0) }
            controller.islandHost.submitWingClaim(
                IslandWingClaim(
                    id: "\(self.pluginID).\(claim.id)",
                    pluginID: self.pluginID,
                    side: side,
                    priority: priority,
                    label: claim.label,
                    symbolName: claim.symbolName,
                    progress: claim.progress,
                    submittedAt: now,
                    expiresAt: expiresAt
                )
            )
        }
    }

    func withdrawClaim(id: String) async {
        await MainActor.run {
            self.controller?.islandHost.withdrawWingClaim(id: "\(self.pluginID).\(id)")
        }
    }

    func withdrawAllClaims() async {
        await MainActor.run {
            self.controller?.islandHost.withdrawWingClaims(forPluginID: self.pluginID)
        }
    }
}

/// Capability-gated Jade Pinning broker (injected only when `.overlayPinWindow` is granted).
private final class LivePluginPinBroker: @unchecked Sendable, PluginPinBroker {
    private weak var controller: ApplicationController?

    init(controller: ApplicationController) {
        self.controller = controller
    }

    func pinText(assetID: UUID, title: String, body: String) async {
        await MainActor.run {
            guard let controller = self.controller,
                  !controller.clipboardStore.mistEnabled else { return }
            controller.jadePinManager.pin(
                assetID: assetID,
                payload: .text(
                    title: title,
                    body: body,
                    onCopy: { [weak controller] text in
                        _ = controller?.clipboardStore.copyText(text)
                    }
                ),
                presentWindow: !controller.automated
            )
        }
    }

    func pinImageData(assetID: UUID, pngData: Data) async -> Bool {
        await MainActor.run {
            guard let controller = self.controller,
                  !controller.clipboardStore.mistEnabled,
                  let image = NSImage(data: pngData) else { return false }
            controller.jadePinManager.pin(
                assetID: assetID,
                payload: .image(image),
                presentWindow: !controller.automated
            )
            return true
        }
    }

    func unpin(assetID: UUID) async {
        await MainActor.run {
            self.controller?.jadePinManager.unpin(assetID: assetID)
        }
    }

    func isPinned(assetID: UUID) async -> Bool {
        await MainActor.run {
            self.controller?.jadePinManager.isHeld(assetID) ?? false
        }
    }
}

/// Redacted OSLog logger scoped to `pluginID` (never leaks PII/paths).
private struct LivePluginLogger: PluginLogger {
    let pluginID: String
    private let logger: Logger

    init(pluginID: String) {
        self.pluginID = pluginID
        self.logger = Logger(subsystem: "com.willxue.pw.weavepivot.plugin", category: pluginID)
    }

    func log(_ level: PluginLogLevel, _ message: String) {
        let safe = LogRedactor.redact(message)
        switch level {
        case .info:
            logger.info("\(safe, privacy: .public)")
        case .warning:
            logger.warning("\(safe, privacy: .public)")
        case .error:
            logger.error("\(safe, privacy: .public)")
        }
    }
}

/// One-shot `@MainActor` CoreLocation + MapKit reverse-geocoding helper (`ADR-026`, privacy-first).
/// Requests coarse city-level accuracy (`kCLLocationAccuracyKilometer`) only on explicit user click,
/// cleans up its delegate immediately, and bounds waiting to 8 seconds.
@MainActor
private final class SingleShotLocationFetcher: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var timeoutTask: Task<Void, Never>?

    isolated deinit {
        timeoutTask?.cancel()
    }

    func fetchLocation() async throws -> CLLocation {
        let status = manager.authorizationStatus
        switch status {
        case .denied, .restricted:
            throw PluginLocationError.permissionDenied
        default:
            break
        }

        return try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            self.manager.desiredAccuracy = kCLLocationAccuracyKilometer
            self.manager.delegate = self

            self.timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(8))
                self?.finish(with: .failure(PluginLocationError.timeout))
            }

            if status == .notDetermined {
                self.manager.requestWhenInUseAuthorization()
            } else {
                self.manager.requestLocation()
            }
        }
    }

    private func finish(with result: Result<CLLocation, Error>) {
        timeoutTask?.cancel()
        timeoutTask = nil
        manager.delegate = nil
        manager.stopUpdatingLocation()
        guard let cont = continuation else { return }
        continuation = nil
        cont.resume(with: result)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self, self.continuation != nil else { return }
            switch status {
            case .authorizedAlways:
                self.manager.requestLocation()
            case .denied, .restricted:
                self.finish(with: .failure(PluginLocationError.permissionDenied))
            case .notDetermined:
                break
            @unknown default:
                self.manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor [weak self] in
            self?.finish(with: .success(latest))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let nsError = error as NSError
        if nsError.domain == kCLErrorDomain && nsError.code == CLError.locationUnknown.rawValue {
            return
        }
        let mapped: Error = (nsError.domain == kCLErrorDomain && nsError.code == CLError.denied.rawValue)
            ? PluginLocationError.permissionDenied
            : PluginLocationError.unavailable
        Task { @MainActor [weak self] in
            self?.finish(with: .failure(mapped))
        }
    }
}

/// Host-side explicit-action location broker injected into plugin contexts (`ADR-026`).
private final class LivePluginLocationBroker: @unchecked Sendable, PluginLocationBroker {
    private weak var controller: ApplicationController?

    init(controller: ApplicationController) {
        self.controller = controller
    }

    func requestCurrentLocation(isUserInitiated: Bool) async throws -> PluginLocationReading {
        guard isUserInitiated else {
            throw PluginLocationError.userInteractionRequired
        }
        let allowed = await MainActor.run(body: { () -> Result<Void, PluginLocationError> in
            guard let controller = self.controller else { return .failure(.unavailable) }
            if controller.clipboardStore.mistEnabled { return .failure(.blockedByMistShield) }
            if controller.automated { return .failure(.unavailable) }
            return .success(())
        })
        if case .failure(let error) = allowed {
            throw error
        }

        let location = try await MainActor.run {
            SingleShotLocationFetcher()
        }.fetchLocation()

        var cityName: String?
        var regionName: String?
        var countryCode: String?
        if let request = MKReverseGeocodingRequest(location: location) {
            if let items = try? await request.mapItems, let first = items.first {
                cityName = first.addressRepresentations?.cityName ?? first.name
                regionName = first.addressRepresentations?.cityWithContext
                countryCode = first.addressRepresentations?.region?.identifier
            }
        }

        return PluginLocationReading(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            city: cityName,
            region: regionName,
            country: countryCode
        )
    }
}

extension ApplicationController {
    /// Builds capability-gated `PluginContextServices` for an activating plugin (`PLUGIN_ARCHITECTURE.md §6`).
    /// Privileged brokers are strictly `nil` unless the plugin declared and was granted the matching capability.
    nonisolated func makePluginServices(
        manifest: PluginManifest,
        granted: Set<PluginCapability>,
        optional: Set<PluginCapability>,
        settingsStore: PluginSettingsStore,
        dataStore: PluginDataStore,
        secretStore: PluginSecretStore,
        networkGateway: PluginNetworkGateway,
        taskEngine: TaskEngine,
        eventBus: KernelEventBus
    ) -> PluginContextServices {
        let allGranted = granted.union(optional)
        let pid = manifest.id

        let assetBroker: (any PluginAssetBroker)? = allGranted.contains(.assetStoreReadWrite)
            ? LivePluginAssetBroker(pluginID: pid, isBuiltInCore: manifest.tier == .builtInCore, controller: self)
            : nil
        let allowPBRead = allGranted.contains(.pasteboardObserve)
        let allowPBWrite = allGranted.contains(.pasteboardWrite)
        let pasteboardBroker: (any PluginPasteboardBroker)? = (allowPBRead || allowPBWrite)
            ? LivePluginPasteboardBroker(allowRead: allowPBRead, allowWrite: allowPBWrite, controller: self)
            : nil
        let pinBroker: (any PluginPinBroker)? = allGranted.contains(.overlayPinWindow)
            ? LivePluginPinBroker(controller: self)
            : nil
        let networkBroker: (any PluginNetworkBroker)? = allGranted.contains(.networkOutbound)
            ? networkGateway.broker(for: pid, policy: manifest.networkPolicy)
            : nil

        return PluginContextServices(
            assets: assetBroker,
            settings: settingsStore.broker(for: pid),
            tasks: LivePluginTaskBroker(pluginID: pid, engine: taskEngine),
            permissions: LivePluginPermissionBroker(controller: self),
            pasteboard: pasteboardBroker,
            feedback: LivePluginFeedbackBroker(controller: self),
            wings: LivePluginWingBroker(pluginID: pid, controller: self),
            pinning: pinBroker,
            dataDirectory: dataStore.broker(for: pid),
            eventBus: eventBus,
            logger: LivePluginLogger(pluginID: pid),
            network: networkBroker,
            secrets: secretStore.broker(for: pid),
            location: LivePluginLocationBroker(controller: self)
        )
    }
}

// MARK: - Built-in Plugin Host Actions (`ADR-016`, `BKD-03`)

/// Lock-protected current shell language so `@Sendable` plugin localization closures never touch `@MainActor` state.
final class PluginLanguageBox: @unchecked Sendable {
    private let lock = NSLock()
    private var language: ShellLanguage = .system

    var current: ShellLanguage { lock.withLock { language } }

    func set(_ next: ShellLanguage) {
        lock.withLock { language = next }
    }
}

/// Lock-protected Mist Shield state mirror so `@Sendable` Island widget renderers read redaction status thread-safely.
final class PluginMistStateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled: Bool = false

    var isEnabled: Bool { lock.withLock { enabled } }

    func set(_ next: Bool) {
        lock.withLock { enabled = next }
    }
}

extension ApplicationController {
    func makeBuiltInPluginLocalize() -> @Sendable (String) -> String {
        let box = pluginLanguageBox
        return { key in ShellL10n.text(key, language: box.current) }
    }

    func makeDeskHostActions() -> DeskPluginHostActions {
        DeskPluginHostActions(
            openDeskHub: { [weak self] assetID in
                self?.presentDeskHub(assetID: assetID)
            },
            pasteFromSystemPasteboard: { [weak self] in
                guard let self, !self.automated else { return 0 }
                return await self.deskStore.pasteFromSystemPasteboard().count
            },
            localize: makeBuiltInPluginLocalize()
        )
    }

    func makeClipboardHostActions() -> ClipboardPluginHostActions {
        ClipboardPluginHostActions(
            openClipboardHub: { [weak self] _ in
                self?.selectedDynamicPluginTabID = nil
                self?.openClipboardHistory(nil)
            },
            setMistEnabled: { [weak self] enabled in
                self?.setMistEnabled(enabled)
            },
            popAndPasteNextFromQueue: { [weak self] in
                guard let self, !self.automated else { return }
                if let outcome = await self.clipboardStore.popAndPasteNextFromQueue(yieldFocus: true) {
                    self.presentClipboardOutcome(outcome)
                }
            },
            toggleQuickMenu: { [weak self] in
                guard let self, !self.automated else { return }
                self.toggleClipboardQuickMenu()
            },
            localize: makeBuiltInPluginLocalize()
        )
    }

    func makeCaptureHostActions() -> CapturePluginHostActions {
        CapturePluginHostActions(
            openCaptureStudio: { [weak self] assetID in
                guard let self else { return }
                self.selectedDynamicPluginTabID = nil
                if let assetID {
                    self.openCaptureForLiveEditing(assetID)
                } else if self.isPluginEnabled(CapturePlugin.pluginID) {
                    self.selectedHubTab = .captures
                    self.apply(.openHub)
                }
            },
            onCaptureRequested: { [weak self] mode, seconds in
                guard let self, !self.automated, self.isPluginEnabled(CapturePlugin.pluginID) else { return }
                switch mode {
                case "region": _ = self.captureCoordinator.beginInteractiveCapture()
                case "repeat": _ = self.captureCoordinator.repeatLastRegionCapture()
                case "fullscreen": _ = self.captureCoordinator.beginFullscreenCapture()
                case "delayed": self.captureCoordinator.beginDelayedCapture(seconds: seconds)
                case "scrolling": _ = self.captureCoordinator.beginScrollingCapture(direction: .vertical)
                case "record": _ = self.captureCoordinator.beginQuickRecording()
                default: break
                }
            },
            localize: makeBuiltInPluginLocalize()
        )
    }

    func makeFlowHostActions() -> FlowPluginHostActions {
        FlowPluginHostActions(
            openFlowStudio: { [weak self] workflowID, assetIDs in
                guard let self, self.isPluginEnabled(FlowPlugin.pluginID) else { return }
                self.selectedDynamicPluginTabID = nil
                if !assetIDs.isEmpty {
                    self.flowRunner.stageAssets(assetIDs)
                    self.workflowOrchestrator.stageAssets(assetIDs)
                }
                if let workflowID, self.workflowOrchestrator.workflows.contains(where: { $0.id == workflowID }) {
                    self.workflowOrchestrator.selectedWorkflowID = workflowID
                }
                self.setFlowWorkspaceMode(.studio)
                self.selectedHubTab = .flow
                self.apply(.openHub)
            },
            openFlowPreset: { [weak self] preset, assetIDs in
                guard let self, self.isPluginEnabled(FlowPlugin.pluginID) else { return }
                self.selectedDynamicPluginTabID = nil
                if !assetIDs.isEmpty {
                    self.flowRunner.stageAssets(assetIDs)
                    self.workflowOrchestrator.stageAssets(assetIDs)
                }
                self.flowRunner.selectedPreset = preset
                self.selectOrCloneFlowRecipe(preset.correspondingRecipeID)
                self.setFlowWorkspaceMode(.studio)
                self.selectedHubTab = .flow
                self.apply(.openHub)
            },
            onAutoRuleSuggestionsChanged: { [weak self] enabled in
                self?.deskStore.setAutoRuleSuggestionsEnabled(enabled)
            },
            localize: makeBuiltInPluginLocalize()
        )
    }

    func makeToolboxHostActions() -> ArchiveConvertPluginHostActions {
        ArchiveConvertPluginHostActions(
            openToolboxHub: { [weak self] toolID in
                guard let self, self.isPluginEnabled(ArchiveConvertPlugin.pluginID) else { return }
                self.selectedDynamicPluginTabID = nil
                if let toolID {
                    self.archiveConvertStore.openTool(toolID)
                }
                self.selectedHubTab = .toolbox
                self.apply(.openHub)
            },
            localize: makeBuiltInPluginLocalize()
        )
    }

    func makeQuickNoteHostActions() -> QuickNotePluginHostActions {
        let mistBox = pluginMistStateBox
        return QuickNotePluginHostActions(
            isMistEnabled: { mistBox.isEnabled },
            localize: makeBuiltInPluginLocalize(),
            onDeskAssetsMutated: { [weak self] in
                await MainActor.run {
                    guard let self else { return }
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        await self.deskStore.reload()
                        self.syncIslandShelf()
                        self.syncWeftAssets()
                    }
                }
            }
        )
    }

    func makeCalendarHostActions() -> CalendarPluginHostActions {
        let mistBox = pluginMistStateBox
        let isAutomated = automated
        return CalendarPluginHostActions(
            isMistEnabled: { mistBox.isEnabled },
            localize: makeBuiltInPluginLocalize(),
            openURL: { url in
                guard !isAutomated, url.scheme?.lowercased() == "https" else { return }
                Task { @MainActor in
                    NSWorkspace.shared.open(url)
                }
            },
            openCalendarApp: {
                guard !isAutomated else { return }
                Task { @MainActor in
                    if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
                        let config = NSWorkspace.OpenConfiguration()
                        NSWorkspace.shared.openApplication(at: appURL, configuration: config)
                    }
                }
            }
        )
    }

    func makeMediaHostActions() -> MediaControlPluginHostActions {
        let mistBox = pluginMistStateBox
        return MediaControlPluginHostActions(
            isMistEnabled: { mistBox.isEnabled },
            localize: makeBuiltInPluginLocalize(),
            onPlaybackStateChanged: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.islandHost.refreshActiveIslandWidgetSnapshots()
                    self.islandHost.refreshIslandLiveWings()
                }
            }
        )
    }

    func makeMenuBarHostActions() -> MenuBarPluginHostActions {
        let mistBox = pluginMistStateBox
        let localizeKey = makeBuiltInPluginLocalize()
        return MenuBarPluginHostActions(
            isMistEnabled: { mistBox.isEnabled },
            currentWorkspaceProfileID: { [weak self] in
                guard let self else { return nil }
                if let customID = self.pluginState.activeCustomProfileID {
                    return customID.uuidString
                }
                return self.pluginState.activeWorkspaceProfile?.rawValue
            },
            localize: { key, fallback in
                let resolved = localizeKey(key)
                return resolved == key ? fallback : resolved
            },
            openAccessibilitySettings: { [weak self] in
                guard let self, !self.automated else { return }
                self.presentPermissionCenter(focusing: .accessibility, openSystemSettings: true)
            },
            showToast: { [weak self] message, isWarning in
                guard let self, !self.automated else { return }
                let visible = self.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : message
                JadeToastPresenter.shared.show(visible, tone: isWarning ? .warning : .info)
            },
            refreshIslandWidgets: { [weak self] in
                self?.islandHost.refreshActiveIslandWidgetSnapshots()
            },
            openCompartment: { [weak self] in
                guard let self, !self.automated else { return }
                self.islandHost.selectPluginCompartment(WeaveMenuBarPlugin.widgetID)
            },
            openQuickSearch: { [weak self] in
                guard let self, !self.automated else { return }
                if !self.menus.presentPinnedMenuBarDeckPopover(autoFocusSearch: true) {
                    self.islandHost.selectPluginCompartment(WeaveMenuBarPlugin.widgetID)
                }
            },
            onGestureRevealConfigChanged: { [weak self] hoverRevealPopover, scrollRevealTopBar in
                self?.menus.updateMenuBarGestureReveal(
                    hoverRevealPopover: hoverRevealPopover,
                    scrollRevealTopBar: scrollRevealTopBar
                )
            },
            onSettingsChanged: { [weak self] in
                self?.pluginSettingsRevision &+= 1
            }
        )
    }

    func makeZhiweiHostActions() -> ZhiweiPluginHostActions {
        let mistBox = pluginMistStateBox
        let isAutomated = automated
        return ZhiweiPluginHostActions(
            isMistEnabled: { mistBox.isEnabled },
            localize: makeBuiltInPluginLocalize(),
            onLiveStateChanged: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.islandHost.refreshActiveIslandWidgetSnapshots()
                    self.islandHost.refreshIslandLiveWings()
                }
            },
            onSettingsChanged: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.pluginSettingsRevision &+= 1
                }
            },
            onTransientPulse: { [weak self] pulse in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.islandHost.presentTransientPulse(pulse)
                }
            },
            onDismissTransientPulses: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.islandHost.dismissTransientPulses(forPluginID: WeaveZhiweiPlugin.pluginID)
                }
            },
            onDismissAgentPulses: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.islandHost.dismissTransientPulses(
                        forPluginID: WeaveZhiweiPlugin.pluginID,
                        idPrefix: "zhiwei.agent."
                    )
                }
            },
            onOpenCompartment: { [weak self] in
                guard let self, !isAutomated else { return }
                Task { @MainActor [weak self] in
                    self?.islandHost.selectPluginCompartment(WeaveZhiweiPlugin.widgetID)
                }
            },
            openFile: { url in
                let targetURL = url.standardizedFileURL
                let exists = targetURL.isFileURL && FileManager.default.fileExists(atPath: targetURL.path)
                let log = Logger(subsystem: "com.willxue.pw.weavepivot", category: "ZhiweiBroker")
                guard !isAutomated, exists else {
                    log.notice("openFile skipped automated=\(isAutomated, privacy: .public) exists=\(exists, privacy: .public)")
                    return false
                }
                Task { @MainActor in
                    if let appURL = NSWorkspace.shared.urlForApplication(toOpen: targetURL) {
                        if let bundleID = Bundle(url: appURL)?.bundleIdentifier,
                           let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
                            NSApp?.yieldActivation(to: running)
                        }
                        let config = NSWorkspace.OpenConfiguration()
                        config.activates = true
                        config.hidesOthers = false
                        NSWorkspace.shared.open([targetURL], withApplicationAt: appURL, configuration: config) { _, error in
                            if error != nil {
                                Task { @MainActor in
                                    NSWorkspace.shared.open(targetURL)
                                }
                            }
                        }
                    } else {
                        let openConfig = NSWorkspace.OpenConfiguration()
                        openConfig.activates = true
                        openConfig.hidesOthers = false
                        NSWorkspace.shared.open(targetURL, configuration: openConfig, completionHandler: nil)
                    }
                    log.notice("openFile dispatched")
                }
                return true
            },
            revealInFinder: { url in
                let targetURL = url.standardizedFileURL
                let exists = targetURL.isFileURL && FileManager.default.fileExists(atPath: targetURL.path)
                let log = Logger(subsystem: "com.willxue.pw.weavepivot", category: "ZhiweiBroker")
                guard !isAutomated, exists else {
                    log.notice("revealInFinder skipped automated=\(isAutomated, privacy: .public) exists=\(exists, privacy: .public)")
                    return
                }
                Task { @MainActor in
                    if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
                        if finder.isHidden {
                            finder.unhide()
                        }
                        if NSApp?.isActive == true {
                            NSApp?.yieldActivation(to: finder)
                        }
                    }
                    NSWorkspace.shared.activateFileViewerSelecting([targetURL])
                    let finderURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.finder")
                        ?? URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = true
                    config.hidesOthers = false
                    NSWorkspace.shared.openApplication(at: finderURL, configuration: config) { runningApp, error in
                        let ok = (error == nil)
                        log.notice("revealInFinder openApplication ok=\(ok, privacy: .public) pid=\(runningApp?.processIdentifier ?? -1, privacy: .public)")
                    }
                }
            },
            revealFilesInFinder: { urls in
                let existing = urls
                    .map(\.standardizedFileURL)
                    .filter { $0.isFileURL && FileManager.default.fileExists(atPath: $0.path) }
                let log = Logger(subsystem: "com.willxue.pw.weavepivot", category: "ZhiweiBroker")
                guard !isAutomated, !existing.isEmpty else {
                    log.notice("revealFilesInFinder skipped automated=\(isAutomated, privacy: .public) count=\(existing.count, privacy: .public)")
                    return
                }
                Task { @MainActor in
                    if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
                        if finder.isHidden {
                            finder.unhide()
                        }
                        if NSApp?.isActive == true {
                            NSApp?.yieldActivation(to: finder)
                        }
                    }
                    NSWorkspace.shared.activateFileViewerSelecting(existing)
                    let finderURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.finder")
                        ?? URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = true
                    config.hidesOthers = false
                    NSWorkspace.shared.openApplication(at: finderURL, configuration: config) { runningApp, error in
                        let ok = (error == nil)
                        log.notice("revealFilesInFinder openApplication ok=\(ok, privacy: .public) count=\(existing.count, privacy: .public) pid=\(runningApp?.processIdentifier ?? -1, privacy: .public)")
                    }
                }
            },
            collectFileToDesk: { [weak self] url in
                guard let self, url.isFileURL, FileManager.default.fileExists(atPath: url.path) else {
                    return false
                }
                return await Task { @MainActor in
                    let ingested = await self.deskStore.ingestDroppedURLs([url])
                    await self.deskStore.reload()
                    self.syncIslandShelf()
                    self.syncWeftAssets()
                    if !isAutomated && !ingested.isEmpty {
                        JadeToastPresenter.shared.show(
                            self.localizedPluginText("zhiwei.downloads.collectedToast", pluginID: WeaveZhiweiPlugin.pluginID),
                            tone: .success
                        )
                    }
                    return !ingested.isEmpty
                }.value
            },
            collectFilesToDesk: { [weak self] urls in
                guard let self else { return false }
                let existing = urls
                    .map(\.standardizedFileURL)
                    .filter { $0.isFileURL && FileManager.default.fileExists(atPath: $0.path) }
                guard !existing.isEmpty else { return false }
                return await Task { @MainActor in
                    let ingested = await self.deskStore.ingestDroppedURLs(existing)
                    await self.deskStore.reload()
                    self.syncIslandShelf()
                    self.syncWeftAssets()
                    if !isAutomated && !ingested.isEmpty {
                        JadeToastPresenter.shared.show(
                            self.localizedPluginText("zhiwei.downloads.collectedToast", pluginID: WeaveZhiweiPlugin.pluginID),
                            tone: .success
                        )
                    }
                    return !ingested.isEmpty
                }.value
            },
            ejectVolume: { [weak self] url in
                guard !isAutomated, url.isFileURL else { return false }
                let target = url.standardizedFileURL
                return await Task.detached(priority: .userInitiated) {
                    do {
                        try NSWorkspace.shared.unmountAndEjectDevice(at: target)
                        await MainActor.run { [weak self] in
                            guard let self else { return }
                            JadeToastPresenter.shared.show(
                                self.localizedPluginText("zhiwei.disk.ejectedToast", pluginID: WeaveZhiweiPlugin.pluginID),
                                tone: .success
                            )
                        }
                        return true
                    } catch {
                        await MainActor.run { [weak self] in
                            guard let self else { return }
                            JadeToastPresenter.shared.show(
                                self.localizedPluginText("zhiwei.disk.ejectFailedToast", pluginID: WeaveZhiweiPlugin.pluginID),
                                tone: .warning
                            )
                        }
                        return false
                    }
                }.value
            },
            setAutoMistEnabled: { [weak self] enabled in
                Task { @MainActor [weak self] in
                    self?.setMistEnabled(enabled)
                }
            },
            copyTextToClipboard: { [weak self] text in
                guard !isAutomated, !text.isEmpty else { return }
                Task { @MainActor [weak self] in
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(text, forType: .string)
                    if let self {
                        JadeToastPresenter.shared.show(
                            self.localizedPluginText("zhiwei.agent.hookCopiedToast", pluginID: WeaveZhiweiPlugin.pluginID),
                            tone: .success
                        )
                    }
                }
            },
            playCompletionFeedback: { [weak self] in
                guard !isAutomated else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.playJadeAcousticIfEnabled(.flowChime)
                    let style = self.currentUserSettings.general.hapticFeedbackStyle
                    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                    if style != .off, !reduceMotion {
                        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                    }
                }
            },
            isPrimaryMouseButtonDown: {
                (NSEvent.pressedMouseButtons & 1) != 0
            },
            frontmostAppBundleID: {
                NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            },
            activateApplication: { bundleID, appName in
                guard !isAutomated else { return false }
                let normalizedBundle = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines)
                let normalizedName = appName?.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { @MainActor in
                    var running: NSRunningApplication?
                    if let bid = normalizedBundle, !bid.isEmpty {
                        running = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first
                    }
                    if running == nil, let name = normalizedName, !name.isEmpty {
                        running = NSWorkspace.shared.runningApplications.first { app in
                            app.activationPolicy == .regular
                                && (app.localizedName?.localizedCaseInsensitiveCompare(name) == .orderedSame)
                        }
                    }
                    if let target = running {
                        if NSApp?.isActive == true {
                            NSApp?.yieldActivation(to: target)
                        }
                        _ = target.activate(from: NSRunningApplication.current, options: [])
                    } else if let bid = normalizedBundle,
                              let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                        let cfg = NSWorkspace.OpenConfiguration()
                        cfg.activates = true
                        cfg.hidesOthers = false
                        NSWorkspace.shared.openApplication(at: appURL, configuration: cfg) { _, _ in }
                    }
                }
                return true
            },
            showToast: { message, isWarning in
                guard !isAutomated, !message.isEmpty else { return }
                Task { @MainActor in
                    JadeToastPresenter.shared.show(message, tone: isWarning ? .warning : .success)
                }
            }
        )
    }

    func presentDeskHub(assetID: UUID?) {
        selectedDynamicPluginTabID = nil
        selectedHubTab = .desk
        if let assetID {
            deskStore.selection.selectSingle(assetID)
        }
        apply(.openHub)
    }
}
