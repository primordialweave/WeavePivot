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
           let url = URL(string: raw),
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           url.host != nil {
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

// MARK: - Universal Codec & Image <-> Data URI (`TBX-P1-08`)

public enum ToolboxCodecKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case base64
    case base64URL
    case urlPercent
    case unicodeEscape
    case htmlEntities

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .base64: "Base64"
        case .base64URL: "Base64URL"
        case .urlPercent: "URL"
        case .unicodeEscape: "Unicode"
        case .htmlEntities: "HTML"
        }
    }
}

public enum ToolboxCodecError: Error, Equatable, LocalizedError, Sendable {
    case invalidBase64
    case invalidUTF8
    case invalidPercentEncoding
    case invalidImagePayload

    public var errorDescription: String? {
        switch self {
        case .invalidBase64: "Invalid Base64 input."
        case .invalidUTF8: "Decoded bytes are not valid UTF-8 text."
        case .invalidPercentEncoding: "Invalid URL percent-encoding."
        case .invalidImagePayload: "Input does not decode to a supported image."
        }
    }
}

public struct ToolboxDecodedImagePayload: Sendable, Equatable {
    public let data: Data
    public let mimeType: String
    public let fileExtension: String
    public let pixelWidth: Int
    public let pixelHeight: Int
}

public enum ToolboxCodecService {
    public static func encode(_ text: String, kind: ToolboxCodecKind) -> String {
        switch kind {
        case .base64:
            return Data(text.utf8).base64EncodedString()

        case .base64URL:
            return Data(text.utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")

        case .urlPercent:
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "+&=?/#")
            return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text

        case .unicodeEscape:
            return text.unicodeScalars.map { scalar -> String in
                let v = scalar.value
                if v >= 0x20 && v <= 0x7E {
                    return String(scalar)
                }
                if v <= 0xFFFF {
                    return String(format: "\\u%04X", v)
                }
                return String(format: "\\u{%X}", v)
            }.joined()

        case .htmlEntities:
            return text
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&#39;")
        }
    }

    public static func decode(_ text: String, kind: ToolboxCodecKind) throws -> String {
        switch kind {
        case .base64:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let data = Data(base64Encoded: trimmed, options: [.ignoreUnknownCharacters]) else {
                throw ToolboxCodecError.invalidBase64
            }
            guard let str = String(data: data, encoding: .utf8) else {
                throw ToolboxCodecError.invalidUTF8
            }
            return str

        case .base64URL:
            var normalized = text
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            let rem = normalized.count % 4
            if rem == 2 { normalized += "==" }
            else if rem == 3 { normalized += "=" }
            else if rem == 1 { throw ToolboxCodecError.invalidBase64 }
            guard !normalized.isEmpty,
                  let data = Data(base64Encoded: normalized, options: [.ignoreUnknownCharacters]) else {
                throw ToolboxCodecError.invalidBase64
            }
            guard let str = String(data: data, encoding: .utf8) else {
                throw ToolboxCodecError.invalidUTF8
            }
            return str

        case .urlPercent:
            guard let decoded = text.removingPercentEncoding else {
                throw ToolboxCodecError.invalidPercentEncoding
            }
            return decoded

        case .unicodeEscape:
            return decodeUnicodeEscapes(text)

        case .htmlEntities:
            return decodeHTMLEntities(text)
        }
    }

