import Foundation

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

/// Pure Foundation detector inferring safe local micro-actions without network calls.
public enum AssetContextDetector {
    public static let maxJSONInspectionBytes = 65_536

    public static func detect(in rawText: String) -> AssetContextHint? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let hexResult = parseHexColor(trimmed) {
            return .hexColor(normalized: hexResult.normalized, rgba: hexResult.rgba)
        }

        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
            (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
           trimmed.utf8.count <= maxJSONInspectionBytes,
           let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data, options: []),
           JSONSerialization.isValidJSONObject(object),
           let formattedData = try? JSONSerialization.data(
               withJSONObject: object,
               options: [.prettyPrinted, .sortedKeys]
           ),
           let formatted = String(data: formattedData, encoding: .utf8) {
            return .prettyJSON(formatted: formatted)
        }

        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           url.host != nil {
            return .webURL(url)
        }

        return nil
    }

    public static func swiftUIColorSnippet(for rgba: WeaveRGBA) -> String {
        let r = Double(rgba.red) / 255.0
        let g = Double(rgba.green) / 255.0
        let b = Double(rgba.blue) / 255.0
        return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", r, g, b)
    }

    private static func parseHexColor(_ text: String) -> (normalized: String, rgba: WeaveRGBA)? {
        guard text.hasPrefix("#") else { return nil }
        let hexBody = String(text.dropFirst())
        guard hexBody.allSatisfy(\.isHexDigit) else { return nil }

        if hexBody.count == 3 {
            let expanded = hexBody.map { "\($0)\($0)" }.joined().uppercased()
            guard let value = UInt32(expanded, radix: 16) else { return nil }
            return ("#\(expanded)", WeaveRGBA(hex: value))
        }
        if hexBody.count == 6 {
            let normalized = hexBody.uppercased()
            guard let value = UInt32(normalized, radix: 16) else { return nil }
            return ("#\(normalized)", WeaveRGBA(hex: value))
        }
        return nil
    }
}
