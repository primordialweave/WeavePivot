import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Darwin
import Foundation
import os
import QuickLookUI
import Synchronization
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - Source Application Icon & Display Name Cache (`CLP-05`)

public struct SourceAppInfo: Sendable {
    public let bundleID: String
    public let displayName: String
    public let icon: NSImage?

    public init(bundleID: String, displayName: String, icon: NSImage?) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.icon = icon
    }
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
            return SourceAppInfo(bundleID: bundleID, displayName: fallbackName, icon: NSApp?.applicationIconImage)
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
    case copyFailed
    case sourceFileUnavailable
    case superseded

    public var failureMessageKey: String? {
        switch self {
        case .copyFailed: "clipboard.copyFailed"
        case .sourceFileUnavailable: "clipboard.copyFileUnavailable"
        default: nil
        }
    }

    public func successMessageKey(plainTextOnly: Bool = false) -> String? {
        switch self {
        case .pastedDirectly: "clipboard.pasted"
        case .copiedOnly, .fellBackPermissionMissing:
            plainTextOnly ? "clipboard.copiedPlainText" : "clipboard.copied"
        case .copyFailed, .sourceFileUnavailable, .superseded: nil
        }
    }
}

/// Optional opt-in direct paste helper gated on macOS Accessibility permission (`CLP-11`).
/// Defaults to zero-permission copy-only behavior; never blocks or hangs when permission is missing/revoked.
@MainActor
public final class DirectPasteService {
    public struct Request: Sendable {
        fileprivate let id: UUID
        fileprivate let enabled: Bool
        fileprivate let yieldFocus: Bool
        fileprivate let afterPasteKey: PasteQueueAfterKey
        public let targetPID: pid_t?
    }

    private let isTrustedProvider: @MainActor () -> Bool
    private let promptRequester: @MainActor () -> Bool
    private let eventPoster: @MainActor (pid_t) -> Bool
    private let followUpKeyPoster: @MainActor (pid_t, PasteQueueAfterKey) -> Bool
    private let yieldFocusAction: @MainActor (pid_t) -> Void
    private let isFrontmostAppSelfProvider: (@MainActor () -> Bool)?
    private let frontmostPIDProvider: @MainActor () -> pid_t?
    private let lastExternalPIDProvider: @MainActor () -> pid_t?
    private let settleDelayNanoseconds: UInt64
    private var latestRequestID: UUID?

