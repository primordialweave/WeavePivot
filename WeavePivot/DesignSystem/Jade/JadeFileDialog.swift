import AppKit
import UniformTypeIdentifiers

internal struct JadeFileDialogConfiguration: Equatable, Sendable {
    let isSavePanel: Bool
    let canChooseFiles: Bool
    let canChooseDirectories: Bool
    let allowsMultipleSelection: Bool
    let canCreateDirectories: Bool
    let treatsFilePackagesAsDirectories: Bool
    let allowedContentTypes: [UTType]
    let prompt: String?
    let message: String?
    let suggestedName: String?

    static func open(
        selection: JadeFileDialog.Selection = .files,
        types: [UTType] = [],
        allowsMultiple: Bool = false,
        canCreateFolders: Bool = false,
        treatsPackagesAsFolders: Bool = false,
        prompt: String? = nil,
        message: String? = nil
    ) -> JadeFileDialogConfiguration {
        JadeFileDialogConfiguration(
            isSavePanel: false,
            canChooseFiles: selection != .folders,
            canChooseDirectories: selection != .files,
            allowsMultipleSelection: allowsMultiple,
            canCreateDirectories: canCreateFolders,
            treatsFilePackagesAsDirectories: treatsPackagesAsFolders,
            allowedContentTypes: types,
            prompt: prompt,
            message: message,
            suggestedName: nil
        )
    }

    static func save(
        suggestedName: String,
        types: [UTType] = []
    ) -> JadeFileDialogConfiguration {
        JadeFileDialogConfiguration(
            isSavePanel: true,
            canChooseFiles: false,
            canChooseDirectories: false,
            allowsMultipleSelection: false,
            canCreateDirectories: true,
            treatsFilePackagesAsDirectories: false,
            allowedContentTypes: types,
            prompt: nil,
            message: nil,
            suggestedName: suggestedName
        )
    }
}

/// App-owned file selection wrapping native macOS `NSOpenPanel` / `NSSavePanel`
/// with non-blocking sheet/modeless presentation so SwiftUI button callbacks never freeze.
@MainActor
public final class JadeFileDialog {
    public enum Selection: Equatable, Sendable {
        case files
        case folders
        case filesAndFolders
    }

