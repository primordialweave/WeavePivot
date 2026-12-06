import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Context-aware micro-action hints inferred from plain text or links (`灵犀上下文梭`, ADR-018 #5).
public enum AssetContextHint: Equatable, Sendable {
    case hexColor(normalized: String, rgba: WeaveRGBA)
    case prettyJSON(formatted: String)
    case webURL(URL)

    public var localizationKey: String {
        switch self {
        case .hexColor: "context.action.copySwiftUIColor"
        case .prettyJSON: "context.action.formatJSON"
        case .webURL: "context.action.openURL"
        }
    }

    public var colorHexValue: UInt32? {
        if case .hexColor(_, let rgba) = self { return rgba.hex }
        return nil
    }
}

/// Supported clipboard & capture color output formats (`CLP-07`, `CAP-P2-06`).
public enum ColorFormatOption: String, CaseIterable, Sendable, Identifiable {
    case hex
    case rgb
    case hsl
    case oklch
    case swiftUI
    case css

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .hex: "HEX"
        case .rgb: "RGB"
        case .hsl: "HSL"
        case .oklch: "OKLCH"
        case .swiftUI: "SwiftUI"
        case .css: "CSS"
        }
    }
}

/// Offline text statistics displayed in the inspector (`CLP-07`).
public struct TextStatistics: Equatable, Sendable {
    public let characterCount: Int
    public let wordCount: Int
    public let lineCount: Int

    public init(characterCount: Int, wordCount: Int, lineCount: Int) {
        self.characterCount = characterCount
        self.wordCount = wordCount
        self.lineCount = lineCount
    }
}

/// Header-only image pixel metadata decoded without loading full bitmaps (`CLP-07`).
public struct ImageMetadata: Equatable, Sendable {
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let formatLabel: String

    public init(pixelWidth: Int, pixelHeight: Int, formatLabel: String) {
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.formatLabel = formatLabel
    }

    public var summaryLabel: String {
        "\(pixelWidth) × \(pixelHeight) · \(formatLabel)"
    }
}

/// Lightweight 100% offline Foundation text transformations (`CLP-09`, `CLP-P1-04`).
public enum TextTransformKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case trimWhitespace
    case collapseNewlines
    case uppercase
    case lowercase
    case camelCase
    case urlEncode
    case urlDecode
    case base64Encode
    case base64Decode
    case jsonPretty
    case jsonMinify
    case stripMarkdown
    case cleanTrackingURL

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .trimWhitespace: "clipboard.transform.trim"
        case .collapseNewlines: "clipboard.transform.collapseLines"
        case .uppercase: "clipboard.transform.uppercase"
        case .lowercase: "clipboard.transform.lowercase"
        case .camelCase: "clipboard.transform.camelCase"
        case .urlEncode: "clipboard.transform.urlEncode"
        case .urlDecode: "clipboard.transform.urlDecode"
        case .base64Encode: "clipboard.transform.base64Encode"
        case .base64Decode: "clipboard.transform.base64Decode"
        case .jsonPretty: "clipboard.transform.jsonPretty"
        case .jsonMinify: "clipboard.transform.jsonMinify"
        case .stripMarkdown: "clipboard.transform.stripMarkdown"
        case .cleanTrackingURL: "clipboard.transform.cleanTrackingURL"
        }
    }

    public var iconName: String {
        switch self {
        case .trimWhitespace: "textClean"
        case .collapseNewlines: "compactLines"
        case .uppercase: "textUppercase"
        case .lowercase: "textLowercase"
        case .camelCase: "textCamelCase"
        case .urlEncode: "urlEncode"
        case .urlDecode: "urlDecode"
        case .base64Encode: "base64"
        case .base64Decode: "base64Decode"
        case .jsonPretty: "jsonBraces"
        case .jsonMinify: "minifyCode"
        case .stripMarkdown: "fileMarkdown"
        case .cleanTrackingURL: "link"
        }
    }
}

/// Pure Foundation detector, metadata analyzer, and offline text transformer (zero network calls).
public enum AssetContextDetector {
    public static let maxJSONInspectionBytes = 65_536

    public static func detect(in rawText: String) -> AssetContextHint? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let colorResult = parseColor(trimmed) {
            return .hexColor(normalized: colorResult.normalized, rgba: colorResult.rgba)
        }

        if let formatted = prettyPrintJSON(trimmed) {
            return .prettyJSON(formatted: formatted)
        }

        if let url = allowedExternalWebURL(from: trimmed) {
            return .webURL(url)
        }

