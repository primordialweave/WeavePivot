import CoreGraphics
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - Toolbox Catalog & Workshop Taxonomy (`TBX-P1-00`)

public enum ToolboxWorkshopCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case documents
    case media
    case developer
    case visual

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .documents: "toolbox.category.documents"
        case .media: "toolbox.category.media"
        case .developer: "toolbox.category.developer"
        case .visual: "toolbox.category.visual"
        }
    }
}

public enum ToolboxToolID: String, CaseIterable, Codable, Sendable, Identifiable, Hashable {
    // Workshop 1: Documents & Archives (4)
    case pdfToolbox
    case zipTool
    case batchOCR
    case batchRename

    // Workshop 2: Image & Media (5)
    case imageConvert
    case aiCutout
    case imageStitch
    case exifScrubber
    case mediaTranscode

    // Workshop 3: Developer & Data (8)
    case structuredData
    case universalCodec
    case jwtInspector
    case textRedactor
    case textDiff
    case timestampCron
    case hashRandom
    case regexLab

    // Workshop 4: Visual, Color & QR (3)
    case qrBarcode
    case colorWorkbench
    case iconSlicer

    public var id: String { rawValue }

    public var category: ToolboxWorkshopCategory {
        switch self {
        case .pdfToolbox, .zipTool, .batchOCR, .batchRename:
            return .documents
        case .imageConvert, .aiCutout, .imageStitch, .exifScrubber, .mediaTranscode:
            return .media
        case .structuredData, .universalCodec, .jwtInspector, .textRedactor,
             .textDiff, .timestampCron, .hashRandom, .regexLab:
            return .developer
        case .qrBarcode, .colorWorkbench, .iconSlicer:
            return .visual
        }
    }

    public var titleKey: String {
        switch self {
        case .pdfToolbox: "toolbox.tool.pdf.title"
        case .zipTool: "toolbox.tool.zip.title"
        case .batchOCR: "toolbox.tool.ocr.title"
        case .batchRename: "toolbox.tool.rename.title"
        case .imageConvert: "toolbox.tool.imageConvert.title"
        case .aiCutout: "toolbox.tool.cutout.title"
        case .imageStitch: "toolbox.tool.stitch.title"
        case .exifScrubber: "toolbox.tool.exif.title"
        case .mediaTranscode: "toolbox.tool.media.title"
        case .structuredData: "toolbox.tool.structuredData.title"
        case .universalCodec: "toolbox.tool.codec.title"
        case .jwtInspector: "toolbox.tool.jwt.title"
        case .textRedactor: "toolbox.tool.redact.title"
        case .textDiff: "toolbox.tool.diff.title"
        case .timestampCron: "toolbox.tool.timeCron.title"
        case .hashRandom: "toolbox.tool.hashRandom.title"
        case .regexLab: "toolbox.tool.regex.title"
        case .qrBarcode: "toolbox.tool.qr.title"
        case .colorWorkbench: "toolbox.tool.color.title"
        case .iconSlicer: "toolbox.tool.iconSlicer.title"
        }
    }

    /// Ultra-compact capability chip (2–3 keywords, zero marketing prose).
    public var badgeKey: String {
        switch self {
        case .pdfToolbox: "toolbox.tool.pdf.badge"
        case .zipTool: "toolbox.tool.zip.badge"
        case .batchOCR: "toolbox.tool.ocr.badge"
        case .batchRename: "toolbox.tool.rename.badge"
        case .imageConvert: "toolbox.tool.imageConvert.badge"
        case .aiCutout: "toolbox.tool.cutout.badge"
        case .imageStitch: "toolbox.tool.stitch.badge"
        case .exifScrubber: "toolbox.tool.exif.badge"
        case .mediaTranscode: "toolbox.tool.media.badge"
        case .structuredData: "toolbox.tool.structuredData.badge"
        case .universalCodec: "toolbox.tool.codec.badge"
        case .jwtInspector: "toolbox.tool.jwt.badge"
        case .textRedactor: "toolbox.tool.redact.badge"
        case .textDiff: "toolbox.tool.diff.badge"
        case .timestampCron: "toolbox.tool.timeCron.badge"
        case .hashRandom: "toolbox.tool.hashRandom.badge"
        case .regexLab: "toolbox.tool.regex.badge"
        case .qrBarcode: "toolbox.tool.qr.badge"
        case .colorWorkbench: "toolbox.tool.color.badge"
        case .iconSlicer: "toolbox.tool.iconSlicer.badge"
        }
    }

