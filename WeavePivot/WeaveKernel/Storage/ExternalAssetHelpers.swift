import CryptoKit
import Foundation
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Pure-kernel helpers for non-destructive external user file references (`ADR-006`, `DESK-01`, `BKD-03`).
/// Shared downward by `WeaveServices` (`ThumbnailService`) and `Plugins` (`DeskPlugin`, `ClipboardPlugin`)
/// without creating any cross-plugin or upward layer dependencies.
public enum ExternalAssetHelpers {
    public static func inferKind(for url: URL) -> AssetKind {
        let ext = url.pathExtension
        if let utType = UTType(filenameExtension: ext), utType.conforms(to: .image) {
            return .image
        }
        return .file
    }

    public static func pathFingerprint(_ path: String) -> String {
        let digest = SHA256.hash(data: Data(path.utf8))
        return "desk-file:" + digest.map { String(format: "%02x", $0) }.joined()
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