        return nil
    }

    public static func isAllowedExternalWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return false
        }
        return true
    }

    public static func allowedExternalWebURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              isAllowedExternalWebURL(url) else {
            return nil
        }
        return url
    }

    // MARK: - Rich Color Formatting (`CLP-07`)

    public static func formattedColor(_ rgba: WeaveRGBA, as option: ColorFormatOption) -> String {
        switch option {
        case .hex:
            return hexColorString(for: rgba)
        case .rgb:
            return rgbColorString(for: rgba)
        case .hsl:
            return hslColorString(for: rgba)
        case .oklch:
            return oklchColorString(for: rgba)
        case .swiftUI:
            return swiftUIColorSnippet(for: rgba)
        case .css:
            return "color: \(hexColorString(for: rgba));"
        }
    }

    public static func hexColorString(for rgba: WeaveRGBA) -> String {
        if rgba.alpha < 0.999 {
            let a = Int((min(1, max(0, rgba.alpha)) * 255.0).rounded())
            return String(format: "#%02X%02X%02X%02X", rgba.red, rgba.green, rgba.blue, a)
        }
        return String(format: "#%02X%02X%02X", rgba.red, rgba.green, rgba.blue)
    }

    public static func rgbColorString(for rgba: WeaveRGBA) -> String {
        if rgba.alpha < 0.999 {
            return String(format: "rgba(%d, %d, %d, %.2f)", rgba.red, rgba.green, rgba.blue, rgba.alpha)
        }
        return "rgb(\(rgba.red), \(rgba.green), \(rgba.blue))"
    }

    public static func hslColorString(for rgba: WeaveRGBA) -> String {
        let r = Double(rgba.red) / 255.0
        let g = Double(rgba.green) / 255.0
        let b = Double(rgba.blue) / 255.0
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let delta = maxC - minC
        let l = (maxC + minC) / 2.0

        var h = 0.0
        var s = 0.0
        if delta > 1e-6 {
            s = delta / (1.0 - abs(2.0 * l - 1.0))
            if maxC == r {
                h = 60.0 * (((g - b) / delta).truncatingRemainder(dividingBy: 6.0))
            } else if maxC == g {
                h = 60.0 * (((b - r) / delta) + 2.0)
            } else {
                h = 60.0 * (((r - g) / delta) + 4.0)
            }
            if h < 0 { h += 360.0 }
        }
        let hDeg = Int(h.rounded()) % 360
        let sPct = Int((s * 100.0).rounded())
        let lPct = Int((l * 100.0).rounded())
        if rgba.alpha < 0.999 {
            return String(format: "hsla(%d, %d%%, %d%%, %.2f)", hDeg, sPct, lPct, rgba.alpha)
        }
        return "hsl(\(hDeg), \(sPct)%, \(lPct)%)"
    }

    public static func oklchColorString(for rgba: WeaveRGBA) -> String {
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
        let lPct = String(format: "%.1f%%", bigL * 100.0)
        let cStr = String(format: "%.3f", c)
        let hStr = String(format: "%.1f", c < 0.0005 ? 0.0 : h)
        if rgba.alpha < 0.999 {
            return String(format: "oklch(%@ %@ %@ / %.2f)", lPct, cStr, hStr, rgba.alpha)
        }
        return "oklch(\(lPct) \(cStr) \(hStr))"
    }

    public static func swiftUIColorSnippet(for rgba: WeaveRGBA) -> String {
        let r = Double(rgba.red) / 255.0
        let g = Double(rgba.green) / 255.0
        let b = Double(rgba.blue) / 255.0
        if rgba.alpha < 0.999 {
            return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f, opacity: %.2f)", r, g, b, rgba.alpha)
        }
        return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", r, g, b)
    }

    // MARK: - Rich Text & Image Metadata (`CLP-07`)

    public static func textStatistics(for text: String) -> TextStatistics {
        let charCount = text.count
        guard !text.isEmpty else {
            return TextStatistics(characterCount: 0, wordCount: 0, lineCount: 0)
        }
        let lineCount = text.components(separatedBy: .newlines).count
        var wordCount = 0
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.byWords, .localized]) { _, _, _, _ in
            wordCount += 1
        }
        return TextStatistics(characterCount: charCount, wordCount: wordCount, lineCount: lineCount)
    }

    public static func imageMetadata(from data: Data, fileExtension: String) -> ImageMetadata? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = props[kCGImagePropertyPixelHeight] as? NSNumber,
              width.intValue > 0, height.intValue > 0 else {
            return nil
        }
        let cleanExt = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ".")).uppercased()
        let label = cleanExt.isEmpty ? "IMG" : cleanExt
        return ImageMetadata(pixelWidth: width.intValue, pixelHeight: height.intValue, formatLabel: label)
    }

    // MARK: - Lightweight Offline Text Transformations (`CLP-09`)

    public static func transform(_ text: String, using kind: TextTransformKind) -> String? {
        switch kind {
        case .trimWhitespace:
            return text.trimmingCharacters(in: .whitespacesAndNewlines)

        case .collapseNewlines:
            let normalized = text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            let pieces = normalized
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            return pieces.joined(separator: " ")

        case .uppercase:
            return text.uppercased()

        case .lowercase:
            return text.lowercased()

        case .camelCase:
            let tokens = text
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            guard !tokens.isEmpty else { return nil }
            let head = tokens[0].lowercased()
            let tail = tokens.dropFirst().map { token -> String in
                guard let first = token.first else { return "" }
                return String(first).uppercased() + token.dropFirst().lowercased()
            }
            return ([head] + tail).joined()

        case .urlEncode:
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "+&=?/#")
            return text.addingPercentEncoding(withAllowedCharacters: allowed)

        case .urlDecode:
            return text.removingPercentEncoding

        case .base64Encode:
            return Data(text.utf8).base64EncodedString()

        case .base64Decode:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let decoded = Data(base64Encoded: trimmed, options: [.ignoreUnknownCharacters]),
                  let utf8 = String(data: decoded, encoding: .utf8) else {
                return nil
            }
            return utf8

        case .jsonPretty:
            return prettyPrintJSON(text.trimmingCharacters(in: .whitespacesAndNewlines))

        case .jsonMinify:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.utf8.count <= maxJSONInspectionBytes,
                  let data = trimmed.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data, options: []),
                  JSONSerialization.isValidJSONObject(object),
                  let compact = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
                  let result = String(data: compact, encoding: .utf8) else {
                return nil
            }
            return result

        case .stripMarkdown:
            var output = text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            // Fenced code markers
            output = output.replacingOccurrences(of: "(?m)^```[^\\n]*\\n?", with: "", options: .regularExpression)
            // Headings, blockquotes, list markers
            output = output.replacingOccurrences(of: "(?m)^\\s{0,3}#{1,6}\\s+", with: "", options: .regularExpression)
            output = output.replacingOccurrences(of: "(?m)^\\s*>\\s?", with: "", options: .regularExpression)
            output = output.replacingOccurrences(of: "(?m)^\\s*[-*+]\\s+", with: "", options: .regularExpression)
            // Images ![alt](url) -> alt, Links [label](url) -> label
            output = output.replacingOccurrences(of: "!\\[([^\\]]*)\\]\\([^)]+\\)", with: "$1", options: .regularExpression)
            output = output.replacingOccurrences(of: "\\[([^\\]]+)\\]\\([^)]+\\)", with: "$1", options: .regularExpression)
            // Bold, italic, strikethrough, inline code
            for pattern in ["\\*\\*([^*]+)\\*\\*", "__([^_]+)__", "~~([^~]+)~~", "`([^`]+)`", "\\*([^*]+)\\*", "_([^_]+)_"] {
                output = output.replacingOccurrences(of: pattern, with: "$1", options: .regularExpression)
            }
            return output.trimmingCharacters(in: .whitespacesAndNewlines)

        case .cleanTrackingURL:
            return cleanTrackingURL(text)
        }
    }

    public static func applicableTransforms(for text: String) -> [TextTransformKind] {
        TextTransformKind.allCases.filter { kind in
            switch kind {
            case .jsonPretty, .jsonMinify, .base64Decode, .cleanTrackingURL:
                return transform(text, using: kind) != nil
            default:
                return true
            }
        }
    }

    private static let trackingQueryNames: Set<String> = [
        "fbclid", "gclid", "gbraid", "wbraid", "dclid", "msclkid", "yclid",
        "mc_cid", "mc_eid", "igshid", "igsh", "si", "spm", "spm_id_from",
        "vd_source", "ref_src", "ref_url", "ttclid", "trk", "trkinfo",
        "mkt_tok", "vero_id", "_hsenc", "_hsmi"
    ]

    /// Strips well-known marketing/tracking query parameters from an `http`/`https` URL offline (`CLP-P1-04`).
    /// Returns `nil` when the input is not a web URL or contains no tracking parameters to strip.
    public static func cleanTrackingURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains(where: \.isWhitespace),
              var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              let queryItems = components.queryItems, !queryItems.isEmpty else {
            return nil
        }
        let filtered = queryItems.filter { item in
            let lower = item.name.lowercased()
            if lower.hasPrefix("utm_") { return false }
            return !trackingQueryNames.contains(lower)
        }
        guard filtered.count < queryItems.count else { return nil }
        components.queryItems = filtered.isEmpty ? nil : filtered
        return components.url?.absoluteString
    }

    // MARK: - Private Parsers

    private static func prettyPrintJSON(_ trimmed: String) -> String? {
        guard ((trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
               (trimmed.hasPrefix("[") && trimmed.hasSuffix("]"))),
              trimmed.utf8.count <= maxJSONInspectionBytes,
              let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              JSONSerialization.isValidJSONObject(object),
              let formattedData = try? JSONSerialization.data(
                  withJSONObject: object,
                  options: [.prettyPrinted, .sortedKeys]
              ),
              let formatted = String(data: formattedData, encoding: .utf8) else {
            return nil
        }
        return formatted
    }

    private static func parseColor(_ text: String) -> (normalized: String, rgba: WeaveRGBA)? {
        WeaveRGBA.parseColor(text)
    }
}

