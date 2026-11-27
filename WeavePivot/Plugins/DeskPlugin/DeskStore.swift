import AppKit
import CryptoKit
import Foundation
import Observation
import UniformTypeIdentifiers

public enum DeskViewMode: String, CaseIterable, Sendable {
    case grid
    case list
}

/// Pure multi-selection state supporting toggle, range extension, and list-reconcile pruning.
public struct DeskSelectionModel: Equatable, Sendable {
    public private(set) var selectedIDs: Set<UUID> = []
    public private(set) var anchorID: UUID?

    public init(selectedIDs: Set<UUID> = [], anchorID: UUID? = nil) {
        self.selectedIDs = selectedIDs
        self.anchorID = anchorID
    }

    public mutating func selectSingle(_ id: UUID) {
        selectedIDs = [id]
        anchorID = id
    }

    public mutating func toggle(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
            if anchorID == id {
                anchorID = selectedIDs.first
            }
        } else {
            selectedIDs.insert(id)
            anchorID = id
        }
    }

    public mutating func extendRange(to targetID: UUID, in orderedIDs: [UUID]) {
        guard let targetIndex = orderedIDs.firstIndex(of: targetID) else { return }
        guard let anchorID, let anchorIndex = orderedIDs.firstIndex(of: anchorID) else {
            selectSingle(targetID)
            return
        }
        let lower = min(anchorIndex, targetIndex)
        let upper = max(anchorIndex, targetIndex)
        selectedIDs.formUnion(orderedIDs[lower...upper])
    }

    public mutating func selectAll(_ orderedIDs: [UUID]) {
        selectedIDs = Set(orderedIDs)
        anchorID = orderedIDs.first
    }

    public mutating func clear() {
        selectedIDs.removeAll()
        anchorID = nil
    }

    public mutating func prune(keeping validIDs: Set<UUID>) {
        selectedIDs.formIntersection(validIDs)
        if let anchorID, !validIDs.contains(anchorID) {
            self.anchorID = selectedIDs.first
        }
    }
}