    public static func imageDataToDataURI(_ data: Data, fileExtension: String) -> String {
        let mime = mimeType(forExtension: fileExtension)
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    public static func decodeImageDataURIOrBase64(_ raw: String) throws -> ToolboxDecodedImagePayload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var declaredMime: String?
        let base64Body: String
        if trimmed.hasPrefix("data:"), let commaIdx = trimmed.firstIndex(of: ",") {
            let header = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 5)..<commaIdx])
            declaredMime = header.split(separator: ";").first.map(String.init)
            base64Body = String(trimmed[trimmed.index(after: commaIdx)...])
        } else {
            base64Body = trimmed
        }

        guard !base64Body.isEmpty,
              let data = Data(base64Encoded: base64Body, options: [.ignoreUnknownCharacters]),
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              w > 0, h > 0 else {
            throw ToolboxCodecError.invalidImagePayload
        }

        let utTypeID = CGImageSourceGetType(src) as String?
        let resolvedUT = utTypeID.flatMap { UTType($0) }
        let ext = resolvedUT?.preferredFilenameExtension ?? extensionForMime(declaredMime) ?? "png"
        let mime = declaredMime ?? resolvedUT?.preferredMIMEType ?? mimeType(forExtension: ext)
        return ToolboxDecodedImagePayload(
            data: data,
            mimeType: mime,
            fileExtension: ext,
            pixelWidth: w,
            pixelHeight: h
        )
    }

    public static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "jpg", "jpeg": "image/jpeg"
        case "heic", "heif": "image/heic"
        case "webp": "image/webp"
        case "gif": "image/gif"
        case "tiff", "tif": "image/tiff"
        case "svg": "image/svg+xml"
        default: "image/png"
        }
    }

    private static func extensionForMime(_ mime: String?) -> String? {
        switch mime?.lowercased() {
        case "image/jpeg": "jpg"
        case "image/png": "png"
        case "image/heic", "image/heif": "heic"
        case "image/webp": "webp"
        case "image/gif": "gif"
        case "image/tiff": "tiff"
        default: nil
        }
    }

    private static func decodeUnicodeEscapes(_ input: String) -> String {
        var result = input
        // Handle \u{XXXXXX}
        if let braceRx = try? NSRegularExpression(pattern: #"\\u\{([0-9A-Fa-f]{1,6})\}"#) {
            let matches = braceRx.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result))
            for m in matches.reversed() {
                guard let fullRange = Range(m.range, in: result),
                      let hexRange = Range(m.range(at: 1), in: result),
                      let value = UInt32(result[hexRange], radix: 16),
                      let scalar = UnicodeScalar(value) else { continue }
                result.replaceSubrange(fullRange, with: String(scalar))
            }
        }
        // Handle \uXXXX
        if let fourRx = try? NSRegularExpression(pattern: #"\\u([0-9A-Fa-f]{4})"#) {
            let matches = fourRx.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result))
            for m in matches.reversed() {
                guard let fullRange = Range(m.range, in: result),
                      let hexRange = Range(m.range(at: 1), in: result),
                      let value = UInt32(result[hexRange], radix: 16),
                      let scalar = UnicodeScalar(value) else { continue }
                result.replaceSubrange(fullRange, with: String(scalar))
            }
        }
        return result
    }

    private static func decodeHTMLEntities(_ input: String) -> String {
        var result = input
        // Numeric hex entities &#xXXXX;
        if let hexRx = try? NSRegularExpression(pattern: #"&#[xX]([0-9A-Fa-f]+);"#) {
            let matches = hexRx.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result))
            for m in matches.reversed() {
                guard let full = Range(m.range, in: result),
                      let codeR = Range(m.range(at: 1), in: result),
                      let val = UInt32(result[codeR], radix: 16),
                      let scalar = UnicodeScalar(val) else { continue }
                result.replaceSubrange(full, with: String(scalar))
            }
        }
        // Numeric decimal entities &#DDDD;
        if let decRx = try? NSRegularExpression(pattern: #"&#([0-9]+);"#) {
            let matches = decRx.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result))
            for m in matches.reversed() {
                guard let full = Range(m.range, in: result),
                      let codeR = Range(m.range(at: 1), in: result),
                      let val = UInt32(result[codeR]),
                      let scalar = UnicodeScalar(val) else { continue }
                result.replaceSubrange(full, with: String(scalar))
            }
        }
        let named: [(String, String)] = [
            ("&quot;", "\""),
            ("&apos;", "'"),
            ("&#39;", "'"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&nbsp;", "\u{00A0}"),
            ("&amp;", "&")
        ]
        for (entity, replacement) in named {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        return result
    }
}

// MARK: - 100% Offline JWT Inspector & Local HMAC Verifier (`TBX-P1-09`)

public enum ToolboxJWTSignatureStatus: Equatable, Sendable {
    case notChecked
    case valid
    case invalid
    case unsupportedAlgorithm(String)
}

public enum ToolboxJWTExpiryStatus: Equatable, Sendable {
    case valid(remainingSeconds: TimeInterval)
    case expired(elapsedSeconds: TimeInterval)
    case notYetValid(startsInSeconds: TimeInterval)
    case noExpiry
}

public struct ToolboxJWTClaimRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let key: String
    public let value: String
    public let formattedDate: String?

    public init(key: String, value: String, formattedDate: String? = nil) {
        self.id = key
        self.key = key
        self.value = value
        self.formattedDate = formattedDate
    }
}

public struct ToolboxJWTDecoded: Equatable, Sendable {
    public let algorithm: String
    public let tokenType: String
    public let headerJSON: String
    public let payloadJSON: String
    public let signatureSegment: String
    public let claims: [ToolboxJWTClaimRow]
    public let expiryStatus: ToolboxJWTExpiryStatus
    public let signatureStatus: ToolboxJWTSignatureStatus
}

public enum ToolboxJWTError: Error, Equatable, LocalizedError, Sendable {
    case invalidSegmentCount
    case invalidBase64Segment(String)
    case invalidJSONSegment(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSegmentCount: "JWT must contain 3 dot-separated segments (header.payload.signature)."
        case .invalidBase64Segment(let seg): "Invalid Base64URL encoding in JWT \(seg)."
        case .invalidJSONSegment(let seg): "JWT \(seg) is not valid JSON."
        }
    }
}