// MARK: - Source File Recognition

/// Shared, metadata-only language lookup for code grouping and native previews.
public enum SourceCodeLanguage: String, CaseIterable, Sendable {
    case swift = "SWIFT"
    case typescript = "TS"
    case tsx = "TSX"
    case javascript = "JS"
    case jsx = "JSX"
    case python = "PY"
    case java = "JAVA"
    case kotlin = "KOTLIN"
    case c = "C"
    case cpp = "C++"
    case objectiveC = "OBJC"
    case csharp = "C#"
    case go = "GO"
    case rust = "RUST"
    case ruby = "RUBY"
    case php = "PHP"
    case shell = "SH"
    case powershell = "PS"
    case sql = "SQL"
    case dart = "DART"
    case lua = "LUA"
    case r = "R"
    case scala = "SCALA"
    case groovy = "GROOVY"
    case perl = "PERL"
    case elixir = "ELIXIR"
    case erlang = "ERLANG"
    case fsharp = "F#"
    case visualBasic = "VB"
    case haskell = "HASKELL"
    case ocaml = "OCAML"
    case clojure = "CLOJURE"
    case lisp = "LISP"
    case julia = "JULIA"
    case zig = "ZIG"
    case assembly = "ASM"
    case fortran = "FORTRAN"
    case solidity = "SOLIDITY"
    case html = "HTML"
    case xml = "XML"
    case css = "CSS"
    case vue = "VUE"
    case svelte = "SVELTE"
    case json = "JSON"
    case yaml = "YAML"
    case toml = "TOML"
    case graphql = "GRAPHQL"
    case protobuf = "PROTO"
    case make = "MAKE"
    case cmake = "CMAKE"
    case dockerfile = "DOCKER"
    case starlark = "STARLARK"
    case terraform = "HCL"
    case nix = "NIX"
    case other = "CODE"