/// Pure drag-out `NSItemProvider` builder with explicit UTType conformance (`DESK-02`).
public enum DeskDragProviderFactory {
    public static func makeItemProvider(
        for asset: WeaveAsset,
        repository: SQLiteAssetRepository,
        stagingDirectory: URL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("WeavePivot-DeskDrag", isDirectory: true)
    ) -> NSItemProvider {
        switch asset.payloadLocation {
        case .inlineText(let text):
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
            let resolved = resolveExternalURL(bookmarkData: bookmarkData, lastKnownPath: lastKnownPath)
            let url = resolved ?? URL(fileURLWithPath: lastKnownPath)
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

/// Complete Weave Desk store backing `DESK-01` & `DESK-02`:
/// non-destructive external file bookmarks, missing-source relocation, multi-select,
/// drag-out providers, and `TaskEngine`-backed async export.
@MainActor
@Observable
public final class DeskStore {
    public private(set) var items: [WeaveAsset] = []
    public private(set) var captureItems: [WeaveAsset] = []
    public private(set) var allCountsByKind: [AssetKind: Int] = [:]
    public private(set) var totalDeskCount: Int = 0
    public private(set) var tasks: [TaskRecord] = []
    public var viewMode: DeskViewMode = .list
    public var selectedKind: AssetKind?
    public var searchText: String = ""
    public var selection = DeskSelectionModel()
    public private(set) var mistEnabled = false
    public private(set) var lastErrorMessage: String?
    public private(set) var thumbnails: [UUID: NSImage] = [:]
    public private(set) var activeRuleSuggestion: FlowRuleSuggestion?

    @ObservationIgnored public private(set) var repository: SQLiteAssetRepository
    @ObservationIgnored public let taskEngine: TaskEngine
    @ObservationIgnored public let thumbnailService: ThumbnailService?
    @ObservationIgnored public var copyExternalFilesOnImport: Bool = false
    @ObservationIgnored public var autoRuleSuggestionsEnabled: Bool = true
    @ObservationIgnored public var onItemsChanged: (@MainActor () -> Void)?
    @ObservationIgnored private let localize: (String) -> String
    @ObservationIgnored private var taskStreamTask: Task<Void, Never>?
    @ObservationIgnored private var thumbnailLoadsInFlight: Set<UUID> = []

    public init(
        repository: SQLiteAssetRepository,
        taskEngine: TaskEngine,
        thumbnailService: ThumbnailService? = nil,
        localize: @escaping (String) -> String = { $0 }
    ) {
        self.repository = repository
        self.taskEngine = taskEngine
        self.thumbnailService = thumbnailService
        self.localize = localize
    }

    public func ensureThumbnail(for asset: WeaveAsset) {
        guard asset.kind == .image,
              let thumbnailService,
              thumbnails[asset.id] == nil,
              !thumbnailLoadsInFlight.contains(asset.id) else {
            return
        }
        thumbnailLoadsInFlight.insert(asset.id)
        let repo = repository
        Task { @MainActor [weak self] in
            let data = await thumbnailService.thumbnailData(for: asset, repository: repo)
            guard let self else { return }
            self.thumbnailLoadsInFlight.remove(asset.id)
            if let data, let image = NSImage(data: data) {
                self.thumbnails[asset.id] = image
            }
        }
    }

    public var visibleTaskRecords: [TaskRecord] {
        Array(tasks.prefix(3))
    }

    public func observeTasks() {
        guard taskStreamTask == nil else { return }
        let stream = taskEngine.snapshots()
        taskStreamTask = Task { [weak self] in
            for await snapshot in stream {
                guard !Task.isCancelled, let self else { break }
                self.tasks = snapshot
            }
        }
    }

    public func stopObservingTasks() {
        taskStreamTask?.cancel()
        taskStreamTask = nil
    }

    public func reload() async {
        await reload(refreshingCaptures: true)
    }

    private func reload(refreshingCaptures: Bool) async {
        do {
            let summary = try await repository.summaryCounts(scope: .deskResident)
            totalDeskCount = summary.totalCount
            allCountsByKind = summary.countsByKind
            if refreshingCaptures {
                let captureRepository = repository
                let captures = try await captureRepository.query(
                    AssetQuery(
                        scope: .deskResident,
                        kind: .image,
                        limit: 500,
                        contentFingerprintPrefix: "capture-png:"
                    )
                )
                guard captureRepository === repository else { return }
                captureItems = captures
            }

            let fetched = try await repository.query(
                AssetQuery(
                    scope: .deskResident,
                    kind: selectedKind,
                    searchText: searchText.isEmpty ? nil : searchText,
                    pinnedOnly: false,
                    limit: 500
                )
            )
            var validated: [WeaveAsset] = []
            validated.reserveCapacity(fetched.count)
            for asset in fetched {
                if case .externalReference(let bookmarkData, let lastPath) = asset.payloadLocation {
                    let target = DeskDragProviderFactory.resolveExternalURL(
                        bookmarkData: bookmarkData,
                        lastKnownPath: lastPath
                    )
                    let exists = target.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
                    let expectedAvailability: SourceAvailability = exists ? .available : .missingExternalFile
                    if asset.sourceAvailability != expectedAvailability,
                       let updated = try await repository.updateSourceAvailability(
                           id: asset.id,
                           availability: expectedAvailability
                       ) {
                        validated.append(updated)
                        continue
                    }
                }
                validated.append(asset)
            }
            items = validated
            selection.prune(keeping: Set(validated.map(\.id)))
            lastErrorMessage = nil
            onItemsChanged?()
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
        }
    }

    @discardableResult
    public func copyToPasteboard(_ asset: WeaveAsset, board: NSPasteboard = .general) async -> Bool {
        var blobData: Data?
        if case .managedBlob(let blobID, let ext) = asset.payloadLocation {
            blobData = try? await repository.readManagedBlob(id: blobID, fileExtension: ext)
        }
        let tempBroker = PasteboardBroker(board: board)
        return tempBroker.writeBack(asset: asset, blobData: blobData, currentHostOnly: true)
    }

    /// Reads the current system pasteboard on explicit user click (`⌘V`) and collects into Weave Desk.
    @discardableResult
    public func pasteFromSystemPasteboard(board: NSPasteboard = .general) async -> [WeaveAsset] {
        guard let pasteboardItems = board.pasteboardItems, !pasteboardItems.isEmpty else {
            return []
        }
        var added: [WeaveAsset] = []
        let now = Date()
        for item in pasteboardItems.prefix(8) {
            guard case .payload(let parsed) = PasteboardMultiRepresentationParser.parse(pasteboardItem: item) else {
                continue
            }
            if parsed.kind == .file {
                let url = URL(fileURLWithPath: parsed.searchableText)
                added.append(contentsOf: await ingestDroppedURLs([url]))
                continue
            }
            let location: PayloadStorageLocation
            if parsed.kind == .image || parsed.contentType == "public.rtf" || parsed.contentType == "public.html" {
                let blobID = UUID()
                guard (try? await repository.storeManagedBlob(id: blobID, data: parsed.data, fileExtension: parsed.fileExtension)) != nil else {
                    continue
                }
                location = .managedBlob(blobID: blobID, fileExtension: parsed.fileExtension)
            } else {
                location = .inlineText(parsed.searchableText)
            }
            let asset = WeaveAsset(
                kind: parsed.kind,
                scopes: [.deskResident],
                payloadLocation: location,
                plainText: parsed.plainText,
                contentFingerprint: parsed.fingerprint,
                byteCount: Int64(parsed.data.count),
                createdAt: now,
                updatedAt: now
            )
            if let saved = try? await repository.upsert(asset, title: asset.defaultDisplayTitle, searchText: parsed.searchableText) {
                added.append(saved)
            }
        }
        if !added.isEmpty {
            await reload()
            activeRuleSuggestion = FlowRuleSuggestor.evaluate(
                newlyIngestedAssets: added,
                enabled: autoRuleSuggestionsEnabled
            )
        }
        return added
    }

    public func setFilter(kind: AssetKind?) async {
        selectedKind = kind
        await reload(refreshingCaptures: false)
    }

    public func updateSearch(_ query: String) async {
        searchText = query
        await reload(refreshingCaptures: false)
    }

    public func replaceRepository(_ repository: SQLiteAssetRepository) async {
        captureItems = []
        self.repository = repository
        await reload()
    }

    public func setMistEnabled(_ enabled: Bool) {
        mistEnabled = enabled
    }

    public func dismissRuleSuggestion() {
        activeRuleSuggestion = nil
    }

    public func setAutoRuleSuggestionsEnabled(_ enabled: Bool) {
        autoRuleSuggestionsEnabled = enabled
        if !enabled {
            activeRuleSuggestion = nil
        }
    }

    public func resolveExternalFileURL(for asset: WeaveAsset) -> URL? {
        guard case .externalReference(let bookmarkData, let lastKnownPath) = asset.payloadLocation else {
            return nil
        }
        guard let resolved = DeskDragProviderFactory.resolveExternalURL(
            bookmarkData: bookmarkData,
            lastKnownPath: lastKnownPath
        ), FileManager.default.fileExists(atPath: resolved.path) else {
            return nil
        }
        return resolved
    }

    /// Collects local file URLs into Weave Desk as non-destructive external references (`DESK-01`).
    @discardableResult
    public func ingestDroppedURLs(_ urls: [URL]) async -> [WeaveAsset] {
        var added: [WeaveAsset] = []
        let fm = FileManager.default
        let now = Date()

        for url in urls {
            guard case .success(let validatedURL) = PathSafetyGuard.validateIncomingFileURL(url) else {
                continue
            }
            let standardized = validatedURL.standardizedFileURL
            let bookmark = (try? standardized.bookmarkData(
                options: [.minimalBookmark],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )) ?? Data()
            let attrs = try? fm.attributesOfItem(atPath: standardized.path)
            let exists = fm.fileExists(atPath: standardized.path)
            let kind = Self.inferKind(for: standardized)

            var payloadLocation: PayloadStorageLocation = .externalReference(
                bookmarkData: bookmark,
                lastKnownPath: standardized.path
            )
            var byteCount = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            var fingerprint = Self.pathFingerprint(standardized.path)

            if copyExternalFilesOnImport,
               exists,
               let fileData = try? Data(contentsOf: standardized) {
                let blobID = UUID()
                let cleanExt = ManagedBlobStore.sanitizeExtension(standardized.pathExtension)
                if let storedDigest = try? await repository.storeManagedBlob(
                    id: blobID,
                    data: fileData,
                    fileExtension: cleanExt
                ) {
                    payloadLocation = .managedBlob(blobID: blobID, fileExtension: cleanExt)
                    byteCount = Int64(fileData.count)
                    fingerprint = "desk-copy:\(storedDigest)"
                }
            }

            let asset = WeaveAsset(
                id: UUID(),
                kind: kind,
                scopes: [.deskResident],
                payloadLocation: payloadLocation,
                contentFingerprint: fingerprint,
                sourceBundleID: nil,
                isPinned: false,
                sourceAvailability: exists ? .available : .missingExternalFile,
                byteCount: byteCount,
                createdAt: now,
                updatedAt: now
            )

            do {
                let stored = try await repository.upsert(
                    asset,
                    title: standardized.lastPathComponent,
                    searchText: standardized.path
                )
                added.append(stored)
            } catch {
                lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            }
        }

        if !added.isEmpty {
            await reload()
            activeRuleSuggestion = FlowRuleSuggestor.evaluate(
                newlyIngestedAssets: added,
                enabled: autoRuleSuggestionsEnabled
            )
        }
        return added
    }

    public func togglePin(_ asset: WeaveAsset) async {
        do {
            _ = try await repository.setPinned(id: asset.id, pinned: !asset.isPinned)
            await reload()
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
        }
    }

    /// Rebinds a missing external file reference cleanly after user relocation.
    @discardableResult
    public func relocateMissingAsset(_ asset: WeaveAsset, to url: URL) async -> WeaveAsset? {
        guard case .success(let validatedURL) = PathSafetyGuard.validateIncomingFileURL(url) else {
            return nil
        }
        let standardized = validatedURL.standardizedFileURL
        let bookmark = (try? standardized.bookmarkData(
            options: [.minimalBookmark],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )) ?? Data()
        let exists = FileManager.default.fileExists(atPath: standardized.path)
        do {
            let updated = try await repository.updateExternalReference(
                id: asset.id,
                bookmarkData: bookmark,
                lastKnownPath: standardized.path,
                availability: exists ? .available : .missingExternalFile
            )
            await reload()
            return updated
        } catch {
            lastErrorMessage = LogRedactor.redact(error.localizedDescription)
            return nil
        }
    }

    public func presentRelocatePanel(for asset: WeaveAsset) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = localize("desk.relocate.prompt")
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                _ = await relocateMissingAsset(asset, to: url)
            }
        }
    }