public enum ToolboxJWTService {
    public static func looksLikeJWT(_ raw: String) -> Bool {
        let token = stripBearerPrefix(raw)
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].hasPrefix("eyJ"),
              parts[0].count >= 12,
              parts[1].count >= 8 else {
            return false
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_=")
        return parts.allSatisfy { !$0.isEmpty && $0.unicodeScalars.allSatisfy { allowed.contains($0) } }
    }

    public static func stripBearerPrefix(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("bearer ") {
            return String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    public static func decode(
        _ rawToken: String,
        hmacSecret: String? = nil,
        now: Date = Date()
    ) throws -> ToolboxJWTDecoded {
        let token = stripBearerPrefix(rawToken)
        let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3 else { throw ToolboxJWTError.invalidSegmentCount }

        guard let headerData = decodeBase64URLData(parts[0]) else {
            throw ToolboxJWTError.invalidBase64Segment("header")
        }
        guard let payloadData = decodeBase64URLData(parts[1]) else {
            throw ToolboxJWTError.invalidBase64Segment("payload")
        }
        guard let headerDict = (try? JSONSerialization.jsonObject(with: headerData)) as? [String: Any] else {
            throw ToolboxJWTError.invalidJSONSegment("header")
        }
        guard let payloadDict = (try? JSONSerialization.jsonObject(with: payloadData)) as? [String: Any] else {
            throw ToolboxJWTError.invalidJSONSegment("payload")
        }

        let headerJSON = prettyJSONString(headerDict)
        let payloadJSON = prettyJSONString(payloadDict)
        let algorithm = (headerDict["alg"] as? String) ?? "unknown"
        let tokenType = (headerDict["typ"] as? String) ?? "JWT"

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss ZZZZ"

        let dateClaimKeys: Set<String> = ["exp", "iat", "nbf", "auth_time"]
        let orderedKeys = ["iss", "sub", "aud", "iat", "nbf", "exp", "jti"]
        var claims: [ToolboxJWTClaimRow] = []
        var seen: Set<String> = []
        for k in orderedKeys + payloadDict.keys.sorted() {
            guard seen.insert(k).inserted, let rawVal = payloadDict[k] else { continue }
            var humanDate: String?
            if dateClaimKeys.contains(k), let epoch = numericTimestamp(rawVal) {
                humanDate = dateFormatter.string(from: Date(timeIntervalSince1970: epoch))
            }
            claims.append(ToolboxJWTClaimRow(key: k, value: displayClaimValue(rawVal), formattedDate: humanDate))
        }

        let expiryStatus: ToolboxJWTExpiryStatus
        if let nbf = numericTimestamp(payloadDict["nbf"]), Date(timeIntervalSince1970: nbf) > now {
            expiryStatus = .notYetValid(startsInSeconds: Date(timeIntervalSince1970: nbf).timeIntervalSince(now))
        } else if let exp = numericTimestamp(payloadDict["exp"]) {
            let delta = Date(timeIntervalSince1970: exp).timeIntervalSince(now)
            expiryStatus = delta >= 0 ? .valid(remainingSeconds: delta) : .expired(elapsedSeconds: -delta)
        } else {
            expiryStatus = .noExpiry
        }

        let signatureStatus: ToolboxJWTSignatureStatus
        if let secret = hmacSecret, !secret.isEmpty {
            let signingInput = Data("\(parts[0]).\(parts[1])".utf8)
            let key = SymmetricKey(data: Data(secret.utf8))
            if let providedSig = decodeBase64URLData(parts[2]) {
                switch algorithm.uppercased() {
                case "HS256":
                    let ok = HMAC<SHA256>.isValidAuthenticationCode(providedSig, authenticating: signingInput, using: key)
                    signatureStatus = ok ? .valid : .invalid
                case "HS384":
                    let ok = HMAC<SHA384>.isValidAuthenticationCode(providedSig, authenticating: signingInput, using: key)
                    signatureStatus = ok ? .valid : .invalid
                case "HS512":
                    let ok = HMAC<SHA512>.isValidAuthenticationCode(providedSig, authenticating: signingInput, using: key)
                    signatureStatus = ok ? .valid : .invalid
                default:
                    signatureStatus = .unsupportedAlgorithm(algorithm)
                }
            } else {
                signatureStatus = .invalid
            }
        } else {
            signatureStatus = .notChecked
        }

        return ToolboxJWTDecoded(
            algorithm: algorithm,
            tokenType: tokenType,
            headerJSON: headerJSON,
            payloadJSON: payloadJSON,
            signatureSegment: parts[2],
            claims: claims,
            expiryStatus: expiryStatus,
            signatureStatus: signatureStatus
        )
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        let secs = total % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m \(secs)s" }
        return "\(secs)s"
    }

    private static func decodeBase64URLData(_ segment: String) -> Data? {
        var padded = segment
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = padded.count % 4
        if rem == 2 { padded += "==" }
        else if rem == 3 { padded += "=" }
        else if rem == 1 { return nil }
        return Data(base64Encoded: padded)
    }

    private static func prettyJSONString(_ obj: Any) -> String {
        guard let data = try? JSONSerialization.data(
            withJSONObject: obj,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        ), let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    private static func numericTimestamp(_ val: Any?) -> Double? {
        if let n = val as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            return n.doubleValue
        }
        if let s = val as? String, let d = Double(s) {
            return d
        }
        return nil
    }

    private static func displayClaimValue(_ val: Any) -> String {
        if let s = val as? String { return s }
        if let n = val as? NSNumber {
            return CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? "true" : "false") : "\(n)"
        }
        if let arr = val as? [Any] {
            return arr.map { String(describing: $0) }.joined(separator: ", ")
        }
        return String(describing: val)
    }
}

// MARK: - Offline Log & Text Privacy Redactor (`雾隐洗稿`, `TBX-P1-10`)

public enum ToolboxRedactCategory: String, CaseIterable, Codable, Sendable, Identifiable, Hashable {
    case secrets
    case jwt
    case email
    case phone
    case ipv4
    case bankCard
    case customRegex

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .secrets: "toolbox.redact.cat.secrets"
        case .jwt: "toolbox.redact.cat.jwt"
        case .email: "toolbox.redact.cat.email"
        case .phone: "toolbox.redact.cat.phone"
        case .ipv4: "toolbox.redact.cat.ipv4"
        case .bankCard: "toolbox.redact.cat.bankCard"
        case .customRegex: "toolbox.redact.cat.custom"
        }
    }

    public var placeholderTag: String {
        switch self {
        case .secrets: "[REDACTED_SECRET]"
        case .jwt: "[REDACTED_JWT]"
        case .email: "[REDACTED_EMAIL]"
        case .phone: "[REDACTED_PHONE]"
        case .ipv4: "[REDACTED_IP]"
        case .bankCard: "[REDACTED_CARD]"
        case .customRegex: "[REDACTED_CUSTOM]"
        }
    }
}