    public var tag: String { rawValue }

    public static func infer(for asset: WeaveAsset) -> Self? {
        guard asset.kind == .file, !asset.isMultiFileBundle,
              case let .externalReference(_, path) = asset.payloadLocation else { return nil }
        return infer(fromPath: path)
    }

    public static func infer(fromPath path: String) -> Self? {
        guard path.hasPrefix("/"), !path.hasSuffix("/") else { return nil }
        let filename = (path as NSString).lastPathComponent.lowercased()
        switch filename {
        case ".bashrc", ".bash_profile", ".profile", ".zshrc", ".zprofile", ".zshenv": return .shell
        case "makefile", "gnumakefile": return .make
        case "cmakelists.txt": return .cmake
        case "dockerfile", "containerfile": return .dockerfile
        case "gemfile", "rakefile", "podfile", "fastfile", "brewfile", "vagrantfile": return .ruby
        case "jenkinsfile": return .groovy
        case "build.bazel", "workspace.bazel", "module.bazel": return .starlark
        default: break
        }
        let ext = (filename as NSString).pathExtension
        guard !ext.isEmpty else { return nil }
        if let language = infer(fromExtension: ext) { return language }
        return UTType(filenameExtension: ext)?.conforms(to: .sourceCode) == true ? .other : nil
    }

    public static func infer(fromTag tag: String) -> Self? {
        let normalized = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self(rawValue: normalized.uppercased()) ?? infer(fromExtension: normalized.lowercased())
    }

