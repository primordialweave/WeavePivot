import AppKit
import ClipboardDomain
import ImageIO

public enum ClipReadIssue: String, Sendable {
    case emptyOrUnavailable, accessDenied, unsupportedType, unreadableData
    case tooLarge, invalidImage, invalidURL, sensitiveMarker, batchLimit
}

public enum ClipReadOutcome: Sendable {
    case payload(ClipPayload)
    case skipped(ClipReadIssue)
}

@MainActor
public protocol ClipReading: AnyObject {
    var changeCount: Int { get }
    var provenance: ClipProvenance { get }
    func readPayloads() -> [ClipReadOutcome]
}

/// AppKit exposes no reliable source-application attribution for this adapter.
/// No frontmost snapshot is substituted for a verified copy source.
@MainActor
public final class PasteboardReader: ClipReading {
    public let board: NSPasteboard
    public let maxPayloadBytes: Int
    public let maxReadItems: Int
    public let maxReadBytes: Int
    public private(set) var dataReads = 0
    public var provenance: ClipProvenance { .unknown }
    public var changeCount: Int { board.changeCount }

    public init(board: NSPasteboard, maxPayloadBytes: Int,
                maxReadItems: Int = 16, maxReadBytes: Int = 16 * 1024 * 1024) {
        precondition(maxPayloadBytes > 0 && maxReadItems > 0 && maxReadBytes > 0)
        self.board = board
        self.maxPayloadBytes = maxPayloadBytes
        self.maxReadItems = maxReadItems
        self.maxReadBytes = maxReadBytes
    }

    public var accessDescription: String {
        if #available(macOS 15.4, *) {
            switch board.accessBehavior {
            case .default: return "default"
            case .ask: return "ask"
            case .alwaysAllow: return "alwaysAllow"
            case .alwaysDeny: return "alwaysDeny"
            @unknown default: return "unknown"
            }
        }
        return "API-unavailable-before-15.4"
    }

    public func readPayloads() -> [ClipReadOutcome] {
        if #available(macOS 15.4, *), board.accessBehavior == .alwaysDeny {
            return [.skipped(.accessDenied)]
        }
        guard let items = board.pasteboardItems, !items.isEmpty else {
            // nil can be denied/unavailable as well as empty. Do not invent a success.
            return [.skipped(.emptyOrUnavailable)]
        }
        var acceptedBytes = 0
        var results: [ClipReadOutcome] = []
        for item in items.prefix(maxReadItems) {
            let outcome = parse(item)
            if case .payload(let payload) = outcome {
                guard payload.data.count <= maxReadBytes - acceptedBytes else {
                    results.append(.skipped(.batchLimit))
                    return results
                }
                acceptedBytes += payload.data.count
            }
            results.append(outcome)
        }
        if items.count > maxReadItems { results.append(.skipped(.batchLimit)) }
        return results
    }

    private func parse(_ item: NSPasteboardItem) -> ClipReadOutcome {
        // These are cross-app conventions, not an Apple password-detection guarantee.
        let sensitiveTypes = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
        if item.types.contains(where: { sensitiveTypes.contains($0.rawValue) }) {
            return .skipped(.sensitiveMarker)
        }
        let candidates: [(NSPasteboard.PasteboardType, ClipKind)] = [
            (.fileURL, .fileReference), (.png, .image), (.tiff, .image),
            // RTF may advertise a synthesized plain-text type with no readable
            // conversion. Keep the original rich bytes before those fallbacks.
            (.URL, .url), (.rtf, .richText), (.html, .html), (.string, .text)
        ]
        guard let (type, kind) = candidates.first(where: { item.types.contains($0.0) }) else {
            return .skipped(.unsupportedType)
        }
        dataReads += 1
        guard let data = item.data(forType: type), !data.isEmpty else {
            return .skipped(.unreadableData)
        }
        // NSPasteboard allocates data before its byte count is known. This bound is
        // an admission limit, not a promise to prevent the initial read allocation.
        guard data.count <= maxPayloadBytes else { return .skipped(.tooLarge) }
        if kind == .image {
            guard let image = CGImageSourceCreateWithData(data as CFData, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
                  let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
                  width.intValue > 0, height.intValue > 0,
                  width.intValue <= 16_384, height.intValue <= 16_384 else {
                return .skipped(.invalidImage)
            }
        }
        if kind == .url || kind == .fileReference {
            guard let value = String(data: data, encoding: .utf8),
                  let url = URL(string: value), url.scheme != nil,
                  (kind != .fileReference || (url.isFileURL && url.path.hasPrefix("/"))) else {
                return .skipped(.invalidURL)
            }
            // Never open a file reference or follow a URL.
        }
        if kind == .text && String(data: data, encoding: .utf8) == nil {
            return .skipped(.unreadableData)
        }
        // RTF/HTML are opaque bytes. No HTML importer, remote resource or script runs.
        return .payload(ClipPayload(kind: kind, data: data, contentType: type.rawValue))
    }
}
