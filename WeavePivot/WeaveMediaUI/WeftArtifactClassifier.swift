import Foundation
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif

/// Ten sculpted traditional Eastern artifact categories suspended from the Golden Weft (`金纬器物分形`),
/// plus Mist Shield cloud-silk veil (`云纱素屏`) which preserves outer silhouette while concealing all content.
public enum WeftArtifactKind: String, CaseIterable, Sendable, Equatable {
    /// 宋画立轴 / 手卷（图片 / 截图）
    case scrollPainting
    /// 乌丝栏宣纸花笺 / 泥金笺（文本 / 富文本）
    case xuanPaperNote
    /// 青竹简牍 / 玄木金简（代码 / JSON / 技术片段）
    case bambooCodeSlip
    /// 葵口宋瓷丹青碟（色值 HEX / RGB / OKLCH）
    case pigmentColorDish
    /// 云首青玉牌 / 玄金牌（链接 / 网页）
    case jadeLinkPlaque
    /// 线装古籍 / 弧耳卷宗（单个本地文件 / 文件夹）
    case threadBoundFolio
    /// 玉别四合书函 · 一函多册（多文件原子文件组）
    case folioSlipcase
    /// 八棱封缄宝匣（压缩归档包）
    case sealedArchiveCasket
    /// 影戏胶片光匣（视频文件）
    case filmReelFrame
    /// 律吕黑胶玉盘（音频文件）
    case acousticJadeDisc
}

/// Resolved traditional artifact form & craft metadata for a single hanging Golden Weft asset.
public enum WeftArtifactForm: Equatable, Sendable {
    case scrollPainting(isScreenshot: Bool)
    case xuanPaperNote(isRichText: Bool)
    case bambooCodeSlip(languageTag: String)
    case pigmentColorDish(normalizedHex: String, rgba: WeaveRGBA)
    case jadeLinkPlaque
    case threadBoundFolio(isDirectory: Bool)
    case folioSlipcase(fileCount: Int)
    case sealedArchiveCasket(extensionLabel: String)
    case filmReelFrame(extensionLabel: String)
    case acousticJadeDisc(extensionLabel: String)

    public var kind: WeftArtifactKind {
        switch self {
        case .scrollPainting: .scrollPainting
        case .xuanPaperNote: .xuanPaperNote
        case .bambooCodeSlip: .bambooCodeSlip
        case .pigmentColorDish: .pigmentColorDish
        case .jadeLinkPlaque: .jadeLinkPlaque
        case .threadBoundFolio: .threadBoundFolio
        case .folioSlipcase: .folioSlipcase
        case .sealedArchiveCasket: .sealedArchiveCasket
        case .filmReelFrame: .filmReelFrame
        case .acousticJadeDisc: .acousticJadeDisc
        }
    }
}

/// Pure classifier mapping any `WeaveAsset` to its traditional Song-dynasty craft artifact form
/// without filesystem side effects when overrides are provided (100% unit-testable).
public enum WeftArtifactClassifier {
    public static let archiveExtensions: Set<String> = [
        "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "pkg", "jar", "cbz", "epub"
    ]

