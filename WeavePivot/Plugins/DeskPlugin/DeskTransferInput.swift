import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveServices

/// Reads one representation per dragged item, in the source app's order. An external file
/// URL always wins over its thumbnail, text, or link representation.
enum DeskTransferInput {
    static let acceptedTypes: [UTType] = [.fileURL, .image, .url, .plainText, .rtf, .html]
    static let maximumBatchBytes = Int(UserSettings.defaultManagedBlobSoftLimitBytes)
    static let deskDragMarker = "com.primordialweave.weavepivot.desk-drag"

    @MainActor
    static func snapshot(_ board: NSPasteboard) -> [ParsedPasteboardPayload] {
        guard let pasteboardItems = board.pasteboardItems,
              !pasteboardItems.isEmpty,
              !(board.types ?? []).contains(where: { PasteboardMultiRepresentationParser.sensitiveTypeIdentifiers.contains($0.rawValue) }),
              !pasteboardItems.contains(where: { item in
                  item.types.contains { PasteboardMultiRepresentationParser.sensitiveTypeIdentifiers.contains($0.rawValue) }
              }) else {
            return []
        }
        var payloads: [ParsedPasteboardPayload] = []
        var remaining = maximumBatchBytes
        for item in pasteboardItems {
            guard case .payload(let payload) = PasteboardMultiRepresentationParser.parse(pasteboardItem: item) else { continue }
            guard payload.data.count <= remaining else { return [] }
            remaining -= payload.data.count
            payloads.append(payload)
        }
        return payloads
    }

    @MainActor
    static func accepts(_ providers: [NSItemProvider]) -> Bool {
        let hasPrivateMarker = providers.contains { provider in
            let types = provider.registeredTypeIdentifiers
            return types.contains(deskDragMarker)
                || !PasteboardMultiRepresentationParser.sensitiveTypeIdentifiers.isDisjoint(with: types)
        }
        return !hasPrivateMarker && providers.contains(where: supports)
    }

    private static func supports(_ provider: NSItemProvider) -> Bool {
        acceptedTypes.contains { provider.hasItemConformingToTypeIdentifier($0.identifier) }
    }

    @MainActor
    static func read(_ providers: [NSItemProvider], limit: Int, canRead: () -> Bool) async -> [ParsedPasteboardPayload] {
        guard accepts(providers), limit > 0 else { return [] }
        var remaining = maximumBatchBytes
        var payloads: [ParsedPasteboardPayload] = []
        for provider in providers where supports(provider) {
            guard canRead(), !Task.isCancelled else { return [] }
            guard let payload = await read(provider, limit: min(limit, remaining)) else { continue }
            guard canRead(), !Task.isCancelled else { return [] }
            remaining -= payload.data.count
            payloads.append(payload)
        }
        return payloads
    }

    @MainActor
    private static func read(_ provider: NSItemProvider, limit: Int) async -> ParsedPasteboardPayload? {
        guard limit > 0 else { return nil }
        let offered = provider.registeredTypeIdentifiers.compactMap(UTType.init)
        let images = offered.filter { $0.conforms(to: .image) }
        let orderedTypes: [UTType] = [.fileURL] + images + [.url, .rtf, .utf8PlainText, .utf16PlainText, .plainText, .html]
        for type in orderedTypes where provider.hasItemConformingToTypeIdentifier(type.identifier) {
            guard !Task.isCancelled else { return nil }
            let data: Data?
            if type == .fileURL || type == .url {
                data = await withCheckedContinuation { continuation in
                    provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { bytes, _ in
                        continuation.resume(returning: bytes.flatMap { $0.count <= limit ? $0 : nil })
                    }
                }
            } else {
                // File representations let the receiver inspect actual size before loading bytes.
                // The provider only guarantees this URL inside its completion handler.
                data = await withCheckedContinuation { continuation in
                    provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                        continuation.resume(returning: url.flatMap { readLimitedFile($0, limit: limit) })
                    }
                }
            }
            guard let data, !data.isEmpty else { continue }
            if type.conforms(to: .image) {
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      CGImageSourceGetCount(source) > 0, CGImageSourceGetStatus(source) == .statusComplete,
                      let sourceType = CGImageSourceGetType(source),
                      let imageType = UTType(sourceType as String), imageType.conforms(to: .image),
                      let ext = imageType.preferredFilenameExtension else { continue }
                return ParsedPasteboardPayload(kind: .image, contentType: imageType.identifier, data: data,
                                               searchableText: "image \(ext) \(data.count) bytes", fileExtension: ext)
            }
            let identifier = type == .plainText ? UTType.utf8PlainText.identifier : type.identifier
            let item = NSPasteboardItem()
            guard item.setData(data, forType: .init(identifier)) else { continue }
            if case .payload(let parsed) = PasteboardMultiRepresentationParser.parse(pasteboardItem: item, maxPayloadBytes: limit) {
                return parsed
            }
        }
        return nil
    }

    static func readLimitedFile(_ url: URL, limit: Int) -> Data? {
        guard let metadata = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              metadata.isRegularFile == true, let size = metadata.fileSize, size <= limit,
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        if size == 0 { return Data() }
        guard let data = try? handle.read(upToCount: size < Int.max ? size + 1 : size),
              data.count <= limit, data.count == size else { return nil }
        return data
    }
}