    public var searchKeywords: String {
        switch self {
        case .pdfToolbox: "pdf merge split rotate compress 合并 拆分 压缩 文档"
        case .zipTool: "zip archive unzip compress pack 压缩 解压 归档 打包"
        case .batchOCR: "ocr text vision table tsv markdown 识字 文字识别 表格 扫描"
        case .batchRename: "rename batch file prefix suffix regex sequence 重命名 批量 改名 编号"
        case .imageConvert: "image convert compress png jpeg jpg heic tiff 图片 转换 压缩 格式"
        case .aiCutout: "cutout background remove transparent png 抠图 去背景 主体 提取"
        case .imageStitch: "stitch collage grid long image 拼图 拼接 长图 宫格"
        case .exifScrubber: "exif gps metadata scrub privacy strip camera photo 元数据 定位 隐私 洗白 清除"
        case .mediaTranscode: "video audio mov mp4 hevc gif m4a trim transcode 视频 音频 转码 动图 裁剪"
        case .structuredData: "json plist yaml csv format minify prettify 格式化 互转 配置"
        case .universalCodec: "base64 url unicode html datauri encode decode 编解码 转码 图片"
        case .jwtInspector: "jwt token bearer hs256 payload header exp 令牌 解析 验签"
        case .textRedactor: "redact sanitize mask log privacy secret pii 脱敏 洗稿 隐私 日志 打码"
        case .textDiff: "diff compare patch json text merge 差异 对比 比较 文本"
        case .timestampCron: "timestamp unix epoch iso timezone cron schedule 时间戳 时区 定时 表达式"
        case .hashRandom: "hash checksum sha256 sha512 md5 uuid v7 password token 校验 哈希 随机 密码 密钥"
        case .regexLab: "regex regexp pattern match capture replace 正则 表达式 匹配 替换 敏感规则"
        case .qrBarcode: "qr qrcode barcode code128 wifi scan 二维码 条形码 生成 解码 扫码"
        case .colorWorkbench: "color hex rgb hsl oklch swiftui css wcag apca contrast 色彩 取色 对比度 色阶"
        case .iconSlicer: "icon icns ico favicon appiconset 1x 2x 3x slice 图标 切片 资产"
        }
    }

    public static func tools(in category: ToolboxWorkshopCategory) -> [ToolboxToolID] {
        allCases.filter { $0.category == category }
    }
}

// MARK: - Smart Clipboard Context Recommender (`TBX-P1-00`)

public struct ToolboxClipboardSuggestion: Equatable, Sendable {
    public let toolID: ToolboxToolID
    public let reasonKey: String
    public let textPayload: String?
    public let fileURL: URL?

    public init(toolID: ToolboxToolID, reasonKey: String, textPayload: String? = nil, fileURL: URL? = nil) {
        self.toolID = toolID
        self.reasonKey = reasonKey
        self.textPayload = textPayload
        self.fileURL = fileURL
    }
}

