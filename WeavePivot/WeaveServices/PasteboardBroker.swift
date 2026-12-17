import AppKit
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

public enum PasteboardReadRejection: String, Sendable, Equatable {
    case sensitiveMarker
    case sensitiveContentPattern
    case filteredByPolicy
    case emptyOrUnavailable
    case accessDenied
    case accessRequiresUserConsent
    case skippedNextCopy
    case pendingContinuityImage
    case unsupportedOrInvalid
    case tooLarge
}

public enum ClipboardSystemAccessRestriction: Sendable, Equatable {
    case notDetermined
    case asksEveryTime
    case denied

    var readRejection: PasteboardReadRejection {
        self == .denied ? .accessDenied : .accessRequiresUserConsent
    }
}

public enum ClipboardCaptureState: Sendable, Equatable {
    case inactive
    case recording
    case skippingNextCopy
    case paused(until: Date?)
    case systemAccessRestricted(ClipboardSystemAccessRestriction)

    public var isAccessRestricted: Bool {
        if case .systemAccessRestricted = self { return true }
        return false
    }

    public func localizedTitle(using localize: (String) -> String) -> String {
        switch self {
        case .inactive:
            return localize("clipboard.status.inactive")
        case .recording:
            return localize("clipboard.status.live")
        case .skippingNextCopy:
            return localize("clipboard.status.skippingNext")
        case .paused(let until?):
            return String(
                format: localize("clipboard.status.pausedUntil"),
                until.formatted(date: .omitted, time: .shortened)
            )
        case .paused(nil):
            return localize("clipboard.status.pausedManually")
        case .systemAccessRestricted(.notDetermined):
            return localize("clipboard.status.accessNotDetermined")
        case .systemAccessRestricted(.asksEveryTime):
            return localize("clipboard.status.accessAsks")
        case .systemAccessRestricted(.denied):
            return localize("clipboard.status.accessDenied")
        }
    }
}

public struct ParsedPasteboardPayload: Sendable, Equatable {
    public let kind: AssetKind
    public let contentType: String
    public let data: Data
    public let searchableText: String
    /// Companion readable plain text for text and rich-text (RTF/HTML) payloads (`CLP-02`).
    public let plainText: String?
    public let fileExtension: String
    public let fingerprint: String
    /// Ordered paths when a Finder multi-file copy was coalesced into one atomic bundle (`CLP-P0-01`).
    public let bundledFilePaths: [String]

    public init(
        kind: AssetKind,
        contentType: String,
        data: Data,
        searchableText: String,
        plainText: String? = nil,
        fileExtension: String,
        bundledFilePaths: [String] = []
    ) {
        self.kind = kind
        self.contentType = contentType
        self.data = data
        self.searchableText = searchableText
        self.plainText = plainText
        self.fileExtension = fileExtension
        let normalizedBundle = WeaveAsset.normalizedOrderedPaths(bundledFilePaths)
        self.bundledFilePaths = normalizedBundle
        if normalizedBundle.count > 1 {
            let bundleBlob = Data(normalizedBundle.joined(separator: "\n").utf8)
            self.fingerprint = Self.computeFingerprint(
                kind: kind,
                contentType: "weave.file-bundle",
                data: bundleBlob
            )
        } else {
            self.fingerprint = Self.computeFingerprint(kind: kind, contentType: contentType, data: data)
        }
    }