    private static func infer(fromExtension ext: String) -> Self? {
        switch ext {
        case "swift": .swift
        case "ts", "mts", "cts", "typescript": .typescript
        case "tsx": .tsx
        case "js", "mjs", "cjs", "javascript": .javascript
        case "jsx": .jsx
        case "py", "pyi", "pyw", "python": .python
        case "java": .java
        case "kt", "kts", "kotlin": .kotlin
        case "c", "h": .c
        case "cc", "cpp", "cxx", "c++", "hh", "hpp", "hxx", "ipp", "inl", "ixx", "cppm": .cpp
        case "m", "mm", "objc", "objective-c": .objectiveC
        case "cs", "csx", "csharp": .csharp
        case "go": .go
        case "rs", "rust": .rust
        case "rb", "rake", "gemspec", "ruby": .ruby
        case "php", "phtml": .php
        case "sh", "bash", "zsh", "ksh", "fish", "csh", "tcsh", "shell": .shell
        case "ps1", "psm1", "psd1", "powershell": .powershell
        case "sql", "psql", "plsql": .sql
        case "dart": .dart
        case "lua", "luau": .lua
        case "r", "rscript": .r
        case "scala", "sc", "sbt": .scala
        case "groovy", "gvy", "gradle": .groovy
        case "pl", "pm", "t", "perl": .perl
        case "ex", "exs", "elixir": .elixir
        case "erl", "hrl", "escript", "erlang": .erlang
        case "fs", "fsi", "fsx", "fsharp": .fsharp
        case "vb", "vbs", "bas", "visualbasic": .visualBasic
        case "hs", "lhs", "haskell": .haskell
        case "ml", "mli", "ocaml": .ocaml
        case "clj", "cljs", "cljc", "edn", "clojure": .clojure
        case "lisp", "lsp", "el", "scm", "ss", "rkt": .lisp
        case "jl", "julia": .julia
        case "zig": .zig
        case "s", "asm", "nasm": .assembly
        case "f", "for", "f90", "f95", "f03", "f08", "fortran": .fortran
        case "sol", "solidity": .solidity
        case "html", "htm", "xhtml": .html
        case "xml", "xsd", "xsl", "xslt", "xaml": .xml
        case "css", "scss", "sass", "less": .css
        case "vue": .vue
        case "svelte": .svelte
        case "json", "jsonc", "json5", "jsonl", "ndjson": .json
        case "yaml", "yml": .yaml
        case "toml": .toml
        case "graphql", "gql", "graphqls": .graphql
        case "proto": .protobuf
        case "mk", "mak": .make
        case "cmake": .cmake
        case "dockerfile", "containerfile": .dockerfile
        case "bzl", "bazel", "star": .starlark
        case "tf", "tfvars", "hcl": .terraform
        case "nix": .nix
        default: nil
        }
    }
}

// MARK: - Smart Group Bitmask & Pinyin Search Index (`CLP-P0-02`)

/// Stable bitmask persisted in SQLite `assets.smart_group_mask` for O(1) aggregate counts & SQL-pushed filtering.
/// (`Today` is time-relative and evaluated directly in SQL against `updated_at >= startOfToday`.)
public enum AssetSmartGroupMask {
    public static let code: Int = 1 << 0
    public static let color: Int = 1 << 1
    public static let link: Int = 1 << 2
    public static let email: Int = 1 << 3