    /// Unambiguous video container extensions (`.ts` / `.mts` intentionally excluded so TypeScript
    /// source files classify as `.bambooCodeSlip`, only falling back to film frame on binary MPEG detection).
    public static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mkv", "avi", "webm", "m2ts", "flv", "wmv", "ogv", "3gp"
    ]

    /// Audio container extensions rendered as sculpted acoustic obsidian/jade discs.
    public static let audioExtensions: Set<String> = [
        "mp3", "wav", "m4a", "flac", "aac", "ogg", "aiff", "aif", "opus", "alac", "wma"
    ]

    public static func classify(
        _ asset: WeaveAsset,
        isDirectoryOverride: Bool? = nil
    ) -> WeftArtifactForm {
        switch asset.kind {
        case .image:
            let ext = resolvedFileExtension(for: asset)
            if !ext.isEmpty, isVideoExtension(ext) {
                return .filmReelFrame(extensionLabel: ext.uppercased())
            }
            return .scrollPainting(isScreenshot: isLikelyScreenshot(asset))

        case .link:
            return .jadeLinkPlaque

        case .file:
            if asset.isMultiFileBundle {
                return .folioSlipcase(fileCount: asset.bundledFilePaths.count)
            }
            let path = resolvedFilePath(for: asset)
            let ext = resolvedFileExtension(for: asset)
            if isDirectoryOverride != true, !ext.isEmpty, isVideoExtension(ext) {
                return .filmReelFrame(extensionLabel: ext.uppercased())
            }
            if isDirectoryOverride != true, !ext.isEmpty, isAudioExtension(ext) {
                return .acousticJadeDisc(extensionLabel: ext.uppercased())
            }
            if isDirectoryOverride != true, let language = SourceCodeLanguage.infer(for: asset) {
                return .bambooCodeSlip(languageTag: language.tag)
            }
            if !ext.isEmpty, archiveExtensions.contains(ext) {
                return .sealedArchiveCasket(extensionLabel: ext.uppercased())
            }
            let isDir: Bool = {
                if let override = isDirectoryOverride { return override }
                if path.hasSuffix("/") { return true }
                if !ext.isEmpty { return false }
                var dirFlag: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &dirFlag) {
                    return dirFlag.boolValue
                }
                return false
            }()
            return .threadBoundFolio(isDirectory: isDir)

        case .text:
            let raw = asset.readableText ?? asset.defaultDisplayTitle
            if let hint = AssetContextDetector.detect(in: raw) {
                switch hint {
                case let .hexColor(normalized, rgba):
                    return .pigmentColorDish(normalizedHex: normalized, rgba: rgba)
                case .webURL:
                    return .jadeLinkPlaque
                case .prettyJSON:
                    return .bambooCodeSlip(languageTag: "JSON")
                }
            }
            if ClipboardSmartGroupClassifier.looksLikeCode(raw) {
                return .bambooCodeSlip(languageTag: inferCodeTag(from: raw))
            }
            return .xuanPaperNote(isRichText: asset.isRichText)
        }
    }

    public static func isLikelyScreenshot(_ asset: WeaveAsset) -> Bool {
        if asset.contentFingerprint.lowercased().hasPrefix("capture-") {
            return true
        }
        if let bundleID = asset.sourceBundleID?.lowercased(),
           WeaveRuntimeEnvironment.isWeavePivotBundleIdentifier(bundleID) || bundleID.contains("screencapture") {
            return true
        }
        if asset.tags.contains(where: { tag in
            let lower = tag.lowercased()
            return lower.contains("screenshot") || lower.contains("capture") || lower.contains("截图") || lower.contains("截屏")
        }) {
            return true
        }
        let title = (asset.customAlias ?? asset.defaultDisplayTitle).lowercased()
        return title.contains("screenshot") || title.contains("截屏") || title.contains("截图")
    }

    public static func resolvedFilePath(for asset: WeaveAsset) -> String {
        if case .externalReference(_, let lastKnownPath) = asset.payloadLocation {
            return lastKnownPath
        }
        return asset.defaultDisplayTitle
    }

    /// Resolves the lowercase file extension from external paths, managed blobs (`.managedBlob(_, ext)`),
    /// custom aliases, or display titles so recordings and managed media classify identically to Finder files.
    public static func resolvedFileExtension(for asset: WeaveAsset) -> String {
        let trimSet = CharacterSet(charactersIn: ". \t\r\n")
        switch asset.payloadLocation {
        case .externalReference(_, let lastKnownPath):
            let ext = URL(fileURLWithPath: lastKnownPath).pathExtension
                .trimmingCharacters(in: trimSet)
                .lowercased()
            if !ext.isEmpty { return ext }
        case .managedBlob(_, let fileExtension):
            let cleaned = fileExtension
                .trimmingCharacters(in: trimSet)
                .lowercased()
            if !cleaned.isEmpty { return cleaned }
        case .inlineText:
            break
        }
        if let alias = asset.customAlias {
            let aliasExt = URL(fileURLWithPath: alias).pathExtension
                .trimmingCharacters(in: trimSet)
                .lowercased()
            if !aliasExt.isEmpty { return aliasExt }
        }
        return URL(fileURLWithPath: asset.defaultDisplayTitle).pathExtension
            .trimmingCharacters(in: trimSet)
            .lowercased()
    }

    private static func isVideoExtension(_ ext: String) -> Bool {
        if videoExtensions.contains(ext) { return true }
        // Keep `.ts` / `.mts` reserved for TypeScript detection unless binary media fallback triggers.
        guard ext != "ts", ext != "mts", let utType = UTType(filenameExtension: ext) else { return false }
        return utType.conforms(to: .movie) || utType.conforms(to: .video)
    }

    private static func isAudioExtension(_ ext: String) -> Bool {
        if audioExtensions.contains(ext) { return true }
        guard let utType = UTType(filenameExtension: ext) else { return false }
        return utType.conforms(to: .audio)
    }

    public static func inferCodeTag(from raw: String) -> String {
        let sample = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if sample.hasPrefix("{") || sample.hasPrefix("[") { return "JSON" }
        if sample.hasPrefix("#!/") || sample.contains("sudo ") || sample.contains("xcodebuild") { return "SH" }
        if sample.contains("SELECT ") || sample.contains("INSERT ") || sample.contains("CREATE TABLE") { return "SQL" }
        if sample.contains("import SwiftUI") || sample.contains("func ") || sample.contains("struct ") || sample.contains("@MainActor") { return "SWIFT" }
        if sample.contains("def ") || sample.contains("import ") && sample.contains(":") { return "PY" }
        if sample.contains("const ") || sample.contains("=>") || sample.contains("interface ") { return "TS" }
        return "{}"
    }
}