    public init(
        isTrustedProvider: (@MainActor () -> Bool)? = nil,
        promptRequester: (@MainActor () -> Bool)? = nil,
        eventPoster: (@MainActor () -> Bool)? = nil,
        yieldFocusAction: (@MainActor () -> Void)? = nil,
        isFrontmostAppSelfProvider: (@MainActor () -> Bool)? = nil,
        settleDelayNanoseconds: UInt64 = 90_000_000,
        frontmostPIDProvider: (@MainActor () -> pid_t?)? = nil,
        lastExternalPIDProvider: (@MainActor () -> pid_t?)? = nil,
        targetedEventPoster: (@MainActor (pid_t) -> Bool)? = nil,
        followUpKeyPoster: (@MainActor (pid_t, PasteQueueAfterKey) -> Bool)? = nil
    ) {
        self.isTrustedProvider = isTrustedProvider ?? { AXIsProcessTrusted() }
        self.promptRequester = promptRequester ?? {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        if let targetedEventPoster {
            self.eventPoster = targetedEventPoster
        } else if let eventPoster {
            self.eventPoster = { _ in eventPoster() }
        } else {
            self.eventPoster = DirectPasteService.postCommandVEvent
        }
        self.followUpKeyPoster = followUpKeyPoster ?? DirectPasteService.postFollowUpKeyEvent
        if let yieldFocusAction {
            self.yieldFocusAction = { _ in yieldFocusAction() }
        } else {
            self.yieldFocusAction = DirectPasteService.yieldFocus(to:)
        }
        self.isFrontmostAppSelfProvider = isFrontmostAppSelfProvider
        self.frontmostPIDProvider = frontmostPIDProvider ?? { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        self.lastExternalPIDProvider = lastExternalPIDProvider ?? { nil }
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

    public func preparePaste(
        enabled: Bool,
        yieldFocus: Bool,
        afterPasteKey: PasteQueueAfterKey = .none
    ) -> Request {
        let id = UUID()
        latestRequestID = id
        let currentPID = frontmostPIDProvider()
        let target: pid_t? = if isSelfFrontmost(currentPID) {
            yieldFocus ? lastExternalPIDProvider() : nil
        } else {
            currentPID
        }
        return Request(id: id, enabled: enabled, yieldFocus: yieldFocus, afterPasteKey: afterPasteKey, targetPID: target)
    }

    public func isCurrent(_ request: Request) -> Bool {
        latestRequestID == request.id && !Task.isCancelled
    }

    @discardableResult
    public func performPasteIfEnabled(
        enabled: Bool,
        yieldFocus: Bool,
        afterPasteKey: PasteQueueAfterKey = .none
    ) async -> DirectPasteOutcome {
        guard enabled else { return .copiedOnly }
        let request = preparePaste(enabled: enabled, yieldFocus: yieldFocus, afterPasteKey: afterPasteKey)
        let board = NSPasteboard.general
        let changeCount = board.changeCount
        return await performPaste(request, ownsPasteboard: { board.changeCount == changeCount })
    }

    public func performPaste(_ request: Request, ownsPasteboard: @MainActor () -> Bool) async -> DirectPasteOutcome {
        guard request.enabled, isCurrent(request), ownsPasteboard() else { return .copiedOnly }
        guard isAccessibilityTrusted else { return .fellBackPermissionMissing }
        guard let target = request.targetPID, target > 0,
              target != ProcessInfo.processInfo.processIdentifier else { return .copiedOnly }

        if request.yieldFocus, isSelfFrontmost(frontmostPIDProvider()) {
            yieldFocusAction(target)
        }
        do {
            for _ in 0..<18 {
                guard isCurrent(request), ownsPasteboard() else { return .copiedOnly }
                let frontmost = frontmostPIDProvider()
                if frontmost == target { break }
                guard request.yieldFocus, isSelfFrontmost(frontmost) else { return .copiedOnly }
                try await Task.sleep(nanoseconds: 15_000_000)
            }
            guard frontmostPIDProvider() == target else { return .copiedOnly }
            if settleDelayNanoseconds > 0 {
                try await Task.sleep(nanoseconds: settleDelayNanoseconds)
            }
        } catch {
            return .copiedOnly
        }
        guard isAccessibilityTrusted else { return .fellBackPermissionMissing }
        guard isCurrent(request), ownsPasteboard(), frontmostPIDProvider() == target else { return .copiedOnly }
        guard eventPoster(target) else { return .copiedOnly }

        // Optional Paste Stack 2.0 follow-up Tab / Return key (`CLP-P1-05`).
        if request.afterPasteKey != .none {
            let followUpDelay = min(settleDelayNanoseconds, 45_000_000)
            if followUpDelay > 0 {
                try? await Task.sleep(nanoseconds: followUpDelay)
            }
            if isAccessibilityTrusted, isCurrent(request), frontmostPIDProvider() == target {
                _ = followUpKeyPoster(target, request.afterPasteKey)
            }
        }
        return .pastedDirectly
    }

    private func isSelfFrontmost(_ pid: pid_t?) -> Bool {
        isFrontmostAppSelfProvider?() ?? (pid == ProcessInfo.processInfo.processIdentifier)
    }

    private static func yieldFocus(to targetPID: pid_t) {
        guard let target = NSRunningApplication(processIdentifier: targetPID), !target.isTerminated else { return }
        NSApp?.hide(nil)
        target.activate()
    }

    /// Resolves the virtual key code that maps to lowercase `"v"` when Command is held on the active
    /// keyboard layout (falling back to the ASCII-capable layout under CJK IMEs so Dvorak-QWERTY ⌘,
    /// Colemak, AZERTY, and Russian layouts all send the right Command+V physical key).
    static func virtualKeyCodeForPasteCharacter() -> CGKeyCode {
        let fallback = CGKeyCode(kVK_ANSI_V)
        let candidateSources: [TISInputSource] = [
            TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
        ].compactMap { $0 }

        let commandModifierState = UInt32((cmdKey >> 8) & 0xFF)
        let keyboardType = UInt32(LMGetKbdType())

        for inputSource in candidateSources {
            guard let rawLayoutData = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData) else {
                continue
            }
            let layoutData = Unmanaged<CFData>.fromOpaque(rawLayoutData).takeUnretainedValue()
            guard let bytes = CFDataGetBytePtr(layoutData) else { continue }
            let keyboardLayout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)

            for modifierState in [commandModifierState, UInt32(0)] {
                for keyCode in UInt16(0)..<UInt16(128) {
                    var deadKeyState: UInt32 = 0
                    var chars = [UniChar](repeating: 0, count: 4)
                    var actualLength: Int = 0
                    let status = UCKeyTranslate(
                        keyboardLayout,
                        keyCode,
                        UInt16(kUCKeyActionDown),
                        modifierState,
                        keyboardType,
                        OptionBits(kUCKeyTranslateNoDeadKeysBit),
                        &deadKeyState,
                        chars.count,
                        &actualLength,
                        &chars
                    )
                    if status == noErr, actualLength == 1,
                       let scalar = UnicodeScalar(chars[0]),
                       Character(scalar).lowercased() == "v" {
                        return CGKeyCode(keyCode)
                    }
                }
            }
        }
        return fallback
    }

    private static func postCommandVEvent(to targetPID: pid_t) -> Bool {
        let pasteKeyCode = virtualKeyCodeForPasteCharacter()
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: pasteKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: pasteKeyCode, keyDown: false) else {
            return false
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.postToPid(targetPID)
        keyUp.postToPid(targetPID)
        return true
    }

    private static func postFollowUpKeyEvent(to targetPID: pid_t, key: PasteQueueAfterKey) -> Bool {
        let keyCode: CGKeyCode
        switch key {
        case .none:
            return true
        case .tab:
            keyCode = CGKeyCode(kVK_Tab)
        case .returnKey:
            keyCode = CGKeyCode(kVK_Return)
        }
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return false
        }
        keyDown.flags = []
        keyUp.flags = []
        keyDown.postToPid(targetPID)
        keyUp.postToPid(targetPID)
        return true
    }
}

// MARK: - Plugin-Isolated Drag-Out Provider (`CLP-10`, ADR-016)

/// Builds non-destructive `NSItemProvider` instances for dragging clipboard items directly into external apps.
public enum ClipboardDragProviderFactory {
    public static var clipboardStagingDirectory: URL {
        URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent(WeaveRuntimeEnvironment.temporarySubdirectoryName("ClipboardDrag"), isDirectory: true)
    }

    public static var deskStagingDirectory: URL {
        URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent(WeaveRuntimeEnvironment.temporarySubdirectoryName("DeskDrag"), isDirectory: true)
    }