    private static let emailRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#
    )

    private static let htmlSourceRegex = try? NSRegularExpression(
        pattern: #"(?is)^(?:<!--(?:(?!-->).)*-->\s*)*+(?:<!doctype\s+html(?=\s|>)|<html(?:\s|>)|<(body|head|title|div|span|p|a|h[1-6]|section|article|main|nav|header|footer|form|button|table|ul|ol|li|pre|code|script|style|template)(?:\s[^>]*)?>.*?</\1\s*>)"#
    )

    public static func containsEmail(in text: String) -> Bool {
        guard let regex = emailRegex, !text.isEmpty else { return false }
        let ns = text as NSString
        return regex.firstMatch(in: text, range: NSRange(location: 0, length: min(ns.length, 4096))) != nil
    }

    public static func looksLikeCode(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return false }
        if case .prettyJSON = AssetContextDetector.detect(in: trimmed) { return true }
        let codeSignals = [
            "func ", "struct ", "class ", "enum ", "protocol ", "import ",
            "const ", "let ", "var ", "return ", "def ", "async ", "await ",
            "SELECT ", "INSERT ", "UPDATE ", "CREATE TABLE", "=>", "->",
            "#!/", "```", "public ", "private ", "interface ", "package "
        ]
        var hits = 0
        for signal in codeSignals where trimmed.contains(signal) {
            hits += 1
            if hits >= 2 { return true }
        }
        let hasBraces = trimmed.contains("{") && trimmed.contains("}")
        let hasParensAndSemi = trimmed.contains("(") && trimmed.contains(")") && (trimmed.contains(";") || trimmed.contains(":"))
        if hits >= 1 && (hasBraces || hasParensAndSemi || trimmed.utf8.contains(where: { $0 == 0x0A || $0 == 0x0D })) {
            return true
        }
        return false
    }

    static func looksLikeHTMLSource(_ text: String) -> Bool {
        let content = text.drop(while: \.isWhitespace)
        guard content.first == "<", let htmlSourceRegex else { return false }
        let sample = String(content.prefix(16_384))
        return htmlSourceRegex.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample)) != nil
    }

    /// Computes the persisted content-based smart group bitmask for any `WeaveAsset` in a single pass.
    public static func compute(for asset: WeaveAsset) -> Int {
        var mask = 0
        if asset.kind == .link {
            mask |= link
        }
        if SourceCodeLanguage.infer(for: asset) != nil {
            mask |= code
        }
        guard let text = asset.readableText, !text.isEmpty else {
            return mask
        }
        switch AssetContextDetector.detect(in: text) {
        case .hexColor:
            mask |= color
        case .webURL:
            mask |= link
        case .prettyJSON, .none:
            break
        }
        if containsEmail(in: text) {
            mask |= email
        }
        if asset.kind == .text, looksLikeHTMLSource(text) || looksLikeCode(text) {
            mask |= code
        }
        return mask
    }
}

/// Pure-Foundation CJK → Pinyin index generator used by `SQLiteAssetRepository` so Pinyin initials (`zs`)
/// and full Pinyin (`zhishu`) queries execute directly in SQLite (`CLP-P0-02`).
public enum AssetPinyinIndex {
    private static let maxSampleLength = 512

    public static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
        }
    }

    /// Returns a space-delimited lowercase Pinyin string (`"<full> <initials> <syllables>"`) when `text`
    /// contains CJK characters, or `nil` for pure non-CJK text (zero index overhead).
    public static func searchString(for text: String) -> String? {
        guard containsCJK(text) else { return nil }
        let sample = String(text.prefix(maxSampleLength))
        var syllables: [String] = []
        var imeSyllables: [String] = []
        var hasUMLautVariant = false
        var initials: [Character] = []

        var idx = sample.startIndex
        while idx < sample.endIndex {
            let ch = sample[idx]
            let nextIdx = sample.index(after: idx)
            if isCJKCharacter(ch) {
                let (syllable, imeVariant) = latinSyllableVariants(for: String(ch))
                if let first = syllable.first {
                    syllables.append(syllable)
                    imeSyllables.append(imeVariant)
                    if imeVariant != syllable { hasUMLautVariant = true }
                    initials.append(first)
                }
                idx = nextIdx
            } else if isASCIIAlphanumeric(ch) {
                var endIdx = nextIdx
                while endIdx < sample.endIndex && isASCIIAlphanumeric(sample[endIdx]) {
                    endIdx = sample.index(after: endIdx)
                }
                let word = String(sample[idx..<endIdx]).lowercased()
                if let first = word.first {
                    syllables.append(word)
                    imeSyllables.append(word)
                    initials.append(first)
                }
                idx = endIdx
            } else {
                idx = nextIdx
            }
        }
        guard !syllables.isEmpty else { return nil }
        let suffixCap = min(syllables.count, 24)
        var tokens: [String] = []
        tokens.reserveCapacity(suffixCap * 3 + syllables.count)
        let full = syllables.joined()
        tokens.append(full)
        if suffixCap > 1 {
            for start in 1..<suffixCap {
                tokens.append(syllables[start..<suffixCap].joined())
            }
        }
        if hasUMLautVariant {
            tokens.append(imeSyllables.joined())
            if suffixCap > 1 {
                for start in 1..<suffixCap {
                    tokens.append(imeSyllables[start..<suffixCap].joined())
                }
            }
            tokens.append(contentsOf: imeSyllables)
        }
        let initialStr = String(initials)
        if !initialStr.isEmpty {
            tokens.append(initialStr)
            if initials.count > 2 {
                let initCap = min(initials.count, 24)
                for start in 1..<(initCap - 1) {
                    tokens.append(String(initials[start..<initCap]))
                }
            }
        }
        tokens.append(contentsOf: syllables)
        var seen = Set<String>()
        let unique = tokens.filter { !$0.isEmpty && seen.insert($0).inserted }
        return unique.joined(separator: " ")
    }

    private static func latinSyllableVariants(for singleHanzi: String) -> (standard: String, ime: String) {
        let mutable = NSMutableString(string: singleHanzi)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        let withDiacritics = (mutable as String).lowercased()
        let vMapped = withDiacritics
            .replacingOccurrences(of: "ǖ", with: "v")
            .replacingOccurrences(of: "ǘ", with: "v")
            .replacingOccurrences(of: "ǚ", with: "v")
            .replacingOccurrences(of: "ǜ", with: "v")
            .replacingOccurrences(of: "ü", with: "v")
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        let standard = (mutable as String)
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
        let imeMutable = NSMutableString(string: vMapped)
        CFStringTransform(imeMutable, nil, kCFStringTransformStripDiacritics, false)
        let ime = (imeMutable as String)
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
        return (standard, ime.isEmpty ? standard : ime)
    }

    private static func isASCIIAlphanumeric(_ ch: Character) -> Bool {
        ch.unicodeScalars.allSatisfy { $0.isASCII && CharacterSet.alphanumerics.contains($0) }
    }

    private static func isCJKCharacter(_ ch: Character) -> Bool {
        ch.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
        }
    }
}

