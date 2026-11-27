import AppKit
import ApplicationServices
import Foundation
import QuickLookUI
import UniformTypeIdentifiers

// MARK: - Source Application Icon & Display Name Cache (`CLP-05`)

public struct SourceAppInfo: Sendable {
    public let bundleID: String
    public let displayName: String
    public let icon: NSImage?
}

/// Main-actor cached resolver mapping recorded application bundle IDs to friendly display names
/// and sized AppKit icons without repeating `NSWorkspace` lookups during list scrolling (`CLP-05`).
@MainActor
public final class SourceAppMetadataResolver {
    public static let shared = SourceAppMetadataResolver()

    private struct CachedEntry {
        let displayName: String
        let icon: NSImage?
    }

    private var cache: [String: CachedEntry] = [:]

    public init() {}

    public func resolve(bundleID: String?, fallbackName: String) -> SourceAppInfo {
        guard let bundleID, !bundleID.isEmpty else {
            return SourceAppInfo(bundleID: "", displayName: fallbackName, icon: nil)
        }
        if bundleID == Bundle.main.bundleIdentifier {
            return SourceAppInfo(bundleID: bundleID, displayName: fallbackName, icon: NSApp.applicationIconImage)
        }
        if let hit = cache[bundleID] {
            return SourceAppInfo(bundleID: bundleID, displayName: hit.displayName, icon: hit.icon)
        }

        let resolvedName: String
        let resolvedIcon: NSImage?
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let rawName = FileManager.default.displayName(atPath: appURL.path)
            if rawName.isEmpty {
                resolvedName = bundleID
            } else {
                resolvedName = rawName.hasSuffix(".app") ? String(rawName.dropLast(4)) : rawName
            }
            let icon = NSWorkspace.shared.icon(forFile: appURL.path)
            icon.size = NSSize(width: 18, height: 18)
            resolvedIcon = icon
        } else {
            resolvedName = bundleID
            resolvedIcon = nil
        }

        cache[bundleID] = CachedEntry(displayName: resolvedName, icon: resolvedIcon)
        return SourceAppInfo(bundleID: bundleID, displayName: resolvedName, icon: resolvedIcon)
    }
}

// MARK: - Optional Accessibility-Gated Direct Paste (`CLP-11`)

public enum DirectPasteOutcome: String, Equatable, Sendable {
    /// Auto-paste is disabled; asset was written cleanly onto the system pasteboard with zero permissions.
    case copiedOnly
    /// Auto-paste succeeded by posting a synthetic `⌘V` into the frontmost application.
    case pastedDirectly
    /// Auto-paste is enabled, but macOS Accessibility permission is absent; gracefully fell back to copy-only.
    case fellBackPermissionMissing
}

/// Optional opt-in direct paste helper gated on macOS Accessibility permission (`CLP-11`).
/// Defaults to zero-permission copy-only behavior; never blocks or hangs when permission is missing/revoked.
@MainActor
public final class DirectPasteService {
    private let isTrustedProvider: @MainActor () -> Bool
    private let promptRequester: @MainActor () -> Bool
    private let eventPoster: @MainActor () -> Bool
    private let yieldFocusAction: @MainActor () -> Void
    private let settleDelayNanoseconds: UInt64

    public init(
        isTrustedProvider: (@MainActor () -> Bool)? = nil,
        promptRequester: (@MainActor () -> Bool)? = nil,
        eventPoster: (@MainActor () -> Bool)? = nil,
        yieldFocusAction: (@MainActor () -> Void)? = nil,
        settleDelayNanoseconds: UInt64 = 65_000_000
    ) {
        self.isTrustedProvider = isTrustedProvider ?? { AXIsProcessTrusted() }
        self.promptRequester = promptRequester ?? {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        self.eventPoster = eventPoster ?? { DirectPasteService.postCommandVEvent() }
        self.yieldFocusAction = yieldFocusAction ?? { NSApp.hide(nil) }
        self.settleDelayNanoseconds = settleDelayNanoseconds
    }

    public var isAccessibilityTrusted: Bool {
        isTrustedProvider()
    }

    /// Explicitly prompts macOS Accessibility settings ONLY when invoked by direct user action.
    @discardableResult
    public func requestAccessibilityPermission() -> Bool {
        promptRequester()
    }

    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @discardableResult
    public func performPasteIfEnabled(enabled: Bool, yieldFocus: Bool) async -> DirectPasteOutcome {
        guard enabled else { return .copiedOnly }
        guard isAccessibilityTrusted else { return .fellBackPermissionMissing }
        if yieldFocus {
            yieldFocusAction()
        }
        if settleDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: settleDelayNanoseconds)
        }
        guard isAccessibilityTrusted else { return .fellBackPermissionMissing }
        return eventPoster() ? .pastedDirectly : .copiedOnly
    }

    private static func postCommandVEvent() -> Bool {
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false) else {
            return false
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cgAnnotatedSessionEventTap)
        keyUp.post(tap: .cgAnnotatedSessionEventTap)
        return true
    }
}

// MARK: - Plugin-Isolated Drag-Out Provider (`CLP-10`, ADR-016)