public enum ToolboxContextRecommender {
    /// Recommends the single highest-signal Phase 1 tool for the current clipboard item.
    /// Strictly returns `nil` when Mist Shield (`mistEnabled`) is active so zero private metadata leaks.
    public static func recommend(
        clipboardText: String?,
        fileURL: URL? = nil,
        isImage: Bool = false,
        mistEnabled: Bool
    ) -> ToolboxClipboardSuggestion? {
        guard !mistEnabled else { return nil }

        if let fileURL {
            let ext = fileURL.pathExtension.lowercased()
            if ext == "zip" {
                return ToolboxClipboardSuggestion(toolID: .zipTool, reasonKey: "toolbox.suggest.zip", fileURL: fileURL)
            }
            if ext == "pdf" {
                return ToolboxClipboardSuggestion(toolID: .pdfToolbox, reasonKey: "toolbox.suggest.pdf", fileURL: fileURL)
            }
            if ["png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "bmp"].contains(ext) {
                return ToolboxClipboardSuggestion(toolID: .imageConvert, reasonKey: "toolbox.suggest.image", fileURL: fileURL)
            }
            if ToolboxMediaTranscodeService.supportedFileExtensions.contains(ext) {
                return ToolboxClipboardSuggestion(toolID: .mediaTranscode, reasonKey: "toolbox.suggest.media", fileURL: fileURL)
            }
        }

        if isImage {
            return ToolboxClipboardSuggestion(toolID: .batchOCR, reasonKey: "toolbox.suggest.imageOCR")
        }

        guard let raw = clipboardText?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }

        if ToolboxJWTService.looksLikeJWT(raw) {
            return ToolboxClipboardSuggestion(toolID: .jwtInspector, reasonKey: "toolbox.suggest.jwt", textPayload: raw)
        }

        if ToolboxTimestampCronService.looksLikeUnixTimestamp(raw) {
            return ToolboxClipboardSuggestion(toolID: .timestampCron, reasonKey: "toolbox.suggest.timestamp", textPayload: raw)
        }

        if ToolboxTimestampCronService.looksLikeCronExpression(raw) {
            return ToolboxClipboardSuggestion(toolID: .timestampCron, reasonKey: "toolbox.suggest.cron", textPayload: raw)
        }

        if ToolboxHashAndRandomService.looksLikeHexChecksum(raw) {
            return ToolboxClipboardSuggestion(toolID: .hashRandom, reasonKey: "toolbox.suggest.checksum", textPayload: raw)
        }

        if raw.count <= 64, ToolboxColorWorkbenchService.parseColor(raw) != nil {
            return ToolboxClipboardSuggestion(toolID: .colorWorkbench, reasonKey: "toolbox.suggest.color", textPayload: raw)
        }

        if raw.hasPrefix("data:image/"), raw.contains(";base64,") {
            return ToolboxClipboardSuggestion(toolID: .universalCodec, reasonKey: "toolbox.suggest.dataURI", textPayload: raw)
        }

        if (raw.hasPrefix("{") && raw.hasSuffix("}")) || (raw.hasPrefix("[") && raw.hasSuffix("]")),
           raw.utf8.count <= 256_000,
           (try? ToolboxStructuredDataService.parse(raw, as: .json)) != nil {
            return ToolboxClipboardSuggestion(toolID: .structuredData, reasonKey: "toolbox.suggest.json", textPayload: raw)
        }

        if raw.count >= 24,
           ToolboxTextRedactorService.redact(raw, categories: [.secrets, .bankCard, .email]).totalRedacted > 0 {
            return ToolboxClipboardSuggestion(toolID: .textRedactor, reasonKey: "toolbox.suggest.redact", textPayload: raw)
        }

        if raw.count <= 2048,
           AssetContextDetector.allowedExternalWebURL(from: raw) != nil {
            return ToolboxClipboardSuggestion(toolID: .qrBarcode, reasonKey: "toolbox.suggest.urlQR", textPayload: raw)
        }

        return nil
    }
}

// MARK: - Structured Data Formatter & Converter: JSON / Plist / YAML / CSV (`TBX-P1-07`)

public enum ToolboxStructuredFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case json
    case plistXML
    case yaml
    case csv

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .json: "JSON"
        case .plistXML: "Plist"
        case .yaml: "YAML"
        case .csv: "CSV"
        }
    }
}