// MARK: - Dynamic Snippet Template Variable Engine (`CLP-P1-02`)

/// Interactive placeholder field parsed from `{{input:Label}}` or `{{input:Label|Default}}`.
public struct SnippetTemplateField: Identifiable, Equatable, Hashable, Sendable {
    public let key: String
    public let label: String
    public let defaultValue: String

    public var id: String { key }

    public init(label: String, defaultValue: String = "") {
        let cleaned = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = cleaned
        self.key = cleaned.lowercased()
        self.defaultValue = defaultValue
    }
}

/// Pure-Foundation offline snippet variable expander (`CLP-P1-02`).
/// Supports `{{date}}`, `{{time}}`, `{{datetime}}`, `{{iso8601}}`, `{{uuid}}`, `{{clipboard}}`,
/// and interactive `{{input:Field}}` / `{{input:Field|Default}}` placeholders with zero Input Monitoring permission.
public enum ClipboardSnippetTemplateEngine {
    public static let quickInsertTokens: [String] = [
        "{{date}}",
        "{{time}}",
        "{{datetime}}",
        "{{uuid}}",
        "{{clipboard}}",
        "{{input:name}}"
    ]

    private static let placeholderRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\{\{\s*([^{}]+?)\s*\}\}"#
    )

    private static let builtInNames: Set<String> = [
        "date", "time", "datetime", "iso8601", "uuid", "clipboard"
    ]

    /// Fast predicate returning `true` when `text` contains at least one recognized dynamic variable or `{{input:...}}` field.
    public static func hasTemplateVariables(in text: String) -> Bool {
        guard text.contains("{{"), text.contains("}}"), let regex = placeholderRegex else { return false }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: min(ns.length, 65_536)))
        for match in matches where match.numberOfRanges >= 2 {
            let body = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if parseToken(body) != nil { return true }
        }
        return false
    }

    /// Extracts ordered, deduplicated interactive `{{input:...}}` fields in order of first appearance.
    public static func extractInputFields(from text: String) -> [SnippetTemplateField] {
        guard text.contains("{{"), text.contains("}}"), let regex = placeholderRegex else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: min(ns.length, 65_536)))
        var seen = Set<String>()
        var fields: [SnippetTemplateField] = []
        for match in matches where match.numberOfRanges >= 2 {
            let body = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if case .input(let field) = parseToken(body), seen.insert(field.key).inserted {
                fields.append(field)
            }
        }
        return fields
    }

    /// Expands all recognized variables and interactive fields in `template`.
    public static func render(
        _ template: String,
        inputs: [String: String] = [:],
        clipboardText: String? = nil,
        now: Date = Date(),
        calendar: Calendar = .current,
        uuidProvider: () -> String = { UUID().uuidString }
    ) -> String {
        guard template.contains("{{"), template.contains("}}"), let regex = placeholderRegex else {
            return template
        }
        let ns = template as NSString
        let matches = regex.matches(in: template, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return template }

        var normalizedInputs: [String: String] = [:]
        for (k, v) in inputs {
            normalizedInputs[k.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = v
        }

        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let dateStr = String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
        let timeStr = String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
        let dateTimeStr = "\(dateStr) \(timeStr)"
        lazy var isoStr: String = {
            let formatter = ISO8601DateFormatter()
            formatter.timeZone = calendar.timeZone
            return formatter.string(from: now)
        }()

        var output = ""
        output.reserveCapacity(template.count + 64)
        var cursor = 0
        for match in matches where match.numberOfRanges >= 2 {
            let fullRange = match.range(at: 0)
            let bodyRange = match.range(at: 1)
            if fullRange.location > cursor {
                output += ns.substring(with: NSRange(location: cursor, length: fullRange.location - cursor))
            }
            let body = ns.substring(with: bodyRange).trimmingCharacters(in: .whitespacesAndNewlines)
            if let token = parseToken(body) {
                switch token {
                case .date:
                    output += dateStr
                case .time:
                    output += timeStr
                case .datetime:
                    output += dateTimeStr
                case .iso8601:
                    output += isoStr
                case .uuid:
                    output += uuidProvider()
                case .clipboard:
                    output += clipboardText ?? ""
                case .input(let field):
                    output += normalizedInputs[field.key] ?? field.defaultValue
                }
            } else {
                // Leave unrecognized braces untouched (e.g. Mustache/Jinja/Go templates).
                output += ns.substring(with: fullRange)
            }
            cursor = fullRange.location + fullRange.length
        }
        if cursor < ns.length {
            output += ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
        }
        return output
    }

    private enum Token {
        case date
        case time
        case datetime
        case iso8601
        case uuid
        case clipboard
        case input(SnippetTemplateField)
    }

    private static func parseToken(_ rawBody: String) -> Token? {
        let lower = rawBody.lowercased()
        switch lower {
        case "date": return .date
        case "time": return .time
        case "datetime": return .datetime
        case "iso8601": return .iso8601
        case "uuid": return .uuid
        case "clipboard": return .clipboard
        default:
            guard lower.hasPrefix("input:") else { return nil }
            let remainder = String(rawBody.dropFirst(6))
            let parts = remainder.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let label = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { return nil }
            let defaultVal = parts.count > 1 ? String(parts[1]) : ""
            return .input(SnippetTemplateField(label: label, defaultValue: defaultVal))
        }
    }
}

