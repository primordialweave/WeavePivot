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

    /// Resolves an available external URL on disk without prompting or mounting unmounted volumes.
    /// For multi-file bundles, returns the primary URL when present or the first surviving bundled file.
    public static func resolveAvailableExternalURL(for asset: WeaveAsset) -> URL? {
        guard case let .externalReference(bookmarkData, lastKnownPath) = asset.payloadLocation else {
            return nil
        }
        let fm = FileManager.default
        if let primary = resolveExternalURL(bookmarkData: bookmarkData, lastKnownPath: lastKnownPath),
           fm.fileExists(atPath: primary.path) {
            return primary
        }
        if asset.isMultiFileBundle {
            for path in asset.allExternalFilePaths where !path.isEmpty && fm.fileExists(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    /// Returns `true` for non-external assets and for external references that still have at least one
    /// backing file on disk (never mounts unmounted volumes).
    public static func isExternalSourceAvailable(for asset: WeaveAsset) -> Bool {
        guard asset.payloadLocation.isExternalUserFile else { return true }
        return resolveAvailableExternalURL(for: asset) != nil
    }
}