    public static func clearStagedFiles(preservingBlobIDs: Set<UUID> = [], stagingDirectory: URL? = nil) async throws {
        try await ClipboardDragStaging.shared.clear(
            directory: stagingDirectory ?? clipboardStagingDirectory,
            preservingBlobIDs: preservingBlobIDs
        )
    }

    public static func clearStagedFiles(removingBlobIDs: Set<UUID>, stagingDirectory: URL? = nil) async throws {
        guard !removingBlobIDs.isEmpty else { return }
        try await ClipboardDragStaging.shared.remove(
            blobIDs: removingBlobIDs,
            directory: stagingDirectory ?? clipboardStagingDirectory
        )
    }

    public static func invalidateStaging(for directory: URL? = nil) {
        ClipboardDragStaging.invalidateGeneration(for: directory ?? clipboardStagingDirectory)
    }

    public static func stagingGeneration(for directory: URL? = nil) -> UInt64 {
        ClipboardDragStaging.generation(for: directory ?? clipboardStagingDirectory)
    }

    public static func stageManagedFile(
        _ data: Data,
        id: UUID,
        fileExtension: String,
        directory: URL,
        generation: UInt64
    ) async throws -> URL {
        try await ClipboardDragStaging.shared.stage(
            data,
            id: id,
            fileExtension: fileExtension,
            directory: directory,
            generation: generation
        )
    }

    public static func stageReadOnlyManagedFileSync(
        _ data: Data,
        id: UUID,
        fileExtension: String,
        directory: URL? = nil
    ) -> URL? {
        try? ClipboardDragStaging.stageSync(
            data,
            id: id,
            fileExtension: fileExtension,
            directory: directory ?? clipboardStagingDirectory,
            fileMode: mode_t(0o400)
        )
    }

    public static func stageReadOnlyManagedFile(
        _ data: Data,
        id: UUID,
        fileExtension: String,
        directory: URL? = nil,
        generation: UInt64
    ) async -> URL? {
        try? await ClipboardDragStaging.shared.stage(
            data,
            id: id,
            fileExtension: fileExtension,
            directory: directory ?? clipboardStagingDirectory,
            generation: generation,
            fileMode: mode_t(0o400)
        )
    }