public enum SourceFileReader {
    /// Reads a local regular file without following an unresolved final symlink or blocking on a replaced FIFO.
    /// External reference callers (`ThumbnailService`, `AssetWindowController`, `WeftSourceExcerptView`) first resolve
    /// and canonicalize safe user-selected targets via `PathSafetyGuard.validateIncomingFileURL(_:)`, then pass the
    /// resolved URL here so `rejectSymlinks: true`, `O_NOFOLLOW`, and `fstat(S_IFREG)` block TOCTOU swaps at open time.
    public static func readUTF8(at url: URL, byteLimit: Int, allowPrefix: Bool = false) -> String? {
        guard byteLimit > 0, byteLimit < Int.max,
              let data = readBytes(at: url, upTo: byteLimit + 1) else { return nil }
        if data.count <= byteLimit {
            guard !data.contains(0) else { return nil }
            return String(data: data, encoding: .utf8)
        }
        guard allowPrefix else { return nil }
        let prefix = data.prefix(byteLimit)
        guard !prefix.contains(0) else { return nil }
        // The preview limit can land in the middle of a UTF-8 scalar.
        for trailingBytes in 0..<min(4, prefix.count) {
            if let text = String(data: prefix.dropLast(trailingBytes), encoding: .utf8) {
                return text
            }
        }
        return nil
    }

    public static func isMPEGTransportStream(at url: URL) -> Bool {
        guard let sample = readBytes(at: url, upTo: 832) else { return false }
        // MPEG-TS and formats that add 4 bytes of timing or 16 bytes of error correction.
        for (offset, packetLength) in [(0, 188), (4, 192), (0, 192), (0, 204)] {
            guard sample.count >= offset + 3 * packetLength + 4 else { continue }
            if (0..<4).allSatisfy({ index in
                let start = offset + index * packetLength
                return sample[start] == 0x47 && sample[start + 3] & 0x30 != 0
            }) {
                return true
            }
        }
        return false
    }

    private static func readBytes(at url: URL, upTo byteCount: Int) -> Data? {
        guard case .success(let localURL) = PathSafetyGuard.validateIncomingFileURL(url, rejectSymlinks: true) else {
            return nil
        }
        let fd = localURL.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        }
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }

        var metadata = stat()
        guard fstat(fd, &metadata) == 0,
              (metadata.st_mode & S_IFMT) == S_IFREG else { return nil }
        do {
            return try handle.read(upToCount: byteCount) ?? Data()
        } catch {
            return nil
        }
    }
}