/// Builds non-destructive `NSItemProvider` instances for dragging clipboard items directly into external apps.
public enum ClipboardDragProviderFactory {
    public static func makeItemProvider(
        for asset: WeaveAsset,
        repository: SQLiteAssetRepository,
        stagingDirectory: URL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("WeavePivot-ClipboardDrag", isDirectory: true)
    ) -> NSItemProvider {
        switch asset.payloadLocation {
        case .inlineText(let text):
            if asset.kind == .link, let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                let provider = NSItemProvider(object: url as NSURL)
                provider.registerObject(text as NSString, visibility: .all)
                provider.suggestedName = asset.defaultDisplayTitle
                return provider
            }
            let provider = NSItemProvider(object: text as NSString)
            provider.suggestedName = asset.defaultDisplayTitle
            return provider

        case .managedBlob(let blobID, let fileExtension):
            let cleanExt = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            let ext = cleanExt.isEmpty ? "dat" : cleanExt
            let provider = NSItemProvider()
            provider.suggestedName = "\(blobID.uuidString).\(ext)"

            let primaryType = UTType(filenameExtension: ext) ?? (asset.kind == .image ? .png : .data)
            provider.registerDataRepresentation(forTypeIdentifier: primaryType.identifier, visibility: .all) { completion in
                Task {
                    do {
                        let data = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
                        completion(data, nil)
                    } catch {
                        completion(nil, error)
                    }
                }
                return nil
            }
            if let plain = asset.readableText {
                provider.registerObject(plain as NSString, visibility: .all)
            }
            provider.registerFileRepresentation(
                forTypeIdentifier: UTType.fileURL.identifier,
                fileOptions: [],
                visibility: .all
            ) { completion in
                Task {
                    do {
                        let data = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
                        try FileManager.default.createDirectory(
                            at: stagingDirectory,
                            withIntermediateDirectories: true,
                            attributes: [.posixPermissions: 0o700]
                        )
                        let fileURL = stagingDirectory.appendingPathComponent("\(blobID.uuidString).\(ext)")
                        try data.write(to: fileURL, options: .atomic)
                        completion(fileURL, false, nil)
                    } catch {
                        completion(nil, false, error)
                    }
                }
                return nil
            }
            return provider

        case .externalReference(let bookmarkData, let lastKnownPath):
            let resolvedURL = resolveExternalURL(bookmarkData: bookmarkData, lastKnownPath: lastKnownPath)
            let url = resolvedURL ?? URL(fileURLWithPath: lastKnownPath)
            let provider = NSItemProvider(object: url as NSURL)
            provider.suggestedName = url.lastPathComponent
            return provider
        }
    }

    public static func resolveExternalURL(bookmarkData: Data, lastKnownPath: String) -> URL? {
        if !bookmarkData.isEmpty {
            var isStale = false
            if let resolved = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withoutUI, .withoutMounting],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                return resolved
            }
        }
        guard !lastKnownPath.isEmpty else { return nil }
        return URL(fileURLWithPath: lastKnownPath)
    }
}

// MARK: - Native QuickLook Preview Coordinator (`CLP-10`)

private final class ClipboardQuickLookItem: NSObject, QLPreviewItem, @unchecked Sendable {
    let previewItemURL: URL?
    let previewItemTitle: String?

    init(url: URL, title: String) {
        self.previewItemURL = url
        self.previewItemTitle = title
        super.init()
    }
}

/// Manages native macOS `QLPreviewPanel` staging & presentation for clipboard items (`Space` key preview).
@MainActor
public final class ClipboardQuickLookController: NSObject, QLPreviewPanelDataSource {
    public static let shared = ClipboardQuickLookController()

    private let stagingDirectory: URL
    private var currentItem: ClipboardQuickLookItem?
    private var stagedFileURLs: Set<URL> = []

    public init(
        stagingDirectory: URL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("WeavePivot-QuickLook", isDirectory: true)
    ) {
        self.stagingDirectory = stagingDirectory
        super.init()
    }

    /// Resolves or stages a read-only preview file URL for the given asset without ever modifying external user files.
    public func preparePreviewURL(for asset: WeaveAsset, repository: SQLiteAssetRepository) async -> URL? {
        switch asset.payloadLocation {
        case .externalReference(let bookmarkData, let lastKnownPath):
            guard let url = ClipboardDragProviderFactory.resolveExternalURL(
                bookmarkData: bookmarkData,
                lastKnownPath: lastKnownPath
            ), FileManager.default.fileExists(atPath: url.path) else {
                return nil
            }
            return url

        case .managedBlob(let blobID, let ext):
            guard let data = try? await repository.readManagedBlob(id: blobID, fileExtension: ext) else {
                return nil
            }
            let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return stageReadOnlyFile(data: data, fileName: "\(blobID.uuidString).\(cleanExt.isEmpty ? "dat" : cleanExt)")

        case .inlineText(let text):
            return stageReadOnlyFile(data: Data(text.utf8), fileName: "\(asset.id.uuidString).txt")
        }
    }

    public func present(asset: WeaveAsset, repository: SQLiteAssetRepository) async -> Bool {
        guard let url = await preparePreviewURL(for: asset, repository: repository) else {
            return false
        }
        currentItem = ClipboardQuickLookItem(url: url, title: asset.defaultDisplayTitle)
        guard let panel = QLPreviewPanel.shared() else { return false }
        panel.dataSource = self
        panel.reloadData()
        if !panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
        }
        return true
    }

    public func toggle(asset: WeaveAsset, repository: SQLiteAssetRepository) async -> Bool {
        if let panel = QLPreviewPanel.shared(), panel.isVisible,
           currentItem?.previewItemTitle == asset.defaultDisplayTitle {
            panel.orderOut(nil)
            return true
        }
        return await present(asset: asset, repository: repository)
    }

    public func cleanUpStagedFiles() {
        for url in stagedFileURLs {
            try? FileManager.default.removeItem(at: url)
        }
        stagedFileURLs.removeAll()
    }

    private func stageReadOnlyFile(data: Data, fileName: String) -> URL? {
        do {
            try FileManager.default.createDirectory(
                at: stagingDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let url = stagingDirectory.appendingPathComponent(fileName)
            try data.write(to: url, options: .atomic)
            stagedFileURLs.insert(url)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - QLPreviewPanelDataSource

    public nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { currentItem == nil ? 0 : 1 }
    }

    public nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { currentItem }
    }
}