    public static func makeItemProvider(
        for asset: WeaveAsset,
        repository: SQLiteAssetRepository,
        stagingDirectory: URL = clipboardStagingDirectory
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
            let ext = ManagedBlobStore.sanitizeExtension(fileExtension)
            let directory: URL
            if !asset.scopes.contains(.clipboardHistory), asset.scopes.contains(.deskResident),
               stagingDirectory.path == clipboardStagingDirectory.path {
                directory = stagingDirectory.deletingLastPathComponent()
                    .appendingPathComponent(WeaveRuntimeEnvironment.temporarySubdirectoryName("DeskDrag"), isDirectory: true)
            } else {
                directory = stagingDirectory
            }
            let generation = ClipboardDragStaging.generation(for: directory)
            let provider = NSItemProvider()
            provider.suggestedName = "\(blobID.uuidString).\(ext)"

            let primaryType = UTType(filenameExtension: ext) ?? (asset.kind == .image ? .png : .data)
            provider.registerDataRepresentation(forTypeIdentifier: primaryType.identifier, visibility: .all) { completion in
                Task {
                    do {
                        let data = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
                        guard generation == ClipboardDragStaging.generation(for: directory) else {
                            throw CancellationError()
                        }
                        completion(data, nil)
                    } catch {
                        completion(nil, error)
                    }
                }
                return nil
            }
            if asset.kind == .text || asset.kind == .link {
                let fallbackPlain = asset.readableText
                provider.registerDataRepresentation(
                    forTypeIdentifier: UTType.utf8PlainText.identifier,
                    visibility: .all
                ) { completion in
                    Task {
                        do {
                            let data = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
                            guard generation == ClipboardDragStaging.generation(for: directory) else {
                                throw CancellationError()
                            }
                            let extracted: String? = switch ext.lowercased() {
                            case "rtf": PasteboardMultiRepresentationParser.extractPlainTextFromRTF(data)
                            case "html": PasteboardMultiRepresentationParser.extractPlainTextFromHTML(data)
                            default: String(data: data, encoding: .utf8)
                            }
                            let resolved = (extracted?.isEmpty == false ? extracted : nil) ?? fallbackPlain
                            guard let resolved, !resolved.isEmpty else {
                                completion(nil, CocoaError(.fileReadCorruptFile))
                                return
                            }
                            completion(Data(resolved.utf8), nil)
                        } catch {
                            completion(nil, error)
                        }
                    }
                    return nil
                }
            } else if let plain = asset.readableText {
                provider.registerObject(plain as NSString, visibility: .all)
            }
            guard repository.mode != .memoryOnly, asset.kind != .text, asset.kind != .link else { return provider }
            provider.registerFileRepresentation(
                forTypeIdentifier: UTType.fileURL.identifier,
                fileOptions: [],
                visibility: .all
            ) { completion in
                Task {
                    do {
                        let data = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
                        let fileURL = try await ClipboardDragStaging.shared.stage(
                            data,
                            id: blobID,
                            fileExtension: ext,
                            directory: directory,
                            generation: generation
                        )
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

private actor ClipboardDragStaging {
    static let shared = ClipboardDragStaging()
    private static let generations = Mutex<[String: UInt64]>([:])

    static func generation(for directory: URL) -> UInt64 {
        generations.withLock { $0[directory.standardizedFileURL.path] ?? 0 }
    }

    static func invalidateGeneration(for directory: URL) {
        generations.withLock { $0[directory.standardizedFileURL.path, default: 0] &+= 1 }
    }

    func stage(
        _ data: Data,
        id: UUID,
        fileExtension: String,
        directory: URL,
        generation: UInt64,
        fileMode: mode_t = mode_t(0o600)
    ) throws -> URL {
        try Task.checkCancellation()
        guard generation == Self.generation(for: directory) else { throw CancellationError() }
        return try Self.stageSync(
            data,
            id: id,
            fileExtension: fileExtension,
            directory: directory,
            fileMode: fileMode,
            expectedGeneration: generation
        )
    }

    static func stageSync(
        _ data: Data,
        id: UUID,
        fileExtension: String,
        directory: URL,
        fileMode: mode_t = mode_t(0o600),
        expectedGeneration: UInt64? = nil
    ) throws -> URL {
        if let expectedGeneration {
            try Task.checkCancellation()
            guard expectedGeneration == generation(for: directory) else { throw CancellationError() }
        }
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        guard let directoryFD = try openOwnedDirectory(directory) else {
            throw ManagedBlobStoreError.invalidRoot
        }
        defer { close(directoryFD) }
        let name = ManagedBlobStore.blobFilename(id: id, fileExtension: fileExtension)
        var info = stat()
        if fstatat(directoryFD, name, &info, AT_SYMLINK_NOFOLLOW) == 0 {
            guard isOwnedRegularFile(info) else { throw ManagedBlobStoreError.unsafeFile }
        } else if errno != ENOENT {
            throw ManagedBlobStoreError.posix(errno)
        }

        let pending = "\(UUID().uuidString).pending"
        let fd = openat(directoryFD, pending, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, fileMode)
        guard fd >= 0 else { throw ManagedBlobStoreError.posix(errno) }
        defer {
            close(fd)
            unlinkat(directoryFD, pending, 0)
        }
        try data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(fd, base.advanced(by: offset), buffer.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw ManagedBlobStoreError.posix(count == 0 ? EIO : errno) }
                offset += count
            }
        }
        _ = fchmod(fd, fileMode)
        if expectedGeneration != nil {
            try Task.checkCancellation()
        }
        guard renameat(directoryFD, pending, directoryFD, name) == 0 else {
            throw ManagedBlobStoreError.posix(errno)
        }
        return directory.appendingPathComponent(name)
    }

    func remove(blobIDs: Set<UUID>, directory: URL) throws {
        guard !blobIDs.isEmpty else { return }
        guard let fd = try Self.openOwnedDirectory(directory) else { return }
        guard let entries = fdopendir(fd) else {
            let error = errno
            close(fd)
            throw ManagedBlobStoreError.posix(error)
        }
        defer { closedir(entries) }

        var failure: Int32?
        while true {
            errno = 0
            guard let entry = readdir(entries) else {
                if errno != 0 { failure = failure ?? errno }
                break
            }
            let name = withUnsafePointer(to: entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
            }
            let parts = name.split(separator: ".", maxSplits: 1)
            guard parts.count == 2,
                  let id = UUID(uuidString: String(parts[0])),
                  id.uuidString == parts[0],
                  ManagedBlobStore.sanitizeExtension(String(parts[1])) == parts[1],
                  blobIDs.contains(id) else { continue }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                if errno != ENOENT { failure = failure ?? errno }
                continue
            }
            guard Self.isOwnedRegularFile(info) else { continue }
            if unlinkat(fd, name, 0) != 0, errno != ENOENT {
                failure = failure ?? errno
            }
        }
        if let failure { throw ManagedBlobStoreError.posix(failure) }
    }

    func clear(directory: URL, preservingBlobIDs: Set<UUID>) throws {
        Self.generations.withLock { $0[directory.standardizedFileURL.path, default: 0] &+= 1 }
        guard let fd = try Self.openOwnedDirectory(directory) else { return }
        guard let entries = fdopendir(fd) else {
            let error = errno
            close(fd)
            throw ManagedBlobStoreError.posix(error)
        }
        defer { closedir(entries) }

        var failure: Int32?
        while true {
            errno = 0
            guard let entry = readdir(entries) else {
                if errno != 0 { failure = failure ?? errno }
                break
            }
            let name = withUnsafePointer(to: entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
            }
            let parts = name.split(separator: ".", maxSplits: 1)
            guard parts.count == 2,
                  let id = UUID(uuidString: String(parts[0])),
                  id.uuidString == parts[0],
                  ManagedBlobStore.sanitizeExtension(String(parts[1])) == parts[1],
                  !preservingBlobIDs.contains(id) else { continue }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                if errno != ENOENT { failure = failure ?? errno }
                continue
            }
            guard Self.isOwnedRegularFile(info) else { continue }
            if unlinkat(fd, name, 0) != 0, errno != ENOENT {
                failure = failure ?? errno
            }
        }
        if let failure { throw ManagedBlobStoreError.posix(failure) }
    }

    private static func openOwnedDirectory(_ directory: URL) throws -> Int32? {
        guard directory.isFileURL else { throw ManagedBlobStoreError.invalidRoot }
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0, errno == ENOENT { return nil }
        guard fd >= 0 else { throw ManagedBlobStoreError.posix(errno) }
        var info = stat()
        guard fstat(fd, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              info.st_uid == getuid() else {
            close(fd)
            throw ManagedBlobStoreError.invalidRoot
        }
        if (info.st_mode & 0o077) != 0 {
            guard fchmod(fd, mode_t(0o700)) == 0,
                  fstat(fd, &info) == 0,
                  (info.st_mode & 0o077) == 0 else {
                close(fd)
                throw ManagedBlobStoreError.invalidRoot
            }
        }
        return fd
    }

    private static func isOwnedRegularFile(_ info: stat) -> Bool {
        (info.st_mode & S_IFMT) == S_IFREG && info.st_uid == getuid() && info.st_nlink == 1
    }
}

// MARK: - Native QuickLook Preview Coordinator (`CLP-10`)

private final class ClipboardQuickLookItem: NSObject, QLPreviewItem, @unchecked Sendable {
    let previewItemURL: URL?
    let previewItemTitle: String?

    let assetID: UUID

    init(url: URL, title: String, assetID: UUID) {
        self.previewItemURL = url
        self.previewItemTitle = title
        self.assetID = assetID
        super.init()
    }
}

@MainActor
private final class ClipboardMemoryPreviewPanel: NSPanel {
    var dismissPreview: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 49 || event.keyCode == 53 {
            dismissPreview?()
            return
        }
        super.sendEvent(event)
    }

    override func close() {
        dismissPreview?()
    }

    override func performClose(_ sender: Any?) {
        dismissPreview?()
    }
}

public enum ClipboardPreviewOrigin: Equatable, Sendable {
    case workspace
    case floatingStage
}

public struct ClipboardMemoryPreviewRequest {
    public enum Content {
        case text(String)
        case image(NSImage)
    }