    public static func computeFingerprint(kind: AssetKind, contentType: String, data: Data) -> String {
        var hasher = SHA256()
        for field in [Data(kind.rawValue.utf8), Data(contentType.utf8), data] {
            var length = UInt64(field.count).bigEndian
            hasher.update(data: withUnsafeBytes(of: &length) { Data($0) })
            hasher.update(data: field)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

public enum PasteboardParseOutcome: Sendable, Equatable {
    case payload(ParsedPasteboardPayload)
    case rejected(PasteboardReadRejection)
}

public protocol PasteboardItemInspecting {
    var availableTypes: [String] { get }
    func data(forType typeIdentifier: String) -> Data?
}

public struct MockPasteboardItemSnapshot: PasteboardItemInspecting, Sendable {
    public let availableTypes: [String]
    private let storage: [String: Data]

    public init(availableTypes: [String], storage: [String: Data]) {
        self.availableTypes = availableTypes
        self.storage = storage
    }

    public func data(forType typeIdentifier: String) -> Data? {
        storage[typeIdentifier]
    }
}

/// Sendable snapshot of an `NSPasteboardItem`'s winning candidate UTI bytes captured lazily on `@MainActor`
/// so RTF/HTML parsing, hashing, and sensitive regex checks run off the main thread without eagerly
/// materializing lower-priority or policy-disabled heavy representations (`P1-4` / `P2-6`).
struct CapturedPasteboardItemSnapshot: PasteboardItemInspecting, Sendable {
    let availableTypes: [String]
    let rejectedByPolicy: Bool
    let sawOversizedCandidate: Bool
    private let storage: [String: Data]

    init(
        availableTypes: [String],
        storage: [String: Data],
        rejectedByPolicy: Bool = false,
        sawOversizedCandidate: Bool = false
    ) {
        self.availableTypes = availableTypes
        self.storage = storage
        self.rejectedByPolicy = rejectedByPolicy
        self.sawOversizedCandidate = sawOversizedCandidate
    }

    func data(forType typeIdentifier: String) -> Data? {
        storage[typeIdentifier]
    }
}

struct AppKitPasteboardItemAdapter: PasteboardItemInspecting {
    let item: NSPasteboardItem

    var availableTypes: [String] {
        item.types.map(\.rawValue)
    }

    func data(forType typeIdentifier: String) -> Data? {
        item.data(forType: NSPasteboard.PasteboardType(typeIdentifier))
    }
}

public struct PasteboardBackoffPolicy: Sendable, Equatable {
    public let minimum: TimeInterval
    public let maximum: TimeInterval
    public private(set) var current: TimeInterval

    public init(minimum: TimeInterval = 0.15, maximum: TimeInterval = 1.5) {
        self.minimum = max(0.05, minimum)
        self.maximum = max(self.minimum, maximum)
        self.current = self.minimum
    }

    public mutating func update(changed: Bool) -> TimeInterval {
        current = changed ? minimum : min(maximum, current * 2.0)
        return current
    }
}

/// System capability broker governing clipboard polling, privacy pause, Continuity retry,
/// and non-polluting pasteboard write-back (ADR-013, ADR-016, ADR-017).
@MainActor
public final class PasteboardBroker {
    public let board: NSPasteboard
    public var maxPayloadBytes: Int {
        didSet {
            if maxPayloadBytes < 1 { maxPayloadBytes = 1 }
        }
    }
    public private(set) var isRunning = false
    public private(set) var isPaused = false
    public private(set) var captureState: ClipboardCaptureState = .inactive
    public var isSkipNextCopyArmed: Bool { skipArmedAtChangeCount != nil }
    private var pauseDeadline: Date?
    private var skipArmedAtChangeCount: Int? {
        didSet {
            if (oldValue == nil) != (skipArmedAtChangeCount == nil) {
                onSkipNextCopyChanged?(skipArmedAtChangeCount != nil)
            }
        }
    }
    public private(set) var captureGeneration: UInt64 = 0 {
        didSet { onCaptureInvalidated?() }
    }
    public var allowsPassiveCapture: Bool { !isPaused && !pausedBySleep }
    public var onCaptureStateChanged: (@MainActor (ClipboardCaptureState) -> Void)?
    public var onSkipNextCopyChanged: (@MainActor (Bool) -> Void)?
    public var onCaptureInvalidated: (@MainActor () -> Void)?
    public var excludedBundleIDs: Set<String> = []
    /// Per-type passive capture toggles (`CLP-23`).
    public var capturePolicy: ClipboardCapturePolicy = .allowAll
    public var preservesBrowserHTML = false
    /// Precompiled sensitive token/private-key regex filter (`CLP-22`).
    public var sensitiveFilter: SensitiveContentFilter = SensitiveContentFilter()

    private var lastChangeCount: Int
    private var backoff: PasteboardBackoffPolicy
    private var pollTask: Task<Void, Never>?
    private var continuityRetryTask: Task<Void, Never>?
    private var pauseExpiryTask: Task<Void, Never>?
    private var onCapture: (@MainActor ([ParsedPasteboardPayload], String?) -> Void)?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var pausedBySleep = false
    private let frontmostBundleIDProvider: @MainActor () -> String?
    private let accessBehaviorProvider: @MainActor () -> NSPasteboard.AccessBehavior

    public init(
        board: NSPasteboard = .general,
        maxPayloadBytes: Int = Int(UserSettings.defaultMaxSinglePayloadBytes),
        minimumInterval: TimeInterval = 0.15,
        maximumInterval: TimeInterval = 1.5,
        accessBehaviorProvider: (@MainActor () -> NSPasteboard.AccessBehavior)? = nil,
        frontmostBundleIDProvider: @escaping @MainActor () -> String? = {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        }
    ) {
        self.board = board
        self.maxPayloadBytes = max(1, maxPayloadBytes)
        self.lastChangeCount = board.changeCount
        self.backoff = PasteboardBackoffPolicy(minimum: minimumInterval, maximum: maximumInterval)
        self.frontmostBundleIDProvider = frontmostBundleIDProvider
        self.accessBehaviorProvider = accessBehaviorProvider ?? { board.accessBehavior }
    }

    isolated deinit {
        onCapture = nil
        onCaptureStateChanged = nil
        onSkipNextCopyChanged = nil
        onCaptureInvalidated = nil
        stopPollingTask()
        cancelContinuityRetry()
        pauseExpiryTask?.cancel()
        pauseExpiryTask = nil
        let wnc = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wnc.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }

    public func start(onCapture: @escaping @MainActor ([ParsedPasteboardPayload], String?) -> Void) {
        stop()
        self.onCapture = onCapture
        self.lastChangeCount = board.changeCount

        let wnc = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            wnc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.pausedBySleep = true
                    self.captureGeneration &+= 1
                    self.stopPollingTask()
                    self.cancelContinuityRetry()
                    self.refreshCaptureState()
                }
            }
        )
        workspaceObservers.append(
            wnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.pausedBySleep = false
                    self.captureGeneration &+= 1
                    if !self.isPaused && self.onCapture != nil {
                        self.lastChangeCount = self.board.changeCount
                        self.startPollingTask()
                    }
                    self.refreshCaptureState()
                }
            }
        )

        isRunning = true
        refreshCaptureState()
        if !isPaused && !pausedBySleep {
            startPollingTask()
        }
    }

    public func stop() {
        isRunning = false
        skipArmedAtChangeCount = nil
        captureGeneration &+= 1
        pausedBySleep = false
        stopPollingTask()
        cancelContinuityRetry()
        onCapture = nil
        let wnc = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wnc.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        refreshCaptureState()
    }

    public func pause(duration: TimeInterval? = nil) {
        isPaused = true
        captureGeneration &+= 1
        stopPollingTask()
        cancelContinuityRetry()
        pauseExpiryTask?.cancel()
        pauseExpiryTask = nil

        if let duration, duration > 0, duration < Double(Int64.max) {
            let deadline = Date.now.addingTimeInterval(duration)
            let clock = ContinuousClock()
            let expires = clock.now.advanced(by: .seconds(duration))
            pauseDeadline = deadline
            pauseExpiryTask = Task { [weak self] in
                try? await clock.sleep(until: expires)
                guard !Task.isCancelled, self?.pauseDeadline == deadline else { return }
                self?.resume()
            }
        } else {
            pauseDeadline = nil
        }
        refreshCaptureState()
    }

    /// Resumes collection cleanly: resets `lastChangeCount` so anything copied while paused
    /// is never retroactively ingested (TC-CLIP-03).
    public func resume() {
        pauseExpiryTask?.cancel()
        pauseExpiryTask = nil
        let pauseChanged = isPaused
        isPaused = false
        pauseDeadline = nil
        lastChangeCount = board.changeCount
        if pauseChanged { captureGeneration &+= 1 }
        _ = backoff.update(changed: true)
        if isRunning && !pausedBySleep && pollTask == nil {
            startPollingTask()
        }
        refreshCaptureState()
    }

    public func refreshCaptureState() {
        let restriction = isRunning && !isPaused && !pausedBySleep ? systemAccessRestriction() : nil
        updateCaptureState(accessRestriction: restriction)
    }

    public func skipNextCopy() {
        refreshCaptureState()
        guard captureState == .recording else { return }
        skipArmedAtChangeCount = board.changeCount
        _ = backoff.update(changed: true)
        refreshCaptureState()
    }

    public func cancelSkippingNextCopy() {
        skipArmedAtChangeCount = nil
        refreshCaptureState()
    }

    /// Called only by the explicit Start Recording action. Performs a single minimal content
    /// probe on the first non-sensitive pasteboard item (discarding its bytes immediately without
    /// forwarding to `onCapture`) so macOS 15.4+ presents its pasteboard privacy consent dialog
    /// and registers WeavePivot in System Settings.
    @discardableResult
    public func requestInitialSystemAccess() -> ClipboardCaptureState {
        guard isRunning, !isPaused, systemAccessRestriction() == .notDetermined else { return captureState }
        let boardLevelTypes = board.types?.map(\.rawValue) ?? []
        let boardHasSensitiveMarker = boardLevelTypes.contains {
            PasteboardMultiRepresentationParser.sensitiveTypeIdentifiers.contains($0)
        }
        if !boardHasSensitiveMarker, let items = board.pasteboardItems {
            let anyItemSensitive = items.contains { item in
                item.types.contains { PasteboardMultiRepresentationParser.sensitiveTypeIdentifiers.contains($0.rawValue) }
            }
            if !anyItemSensitive, let firstItem = items.first, let probeType = firstItem.types.first {
                _ = firstItem.data(forType: probeType)
            }
        }
        suppressCurrent()
        refreshCaptureState()
        return captureState
    }

    private func systemAccessRestriction() -> ClipboardSystemAccessRestriction? {
        Self.accessRestriction(for: accessBehaviorProvider(), isGeneralPasteboard: board.name == .general)
    }

    static func accessRestriction(
        for behavior: NSPasteboard.AccessBehavior,
        isGeneralPasteboard: Bool
    ) -> ClipboardSystemAccessRestriction? {
        switch behavior {
        case .alwaysDeny: return .denied
        case .ask: return .asksEveryTime
        case .alwaysAllow: return nil
        case .default: return isGeneralPasteboard ? .notDetermined : nil
        @unknown default: return .asksEveryTime
        }
    }

    private func updateCaptureState(accessRestriction: ClipboardSystemAccessRestriction?) {
        let next: ClipboardCaptureState
        if isPaused {
            next = .paused(until: pauseDeadline)
        } else if !isRunning || pausedBySleep {
            next = .inactive
        } else if let accessRestriction {
            next = .systemAccessRestricted(accessRestriction)
        } else if skipArmedAtChangeCount != nil {
            next = .skippingNextCopy
        } else {
            next = .recording
        }
        guard next != captureState else { return }
        let previous = captureState
        captureState = next
        if next.isAccessRestricted || (previous.isAccessRestricted && !next.isAccessRestricted) {
            cancelContinuityRetry()
            lastChangeCount = board.changeCount
            captureGeneration &+= 1
        }
        onCaptureStateChanged?(next)
    }

    public func suppressCurrent() {
        lastChangeCount = board.changeCount
        _ = backoff.update(changed: true)
    }

    /// Applies recording rules to known app-written text without reading the system pasteboard.
    public func payloadForWrittenText(_ text: String, sourceBundleID: String?, byteLimit: Int64) -> ParsedPasteboardPayload? {
        refreshCaptureState()
        if captureState == .skippingNextCopy {
            cancelSkippingNextCopy()
            return nil
        }
        guard captureState == .recording,
              sourceBundleID.map({ !excludedBundleIDs.contains($0) }) ?? true,
              capturePolicy.allows(kind: .text), !text.isEmpty,
              text.utf8.count <= byteLimit,
              !sensitiveFilter.shouldIgnore(text) else { return nil }
        return ParsedPasteboardPayload(
            kind: .text,
            contentType: "public.utf8-plain-text",
            data: Data(text.utf8),
            searchableText: text,
            plainText: text,
            fileExtension: "txt"
        )
    }

    private enum CaptureBatchPreparation {
        case immediate([PasteboardParseOutcome])
        case snapshots(
            items: [CapturedPasteboardItemSnapshot],
            maxPayloadBytes: Int,
            preservesBrowserHTML: Bool,
            capturePolicy: ClipboardCapturePolicy,
            sensitiveFilter: SensitiveContentFilter
        )
    }

    /// Single deterministic poll step exposed cleanly for synchronous unit/integration tests.
    @discardableResult
    public func pollOnce() -> [PasteboardParseOutcome] {
        guard allowsPassiveCapture else { return [] }
        let currentCount = board.changeCount
        let changed = currentCount != lastChangeCount
        _ = backoff.update(changed: changed)
        guard changed else { return [] }

        lastChangeCount = currentCount
        cancelContinuityRetry()

        let frontBundleID = frontmostBundleIDProvider()
        let outcomes = readCaptureOutcomes(sourceBundleID: frontBundleID, newChangeCount: currentCount)
        let payloads = acceptedPayloads(from: outcomes)
        if !payloads.isEmpty {
            onCapture?(payloads, frontBundleID)
        } else if isRunning && outcomes.contains(.rejected(.pendingContinuityImage)) {
            scheduleContinuityRetry(forChangeCount: currentCount, sourceBundleID: frontBundleID)
        }
        return outcomes
    }

    /// Asynchronous poll step used by background polling: snapshots raw pasteboard bytes on `@MainActor`
    /// and offloads RTF/HTML parsing, image validation, hashing, and sensitive regex checks to a detached worker (`P2-6`).
    @discardableResult
    public func pollOnceAsync() async -> [PasteboardParseOutcome] {
        guard allowsPassiveCapture else { return [] }
        let currentCount = board.changeCount
        let changed = currentCount != lastChangeCount
        _ = backoff.update(changed: changed)
        guard changed else { return [] }

        lastChangeCount = currentCount
        cancelContinuityRetry()

        let expectedGeneration = captureGeneration
        let frontBundleID = frontmostBundleIDProvider()
        let outcomes = await readCaptureOutcomesAsync(sourceBundleID: frontBundleID, newChangeCount: currentCount)
        guard !Task.isCancelled,
              allowsPassiveCapture,
              captureGeneration == expectedGeneration,
              lastChangeCount == currentCount else {
            return []
        }
        let payloads = acceptedPayloads(from: outcomes)
        if !payloads.isEmpty {
            onCapture?(payloads, frontBundleID)
        } else if isRunning && outcomes.contains(.rejected(.pendingContinuityImage)) {
            scheduleContinuityRetry(forChangeCount: currentCount, sourceBundleID: frontBundleID)
        }
        return outcomes
    }

    private func readCaptureOutcomes(sourceBundleID: String?, newChangeCount: Int? = nil) -> [PasteboardParseOutcome] {
        switch prepareCaptureBatch(sourceBundleID: sourceBundleID, newChangeCount: newChangeCount) {
        case .immediate(let outcomes):
            return outcomes
        case .snapshots(let items, let maxBytes, let preservesHTML, let policy, let filter):
            return Self.parseCapturedSnapshots(
                items: items,
                maxPayloadBytes: maxBytes,
                preservesBrowserHTML: preservesHTML,
                capturePolicy: policy,
                sensitiveFilter: filter
            )
        }
    }

    private func readCaptureOutcomesAsync(sourceBundleID: String?, newChangeCount: Int? = nil) async -> [PasteboardParseOutcome] {
        switch prepareCaptureBatch(sourceBundleID: sourceBundleID, newChangeCount: newChangeCount) {
        case .immediate(let outcomes):
            return outcomes
        case .snapshots(let items, let maxBytes, let preservesHTML, let policy, let filter):
            let worker = Task.detached(priority: .userInitiated) {
                Self.parseCapturedSnapshots(
                    items: items,
                    maxPayloadBytes: maxBytes,
                    preservesBrowserHTML: preservesHTML,
                    capturePolicy: policy,
                    sensitiveFilter: filter
                )
            }
            return await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
        }
    }

    private func prepareCaptureBatch(sourceBundleID: String?, newChangeCount: Int? = nil) -> CaptureBatchPreparation {
        let previousState = captureState
        let restriction = systemAccessRestriction()
        updateCaptureState(accessRestriction: restriction)
        if let restriction { return .immediate([.rejected(restriction.readRejection)]) }
        // The change which prompted the post-authorization check may predate consent.
        if previousState.isAccessRestricted { return .immediate([]) }
        if let newChangeCount, let armedAt = skipArmedAtChangeCount, newChangeCount != armedAt {
            skipArmedAtChangeCount = nil
            updateCaptureState(accessRestriction: nil)
            return .immediate([.rejected(.skippedNextCopy)])
        }

        if let sourceBundleID, excludedBundleIDs.contains(sourceBundleID) {
            return .immediate([])
        }

        // Reject the entire pasteboard batch if ANY pasteboard-level type or companion item carries a
        // concealed/transient/password-manager marker (`P1-11`).
        if let boardTypes = board.types,
           boardTypes.contains(where: { PasteboardMultiRepresentationParser.sensitiveTypeIdentifiers.contains($0.rawValue) }) {
            return .immediate([.rejected(.sensitiveMarker)])
        }

        guard let items = board.pasteboardItems, !items.isEmpty else {
            return .immediate([.rejected(.emptyOrUnavailable)])
        }

        if items.contains(where: { item in
            item.types.contains { PasteboardMultiRepresentationParser.sensitiveTypeIdentifiers.contains($0.rawValue) }
        }) {
            return .immediate([.rejected(.sensitiveMarker)])
        }

        let allItemsAreFiles = items.count > 1 && items.allSatisfy { item in
            item.types.contains(.fileURL)
        }
        let inspectLimit = allItemsAreFiles ? Self.maxMultiFileBundleCount : 16
        let policy = capturePolicy
        let limitBytes = maxPayloadBytes
        let preserveHTML = preservesBrowserHTML
        let snapshots = items.prefix(inspectLimit).map { item in
            Self.snapshotPasteboardItem(
                AppKitPasteboardItemAdapter(item: item),
                capturePolicy: policy,
                maxPayloadBytes: limitBytes,
                preservesBrowserHTML: preserveHTML
            )
        }
        return .snapshots(
            items: snapshots,
            maxPayloadBytes: limitBytes,
            preservesBrowserHTML: preserveHTML,
            capturePolicy: policy,
            sensitiveFilter: sensitiveFilter
        )
    }

    nonisolated static func snapshotPasteboardItem(
        _ item: any PasteboardItemInspecting,
        capturePolicy: ClipboardCapturePolicy,
        maxPayloadBytes: Int,
        preservesBrowserHTML: Bool
    ) -> CapturedPasteboardItemSnapshot {
        let types = item.availableTypes
        if types.contains(where: { PasteboardMultiRepresentationParser.sensitiveTypeIdentifiers.contains($0) }) {
            return CapturedPasteboardItemSnapshot(availableTypes: types, storage: [:])
        }
        if !capturePolicy.captureUniversalClipboard,
           types.contains("com.apple.is-remote-clipboard") {
            return CapturedPasteboardItemSnapshot(availableTypes: types, storage: [:], rejectedByPolicy: true)
        }
        let typeSet = Set(types)
        let ordered = PasteboardMultiRepresentationParser.orderedCandidateTypes(
            preservesBrowserHTML: preservesBrowserHTML
        )
        var storage: [String: Data] = [:]
        var sawOversized = false
        for candidate in ordered where typeSet.contains(candidate.type) {
            if !capturePolicy.allows(kind: candidate.kind) {
                return CapturedPasteboardItemSnapshot(
                    availableTypes: types,
                    storage: [:],
                    rejectedByPolicy: true
                )
            }
            guard let data = item.data(forType: candidate.type) else {
                continue
            }
            if data.isEmpty {
                // Keep zero-byte image declarations so the parser can trigger Continuity retry.
                storage[candidate.type] = data
                continue
            }
            if data.count > maxPayloadBytes {
                sawOversized = true
                continue
            }
            storage[candidate.type] = data
            if PasteboardMultiRepresentationParser.isUsableCandidateData(
                type: candidate.type,
                kind: candidate.kind,
                data: data
            ) {
                if candidate.type == "public.rtf" || candidate.type == "public.html" {
                    for plainType in ["public.utf8-plain-text", "public.utf16-plain-text"]
                    where typeSet.contains(plainType) && storage[plainType] == nil {
                        if let plainData = item.data(forType: plainType),
                           !plainData.isEmpty,
                           plainData.count <= maxPayloadBytes {
                            storage[plainType] = plainData
                            break
                        }
                    }
                }
                break
            }
        }
        return CapturedPasteboardItemSnapshot(
            availableTypes: types,
            storage: storage,
            rejectedByPolicy: false,
            sawOversizedCandidate: sawOversized
        )
    }

    nonisolated static func parseCapturedSnapshots(
        items: [CapturedPasteboardItemSnapshot],
        maxPayloadBytes: Int,
        preservesBrowserHTML: Bool,
        capturePolicy: ClipboardCapturePolicy,
        sensitiveFilter: SensitiveContentFilter
    ) -> [PasteboardParseOutcome] {
        let rawOutcomes: [PasteboardParseOutcome] = items.map { snapshot in
            if snapshot.rejectedByPolicy {
                return .rejected(.filteredByPolicy)
            }
            if !capturePolicy.captureUniversalClipboard,
               snapshot.availableTypes.contains("com.apple.is-remote-clipboard") {
                return .rejected(.filteredByPolicy)
            }
            let outcome = PasteboardMultiRepresentationParser.parse(
                item: snapshot,
                maxPayloadBytes: maxPayloadBytes,
                preservesBrowserHTML: preservesBrowserHTML
            )
            switch outcome {
            case .payload(let parsed):
                guard capturePolicy.allows(kind: parsed.kind) else {
                    return .rejected(.filteredByPolicy)
                }
                let textToCheck = parsed.plainText ?? (parsed.kind == .text || parsed.kind == .link ? parsed.searchableText : nil)
                if let textToCheck, sensitiveFilter.shouldIgnore(textToCheck) {
                    return .rejected(.sensitiveContentPattern)
                }
                if sensitiveFilter.isEnabled, parsed.contentType == "public.html",
                   let markup = PasteboardMultiRepresentationParser.decodeHTML(parsed.data),
                   sensitiveFilter.shouldIgnore(markup) {
                    return .rejected(.sensitiveContentPattern)
                }
                return outcome
            case .rejected(.pendingContinuityImage)
                where !capturePolicy.captureUniversalClipboard || !capturePolicy.captureImages:
                return .rejected(.filteredByPolicy)
            case .rejected(.emptyOrUnavailable), .rejected(.unsupportedOrInvalid):
                return snapshot.sawOversizedCandidate ? .rejected(.tooLarge) : outcome
            case .rejected:
                return outcome
            }
        }
        return Self.coalesceMultiFileOutcomesIfApplicable(rawOutcomes)
    }

    public static let maxMultiFileBundleCount = 256

    /// Coalesces a multi-file Finder copy (`>= 2` valid `.file` items in a single pasteboard change)
    /// into one atomic `.file` bundle asset (`CLP-P0-01`) while leaving single-file and mixed batches intact.
    nonisolated static func coalesceMultiFileOutcomesIfApplicable(
        _ outcomes: [PasteboardParseOutcome]
    ) -> [PasteboardParseOutcome] {
        let payloads = outcomes.compactMap { outcome -> ParsedPasteboardPayload? in
            if case .payload(let p) = outcome { return p }
            return nil
        }
        guard payloads.count >= 2, payloads.allSatisfy({ $0.kind == .file }) else {
            return outcomes
        }
        let orderedPaths = WeaveAsset.normalizedOrderedPaths(payloads.map(\.searchableText))
        guard orderedPaths.count >= 2 else {
            return outcomes
        }
        let joined = orderedPaths.joined(separator: "\n")
        let bundled = ParsedPasteboardPayload(
            kind: .file,
            contentType: "public.file-url",
            data: Data(joined.utf8),
            searchableText: joined,
            plainText: nil,
            fileExtension: "url",
            bundledFilePaths: orderedPaths
        )
        return [.payload(bundled)]
    }

    private func acceptedPayloads(from outcomes: [PasteboardParseOutcome]) -> [ParsedPasteboardPayload] {
        outcomes.compactMap { outcome in
            guard case .payload(let payload) = outcome else { return nil }
            return payload
        }
    }

    public enum WriteFailure: Error, Sendable {
        case unavailableFile
        case unusablePayload
        case cancelled
    }

    /// Writes an asset back to the pasteboard while suppressing immediate self-recollection.
    @discardableResult
    public func writeBack(
        asset: WeaveAsset,
        blobData: Data?,
        plainTextOnly: Bool = false,
        currentHostOnly: Bool = true,
        managedFileURL: URL? = nil
    ) -> Bool {
        (try? writeValidatedAsset(
            asset,
            blobData: blobData,
            plainTextOnly: plainTextOnly,
            currentHostOnly: currentHostOnly,
            managedFileURL: managedFileURL,
            canWrite: { true }
        )) != nil
    }

    struct PreparedImagePayload: Sendable {
        let nativeTypeIdentifier: String
        let pngFallbackData: Data?
    }

    nonisolated static func prepareImagePayload(_ blobData: Data) -> PreparedImagePayload? {
        guard !blobData.isEmpty,
              let source = CGImageSourceCreateWithData(blobData as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              CGImageSourceGetStatus(source) == .statusComplete,
              let contentType = CGImageSourceGetType(source),
              let imageType = UTType(contentType as String),
              imageType.conforms(to: .image) else {
            return nil
        }
        let nativeTypeIdentifier = imageType.identifier
        let needsPNGFallback = nativeTypeIdentifier != NSPasteboard.PasteboardType.png.rawValue
            && nativeTypeIdentifier != NSPasteboard.PasteboardType.tiff.rawValue
        let pngFallbackData = needsPNGFallback ? transcodeToPNGData(blobData) : nil
        return PreparedImagePayload(nativeTypeIdentifier: nativeTypeIdentifier, pngFallbackData: pngFallbackData)
    }

    static func prepareImagePayloadAsync(_ blobData: Data) async -> PreparedImagePayload? {
        let worker = Task.detached(priority: .userInitiated) {
            prepareImagePayload(blobData)
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    public func writeValidatedAssetAsync(
        _ asset: WeaveAsset,
        blobData: Data?,
        plainTextOnly: Bool,
        currentHostOnly: Bool,
        managedFileURL: URL? = nil,
        canWrite: @MainActor () -> Bool
    ) async throws(WriteFailure) -> Int {
        guard canWrite() else { throw .cancelled }
        let items = try await prepareTransferItems(
            for: asset, blobData: blobData, plainTextOnly: plainTextOnly, managedFileURL: managedFileURL
        )
        guard canWrite() else { throw .cancelled }
        return try writePreparedItems(items, currentHostOnly: currentHostOnly)
    }

    /// Prepares native representations without taking ownership of the pasteboard.
    public func prepareTransferItems(
        for asset: WeaveAsset,
        blobData: Data?,
        plainTextOnly: Bool = false,
        managedFileURL: URL? = nil
    ) async throws(WriteFailure) -> [NSPasteboardItem] {
        var prebuiltImagePayload: PreparedImagePayload?
        if case .managedBlob = asset.payloadLocation,
           !plainTextOnly,
           asset.kind == .image,
           let blobData {
            guard let prepared = await Self.prepareImagePayloadAsync(blobData) else {
                throw .unusablePayload
            }
            prebuiltImagePayload = prepared
            guard !Task.isCancelled else { throw .cancelled }
        }
        return try prepareWriteItems(
            for: asset,
            blobData: blobData,
            plainTextOnly: plainTextOnly,
            managedFileURL: managedFileURL,
            prebuiltImagePayload: prebuiltImagePayload
        )
    }

    public func writeValidatedAsset(
        _ asset: WeaveAsset,
        blobData: Data?,
        plainTextOnly: Bool,
        currentHostOnly: Bool,
        managedFileURL: URL? = nil,
        canWrite: @MainActor () -> Bool
    ) throws(WriteFailure) -> Int {
        guard canWrite() else { throw .cancelled }
        let items = try prepareWriteItems(
            for: asset,
            blobData: blobData,
            plainTextOnly: plainTextOnly,
            managedFileURL: managedFileURL
        )
        guard canWrite() else { throw .cancelled }
        return try writePreparedItems(items, currentHostOnly: currentHostOnly)
    }

    /// Commits one complete selection in order and suppresses this broker's own change.
    @discardableResult
    public func writePreparedItems(_ items: [NSPasteboardItem], currentHostOnly: Bool) throws(WriteFailure) -> Int {
        guard !items.isEmpty else { throw .unusablePayload }
        let options: NSPasteboard.ContentsOptions = currentHostOnly ? [.currentHostOnly] : []
        board.prepareForNewContents(with: options)
        let wrote = board.writeObjects(items)
        suppressCurrent()
        guard wrote else { throw .unusablePayload }
        return board.changeCount
    }

    /// Validates all pasteboard items before acquiring the board, supporting both single items and multi-file bundles (`CLP-P0-01`).
    public func prepareWriteItems(
        for asset: WeaveAsset,
        blobData: Data?,
        plainTextOnly: Bool,
        managedFileURL: URL? = nil
    ) throws(WriteFailure) -> [NSPasteboardItem] {
        try prepareWriteItems(
            for: asset,
            blobData: blobData,
            plainTextOnly: plainTextOnly,
            managedFileURL: managedFileURL,
            prebuiltImagePayload: nil
        )
    }

    func prepareWriteItems(
        for asset: WeaveAsset,
        blobData: Data?,
        plainTextOnly: Bool,
        managedFileURL: URL? = nil,
        prebuiltImagePayload: PreparedImagePayload? = nil
    ) throws(WriteFailure) -> [NSPasteboardItem] {
        if asset.isMultiFileBundle {
            let fm = FileManager.default
            var existingURLs: [URL] = []
            var seen = Set<String>()
            for rawPath in asset.bundledFilePaths {
                guard rawPath.hasPrefix("/"),
                      fm.fileExists(atPath: rawPath),
                      seen.insert(rawPath).inserted else {
                    continue
                }
                existingURLs.append(URL(fileURLWithPath: rawPath))
            }
            guard !existingURLs.isEmpty else { throw .unavailableFile }
            if plainTextOnly {
                let item = NSPasteboardItem()
                let joined = existingURLs.map(\.path).joined(separator: "\n")
                guard item.setString(joined, forType: .string) else { throw .unusablePayload }
                return [item]
            }
            var bundleItems: [NSPasteboardItem] = []
            bundleItems.reserveCapacity(existingURLs.count)
            for url in existingURLs {
                let item = NSPasteboardItem()
                guard item.setString(url.absoluteString, forType: .fileURL) else { throw .unusablePayload }
                bundleItems.append(item)
            }
            return bundleItems
        }
        return [try prepareWriteItem(
            for: asset,
            blobData: blobData,
            plainTextOnly: plainTextOnly,
            managedFileURL: managedFileURL,
            prebuiltImagePayload: prebuiltImagePayload
        )]
    }

    /// Validates the complete item before acquiring the board, including representation setters.
    private func prepareWriteItem(
        for asset: WeaveAsset,
        blobData: Data?,
        plainTextOnly: Bool,
        managedFileURL: URL? = nil,
        prebuiltImagePayload: PreparedImagePayload? = nil
    ) throws(WriteFailure) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        switch asset.payloadLocation {
        case .externalReference(let bookmarkData, let lastKnownPath):
            let absolutePath = lastKnownPath.hasPrefix("/") ? lastKnownPath : ""
            let resolvedURL = ClipboardDragProviderFactory.resolveExternalURL(
                bookmarkData: bookmarkData, lastKnownPath: absolutePath
            )
            let originalURL = absolutePath.isEmpty ? nil : URL(fileURLWithPath: absolutePath)
            guard let url = [resolvedURL, originalURL].compactMap({ $0 }).first(where: {
                $0.isFileURL && FileManager.default.fileExists(atPath: $0.path)
            }) else { throw .unavailableFile }
            let inserted = plainTextOnly
                ? item.setString(url.path, forType: .string)
                : item.setString(url.absoluteString, forType: .fileURL)
            guard inserted else { throw .unusablePayload }

        case .inlineText(let value):
            guard item.setString(value, forType: .string) else { throw .unusablePayload }
            if asset.kind == .link && !plainTextOnly {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if let url = URL(string: trimmed), let scheme = url.scheme, !scheme.isEmpty {
                    guard item.setString(url.absoluteString, forType: .URL) else { throw .unusablePayload }
                }
            }

        case .managedBlob(_, let fileExtension):
            let ext = fileExtension.lowercased()
            if plainTextOnly {
                guard let plain = resolvedPlainText(for: asset, blobData: blobData),
                      item.setString(plain, forType: .string) else { throw .unusablePayload }
                return item
            }
            if asset.kind == .image {
                guard let blobData,
                      let prepared = prebuiltImagePayload ?? Self.prepareImagePayload(blobData) else {
                    throw .unusablePayload
                }
                let nativeType = NSPasteboard.PasteboardType(prepared.nativeTypeIdentifier)
                guard item.setData(blobData, forType: nativeType) else { throw .unusablePayload }
                if let pngFallback = prepared.pngFallbackData {
                    guard item.setData(pngFallback, forType: .png) else { throw .unusablePayload }
                }
                return item
            }

            if asset.kind == .file {
                guard let blobData, !blobData.isEmpty else { throw .unusablePayload }
                if let managedFileURL, managedFileURL.isFileURL {
                    var info = stat()
                    if lstat(managedFileURL.path, &info) == 0,
                       (info.st_mode & S_IFMT) == S_IFREG,
                       info.st_uid == getuid() {
                        guard item.setString(managedFileURL.absoluteString, forType: .fileURL) else {
                            throw .unusablePayload
                        }
                    }
                }
                let type = UTType(filenameExtension: ext) ?? .data
                guard item.setData(blobData, forType: NSPasteboard.PasteboardType(type.identifier)) else {
                    throw .unusablePayload
                }
                return item
            }

            let plain = resolvedPlainText(for: asset, blobData: blobData)
            if let blobData, ext == "rtf",
               NSAttributedString(rtf: blobData, documentAttributes: nil) != nil {
                guard item.setData(blobData, forType: .rtf) else { throw .unusablePayload }
            } else if let blobData, ext == "html",
                      PasteboardMultiRepresentationParser.decodeHTML(blobData) != nil {
                guard item.setData(blobData, forType: .html) else { throw .unusablePayload }
            }
            if let plain {
                guard item.setString(plain, forType: .string) else { throw .unusablePayload }
            }
            guard !item.types.isEmpty else { throw .unusablePayload }
        }
        return item
    }

    public static func imagePasteboardType(forExtension ext: String) -> NSPasteboard.PasteboardType {
        switch ext.lowercased() {
        case "png": return .png
        case "tiff", "tif": return .tiff
        case "heic": return NSPasteboard.PasteboardType("public.heic")
        case "jpg", "jpeg": return NSPasteboard.PasteboardType("public.jpeg")
        case "webp": return NSPasteboard.PasteboardType("org.webmproject.webp")
        case "gif": return NSPasteboard.PasteboardType("com.compuserve.gif")
        default: return .png
        }
    }

    private func resolvedPlainText(for asset: WeaveAsset, blobData: Data?) -> String? {
        if let readable = asset.readableText, !readable.isEmpty {
            return readable
        }
        guard let blobData, case .managedBlob(_, let ext) = asset.payloadLocation else { return nil }
        switch ext.lowercased() {
        case "rtf":
            return PasteboardMultiRepresentationParser.extractPlainTextFromRTF(blobData)
        case "html":
            return PasteboardMultiRepresentationParser.extractPlainTextFromHTML(blobData)
        default:
            return String(data: blobData, encoding: .utf8)
        }
    }

    private nonisolated static func transcodeToPNGData(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let rawImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let cgImage = ImageConversionService.applyOrientationIfNeeded(rawImage, source: source, bakeOrientation: true)
        let destinationData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            destinationData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return destinationData as Data
    }

    private func startPollingTask() {
        stopPollingTask()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.isRunning, !self.isPaused, !self.pausedBySleep else { return }
                let delay = self.backoff.current
                do {
                    try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                } catch {
                    return
                }
                guard !Task.isCancelled, self.isRunning, !self.isPaused else { return }
                _ = await self.pollOnceAsync()
            }
        }
    }

    private func stopPollingTask() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func cancelContinuityRetry() {
        continuityRetryTask?.cancel()
        continuityRetryTask = nil
    }

    /// ADR-017 §3: Continuity async image wait up to 6.0 s; aborts cleanly if `changeCount` changes.
    private func scheduleContinuityRetry(forChangeCount expectedChangeCount: Int, sourceBundleID: String?) {
        cancelContinuityRetry()
        let retryDelaysSeconds: [Double] = [0.25, 0.5, 1.0, 1.75, 2.5]
        let expectedGeneration = captureGeneration
        continuityRetryTask = Task { [weak self] in
            for delay in retryDelaysSeconds {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard !Task.isCancelled,
                      let self,
                      self.isRunning,
                      self.allowsPassiveCapture,
                      self.captureGeneration == expectedGeneration,
                      self.capturePolicy.captureUniversalClipboard,
                      self.capturePolicy.captureImages,
                      self.board.changeCount == expectedChangeCount else {
                    return
                }
                let outcomes = await self.readCaptureOutcomesAsync(sourceBundleID: sourceBundleID)
                guard !Task.isCancelled,
                      self.isRunning,
                      self.allowsPassiveCapture,
                      self.captureGeneration == expectedGeneration,
                      self.board.changeCount == expectedChangeCount else {
                    return
                }
                let resolved = self.acceptedPayloads(from: outcomes)
                if !resolved.isEmpty {
                    self.onCapture?(resolved, sourceBundleID)
                    return
                }
                guard outcomes.contains(.rejected(.pendingContinuityImage)) else { return }
            }
        }
    }

    /// Returns the safe AppKit outbound drag operation mask for prepared pasteboard items.
    ///
    /// - File URL drags stay strictly `.copy` so Finder never moves or alters the user's external files.
    /// - Text/link drags without `.fileURL` also advertise `.generic` so Electron/Chromium editors
    ///   (such as Claude Desktop) and Cocoa text views that return `.generic` accept the drop.
    public nonisolated static func outboundDragOperationMask(for items: [NSPasteboardItem]) -> NSDragOperation {
        let containsFileURL = items.contains { $0.types.contains(.fileURL) }
        return containsFileURL ? .copy : [.copy, .generic]
    }
}
