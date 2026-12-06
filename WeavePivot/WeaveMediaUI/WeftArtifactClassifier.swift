import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif

/// Eight sculpted traditional Eastern artifact categories suspended from the Golden Weft (`金纬器物分形`),
/// plus Mist Shield cloud-silk veil (`云纱素屏`) which preserves outer silhouette while concealing all content.
public enum WeftArtifactKind: String, CaseIterable, Sendable, Equatable {
    /// 宋画立轴（图片 / 截图）
    case scrollPainting
    /// 乌丝栏宣纸花笺（文本 / 富文本）
    case xuanPaperNote
    /// 墨竹简牍（代码 / JSON / 技术片段）
    case bambooCodeSlip
    /// 丹青颜料碟（色值 HEX / RGB / OKLCH）
    case pigmentColorDish
    /// 削肩青玉牌（链接 / 网页）
    case jadeLinkPlaque
    /// 线装书匣（单个本地文件 / 文件夹）
    case threadBoundFolio
    /// 玉别书函 · 一函多册（多文件原子文件组）
    case folioSlipcase
    /// 封缄锦匣（压缩归档包）
    case sealedArchiveCasket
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
        }
    }
}

/// Pure classifier mapping any `WeaveAsset` to its traditional Song-dynasty craft artifact form
/// without filesystem side effects when overrides are provided (100% unit-testable).
public enum WeftArtifactClassifier {
    public static let archiveExtensions: Set<String> = [
        "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "pkg", "jar", "cbz", "epub"
    ]

    public static func classify(
        _ asset: WeaveAsset,
        isDirectoryOverride: Bool? = nil
    ) -> WeftArtifactForm {
        switch asset.kind {
        case .image:
            return .scrollPainting(isScreenshot: isLikelyScreenshot(asset))

        case .link:
            return .jadeLinkPlaque

        case .file:
            if asset.isMultiFileBundle {
                return .folioSlipcase(fileCount: asset.bundledFilePaths.count)
            }
            let path = resolvedFilePath(for: asset)
            let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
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
           bundleID == "com.willxue.pw.weavepivot" || bundleID.contains("screencapture") {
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