    public let content: Content
    public let title: String
    public let origin: ClipboardPreviewOrigin
}

/// Presents file-backed Quick Look or lets the app render a preview entirely in memory.
@MainActor
public final class ClipboardQuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    public typealias MemoryPreviewRenderer = @MainActor (
        ClipboardMemoryPreviewRequest, @escaping @MainActor () -> Void
    ) -> NSView?

    public struct SourcePreviewAnchor {
        public let screenRect: CGRect?
        public let transitionImage: NSImage?

        public init(screenRect: CGRect?, transitionImage: NSImage? = nil) {
            self.screenRect = screenRect
            self.transitionImage = transitionImage
        }
    }

    public static let shared = ClipboardQuickLookController()
    public static weak var activeController: ClipboardQuickLookController?

    public var memoryPreviewRenderer: MemoryPreviewRenderer?
    public var sourceAnchorProvider: (@MainActor (_ assetID: UUID, _ origin: ClipboardPreviewOrigin) -> SourcePreviewAnchor)?
    public var memoryPanelPresenter: (@MainActor (_ panel: NSPanel, _ view: NSView, _ assetID: UUID, _ origin: ClipboardPreviewOrigin) -> Void)?
    public var memoryPanelCloser: (@MainActor (_ panel: NSPanel, _ finishClose: @escaping @MainActor () -> Void) -> Bool)?
    private let stagingDirectory: URL
    private var currentItems: [ClipboardQuickLookItem] = []
    private var stagedFileURLs: Set<URL> = []
    private var memoryPanel: ClipboardMemoryPreviewPanel?
    private var memoryAssetID: UUID?
    private var lastPreviewOrigin: ClipboardPreviewOrigin = .workspace
    private var previewGeneration: UInt64 = 0
    private var mistEnabled = false

    public init(
        stagingDirectory: URL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent(WeaveRuntimeEnvironment.temporarySubdirectoryName("QuickLook"), isDirectory: true)
    ) {
        self.stagingDirectory = stagingDirectory
        super.init()
    }

    isolated deinit {
        if Self.activeController === self {
            Self.activeController = nil
        }
        if QLPreviewPanel.sharedPreviewPanelExists(), let sharedPanel = QLPreviewPanel.shared() {
            endControl(for: sharedPanel)
        }
        cleanUpStagedFiles()
        memoryPanel?.dismissPreview = nil
        memoryPanel?.contentView = nil
        memoryPanel?.orderOut(nil)
        memoryPanel = nil
    }

    public func setMistEnabled(_ enabled: Bool) {
        guard mistEnabled != enabled else { return }
        mistEnabled = enabled
        if enabled { cleanUpStagedFiles() }
    }

    /// Resolves or stages read-only preview file URL(s) for the given asset without ever modifying external user files.
    public func preparePreviewURL(for asset: WeaveAsset, repository: SQLiteAssetRepository) async -> URL? {
        await preparePreviewURLs(for: asset, repository: repository).first
    }

    /// Resolves all previewable URLs for single assets or Finder multi-file bundles (`CLP-P0-01`).
    public func preparePreviewURLs(for asset: WeaveAsset, repository: SQLiteAssetRepository) async -> [URL] {
        guard !mistEnabled, !usesMemoryPreview(asset: asset, repository: repository) else { return [] }
        let generation = previewGeneration
        if asset.isMultiFileBundle {
            let fm = FileManager.default
            var urls: [URL] = []
            for path in asset.bundledFilePaths {
                guard path.hasPrefix("/"), fm.fileExists(atPath: path) else { continue }
                urls.append(URL(fileURLWithPath: path))
            }
            return urls
        }
        switch asset.payloadLocation {
        case .externalReference(let bookmarkData, let lastKnownPath):
            guard let url = ClipboardDragProviderFactory.resolveExternalURL(
                bookmarkData: bookmarkData,
                lastKnownPath: lastKnownPath
            ), FileManager.default.fileExists(atPath: url.path) else {
                return []
            }
            return [url]

        case .managedBlob(let blobID, let ext):
            guard let data = try? await repository.readManagedBlob(id: blobID, fileExtension: ext),
                  !mistEnabled, generation == previewGeneration else {
                return []
            }
            let safeExt = ManagedBlobStore.sanitizeExtension(ext)
            return stageReadOnlyFile(data: data, fileName: "\(blobID.uuidString).\(safeExt)").map { [$0] } ?? []

        case .inlineText(let text):
            return stageReadOnlyFile(data: Data(text.utf8), fileName: "\(asset.id.uuidString).txt").map { [$0] } ?? []
        }
    }