public enum ToolboxRedactStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case taggedPlaceholder
    case maskedKeepEnds
    case solidBlocks

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .taggedPlaceholder: "toolbox.redact.style.tag"
        case .maskedKeepEnds: "toolbox.redact.style.mask"
        case .solidBlocks: "toolbox.redact.style.block"
        }
    }
}

public struct ToolboxTextRedactionResult: Equatable, Sendable {
    public let sanitizedText: String
    public let totalRedacted: Int
    public let countsByCategory: [ToolboxRedactCategory: Int]
}

public enum ToolboxTextRedactorService {
    private static let jwtRegex = try? NSRegularExpression(
        pattern: #"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b"#
    )
    private static let extraSecretRegex = try? NSRegularExpression(
        pattern: #"\b(?:(?:sk|pk|rk)[-_](?:live|test|proj|ant|api)?[-_]?[A-Za-z0-9_\-]{16,}|(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{18,}|AKIA[0-9A-Z]{16})\b"#,
        options: [.caseInsensitive]
    )
    private static let emailRegex = try? NSRegularExpression(
        pattern: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#
    )
    private static let ipv4Regex = try? NSRegularExpression(
        pattern: #"\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b"#
    )
    private static let cardRegex = try? NSRegularExpression(
        pattern: #"\b(?:\d[ \-]?){13,19}\b"#
    )
    private static let phoneRegex = try? NSRegularExpression(
        pattern: #"(?:\+?\d{1,3}[\s\-]?)?(?:\(?\d{3}\)?[\s\-]?\d{3,4}[\s\-]?\d{4}|1[3-9]\d[\s\-]?\d{4}[\s\-]?\d{4})\b"#
    )

    private struct SpanMatch {
        let range: NSRange
        let category: ToolboxRedactCategory
        let priority: Int
    }

