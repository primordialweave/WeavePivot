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
        let targetBundleID = bundleIdentifier
        let targetScene = sceneID
        Task { @MainActor in
            if let point = try? AppExtensionPoint(identifier: ExtensionKitHostConfig.extensionPointStaticIdentifier),
               let monitor = try? await AppExtensionPoint.Monitor(appExtensionPoint: point),
               let match = monitor.identities.first(where: { $0.bundleIdentifier == targetBundleID }) {
                host.configuration = EXHostViewController.Configuration(
                    appExtension: match,
                    sceneID: targetScene
                )
            }
        }
        return host
        #else
        return NSViewController()
        #endif
    }

    public func updateNSViewController(_ nsViewController: NSViewController, context: Context) {
        context.coordinator.onActivated = onActivated
        context.coordinator.onDeactivated = onDeactivated
    }

    @MainActor
    public final class Coordinator: NSObject {
        var onActivated: (@MainActor () -> Void)?
        var onDeactivated: (@MainActor (Error?) -> Void)?

        init(onActivated: (@MainActor () -> Void)?, onDeactivated: (@MainActor (Error?) -> Void)?) {
            self.onActivated = onActivated
            self.onDeactivated = onDeactivated
        }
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