public enum ToolboxStructuredDataError: Error, Equatable, LocalizedError, Sendable {
    case emptyInput
    case payloadTooLarge
    case parseFailed(String)
    case unsupportedCSVStructure
    case encodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput: "Input is empty."
        case .payloadTooLarge: "Input exceeds the 4 MB offline workbench limit."
        case .parseFailed(let detail): detail
        case .unsupportedCSVStructure: "CSV export requires an object or an array of objects."
        case .encodingFailed(let detail): detail
        }
    }
}

public enum ToolboxStructuredDataService {
    public static let maxBytes = 4 * 1024 * 1024

    public static func formatJSON(_ raw: String, sortedKeys: Bool = true, unescapeSlashes: Bool = true) throws -> String {
        let obj = try parse(raw, as: .json)
        return try serializeJSON(obj, pretty: true, sortedKeys: sortedKeys, unescapeSlashes: unescapeSlashes)
    }

    public static func minifyJSON(_ raw: String, sortedKeys: Bool = false) throws -> String {
        let obj = try parse(raw, as: .json)
        return try serializeJSON(obj, pretty: false, sortedKeys: sortedKeys, unescapeSlashes: true)
    }

    public static func escapeStringLiteral(_ raw: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [raw], options: [.withoutEscapingSlashes]),
           let arr = String(data: data, encoding: .utf8),
           arr.count >= 4 {
            return String(arr.dropFirst(2).dropLast(2))
        }
        return raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
    }

    public static func unescapeStringLiteral(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let wrapped = (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"")) ? trimmed : "\"\(trimmed)\""
        guard let data = "[\(wrapped)]".data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [String],
              let first = arr.first else {
            throw ToolboxStructuredDataError.parseFailed("Invalid escaped string literal.")
        }
        return first
    }

    public static func convert(
        _ raw: String,
        from source: ToolboxStructuredFormat,
        to target: ToolboxStructuredFormat,
        sortedKeys: Bool = true
    ) throws -> String {
        let obj = try parse(raw, as: source)
        return try emit(obj, as: target, sortedKeys: sortedKeys)
    }

    /// Reads either XML or binary `.plist` file data directly into formatted JSON/Plist/YAML/CSV.
    public static func convertPlistFileData(
        _ data: Data,
        to target: ToolboxStructuredFormat,
        sortedKeys: Bool = true
    ) throws -> String {
        guard data.count <= maxBytes else { throw ToolboxStructuredDataError.payloadTooLarge }
        let obj = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let sanitized = sanitizeForJSON(obj)
        return try emit(sanitized, as: target, sortedKeys: sortedKeys)
    }

    public static func parse(_ raw: String, as format: ToolboxStructuredFormat) throws -> Any {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolboxStructuredDataError.emptyInput }
        guard trimmed.utf8.count <= maxBytes else { throw ToolboxStructuredDataError.payloadTooLarge }

        switch format {
        case .json:
            guard let data = trimmed.data(using: .utf8) else {
                throw ToolboxStructuredDataError.parseFailed("Invalid UTF-8 text.")
            }
            do {
                return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            } catch let nsError as NSError {
                let debug = (nsError.userInfo["NSDebugDescription"] as? String) ?? nsError.localizedDescription
                throw ToolboxStructuredDataError.parseFailed(debug)
            }

        case .plistXML:
            guard let data = trimmed.data(using: .utf8) else {
                throw ToolboxStructuredDataError.parseFailed("Invalid UTF-8 Plist.")
            }
            do {
                let rawObj = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                return sanitizeForJSON(rawObj)
            } catch {
                throw ToolboxStructuredDataError.parseFailed(error.localizedDescription)
            }

        case .yaml:
            return try parseSimpleYAML(trimmed)

        case .csv:
            return try parseCSV(trimmed)
        }
    }

    public static func emit(_ object: Any, as format: ToolboxStructuredFormat, sortedKeys: Bool = true) throws -> String {
        switch format {
        case .json:
            return try serializeJSON(object, pretty: true, sortedKeys: sortedKeys, unescapeSlashes: true)

        case .plistXML:
            let plistReady = sanitizeForPlist(object)
            do {
                let data = try PropertyListSerialization.data(fromPropertyList: plistReady, format: .xml, options: 0)
                guard let text = String(data: data, encoding: .utf8) else {
                    throw ToolboxStructuredDataError.encodingFailed("Failed to decode XML Plist UTF-8.")
                }
                return text
            } catch {
                throw ToolboxStructuredDataError.encodingFailed(error.localizedDescription)
            }

        case .yaml:
            return emitYAML(object, indent: 0, sortedKeys: sortedKeys) + "\n"

        case .csv:
            return try emitCSV(object, sortedKeys: sortedKeys)
        }
    }

    private static func serializeJSON(
        _ object: Any,
        pretty: Bool,
        sortedKeys: Bool,
        unescapeSlashes: Bool
    ) throws -> String {
        var opts: JSONSerialization.WritingOptions = [.fragmentsAllowed]
        if pretty { opts.insert(.prettyPrinted) }
        if sortedKeys { opts.insert(.sortedKeys) }
        if unescapeSlashes { opts.insert(.withoutEscapingSlashes) }
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: opts),
              let result = String(data: data, encoding: .utf8) else {
            throw ToolboxStructuredDataError.encodingFailed("Unable to serialize JSON output.")
        }
        return result
    }

    private static func sanitizeForJSON(_ value: Any) -> Any {
        if let dict = value as? [String: Any] {
            return dict.mapValues { sanitizeForJSON($0) }
        }
        if let arr = value as? [Any] {
            return arr.map { sanitizeForJSON($0) }
        }
        if let date = value as? Date {
            return ISO8601DateFormatter().string(from: date)
        }
        if let data = value as? Data {
            return data.base64EncodedString()
        }
        return value
    }

    private static func sanitizeForPlist(_ value: Any) -> Any {
        if value is NSNull {
            return ""
        }
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict where !(v is NSNull) {
                out[k] = sanitizeForPlist(v)
            }
            return out
        }
        if let arr = value as? [Any] {
            return arr.map { sanitizeForPlist($0) }
        }
        return value
    }

    // MARK: Lightweight Offline YAML Emitter & Parser

    private static func emitYAML(_ value: Any, indent: Int, sortedKeys: Bool) -> String {
        let pad = String(repeating: "  ", count: indent)
        if value is NSNull { return "null" }
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return num.boolValue ? "true" : "false"
            }
            return "\(num)"
        }
        if let str = value as? String {
            return yamlQuoteIfNeeded(str)
        }
        if let arr = value as? [Any] {
            if arr.isEmpty { return "[]" }
            return arr.map { element -> String in
                if let childDict = element as? [String: Any], !childDict.isEmpty {
                    let body = emitYAML(childDict, indent: indent + 1, sortedKeys: sortedKeys)
                    let lines = body.components(separatedBy: "\n")
                    guard let first = lines.first else { return "\(pad)- {}" }
                    let firstTrimmed = first.dropFirst((indent + 1) * 2)
                    let rest = lines.dropFirst().joined(separator: "\n")
                    return rest.isEmpty ? "\(pad)- \(firstTrimmed)" : "\(pad)- \(firstTrimmed)\n\(rest)"
                } else if let childArr = element as? [Any], !childArr.isEmpty {
                    let body = emitYAML(childArr, indent: indent + 1, sortedKeys: sortedKeys)
                    return "\(pad)-\n\(body)"
                } else {
                    return "\(pad)- \(emitYAML(element, indent: 0, sortedKeys: sortedKeys))"
                }
            }.joined(separator: "\n")
        }
        if let dict = value as? [String: Any] {
            if dict.isEmpty { return "{}" }
            let keys = sortedKeys ? dict.keys.sorted() : Array(dict.keys)
            return keys.map { key -> String in
                let val = dict[key] ?? NSNull()
                let safeKey = yamlQuoteIfNeeded(key)
                if let subDict = val as? [String: Any], !subDict.isEmpty {
                    return "\(pad)\(safeKey):\n\(emitYAML(subDict, indent: indent + 1, sortedKeys: sortedKeys))"
                }
                if let subArr = val as? [Any], !subArr.isEmpty {
                    return "\(pad)\(safeKey):\n\(emitYAML(subArr, indent: indent + 1, sortedKeys: sortedKeys))"
                }
                return "\(pad)\(safeKey): \(emitYAML(val, indent: 0, sortedKeys: sortedKeys))"
            }.joined(separator: "\n")
        }
        return yamlQuoteIfNeeded(String(describing: value))
    }

    private static func yamlQuoteIfNeeded(_ text: String) -> String {
        if text.isEmpty { return "\"\"" }
        let lower = text.lowercased()
        let reserved: Set<String> = ["true", "false", "null", "yes", "no", "on", "off", "~"]
        let needsQuote = reserved.contains(lower)
            || Double(text) != nil
            || text.hasPrefix(" ") || text.hasSuffix(" ")
            || text.utf8.contains(where: { $0 == 0x0A || $0 == 0x0D })
            || text.contains(":") || text.contains("#")
            || text.contains("\"") || text.contains("'")
            || text.hasPrefix("-") || text.hasPrefix("[") || text.hasPrefix("{")
            || text.hasPrefix("*") || text.hasPrefix("&") || text.hasPrefix("!")
        if !needsQuote { return text }
        return "\"\(escapeStringLiteral(text))\""
    }

    private struct YAMLLine {
        let indent: Int
        let content: String
        let lineNumber: Int
    }

    private static func parseSimpleYAML(_ raw: String) throws -> Any {
        // If user pasted JSON into YAML mode, accept it cleanly (YAML 1.2 is a superset of JSON).
        if (raw.hasPrefix("{") && raw.hasSuffix("}")) || (raw.hasPrefix("[") && raw.hasSuffix("]")),
           let data = raw.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            return json
        }

        var lines: [YAMLLine] = []
        for (idx, original) in raw.components(separatedBy: .newlines).enumerated() {
            let cleaned = stripYAMLComment(original)
            let trimmed = cleaned.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed == "---" || trimmed == "..." { continue }
            let indent = cleaned.prefix(while: { $0 == " " }).count
            lines.append(YAMLLine(indent: indent, content: trimmed, lineNumber: idx + 1))
        }
        guard !lines.isEmpty else { throw ToolboxStructuredDataError.emptyInput }
        var index = 0
        return try parseYAMLBlock(lines: lines, index: &index, minIndent: lines[0].indent)
    }

    private static func stripYAMLComment(_ line: String) -> String {
        var inSingle = false
        var inDouble = false
        var escaped = false
        var result = ""
        for ch in line {
            if escaped {
                result.append(ch)
                escaped = false
                continue
            }
            if ch == "\\" && inDouble {
                result.append(ch)
                escaped = true
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
            } else if ch == "\"" && !inSingle {
                inDouble.toggle()
            } else if ch == "#" && !inSingle && !inDouble {
                if result.isEmpty || result.last == " " || result.last == "\t" {
                    break
                }
            }
            result.append(ch)
        }
        return result
    }

    private static func parseYAMLBlock(lines: [YAMLLine], index: inout Int, minIndent: Int) throws -> Any {
        guard index < lines.count else { return NSNull() }
        if lines[index].content.hasPrefix("- ") || lines[index].content == "-" {
            var arr: [Any] = []
            let listIndent = lines[index].indent
            while index < lines.count, lines[index].indent == listIndent,
                  (lines[index].content.hasPrefix("- ") || lines[index].content == "-") {
                let line = lines[index]
                let afterDash = line.content == "-" ? "" : String(line.content.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                index += 1
                if afterDash.isEmpty {
                    if index < lines.count && lines[index].indent > listIndent {
                        arr.append(try parseYAMLBlock(lines: lines, index: &index, minIndent: lines[index].indent))
                    } else {
                        arr.append(NSNull())
                    }
                } else if let (k, v) = splitYAMLKeyValue(afterDash) {
                    var itemDict: [String: Any] = [:]
                    if v.isEmpty {
                        if index < lines.count && lines[index].indent > listIndent {
                            itemDict[k] = try parseYAMLBlock(lines: lines, index: &index, minIndent: lines[index].indent)
                        } else {
                            itemDict[k] = NSNull()
                        }
                    } else {
                        itemDict[k] = parseYAMLScalar(v)
                    }
                    // Consume sibling keys indented under this sequence item
                    while index < lines.count && lines[index].indent > listIndent {
                        let subIndent = lines[index].indent
                        let subLine = lines[index]
                        guard let (sk, sv) = splitYAMLKeyValue(subLine.content) else { break }
                        index += 1
                        if sv.isEmpty {
                            if index < lines.count && lines[index].indent > subIndent {
                                itemDict[sk] = try parseYAMLBlock(lines: lines, index: &index, minIndent: lines[index].indent)
                            } else {
                                itemDict[sk] = NSNull()
                            }
                        } else {
                            itemDict[sk] = parseYAMLScalar(sv)
                        }
                    }
                    arr.append(itemDict)
                } else {
                    arr.append(parseYAMLScalar(afterDash))
                }
            }
            return arr
        }

        var dict: [String: Any] = [:]
        let mapIndent = lines[index].indent
        while index < lines.count, lines[index].indent == mapIndent {
            let line = lines[index]
            guard let (key, rawVal) = splitYAMLKeyValue(line.content) else {
                if dict.isEmpty {
                    index += 1
                    return parseYAMLScalar(line.content)
                }
                throw ToolboxStructuredDataError.parseFailed("YAML syntax error on line \(line.lineNumber): expected 'key: value'.")
            }
            index += 1
            if rawVal.isEmpty {
                if index < lines.count && lines[index].indent > mapIndent {
                    dict[key] = try parseYAMLBlock(lines: lines, index: &index, minIndent: lines[index].indent)
                } else {
                    dict[key] = NSNull()
                }
            } else {
                dict[key] = parseYAMLScalar(rawVal)
            }
        }
        return dict
    }

    private static func splitYAMLKeyValue(_ content: String) -> (String, String)? {
        var inSingle = false
        var inDouble = false
        for idx in content.indices {
            let ch = content[idx]
            if ch == "'" && !inDouble { inSingle.toggle(); continue }
            if ch == "\"" && !inSingle { inDouble.toggle(); continue }
            if ch == ":" && !inSingle && !inDouble {
                let next = content.index(after: idx)
                if next == content.endIndex || content[next] == " " || content[next] == "\t" {
                    let rawKey = String(content[..<idx]).trimmingCharacters(in: .whitespaces)
                    let key = unquoteYAMLScalar(rawKey)
                    let val = next == content.endIndex ? "" : String(content[next...]).trimmingCharacters(in: .whitespaces)
                    return (key, val)
                }
            }
        }
        return nil
    }

    private static func unquoteYAMLScalar(_ s: String) -> String {
        if s.count >= 2 && s.hasPrefix("\"") && s.hasSuffix("\"") {
            return (try? unescapeStringLiteral(s)) ?? String(s.dropFirst().dropLast())
        }
        if s.count >= 2 && s.hasPrefix("'") && s.hasSuffix("'") {
            return String(s.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        return s
    }

    private static func parseYAMLScalar(_ raw: String) -> Any {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s == "[]" { return [Any]() }
        if s == "{}" { return [String: Any]() }
        if (s.hasPrefix("[") && s.hasSuffix("]")) || (s.hasPrefix("{") && s.hasSuffix("}")),
           let data = s.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            return parsed
        }
        if (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
            return unquoteYAMLScalar(s)
        }
        switch s.lowercased() {
        case "null", "~": return NSNull()
        case "true": return true
        case "false": return false
        default: break
        }
        if let intVal = Int(s) { return intVal }
        if let dblVal = Double(s) { return dblVal }
        return s
    }

    // MARK: RFC 4180 CSV Parser & Emitter

    private static func parseCSV(_ raw: String) throws -> [[String: Any]] {
        let rows = parseCSVRows(raw)
        guard let headers = rows.first, !headers.isEmpty else {
            throw ToolboxStructuredDataError.parseFailed("CSV requires a header row.")
        }
        var result: [[String: Any]] = []
        for row in rows.dropFirst() {
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            var dict: [String: Any] = [:]
            for (idx, header) in headers.enumerated() {
                let key = header.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !key.isEmpty else { continue }
                let cell = idx < row.count ? row[idx] : ""
                dict[key] = cell
            }
            result.append(dict)
        }
        return result
    }

    private static func parseCSVRows(_ raw: String) -> [[String]] {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        let scalars = Array(raw.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let scalar = scalars[i]
            if inQuotes {
                if scalar == "\"" {
                    if i + 1 < scalars.count && scalars[i + 1] == "\"" {
                        field.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(scalar)
                }
            } else {
                if scalar == "\"" {
                    inQuotes = true
                } else if scalar == "," {
                    currentRow.append(String(field))
                    field.removeAll(keepingCapacity: true)
                } else if scalar == "\r" || scalar == "\n" {
                    if scalar == "\r" && i + 1 < scalars.count && scalars[i + 1] == "\n" { i += 1 }
                    currentRow.append(String(field))
                    rows.append(currentRow)
                    currentRow = []
                    field.removeAll(keepingCapacity: true)
                } else {
                    field.append(scalar)
                }
            }
            i += 1
        }
        if !field.isEmpty || !currentRow.isEmpty {
            currentRow.append(String(field))
            rows.append(currentRow)
        }
        return rows
    }

    private static func emitCSV(_ object: Any, sortedKeys: Bool) throws -> String {
        let dictRows: [[String: Any]]
        if let arr = object as? [[String: Any]] {
            dictRows = arr
        } else if let single = object as? [String: Any] {
            dictRows = [single]
        } else {
            throw ToolboxStructuredDataError.unsupportedCSVStructure
        }
        guard !dictRows.isEmpty else { return "" }

        var headerOrder: [String] = []
        var seen: Set<String> = []
        for row in dictRows {
            let keys = sortedKeys ? row.keys.sorted() : Array(row.keys)
            for k in keys where seen.insert(k).inserted {
                headerOrder.append(k)
            }
        }
        if sortedKeys { headerOrder.sort() }

        func escapeCell(_ value: Any?) -> String {
            let str: String
            if value == nil || value is NSNull {
                str = ""
            } else if let s = value as? String {
                str = s
            } else if let n = value as? NSNumber {
                str = CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? "true" : "false") : "\(n)"
            } else if let nested = value,
                      JSONSerialization.isValidJSONObject(nested),
                      let d = try? JSONSerialization.data(withJSONObject: nested, options: [.sortedKeys]),
                      let j = String(data: d, encoding: .utf8) {
                str = j
            } else {
                str = String(describing: value!)
            }
            if str.utf8.contains(where: { $0 == 0x2C || $0 == 0x22 || $0 == 0x0A || $0 == 0x0D }) {
                return "\"\(str.replacingOccurrences(of: "\"", with: "\"\""))\""
            }
            return str
        }

        var lines: [String] = [headerOrder.map { escapeCell($0) }.joined(separator: ",")]
        for row in dictRows {
            lines.append(headerOrder.map { escapeCell(row[$0]) }.joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }
}