    public static func redact(
        _ input: String,
        categories: Set<ToolboxRedactCategory> = Set(ToolboxRedactCategory.allCases),
        style: ToolboxRedactStyle = .taggedPlaceholder,
        customPatterns: [String] = []
    ) -> ToolboxTextRedactionResult {
        guard !input.isEmpty, !categories.isEmpty else {
            return ToolboxTextRedactionResult(sanitizedText: input, totalRedacted: 0, countsByCategory: [:])
        }

        let ns = input as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        var rawMatches: [SpanMatch] = []

        if categories.contains(.jwt), let jwtRegex {
            for m in jwtRegex.matches(in: input, range: fullRange) {
                rawMatches.append(SpanMatch(range: m.range, category: .jwt, priority: 100))
            }
        }

        if categories.contains(.secrets) {
            for rule in SensitiveContentRule.builtInRules {
                guard let rx = try? NSRegularExpression(pattern: rule.pattern) else { continue }
                for m in rx.matches(in: input, range: fullRange) {
                    rawMatches.append(SpanMatch(range: m.range, category: .secrets, priority: 95))
                }
            }
            if let extraSecretRegex {
                for m in extraSecretRegex.matches(in: input, range: fullRange) {
                    let s = ns.substring(with: m.range)
                    if s.contains(where: \.isNumber) {
                        rawMatches.append(SpanMatch(range: m.range, category: .secrets, priority: 94))
                    }
                }
            }
        }

        if categories.contains(.customRegex) {
            for pattern in customPatterns {
                let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty,
                      !ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(trimmed),
                      let rx = try? NSRegularExpression(pattern: trimmed) else { continue }
                for m in rx.matches(in: input, range: fullRange) where m.range.length > 0 {
                    rawMatches.append(SpanMatch(range: m.range, category: .customRegex, priority: 90))
                }
            }
        }

        if categories.contains(.email), let emailRegex {
            for m in emailRegex.matches(in: input, range: fullRange) {
                rawMatches.append(SpanMatch(range: m.range, category: .email, priority: 80))
            }
        }

        if categories.contains(.bankCard), let cardRegex {
            for m in cardRegex.matches(in: input, range: fullRange) {
                let digits = ns.substring(with: m.range).filter(\.isNumber)
                if digits.count >= 13 && digits.count <= 19 && passesLuhn(digits) {
                    rawMatches.append(SpanMatch(range: m.range, category: .bankCard, priority: 75))
                }
            }
        }

        if categories.contains(.ipv4), let ipv4Regex {
            for m in ipv4Regex.matches(in: input, range: fullRange) {
                rawMatches.append(SpanMatch(range: m.range, category: .ipv4, priority: 70))
            }
        }

        if categories.contains(.phone), let phoneRegex {
            for m in phoneRegex.matches(in: input, range: fullRange) {
                let digits = ns.substring(with: m.range).filter(\.isNumber)
                if digits.count >= 10 && digits.count <= 15 {
                    rawMatches.append(SpanMatch(range: m.range, category: .phone, priority: 60))
                }
            }
        }

        // Resolve overlaps: higher priority, then longer match wins.
        let ordered = rawMatches.sorted { a, b in
            if a.priority != b.priority { return a.priority > b.priority }
            if a.range.length != b.range.length { return a.range.length > b.range.length }
            return a.range.location < b.range.location
        }
        var accepted: [SpanMatch] = []
        for cand in ordered {
            let overlaps = accepted.contains { NSIntersectionRange($0.range, cand.range).length > 0 }
            if !overlaps {
                accepted.append(cand)
            }
        }

        guard !accepted.isEmpty else {
            return ToolboxTextRedactionResult(sanitizedText: input, totalRedacted: 0, countsByCategory: [:])
        }

        var counts: [ToolboxRedactCategory: Int] = [:]
        let mutable = NSMutableString(string: input)
        // Replace from end to start so earlier NSRanges remain valid.
        for item in accepted.sorted(by: { $0.range.location > $1.range.location }) {
            let original = mutable.substring(with: item.range)
            let replacement = formatReplacement(original: original, category: item.category, style: style)
            mutable.replaceCharacters(in: item.range, with: replacement)
            counts[item.category, default: 0] += 1
        }

        return ToolboxTextRedactionResult(
            sanitizedText: mutable as String,
            totalRedacted: accepted.count,
            countsByCategory: counts
        )
    }

    private static func formatReplacement(
        original: String,
        category: ToolboxRedactCategory,
        style: ToolboxRedactStyle
    ) -> String {
        switch style {
        case .taggedPlaceholder:
            return category.placeholderTag
        case .solidBlocks:
            return String(repeating: "█", count: min(12, max(6, original.count / 2)))
        case .maskedKeepEnds:
            if original.count <= 6 { return "******" }
            let prefix = original.prefix(3)
            let suffix = original.suffix(2)
            return "\(prefix)***\(suffix)"
        }
    }

    private static func passesLuhn(_ digits: String) -> Bool {
        var sum = 0
        var shouldDouble = false
        for ch in digits.reversed() {
            guard let d = ch.wholeNumberValue else { return false }
            var v = d
            if shouldDouble {
                v *= 2
                if v > 9 { v -= 9 }
            }
            sum += v
            shouldDouble.toggle()
        }
        return sum > 0 && sum % 10 == 0
    }
}

// MARK: - QR & Barcode Generator / Offline Decoder (`TBX-P1-11`)

public enum ToolboxBarcodeSymbology: String, CaseIterable, Codable, Sendable, Identifiable {
    case qrCode
    case code128

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .qrCode: "QR Code"
        case .code128: "Code 128"
        }
    }
}

public enum ToolboxQRCorrectionLevel: String, CaseIterable, Codable, Sendable, Identifiable {
    case low = "L"
    case medium = "M"
    case quartile = "Q"
    case high = "H"

    public var id: String { rawValue }
}

public enum ToolboxBarcodeActionKind: Equatable, Sendable {
    case webURL(URL)
    case wifi(ssid: String)
    case plainText
}

