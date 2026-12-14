import AppKit
import WeaveKernelCore
import WeavePluginKit
import WeaveServices

extension DeskStore {
    /// Dragging outside a selection acts on the card under the pointer. A selected card carries
    /// the selection in display order, including the current reverse sort.
    func transferSelection(startingAt asset: WeaveAsset? = nil) -> [WeaveAsset] {
        if let asset, !selection.selectedIDs.contains(asset.id) { return [asset] }
        return items.filter { selection.selectedIDs.contains($0.id) }
    }

    public func copySelectionToPasteboard(board: NSPasteboard? = nil) async -> Bool {
        let broker = board.map { PasteboardBroker(board: $0) } ?? transferBroker ?? PasteboardBroker()
        let prepared = await prepareTransferItems(transferSelection(), broker: broker, forDrag: false)
        guard !mistEnabled, !Task.isCancelled, !prepared.isEmpty else { return false }
        return (try? broker.writePreparedItems(prepared, currentHostOnly: true)) != nil
    }

    public func prepareTransferItems(
        _ assets: [WeaveAsset], broker: PasteboardBroker, forDrag: Bool
    ) async -> [NSPasteboardItem] {
        let source = repository
        let directory = dragStagingDirectory
        let generation = ClipboardDragProviderFactory.stagingGeneration(for: directory)
        func canTransfer() -> Bool {
            !mistEnabled && !Task.isCancelled && repository === source
                && generation == ClipboardDragProviderFactory.stagingGeneration(for: directory)
        }
        var items: [NSPasteboardItem] = []
        var stagedIDs: Set<UUID> = []
        do {
            var remaining = DeskTransferInput.maximumBatchBytes
            for asset in assets {
                guard canTransfer(), let current = try await source.asset(id: asset.id, in: .deskResident),
                      current.payloadLocation == asset.payloadLocation, canTransfer() else { throw CancellationError() }
                var bytes: Data?
                var fileURL: URL?
                if case .managedBlob(let id, let ext) = current.payloadLocation {
                    guard current.byteCount <= Int64(remaining) else { throw PasteboardBroker.WriteFailure.unusablePayload }
                    let data = try await source.readManagedBlob(id: id, fileExtension: ext)
                    guard data.count <= remaining, canTransfer() else { throw CancellationError() }
                    remaining -= data.count
                    bytes = data
                    let shouldStageFile = current.kind == .file || (forDrag && current.kind == .image)
                    if source.mode != .memoryOnly && shouldStageFile {
                        fileURL = try await ClipboardDragProviderFactory.stageManagedFile(
                            data, id: id, fileExtension: ext, directory: directory, generation: generation
                        )
                        stagedIDs.insert(id)
                    }
                }
                let parts = try await broker.prepareTransferItems(for: current, blobData: bytes, managedFileURL: fileURL)
                if current.isMultiFileBundle && parts.count != current.allExternalFilePaths.count {
                    throw PasteboardBroker.WriteFailure.unavailableFile
                }
                if let fileURL, forDrag, current.kind == .image || current.kind == .file {
                    guard parts.first?.setString(fileURL.absoluteString, forType: .fileURL) == true else {
                        throw PasteboardBroker.WriteFailure.unusablePayload
                    }
                }
                items.append(contentsOf: parts)
            }
            // Recheck after all asynchronous work. Clearing the Desk or replacing a reference
            // while an image is preparing must not publish an earlier card in the same batch.
            for asset in assets {
                guard let latest = try await source.asset(id: asset.id, in: .deskResident),
                      latest.payloadLocation == asset.payloadLocation, latest.bundledFilePaths == asset.bundledFilePaths,
                      canTransfer() else { throw CancellationError() }
            }
            if forDrag {
                for item in items { item.setString("", forType: .init(DeskTransferInput.deskDragMarker)) }
            }
            return items
        } catch {
            if !stagedIDs.isEmpty {
                try? await DeskDragProviderFactory.clearStagedFiles(removingBlobIDs: stagedIDs, stagingDirectory: directory)
            }
            return []
        }
    }
}
