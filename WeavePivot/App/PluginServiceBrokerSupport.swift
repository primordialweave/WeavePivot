import AppKit
import CoreLocation
import Foundation
import MapKit
import WeavePluginKit
import WeaveKernelCore
import WeaveServices

/// One-shot `@MainActor` CoreLocation + MapKit reverse-geocoding helper (`ADR-026`, privacy-first).
/// Requests coarse city-level accuracy (`kCLLocationAccuracyKilometer`) only on explicit user click,
/// cleans up its delegate immediately, and bounds waiting to 8 seconds.
@MainActor
final class SingleShotLocationFetcher: NSObject, CLLocationManagerDelegate {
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
final class LivePluginLocationBroker: @unchecked Sendable, PluginLocationBroker {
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

/// Capability-gated translation broker routing through `ApplicationController.translationRouter` (`ADR-006`, `ADR-040`).
final class LivePluginTranslationBroker: PluginTranslationBroker, @unchecked Sendable {
    private weak var controller: ApplicationController?
    private let serviceOverride: (any OfflineTranslationProviding)?

    init(
        controller: ApplicationController,
        service: (any OfflineTranslationProviding)? = nil
    ) {
        self.controller = controller
        self.serviceOverride = service
    }

    private func resolveService() async -> any OfflineTranslationProviding {
        if let serviceOverride { return serviceOverride }
        return await MainActor.run { [weak self] in
            self?.controller?.translationRouter ?? TranslationServiceRegistry.shared.current
        }
    }

    func supportedLanguageCodes() async -> [String] {
        await resolveService().supportedLanguageCodes()
    }

    func inferLanguagePair(for text: String) -> (sourceCode: String, targetCode: String) {
        LiveOfflineTranslationService().inferLanguagePair(
            for: text,
            preferredTargetCode: OfflineTranslationPreferences.preferredTargetCode
        )
    }

    func activeEngineID() async -> TranslationEngineID {
        await MainActor.run { [weak self] in
            self?.controller?.translationRouter.configuration.primaryEngine ?? .appleOffline
        }
    }

    func translateOffline(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode
    ) async -> OfflineTranslationOutcome {
        let mistActive = await MainActor.run { [weak self] in
            self?.controller?.clipboardStore.mistEnabled ?? false
        }
        guard !mistActive else { return .failed("Mist Shield active") }
        return await resolveService().translateStrictlyOffline(
            text,
            sourceCode: sourceCode,
            targetCode: targetCode,
            outputMode: outputMode
        )
    }

    func translate(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode,
        engineOverride: TranslationEngineID?
    ) async -> OfflineTranslationOutcome {
        let mistActive = await MainActor.run { [weak self] in
            self?.controller?.clipboardStore.mistEnabled ?? false
        }
        guard !mistActive else { return .failed("Mist Shield active") }
        let svc = await resolveService()
        if let router = svc as? TranslationRouter {
            return await router.translate(
                text,
                sourceCode: sourceCode,
                targetCode: targetCode,
                outputMode: outputMode,
                engineOverride: engineOverride
            )
        }
        return await svc.translateStrictlyOffline(
            text,
            sourceCode: sourceCode,
            targetCode: targetCode,
            outputMode: outputMode
        )
    }

    func translateBatchOffline(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?
    ) async -> [OfflineTranslationOutcome] {
        let mistActive = await MainActor.run { [weak self] in
            self?.controller?.clipboardStore.mistEnabled ?? false
        }
        guard !mistActive else { return texts.map { _ in .failed("Mist Shield active") } }
        return await resolveService().translateBatchStrictlyOffline(
            texts,
            sourceCode: sourceCode,
            targetCode: targetCode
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

/// Lock-protected cloud-translation `SensitiveContentFilter` mirror carrying user + plugin custom regex patterns (`ADR-006`, `ADR-040`).
final class PluginSensitiveFilterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var filter = SensitiveContentFilter(isEnabled: true)

    func containsSensitiveContent(_ text: String) -> Bool {
        let current = lock.withLock { filter }
        return current.match(in: text) != nil
    }

    func set(customPatterns: [String]) {
        let next = SensitiveContentFilter(isEnabled: true, customPatterns: customPatterns)
        lock.withLock { filter = next }
    }
}