public struct ToolboxDecodedBarcode: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let payload: String
    public let symbology: String
    public let actionKind: ToolboxBarcodeActionKind

    public init(id: UUID = UUID(), payload: String, symbology: String) {
        self.id = id
        self.payload = payload
        self.symbology = symbology
        self.actionKind = Self.classify(payload)
    }

    public static func classify(_ payload: String) -> ToolboxBarcodeActionKind {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("WIFI:"), let range = trimmed.range(of: "S:") {
            let ssid = trimmed[range.upperBound...].prefix(while: { $0 != ";" })
            if !ssid.isEmpty { return .wifi(ssid: String(ssid)) }
        }
        if let url = AssetContextDetector.allowedExternalWebURL(from: trimmed) {
            return .webURL(url)
        }
        return .plainText
    }
}

public enum ToolboxBarcodeService {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    public static func buildWiFiPayload(
        ssid: String,
        password: String,
        security: String = "WPA",
        hidden: Bool = false
    ) -> String {
        func escapeWiFi(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,")
                .replacingOccurrences(of: ":", with: "\\:")
        }
        let sec = security.isEmpty ? "nopass" : security
        let hiddenFlag = hidden ? "true" : "false"
        return "WIFI:T:\(sec);S:\(escapeWiFi(ssid));P:\(escapeWiFi(password));H:\(hiddenFlag);;"
    }

    public static func generate(
        payload: String,
        symbology: ToolboxBarcodeSymbology = .qrCode,
        correctionLevel: ToolboxQRCorrectionLevel = .medium,
        foregroundHex: UInt32 = 0x102924,
        backgroundHex: UInt32 = 0xFFFFFF,
        pixelSize: Int = 512
    ) -> CGImage? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let filter: CIFilter?
        switch symbology {
        case .qrCode:
            guard let data = trimmed.data(using: .utf8),
                  let qr = CIFilter(name: "CIQRCodeGenerator") else { return nil }
            qr.setValue(data, forKey: "inputMessage")
            qr.setValue(correctionLevel.rawValue, forKey: "inputCorrectionLevel")
            filter = qr
        case .code128:
            guard let data = trimmed.data(using: .ascii) ?? trimmed.data(using: .utf8),
                  let bar = CIFilter(name: "CICode128BarcodeGenerator") else { return nil }
            bar.setValue(data, forKey: "inputMessage")
            bar.setValue(7.0, forKey: "inputQuietSpace")
            filter = bar
        }

        guard let rawOutput = filter?.outputImage,
              rawOutput.extent.width > 0, rawOutput.extent.height > 0 else {
            return nil
        }

        let fg = ciColor(hex: foregroundHex)
        let bg = ciColor(hex: backgroundHex)
        let colored: CIImage
        if let falseColor = CIFilter(name: "CIFalseColor") {
            falseColor.setValue(rawOutput, forKey: kCIInputImageKey)
            falseColor.setValue(fg, forKey: "inputColor0")
            falseColor.setValue(bg, forKey: "inputColor1")
            colored = falseColor.outputImage ?? rawOutput
        } else {
            colored = rawOutput
        }

        let targetPx = max(128, min(2048, pixelSize))
        let margin = max(16, targetPx / 16)
        let innerSpan = CGFloat(targetPx - margin * 2)
        let scaleX = innerSpan / colored.extent.width
        let scaleY = symbology == .qrCode ? scaleX : max(2.0, min(scaleX, CGFloat(targetPx / 3) / colored.extent.height))
        let scaledCI = colored.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        guard let codeCG = sharedCIContext.createCGImage(scaledCI, from: scaledCI.extent) else { return nil }