    public func present(
        asset: WeaveAsset, repository: SQLiteAssetRepository, origin: ClipboardPreviewOrigin = .workspace
    ) async -> Bool {
        guard !mistEnabled else { return false }
        previewGeneration &+= 1
        let generation = previewGeneration
        lastPreviewOrigin = origin
        if usesMemoryPreview(asset: asset, repository: repository) {
            guard let renderer = memoryPreviewRenderer,
                  let content = await makeMemoryPreviewContent(for: asset, repository: repository),
                  generation == previewGeneration, !Task.isCancelled, !mistEnabled else { return false }
            let assetID = asset.id
            let request = ClipboardMemoryPreviewRequest(content: content, title: asset.defaultDisplayTitle, origin: origin)
            guard let view = renderer(request, { [weak self] in
                guard let self, self.memoryAssetID == assetID else { return }
                self.dismissMemoryPreview()
            }) else { return false }
            if QLPreviewPanel.sharedPreviewPanelExists(), !currentItems.isEmpty {
                QLPreviewPanel.shared()?.orderOut(nil)
            }
            currentItems = []
            let panel = memoryPanel ?? makeMemoryPreviewPanel()
            memoryAssetID = assetID
            panel.title = request.title
            if let presenter = memoryPanelPresenter {
                presenter(panel, view, assetID, origin)
            } else {
                panel.contentViewController = nil
                panel.contentView = view
                panel.makeKeyAndOrderFront(nil)
            }
            return true
        }
        let urls = await preparePreviewURLs(for: asset, repository: repository)
        guard !urls.isEmpty, generation == previewGeneration else {
            return false
        }
        guard let panel = QLPreviewPanel.shared() else { return false }
        hideMemoryPreview()
        Self.activeController = self
        currentItems = urls.map { url in
            let title = urls.count > 1 ? url.lastPathComponent : asset.defaultDisplayTitle
            return ClipboardQuickLookItem(url: url, title: title, assetID: asset.id)
        }
        panel.dataSource = self
        panel.delegate = self
        panel.hidesOnDeactivate = false
        panel.reloadData()
        if !panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
            // Re-assert ownership if AppKit's responder chain did not adopt QLPreviewPanelController.
            if panel.dataSource !== self { panel.dataSource = self }
            if panel.delegate !== self { panel.delegate = self }
            panel.reloadData()
        }
        return true
    }

    /// Presents macOS native `QLPreviewPanel` for an explicit multi-file bundle starting at `initialIndex`,
    /// letting the user flip across all remaining files in the bundle via Left/Right keys.
    @discardableResult
    public func present(filePaths: [String], initialIndex: Int = 0, assetID: UUID) -> Bool {
        guard !mistEnabled else { return false }
        previewGeneration &+= 1
        lastPreviewOrigin = .workspace
        let fm = FileManager.default
        var validItems: [ClipboardQuickLookItem] = []
        var mappedInitialIndex = 0
        for (rawIdx, path) in filePaths.enumerated() {
            guard path.hasPrefix("/") else { continue }
            let url = URL(fileURLWithPath: path)
            guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url),
                  fm.fileExists(atPath: safeURL.path) else {
                continue
            }
            if rawIdx == initialIndex {
                mappedInitialIndex = validItems.count
            }
            validItems.append(ClipboardQuickLookItem(url: safeURL, title: safeURL.lastPathComponent, assetID: assetID))
        }
        guard !validItems.isEmpty, let panel = QLPreviewPanel.shared() else { return false }
        hideMemoryPreview()
        Self.activeController = self
        currentItems = validItems
        panel.dataSource = self
        panel.delegate = self
        panel.hidesOnDeactivate = false
        panel.reloadData()
        panel.currentPreviewItemIndex = min(max(0, mappedInitialIndex), validItems.count - 1)
        if !panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
            if panel.dataSource !== self { panel.dataSource = self }
            if panel.delegate !== self { panel.delegate = self }
            panel.reloadData()
            panel.currentPreviewItemIndex = min(max(0, mappedInitialIndex), validItems.count - 1)
        }
        return true
    }

    /// Attaches this controller when a host window accepts `QLPreviewPanelController` control.
    public func beginControl(for panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
        panel.hidesOnDeactivate = false
        panel.reloadData()
    }

    /// Detaches this controller when a host window relinquishes `QLPreviewPanelController` control.
    public func endControl(for panel: QLPreviewPanel) {
        if panel.dataSource === self {
            panel.dataSource = nil
        }
        if panel.delegate === self {
            panel.delegate = nil
        }
    }

    public func toggle(
        asset: WeaveAsset, repository: SQLiteAssetRepository, origin: ClipboardPreviewOrigin = .workspace
    ) async -> Bool {
        guard !mistEnabled else { return false }
        if usesMemoryPreview(asset: asset, repository: repository),
           memoryAssetID == asset.id, memoryPanel?.isVisible == true {
            dismissMemoryPreview()
            return true
        }
        if !usesMemoryPreview(asset: asset, repository: repository),
           QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible,
           currentItems.first?.assetID == asset.id {
            closeQuickLookPanelAnimated(panel)
            return true
        }
        return await present(asset: asset, repository: repository, origin: origin)
    }

    private func closeQuickLookPanelAnimated(_ panel: QLPreviewPanel) {
        previewGeneration &+= 1
        let isHeadlessTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if isHeadlessTest || reduceMotion {
            panel.orderOut(nil)
            currentItems = []
        } else {
            // Keep `currentItems` populated during `panel.close()` so AppKit queries
            // `sourceFrameOnScreenFor` / `transitionImageFor` for the zoom-back flight.
            panel.close()
        }
    }

    public func cleanUpStagedFiles() {
        do {
            try purgeStagedFiles()
        } catch {
            Logger(subsystem: "com.willxue.pw.weavepivot", category: "Clipboard")
                .error("Could not remove a staged clipboard preview")
        }
    }

    public func purgeStagedFiles() throws {
        previewGeneration &+= 1
        hideMemoryPreview()
        if QLPreviewPanel.sharedPreviewPanelExists(), !currentItems.isEmpty {
            QLPreviewPanel.shared()?.orderOut(nil)
        }
        currentItems = []
        var firstError: (any Error)?
        var remaining: Set<URL> = []
        for url in stagedFileURLs {
            do {
                try FileManager.default.removeItem(at: url)
            } catch let error as CocoaError where error.code == .fileNoSuchFile {
                continue
            } catch {
                remaining.insert(url)
                if firstError == nil { firstError = error }
            }
        }
        stagedFileURLs = remaining
        do {
            try Self.purgeStagingDirectory(stagingDirectory)
        } catch {
            if firstError == nil { firstError = error }
        }
        if let firstError { throw firstError }
    }

    public func purgeStagedFiles(matchingIDs ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        if let currentID = currentItems.first?.assetID, ids.contains(currentID) {
            previewGeneration &+= 1
            if QLPreviewPanel.sharedPreviewPanelExists() {
                QLPreviewPanel.shared()?.orderOut(nil)
            }
            currentItems = []
        }
        if let memID = memoryAssetID, ids.contains(memID) {
            previewGeneration &+= 1
            hideMemoryPreview()
        }
        let targetPrefixes = Set(ids.map(\.uuidString))
        for url in stagedFileURLs {
            let stem = url.deletingPathExtension().lastPathComponent
            if targetPrefixes.contains(stem) {
                try? FileManager.default.removeItem(at: url)
                stagedFileURLs.remove(url)
            }
        }
        try? Self.purgeStagingDirectory(stagingDirectory, matchingUUIDs: ids)
    }

    private func usesMemoryPreview(asset: WeaveAsset, repository: SQLiteAssetRepository) -> Bool {
        repository.mode == .memoryOnly && !asset.payloadLocation.isExternalUserFile
    }

    func makeMemoryPreviewContent(
        for asset: WeaveAsset, repository: SQLiteAssetRepository
    ) async -> ClipboardMemoryPreviewRequest.Content? {
        if let text = asset.readableText {
            return .text(text)
        }
        guard asset.kind == .image,
              case .managedBlob(let blobID, let ext) = asset.payloadLocation,
              let data = try? await repository.readManagedBlob(id: blobID, fileExtension: ext),
              let image = NSImage(data: data) else { return nil }
        return .image(image)
    }

    private func makeMemoryPreviewPanel() -> ClipboardMemoryPreviewPanel {
        let panel = ClipboardMemoryPreviewPanel(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 420),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.minSize = CGSize(width: 300, height: 180)
        panel.hidesOnDeactivate = false
        panel.center()
        panel.dismissPreview = { [weak self] in self?.dismissMemoryPreview() }
        memoryPanel = panel
        return panel
    }

    private func dismissMemoryPreview() {
        previewGeneration &+= 1
        memoryAssetID = nil
        if let panel = memoryPanel, panel.isVisible, let closer = memoryPanelCloser {
            let closeImmediately = closer(panel) { [weak self] in
                self?.hideMemoryPreview()
            }
            if closeImmediately {
                hideMemoryPreview()
            }
            return
        }
        hideMemoryPreview()
    }

    private func hideMemoryPreview() {
        memoryPanel?.orderOut(nil)
        memoryPanel?.contentViewController = nil
        memoryPanel?.contentView = nil
        memoryPanel?.title = ""
        memoryAssetID = nil
    }

    private func stageReadOnlyFile(data: Data, fileName: String) -> URL? {
        do {
            try FileManager.default.createDirectory(
                at: stagingDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let directoryFD = open(stagingDirectory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard directoryFD >= 0 else { return nil }
            defer { close(directoryFD) }

            var dirInfo = stat()
            guard fstat(directoryFD, &dirInfo) == 0,
                  (dirInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
                  dirInfo.st_uid == getuid() else {
                return nil
            }
            if (dirInfo.st_mode & 0o077) != 0 {
                guard fchmod(directoryFD, mode_t(0o700)) == 0,
                      fstat(directoryFD, &dirInfo) == 0,
                      (dirInfo.st_mode & 0o077) == 0 else {
                    return nil
                }
            }

            var existingInfo = stat()
            if fstatat(directoryFD, fileName, &existingInfo, AT_SYMLINK_NOFOLLOW) == 0 {
                guard (existingInfo.st_mode & S_IFMT) == S_IFREG,
                      existingInfo.st_uid == getuid(),
                      existingInfo.st_nlink == 1 else {
                    return nil
                }
            } else if errno != ENOENT {
                return nil
            }

            let pending = "\(UUID().uuidString).pending"
            let fd = openat(directoryFD, pending, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
            guard fd >= 0 else { return nil }
            defer {
                close(fd)
                unlinkat(directoryFD, pending, 0)
            }
            try data.withUnsafeBytes { buffer in
                guard let base = buffer.baseAddress else { return }
                var offset = 0
                while offset < buffer.count {
                    let written = Darwin.write(fd, base.advanced(by: offset), buffer.count - offset)
                    if written < 0 && errno == EINTR { continue }
                    guard written > 0 else { throw ManagedBlobStoreError.posix(written == 0 ? EIO : errno) }
                    offset += written
                }
            }
            guard renameat(directoryFD, pending, directoryFD, fileName) == 0 else {
                return nil
            }
            let url = stagingDirectory.appendingPathComponent(fileName)
            stagedFileURLs.insert(url)
            return url
        } catch {
            return nil
        }
    }

    private static func purgeStagingDirectory(_ directory: URL, matchingUUIDs: Set<UUID>? = nil) throws {
        guard directory.isFileURL else { throw ManagedBlobStoreError.invalidRoot }
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0, errno == ENOENT { return }
        guard fd >= 0 else { throw ManagedBlobStoreError.posix(errno) }
        var dirInfo = stat()
        guard fstat(fd, &dirInfo) == 0,
              (dirInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              dirInfo.st_uid == getuid() else {
            close(fd)
            throw ManagedBlobStoreError.invalidRoot
        }
        if (dirInfo.st_mode & 0o077) != 0 {
            guard fchmod(fd, mode_t(0o700)) == 0,
                  fstat(fd, &dirInfo) == 0,
                  (dirInfo.st_mode & 0o077) == 0 else {
                close(fd)
                throw ManagedBlobStoreError.invalidRoot
            }
        }
        guard let entries = fdopendir(fd) else {
            let error = errno
            close(fd)
            throw ManagedBlobStoreError.posix(error)
        }
        defer { closedir(entries) }

        var failure: Int32?
        while true {
            errno = 0
            guard let entry = readdir(entries) else {
                if errno != 0 { failure = failure ?? errno }
                break
            }
            let name = withUnsafePointer(to: entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
            }
            guard name != ".", name != ".." else { continue }
            let parts = name.split(separator: ".", maxSplits: 1)
            guard parts.count == 2,
                  let id = UUID(uuidString: String(parts[0])),
                  id.uuidString == parts[0] else {
                continue
            }
            if let matchingUUIDs, !matchingUUIDs.contains(id) {
                continue
            }
            let ext = String(parts[1])
            guard ext == "pending" || ManagedBlobStore.sanitizeExtension(ext) == ext else {
                continue
            }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                if errno != ENOENT { failure = failure ?? errno }
                continue
            }
            guard (info.st_mode & S_IFMT) == S_IFREG,
                  info.st_uid == getuid(),
                  info.st_nlink == 1 else {
                continue
            }
            if unlinkat(fd, name, 0) != 0, errno != ENOENT {
                failure = failure ?? errno
            }
        }
        if let failure { throw ManagedBlobStoreError.posix(failure) }
    }

    // MARK: - QLPreviewPanelDataSource & QLPreviewPanelDelegate

    public nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { currentItems.count }
    }

    public nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let item: ClipboardQuickLookItem? = MainActor.assumeIsolated {
            currentItems.indices.contains(index) ? currentItems[index] : nil
        }
        return item
    }

    public nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown else { return false }
        let keyCode = event.keyCode
        guard keyCode == 49 || keyCode == 53 else { return false }
        return MainActor.assumeIsolated {
            if let sharedPanel = QLPreviewPanel.shared() {
                closeQuickLookPanelAnimated(sharedPanel)
            } else {
                previewGeneration &+= 1
                currentItems = []
            }
            return true
        }
    }

    public nonisolated func previewPanel(
        _ panel: QLPreviewPanel!,
        sourceFrameOnScreenFor item: (any QLPreviewItem)!
    ) -> NSRect {
        guard let assetID = (item as? ClipboardQuickLookItem)?.assetID else { return .zero }
        return MainActor.assumeIsolated {
            guard !mistEnabled,
                  let rect = sourceAnchorProvider?(assetID, lastPreviewOrigin).screenRect,
                  rect.origin.x.isFinite,
                  rect.origin.y.isFinite,
                  rect.width.isFinite,
                  rect.height.isFinite,
                  rect.width >= 4,
                  rect.height >= 4 else {
                return .zero
            }
            return rect
        }
    }

    public nonisolated func previewPanel(
        _ panel: QLPreviewPanel!,
        transitionImageFor item: (any QLPreviewItem)!,
        contentRect: UnsafeMutablePointer<NSRect>!
    ) -> Any! {
        guard let assetID = (item as? ClipboardQuickLookItem)?.assetID else { return nil }
        let payload: (cgImage: CGImage?, tiffData: Data?, size: NSSize)? = MainActor.assumeIsolated {
            guard !mistEnabled,
                  let image = sourceAnchorProvider?(assetID, lastPreviewOrigin).transitionImage,
                  image.size.width > 1,
                  image.size.height > 1 else {
                return nil
            }
            if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                return (cg, nil, image.size)
            }
            return (nil, image.tiffRepresentation, image.size)
        }
        guard let payload else { return nil }
        let resolvedImage: NSImage?
        if let cg = payload.cgImage {
            resolvedImage = NSImage(cgImage: cg, size: payload.size)
        } else if let tiff = payload.tiffData {
            resolvedImage = NSImage(data: tiff)
        } else {
            resolvedImage = nil
        }
        guard let resolvedImage else { return nil }
        if let contentRect {
            contentRect.pointee = NSRect(origin: .zero, size: payload.size)
        }
        return resolvedImage
    }
}
