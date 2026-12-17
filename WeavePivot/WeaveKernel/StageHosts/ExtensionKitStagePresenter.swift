import AppKit
import SwiftUI
#if canImport(ExtensionFoundation)
import ExtensionFoundation
#endif
#if canImport(ExtensionKit)
import ExtensionKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
#endif

/// Out-of-process `EXHostViewController` SwiftUI bridge living in `StageHosts/` (`ADR-016`, `BKD-02`).
/// Safely isolates remote ExtensionKit rendering and forwards crash/deactivation signals without affecting host UI.
@MainActor
public struct ExtensionKitStageView: NSViewControllerRepresentable {
    public let bundleIdentifier: String
    public let sceneID: String
    public let onActivated: (@MainActor () -> Void)?
    public let onDeactivated: (@MainActor (Error?) -> Void)?

    public init(
        bundleIdentifier: String,
        sceneID: String = ExtensionKitHostConfig.defaultSceneIdentifier,
        onActivated: (@MainActor () -> Void)? = nil,
        onDeactivated: (@MainActor (Error?) -> Void)? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.sceneID = sceneID
        self.onActivated = onActivated
        self.onDeactivated = onDeactivated
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onActivated: onActivated, onDeactivated: onDeactivated)
    }

    public func makeNSViewController(context: Context) -> NSViewController {
        #if canImport(ExtensionKit) && canImport(ExtensionFoundation)
        let host = EXHostViewController()
        host.delegate = context.coordinator
        context.coordinator.configure(host: host, bundleIdentifier: bundleIdentifier, sceneID: sceneID)
        return host
        #else
        return NSViewController()
        #endif
    }

    public func updateNSViewController(_ nsViewController: NSViewController, context: Context) {
        context.coordinator.onActivated = onActivated
        context.coordinator.onDeactivated = onDeactivated
        #if canImport(ExtensionKit) && canImport(ExtensionFoundation)
        if let host = nsViewController as? EXHostViewController {
            context.coordinator.configure(host: host, bundleIdentifier: bundleIdentifier, sceneID: sceneID)
        }
        #endif
    }

    public static func dismantleNSViewController(_ nsViewController: NSViewController, coordinator: Coordinator) {
        coordinator.cancelLoad()
    }

    @MainActor
    public final class Coordinator: NSObject {
        var onActivated: (@MainActor () -> Void)?
        var onDeactivated: (@MainActor (Error?) -> Void)?
        private var loadTask: Task<Void, Never>?
        private var lastBundleIdentifier: String?
        private var lastSceneID: String?

        init(onActivated: (@MainActor () -> Void)?, onDeactivated: (@MainActor (Error?) -> Void)?) {
            self.onActivated = onActivated
            self.onDeactivated = onDeactivated
        }

        func cancelLoad() {
            loadTask?.cancel()
            loadTask = nil
        }

        #if canImport(ExtensionKit) && canImport(ExtensionFoundation)
        func configure(host: EXHostViewController, bundleIdentifier: String, sceneID: String) {
            guard lastBundleIdentifier != bundleIdentifier || lastSceneID != sceneID else { return }
            lastBundleIdentifier = bundleIdentifier
            lastSceneID = sceneID
            loadTask?.cancel()
            loadTask = Task { @MainActor [weak self, weak host] in
                do {
                    let point = try AppExtensionPoint(identifier: ExtensionKitHostConfig.extensionPointStaticIdentifier)
                    let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: point)
                    guard !Task.isCancelled, let host else { return }
                    if let match = monitor.identities.first(where: { $0.bundleIdentifier == bundleIdentifier }) {
                        host.configuration = EXHostViewController.Configuration(
                            appExtension: match,
                            sceneID: sceneID
                        )
                    } else {
                        self?.onDeactivated?(ExtensionKitHostError.missingAppexBundle)
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.onDeactivated?(error)
                }
            }
        }
        #endif
    }
}

#if canImport(ExtensionKit)
extension ExtensionKitStageView.Coordinator: EXHostViewControllerDelegate {
    public func hostViewControllerDidActivate(_ viewController: EXHostViewController) {
        onActivated?()
    }

    public func hostViewControllerWillDeactivate(_ viewController: EXHostViewController, error: (any Error)?) {
        onDeactivated?(error)
    }
}
#endif