    public static func open(
        selection: Selection = .files,
        types: [UTType] = [],
        allowsMultiple: Bool = false,
        canCreateFolders: Bool = false,
        treatsPackagesAsFolders: Bool = false,
        prompt: String? = nil,
        message: String? = nil,
        relativeTo host: NSWindow? = nil
    ) async -> [URL] {
        let config = JadeFileDialogConfiguration.open(
            selection: selection,
            types: types,
            allowsMultiple: allowsMultiple,
            canCreateFolders: canCreateFolders,
            treatsPackagesAsFolders: treatsPackagesAsFolders,
            prompt: prompt,
            message: message
        )
        let dialog = JadeFileDialog(configuration: config)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                dialog.present(relativeTo: host) { urls in
                    continuation.resume(returning: urls)
                }
            }
        } onCancel: {
            Task { @MainActor in
                dialog.cancel()
            }
        }
    }

    public static func save(
        suggestedName: String,
        types: [UTType] = [],
        relativeTo host: NSWindow? = nil
    ) async -> URL? {
        let config = JadeFileDialogConfiguration.save(
            suggestedName: suggestedName,
            types: types
        )
        let dialog = JadeFileDialog(configuration: config)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                dialog.present(relativeTo: host) { urls in
                    continuation.resume(returning: urls.first)
                }
            }
        } onCancel: {
            Task { @MainActor in
                dialog.cancel()
            }
        }
    }

    /// Presents a non-blocking native open panel document-modally on `host` (or the active normal window),
    /// falling back to a standalone modeless panel when no host window is available.
    @discardableResult
    public static func beginOpen(
        selection: Selection = .files,
        types: [UTType] = [],
        allowsMultiple: Bool = false,
        canCreateFolders: Bool = false,
        treatsPackagesAsFolders: Bool = false,
        prompt: String? = nil,
        message: String? = nil,
        relativeTo host: NSWindow? = nil,
        completion: @escaping @MainActor ([URL]) -> Void
    ) -> JadeFileDialog {
        let config = JadeFileDialogConfiguration.open(
            selection: selection,
            types: types,
            allowsMultiple: allowsMultiple,
            canCreateFolders: canCreateFolders,
            treatsPackagesAsFolders: treatsPackagesAsFolders,
            prompt: prompt,
            message: message
        )
        let dialog = JadeFileDialog(configuration: config)
        dialog.present(relativeTo: host, completion: completion)
        return dialog
    }

    /// Presents a non-blocking native save panel document-modally when the caller has a host.
    @discardableResult
    public static func beginSave(
        suggestedName: String,
        types: [UTType] = [],
        relativeTo host: NSWindow? = nil,
        completion: @escaping @MainActor (URL?) -> Void
    ) -> JadeFileDialog {
        let config = JadeFileDialogConfiguration.save(
            suggestedName: suggestedName,
            types: types
        )
        let dialog = JadeFileDialog(configuration: config)
        dialog.present(relativeTo: host) { completion($0.first) }
        return dialog
    }

    internal static func makeNativePanel(for config: JadeFileDialogConfiguration) -> NSSavePanel {
        if config.isSavePanel {
            let panel = NSSavePanel()
            panel.canCreateDirectories = config.canCreateDirectories
            panel.nameFieldStringValue = config.suggestedName ?? ""
            if !config.allowedContentTypes.isEmpty {
                panel.allowedContentTypes = config.allowedContentTypes
            }
            return panel
        } else {
            let panel = NSOpenPanel()
            panel.canChooseFiles = config.canChooseFiles
            panel.canChooseDirectories = config.canChooseDirectories
            panel.allowsMultipleSelection = config.allowsMultipleSelection
            panel.canCreateDirectories = config.canCreateDirectories
            panel.treatsFilePackagesAsDirectories = config.treatsFilePackagesAsDirectories
            if !config.allowedContentTypes.isEmpty {
                panel.allowedContentTypes = config.allowedContentTypes
            }
            if let prompt = config.prompt {
                panel.prompt = prompt
            }
            if let message = config.message {
                panel.message = message
            }
            return panel
        }
    }

    private static var activeDialogs: [ObjectIdentifier: JadeFileDialog] = [:]

    private let panel: NSSavePanel
    private var onComplete: (@MainActor ([URL]) -> Void)?
    private weak var sheetHost: NSWindow?
    private var isCancelled = false

    internal static var testingActiveDialogCount: Int { activeDialogs.count }
    internal var testingPanel: NSSavePanel { panel }
    internal var isPresentedAsSheet: Bool { sheetHost != nil }

    private init(configuration: JadeFileDialogConfiguration) {
        self.panel = Self.makeNativePanel(for: configuration)
    }

    public func cancel() {
        isCancelled = true
        guard onComplete != nil else { return }
        panel.cancel(nil)
        completePresentation([])
    }

    private func present(relativeTo host: NSWindow?, completion: @escaping @MainActor ([URL]) -> Void) {
        guard !Task.isCancelled, !isCancelled else {
            completion([])
            return
        }
        guard let application = NSApp else {
            completion([])
            return
        }
        Self.activeDialogs[ObjectIdentifier(self)] = self
        onComplete = completion

        let handleResponse: @Sendable (NSApplication.ModalResponse) -> Void = { [weak self] response in
            Task { @MainActor in
                guard let self else { return }
                self.finish(response: response)
            }
        }

        if let resolvedHost = Self.resolveSheetHost(relativeTo: host) {
            sheetHost = resolvedHost
            panel.beginSheetModal(for: resolvedHost, completionHandler: handleResponse)
        } else {
            application.activate()
            panel.begin(completionHandler: handleResponse)
        }
    }

    private static func resolveSheetHost(relativeTo explicitHost: NSWindow?) -> NSWindow? {
        if let explicitHost,
           explicitHost.isVisible,
           explicitHost.attachedSheet == nil,
           !explicitHost.ignoresMouseEvents {
            return explicitHost
        }
        guard let application = NSApp else { return nil }
        for candidate in [application.keyWindow, application.mainWindow].compactMap({ $0 }) {
            if candidate.isVisible,
               candidate.attachedSheet == nil,
               !candidate.ignoresMouseEvents,
               candidate.level == .normal,
               !(candidate is NSPanel) {
                return candidate
            }
        }
        return nil
    }

    private func finish(response: NSApplication.ModalResponse) {
        let urls: [URL]
        if response == .OK {
            if let openPanel = panel as? NSOpenPanel {
                urls = openPanel.urls
            } else {
                urls = panel.url.map { [$0] } ?? []
            }
        } else {
            urls = []
        }
        completePresentation(urls)
    }

    private func completePresentation(_ urls: [URL]) {
        guard let completion = onComplete else { return }
        onComplete = nil
        sheetHost = nil
        Self.activeDialogs.removeValue(forKey: ObjectIdentifier(self))
        completion(urls)
    }
}