    /// Non-destructive removal: deletes only the Desk reference / managed blob, never external user files.
    public func removeAssets(ids: Set<UUID>) async {
        guard !ids.isEmpty else { return }
        let removedNonClipboard = (items + captureItems).filter {
            ids.contains($0.id) && !$0.scopes.contains(.clipboardHistory)
        }
        for id in ids {
            thumbnails.removeValue(forKey: id)
        }
        do {
            try await repository.remove(ids: ids)
            await thumbnailService?.removeThumbnails(for: removedNonClipboard)
            selection.clear()
            await reload()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func dragItemProvider(for asset: WeaveAsset) -> NSItemProvider {
        DeskDragProviderFactory.makeItemProvider(for: asset, repository: repository)
    }

    /// Submits an async cancellable batch export job to `TaskEngine` (`TASK-01`, `DESK-02`).
    @discardableResult
    public func exportSelected(to destinationDirectory: URL) async -> UUID? {
        let selectedAssets = items.filter { selection.selectedIDs.contains($0.id) }
        guard !selectedAssets.isEmpty else { return nil }
        return await exportAssets(selectedAssets, to: destinationDirectory)
    }

    @discardableResult
    public func exportAssets(_ assets: [WeaveAsset], to destinationDirectory: URL) async -> UUID? {
        guard !assets.isEmpty else { return nil }
        let repository = self.repository
        let inputIDs = assets.map(\.id)
        let submission = TaskSubmission(
            kind: "desk.export",
            inputAssetIDs: inputIDs,
            isCancellable: true
        )

        return await taskEngine.run(submission) { _, reportProgress in
            try FileManager.default.createDirectory(
                at: destinationDirectory,
                withIntermediateDirectories: true
            )
            let total = max(1, assets.count)
            for (index, asset) in assets.enumerated() {
                try Task.checkCancellation()
                try await Self.writeExportCopy(
                    for: asset,
                    into: destinationDirectory,
                    repository: repository
                )
                await reportProgress(Double(index + 1) / Double(total))
            }
            return []
        }
    }

    public func cancelTask(id: UUID) async {
        await taskEngine.cancel(id: id)
    }

    private static func writeExportCopy(
        for asset: WeaveAsset,
        into directory: URL,
        repository: SQLiteAssetRepository
    ) async throws {
        let fm = FileManager.default
        switch asset.payloadLocation {
        case .inlineText(let text):
            let dest = uniqueDestinationURL(
                baseName: "note-\(asset.id.uuidString.prefix(8))",
                fileExtension: "txt",
                in: directory,
                fileManager: fm
            )
            try Data(text.utf8).write(to: dest, options: .atomic)

        case .managedBlob(let blobID, let ext):
            let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            let data = try await repository.readManagedBlob(id: blobID, fileExtension: cleanExt)
            let dest = uniqueDestinationURL(
                baseName: "weave-\(asset.id.uuidString.prefix(8))",
                fileExtension: cleanExt.isEmpty ? "dat" : cleanExt,
                in: directory,
                fileManager: fm
            )
            try data.write(to: dest, options: .atomic)

        case .externalReference(let bookmarkData, let lastKnownPath):
            guard let sourceURL = DeskDragProviderFactory.resolveExternalURL(
                bookmarkData: bookmarkData,
                lastKnownPath: lastKnownPath
            ), fm.fileExists(atPath: sourceURL.path) else {
                throw NSError(
                    domain: "WeavePivot.DeskExport",
                    code: 404,
                    userInfo: [NSLocalizedDescriptionKey: "Missing source file: \(lastKnownPath)"]
                )
            }
            let base = sourceURL.deletingPathExtension().lastPathComponent
            let ext = sourceURL.pathExtension
            let dest = uniqueDestinationURL(
                baseName: base.isEmpty ? "item" : base,
                fileExtension: ext,
                in: directory,
                fileManager: fm
            )
            try fm.copyItem(at: sourceURL, to: dest)
        }
    }

    private static func uniqueDestinationURL(
        baseName: String,
        fileExtension: String,
        in directory: URL,
        fileManager: FileManager
    ) -> URL {
        let cleanBase = baseName.isEmpty ? "export" : baseName
        func candidate(_ suffix: String) -> URL {
            let name = fileExtension.isEmpty ? "\(cleanBase)\(suffix)" : "\(cleanBase)\(suffix).\(fileExtension)"
            return directory.appendingPathComponent(name)
        }
        var attempt = candidate("")
        var counter = 2
        while fileManager.fileExists(atPath: attempt.path) {
            attempt = candidate(" \(counter)")
            counter += 1
        }
        return attempt
    }

    private static func inferKind(for url: URL) -> AssetKind {
        let ext = url.pathExtension
        if let utType = UTType(filenameExtension: ext), utType.conforms(to: .image) {
            return .image
        }
        return .file
    }

    private static func pathFingerprint(_ path: String) -> String {
        let digest = SHA256.hash(data: Data(path.utf8))
        return "desk-file:" + digest.map { String(format: "%02x", $0) }.joined()
    }
}