        let outW = codeCG.width + margin * 2
        let outH = codeCG.height + margin * 2
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return codeCG
        }
        let br = CGFloat((backgroundHex >> 16) & 0xFF) / 255.0
        let bgG = CGFloat((backgroundHex >> 8) & 0xFF) / 255.0
        let bb = CGFloat(backgroundHex & 0xFF) / 255.0
        ctx.setFillColor(CGColor(srgbRed: br, green: bgG, blue: bb, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
        ctx.interpolationQuality = .none
        ctx.draw(codeCG, in: CGRect(x: margin, y: margin, width: codeCG.width, height: codeCG.height))
        return ctx.makeImage()
    }

    public static func decode(in image: CGImage) async -> [ToolboxDecodedBarcode] {
        await Task.detached(priority: .userInitiated) {
            let req = VNDetectBarcodesRequest()
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            try? handler.perform([req])
            return (req.results ?? []).compactMap { obs -> ToolboxDecodedBarcode? in
                guard let payload = obs.payloadStringValue, !payload.isEmpty else { return nil }
                return ToolboxDecodedBarcode(payload: payload, symbology: obs.symbology.rawValue)
            }
        }.value
    }

    private static func ciColor(hex: UInt32) -> CIColor {
        CIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

// MARK: - Color Workbench: 6 Formats, WCAG 2.2 + APCA Contrast & OKLCH Ramp (`TBX-P1-12`)

public struct ToolboxColorContrastScore: Equatable, Sendable {
    public let wcagRatio: Double
    public let wcagGrade: String
    public let passesAA: Bool
    public let passesAAA: Bool
    public let passesAALarge: Bool
    /// APCA W3 lightness contrast `Lc` (`-108 ... +106`).
    public let apcaLc: Double
    public let passesAPCABody: Bool

    public var wcagFormatted: String {
        String(format: "%.2f:1", wcagRatio)
    }

    public var apcaFormatted: String {
        String(format: "Lc %.0f", abs(apcaLc))
    }
}

public struct ToolboxColorShadeStep: Identifiable, Equatable, Sendable {
    public let step: Int
    public let rgba: WeaveRGBA
    public let hex: String

    public var id: Int { step }
}

public enum ToolboxColorWorkbenchService {
    /// Parses `#RGB`, `#RRGGBB`, `#RRGGBBAA`, `rgb(...)`, `rgba(...)`, `hsl(...)`, `hsla(...)`, and `oklch(...)`.
    public static func parseColor(_ raw: String) -> WeaveRGBA? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. HEX / RGB(A) via shared AssetContextDetector
        if case .hexColor(_, let rgba) = AssetContextDetector.detect(in: trimmed) {
            return rgba
        }
        // Also allow bare 6-digit hex without '#'
        if trimmed.count == 6, trimmed.allSatisfy(\.isHexDigit), let val = UInt32(trimmed, radix: 16) {
            return WeaveRGBA(hex: val)
        }
        if let hsl = parseHSL(trimmed) { return hsl }
        if let oklch = parseOKLCH(trimmed) { return oklch }
        return nil
    }

    public static func allFormattedValues(for rgba: WeaveRGBA) -> [(option: ColorFormatOption, value: String)] {
        ColorFormatOption.allCases.map { opt in
            (opt, AssetContextDetector.formattedColor(rgba, as: opt))
        }
    }

    public static func contrast(foreground: WeaveRGBA, background: WeaveRGBA) -> ToolboxColorContrastScore {
        let ratio = foreground.contrastRatio(against: background)
        let grade: String
        if ratio >= 7.0 {
            grade = "AAA"
        } else if ratio >= 4.5 {
            grade = "AA"
        } else if ratio >= 3.0 {
            grade = "AA Large"
        } else {
            grade = "Fail"
        }
        let apca = computeAPCALc(text: foreground, background: background)
        return ToolboxColorContrastScore(
            wcagRatio: ratio,
            wcagGrade: grade,
            passesAA: ratio >= 4.5,
            passesAAA: ratio >= 7.0,
            passesAALarge: ratio >= 3.0,
            apcaLc: apca,
            passesAPCABody: abs(apca) >= 60.0
        )
    }

    /// Builds a 9-step perceptual lightness ramp (100...900) in OKLCH preserving hue & harmonious chroma.
    public static func generateShades(for base: WeaveRGBA) -> [ToolboxColorShadeStep] {
        let (_, baseC, baseH) = srgbToOKLCH(base)
        let targets: [(Int, Double, Double)] = [
            (100, 0.96, 0.25),
            (200, 0.89, 0.45),
            (300, 0.80, 0.72),
            (400, 0.70, 0.92),
            (500, 0.60, 1.00),
            (600, 0.50, 0.95),
            (700, 0.40, 0.85),
            (800, 0.30, 0.72),
            (900, 0.20, 0.55)
        ]
        return targets.map { step, l, cScale in
            let rgba = oklchToSRGB(L: l, C: baseC * cScale, H: baseH, alpha: 1.0)
            return ToolboxColorShadeStep(
                step: step,
                rgba: rgba,
                hex: AssetContextDetector.hexColorString(for: rgba)
            )
        }
    }

    private static func parseHSL(_ raw: String) -> WeaveRGBA? {
        let lower = raw.lowercased()
        guard (lower.hasPrefix("hsl(") || lower.hasPrefix("hsla(")), lower.hasSuffix(")"),
              let open = lower.firstIndex(of: "("), let close = lower.lastIndex(of: ")") else {
            return nil
        }
        let body = String(lower[lower.index(after: open)..<close])
            .replacingOccurrences(of: "/", with: ",")
        let parts = body.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 3 || parts.count == 4,
              let h = Double(parts[0].replacingOccurrences(of: "deg", with: "")),
              let sPct = Double(parts[1].replacingOccurrences(of: "%", with: "")),
              let lPct = Double(parts[2].replacingOccurrences(of: "%", with: "")) else {
            return nil
        }
        let alpha = parts.count == 4 ? (Double(parts[3]) ?? 1.0) : 1.0
        let s = min(1.0, max(0.0, sPct / 100.0))
        let l = min(1.0, max(0.0, lPct / 100.0))
        let hNorm = ((h.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let x = c * (1.0 - abs((hNorm / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = l - c / 2.0
        let (r1, g1, b1): (Double, Double, Double) = switch hNorm {
        case 0..<60: (c, x, 0)
        case 60..<120: (x, c, 0)
        case 120..<180: (0, c, x)
        case 180..<240: (0, x, c)
        case 240..<300: (x, 0, c)
        default: (c, 0, x)
        }
        return makeRGBA(r: r1 + m, g: g1 + m, b: b1 + m, alpha: alpha)
    }

    private static func parseOKLCH(_ raw: String) -> WeaveRGBA? {
        let lower = raw.lowercased()
        guard lower.hasPrefix("oklch("), lower.hasSuffix(")"),
              let open = lower.firstIndex(of: "("), let close = lower.lastIndex(of: ")") else {
            return nil
        }
        let body = String(lower[lower.index(after: open)..<close])
            .replacingOccurrences(of: "/", with: " ")
        let parts = body.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        let lRaw = parts[0]
        let l: Double
        if lRaw.hasSuffix("%"), let pct = Double(lRaw.dropLast()) {
            l = pct / 100.0
        } else if let direct = Double(lRaw) {
            l = direct
        } else {
            return nil
        }
        guard let c = Double(parts[1]),
              let h = Double(parts[2].replacingOccurrences(of: "deg", with: "")) else {
            return nil
        }
        let alpha = parts.count == 4 ? (Double(parts[3]) ?? 1.0) : 1.0
        return oklchToSRGB(L: min(1.0, max(0.0, l)), C: max(0.0, c), H: h, alpha: alpha)
    }

    private static func srgbToOKLCH(_ rgba: WeaveRGBA) -> (L: Double, C: Double, H: Double) {
        func linearize(_ c: Double) -> Double {
            c <= 0.04045 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linearize(Double(rgba.red) / 255.0)
        let g = linearize(Double(rgba.green) / 255.0)
        let b = linearize(Double(rgba.blue) / 255.0)

        let l = cbrt(max(0.0, 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b))
        let m = cbrt(max(0.0, 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b))
        let s = cbrt(max(0.0, 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b))

        let bigL = min(1.0, max(0.0, 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s))
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bLab = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let c = hypot(a, bLab)
        var h = atan2(bLab, a) * 180.0 / .pi
        if h < 0 { h += 360.0 }
        return (bigL, c, c < 0.0005 ? 0 : h)
    }

    private static func oklchToSRGB(L: Double, C: Double, H: Double, alpha: Double) -> WeaveRGBA {
        let rad = H * .pi / 180.0
        let a = C * cos(rad)
        let bLab = C * sin(rad)

        let l_ = L + 0.3963377774 * a + 0.2158037573 * bLab
        let m_ = L - 0.1055613458 * a - 0.0638541728 * bLab
        let s_ = L - 0.0894841775 * a - 1.2914855480 * bLab

        let l = l_ * l_ * l_
        let m = m_ * m_ * m_
        let s = s_ * s_ * s_

        let rLin = +4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let gLin = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let bLin = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s

        func delinearize(_ c: Double) -> Double {
            let clamped = min(1.0, max(0.0, c))
            return clamped <= 0.0031308 ? (12.92 * clamped) : (1.055 * pow(clamped, 1.0 / 2.4) - 0.055)
        }
        return makeRGBA(r: delinearize(rLin), g: delinearize(gLin), b: delinearize(bLin), alpha: alpha)
    }

    private static func makeRGBA(r: Double, g: Double, b: Double, alpha: Double) -> WeaveRGBA {
        let ri = UInt32(min(255, max(0, Int((r * 255.0).rounded()))))
        let gi = UInt32(min(255, max(0, Int((g * 255.0).rounded()))))
        let bi = UInt32(min(255, max(0, Int((b * 255.0).rounded()))))
        return WeaveRGBA(hex: (ri << 16) | (gi << 8) | bi, alpha: min(1.0, max(0.0, alpha)))
    }

    /// APCA-W3 0.0.98G-4g perceptual contrast formula (`Lc`).
    private static func computeAPCALc(text: WeaveRGBA, background: WeaveRGBA) -> Double {
        func yAPCA(_ c: WeaveRGBA) -> Double {
            let r = pow(Double(c.red) / 255.0, 2.4)
            let g = pow(Double(c.green) / 255.0, 2.4)
            let b = pow(Double(c.blue) / 255.0, 2.4)
            var y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
            if y < 0.022 {
                y += pow(0.022 - y, 1.414)
            }
            return y
        }
        let yTxt = yAPCA(text)
        let yBg = yAPCA(background)
        if abs(yBg - yTxt) < 0.0005 { return 0.0 }
        let sapc: Double
        if yBg > yTxt {
            sapc = (pow(yBg, 0.56) - pow(yTxt, 0.57)) * 1.14
            return sapc < 0.1 ? 0.0 : (sapc - 0.027) * 100.0
        } else {
            sapc = (pow(yBg, 0.65) - pow(yTxt, 0.62)) * 1.14
            return sapc > -0.1 ? 0.0 : (sapc + 0.027) * 100.0
        }
    }
}
