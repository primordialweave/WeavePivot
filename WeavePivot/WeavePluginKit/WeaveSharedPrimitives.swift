import Foundation

/// Pure-Foundation language preference shared across `WeaveKernel`, `DesignSystem`, `Plugins`, and `App`.
public enum ShellLanguage: String, CaseIterable, Sendable {
    case system, en, zhHans
}

/// Pure-Foundation collection layout preference shared across Clipboard and Desk stores (`BKD-03`).
public enum CollectionViewMode: String, CaseIterable, Sendable {
    case grid
    case list
}

/// Backward-compatible alias for `CollectionViewMode`.
public typealias DeskViewMode = CollectionViewMode

/// Pure-Foundation RGBA color value with WCAG contrast math and color-string parsing.
/// Lives in `WeavePluginKit` so `WeaveKernel`, `WeaveServices`, and `DesignSystem` all depend downward.
public struct WeaveRGBA: Equatable, Sendable {
    public let red: UInt8, green: UInt8, blue: UInt8
    public let alpha: Double

    public init(hex: UInt32, alpha: Double = 1) {
        red = UInt8(hex >> 16 & 0xFF)
        green = UInt8(hex >> 8 & 0xFF)
        blue = UInt8(hex & 0xFF)
        self.alpha = alpha
    }

    public var hex: UInt32 { UInt32(red) << 16 | UInt32(green) << 8 | UInt32(blue) }

    /// WCAG 2 relative luminance of the opaque colour; alpha is not taken into account.
    public var relativeLuminance: Double {
        func linear(_ channel: UInt8) -> Double {
            let value = Double(channel) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG 2 contrast ratio, from 1 (identical) to 21 (black on white).
    public func contrastRatio(against other: WeaveRGBA) -> Double {
        let lighter = max(relativeLuminance, other.relativeLuminance)
        let darker = min(relativeLuminance, other.relativeLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    public var canonicalHexString: String {
        if alpha < 0.999 {
            let a = Int((min(1, max(0, alpha)) * 255.0).rounded())
            return String(format: "#%02X%02X%02X%02X", red, green, blue, a)
        }
        return String(format: "#%02X%02X%02X", red, green, blue)
    }

    /// Parses `#RGB`, `#RRGGBB`, `#RRGGBBAA`, `rgb(...)`, and `rgba(...)` literals.
    public static func parseColor(_ rawText: String) -> (normalized: String, rgba: WeaveRGBA)? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let hex = parseHexColor(trimmed) { return hex }
        return parseRGBFunctionColor(trimmed)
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
        if hexBody.count == 8 {
            let normalized = hexBody.uppercased()
            let rgbPart = String(normalized.prefix(6))
            let alphaPart = String(normalized.suffix(2))
            guard let rgbValue = UInt32(rgbPart, radix: 16),
                  let alphaByte = UInt32(alphaPart, radix: 16) else { return nil }
            let alpha = Double(alphaByte) / 255.0
            return ("#\(normalized)", WeaveRGBA(hex: rgbValue, alpha: alpha))
        }
        return nil
    }

    private static func parseRGBFunctionColor(_ text: String) -> (normalized: String, rgba: WeaveRGBA)? {
        let lower = text.lowercased()
        guard (lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(")), lower.hasSuffix(")") else {
            return nil
        }
        guard let open = lower.firstIndex(of: "("), let close = lower.lastIndex(of: ")") else {
            return nil
        }
        let body = lower[lower.index(after: open)..<close]
        let parts = body
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 3 || parts.count == 4,
              let r = Int(parts[0]), (0...255).contains(r),
              let g = Int(parts[1]), (0...255).contains(g),
              let b = Int(parts[2]), (0...255).contains(b) else {
            return nil
        }
        let alpha: Double
        if parts.count == 4 {
            guard let a = Double(parts[3]), (0.0...1.0).contains(a) else { return nil }
            alpha = a
        } else {
            alpha = 1.0
        }
        let rgbHex = (UInt32(r) << 16) | (UInt32(g) << 8) | UInt32(b)
        let rgba = WeaveRGBA(hex: rgbHex, alpha: alpha)
        return (rgba.canonicalHexString, rgba)
    }
}

/// SIG-06 ("Celadon Mist Shield"): fixed-length privacy mask that never leaks character counts.
public enum MistShieldMask {
    public static let fixedPlaceholder = "••••  ••••  ••••"
    public static let fixedSlotCount = 12

    /// Always returns the exact same placeholder string regardless of `rawText` length or contents.
    public static func maskedSummary(for rawText: String) -> String {
        _ = rawText
        return fixedPlaceholder
    }
}

/// Shared pure-Foundation formatting utilities for asset byte counts and relative timestamps (`BKD-03`).
public enum WeaveAssetFormatting {
    public static func formattedByteCount(_ byteCount: Int64) -> String {
        if byteCount < 1024 { return "\(byteCount) B" }
        if byteCount < 1024 * 1024 { return String(format: "%.1f KB", Double(byteCount) / 1024.0) }
        return String(format: "%.1f MB", Double(byteCount) / (1024.0 * 1024.0))
    }

    public static func relativeTimeLabel(
        for date: Date,
        now: Date = Date(),
        localize: ((String) -> String)? = nil
    ) -> String {
        let delta = max(0, Int(now.timeIntervalSince(date)))
        let resolve: (String, String) -> String = { key, fallback in
            guard let localize else { return fallback }
            let translated = localize(key)
            return translated == key ? fallback : translated
        }
        if delta < 60 { return resolve("time.relative.now", "Just now") }
        if delta < 3600 { return String(format: resolve("time.relative.minutes", "%dm ago"), delta / 60) }
        if delta < 86400 { return String(format: resolve("time.relative.hours", "%dh ago"), delta / 3600) }
        return String(format: resolve("time.relative.days", "%dd ago"), delta / 86400)
    }
}

/// Pure-Foundation image conversion format & options shared by `WeaveServices`, `WeaveKernel`, and `DesignSystem`.
public enum ImageOutputFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case png
    case jpeg
    case heic
    case tiff

    public var id: String { rawValue }

    public var fileExtension: String { rawValue }

    public var displayName: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .tiff: "TIFF"
        }
    }

    public var supportsLossyQuality: Bool {
        self == .jpeg || self == .heic
    }
}

public struct ImageConversionOptions: Sendable, Equatable {
    public var format: ImageOutputFormat
    public var compressionQuality: Double
    public var maxPixelDimension: Int?
    public var stripMetadata: Bool

    public init(
        format: ImageOutputFormat = .png,
        compressionQuality: Double = 0.85,
        maxPixelDimension: Int? = nil,
        stripMetadata: Bool = false
    ) {
        self.format = format
        self.compressionQuality = min(1.0, max(0.1, compressionQuality))
        self.maxPixelDimension = maxPixelDimension
        self.stripMetadata = stripMetadata
    }
}

// MARK: - General Application Preferences (ADR-027)

/// Default Hub module shown when opening the main workspace window.
public enum GeneralDefaultHubTab: String, CaseIterable, Codable, Sendable, Identifiable {
    case rememberLast
    case desk
    case clipboard
    case flow
    case captures
    case toolbox

    public var id: String { rawValue }
}

/// Host application presence policy controlling Dock visibility alongside Weave Island and Menu Bar.
public enum AppPresenceMode: String, CaseIterable, Codable, Sendable, Identifiable {
    /// `.accessory` — hides Dock icon, resident in Weave Island and Menu Bar only.
    case islandAndMenuBar
    /// `.regular` — standard macOS app with Dock icon, Menu Bar, and Weave Island.
    case dockAndMenuBar

    public var id: String { rawValue }
}

/// Multi-display placement policy when summoning the main Hub window.
public enum HubWindowTargetScreen: String, CaseIterable, Codable, Sendable, Identifiable {
    case mouseCursor
    case activeWindow
    case primaryDisplay

    public var id: String { rawValue }
}

/// macOS Spaces affinity policy for the main Hub window.
public enum HubWindowSpacesBehavior: String, CaseIterable, Codable, Sendable, Identifiable {
    case moveToActiveSpace
    case stayOnAssignedSpace

    public var id: String { rawValue }
}

/// Global trackpad haptic intensity profile across Hub, Island, and built-in plugins.
public enum GeneralHapticStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case off
    case gentle
    case crisp

    public var id: String { rawValue }
}

/// Pure-Foundation General application-level preferences (`ADR-027`, zero UI imports per `BKD-01`).
public struct GeneralPreferences: Codable, Sendable, Equatable {
    public var defaultHubTab: GeneralDefaultHubTab
    public var appPresenceMode: AppPresenceMode
    public var openHubWindowOnLaunch: Bool
    public var launchAtLoginEnabled: Bool
    public var hubTargetScreen: HubWindowTargetScreen
    public var hubSpacesBehavior: HubWindowSpacesBehavior
    public var autoYieldHubOnExternalDrag: Bool
    public var autoHideHubOnFocusLoss: Bool
    public var hapticFeedbackStyle: GeneralHapticStyle
    public var soundEffectsEnabled: Bool
    public var automaticallyChecksForUpdates: Bool
    public var confirmBeforeQuit: Bool

    enum CodingKeys: String, CodingKey {
        case defaultHubTab
        case appPresenceMode
        case openHubWindowOnLaunch
        case launchAtLoginEnabled
        case hubTargetScreen
        case hubSpacesBehavior
        case autoYieldHubOnExternalDrag
        case autoHideHubOnFocusLoss
        case hapticFeedbackStyle
        case soundEffectsEnabled
        case automaticallyChecksForUpdates
        case confirmBeforeQuit
    }

    public init(
        defaultHubTab: GeneralDefaultHubTab = .rememberLast,
        appPresenceMode: AppPresenceMode = .islandAndMenuBar,
        openHubWindowOnLaunch: Bool = false,
        launchAtLoginEnabled: Bool = false,
        hubTargetScreen: HubWindowTargetScreen = .mouseCursor,
        hubSpacesBehavior: HubWindowSpacesBehavior = .moveToActiveSpace,
        autoYieldHubOnExternalDrag: Bool = false,
        autoHideHubOnFocusLoss: Bool = false,
        hapticFeedbackStyle: GeneralHapticStyle = .gentle,
        soundEffectsEnabled: Bool = true,
        automaticallyChecksForUpdates: Bool = false,
        confirmBeforeQuit: Bool = false
    ) {
        self.defaultHubTab = defaultHubTab
        self.appPresenceMode = appPresenceMode
        self.openHubWindowOnLaunch = openHubWindowOnLaunch
        self.launchAtLoginEnabled = launchAtLoginEnabled
        self.hubTargetScreen = hubTargetScreen
        self.hubSpacesBehavior = hubSpacesBehavior
        self.autoYieldHubOnExternalDrag = autoYieldHubOnExternalDrag
        self.autoHideHubOnFocusLoss = autoHideHubOnFocusLoss
        self.hapticFeedbackStyle = hapticFeedbackStyle
        self.soundEffectsEnabled = soundEffectsEnabled
        self.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        self.confirmBeforeQuit = confirmBeforeQuit
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.defaultHubTab = try container.decodeIfPresent(GeneralDefaultHubTab.self, forKey: .defaultHubTab) ?? .rememberLast
        self.appPresenceMode = try container.decodeIfPresent(AppPresenceMode.self, forKey: .appPresenceMode) ?? .islandAndMenuBar
        self.openHubWindowOnLaunch = try container.decodeIfPresent(Bool.self, forKey: .openHubWindowOnLaunch) ?? false
        self.launchAtLoginEnabled = try container.decodeIfPresent(Bool.self, forKey: .launchAtLoginEnabled) ?? false
        self.hubTargetScreen = try container.decodeIfPresent(HubWindowTargetScreen.self, forKey: .hubTargetScreen) ?? .mouseCursor
        self.hubSpacesBehavior = try container.decodeIfPresent(HubWindowSpacesBehavior.self, forKey: .hubSpacesBehavior) ?? .moveToActiveSpace
        self.autoYieldHubOnExternalDrag = try container.decodeIfPresent(Bool.self, forKey: .autoYieldHubOnExternalDrag) ?? false
        self.autoHideHubOnFocusLoss = try container.decodeIfPresent(Bool.self, forKey: .autoHideHubOnFocusLoss) ?? false
        self.hapticFeedbackStyle = try container.decodeIfPresent(GeneralHapticStyle.self, forKey: .hapticFeedbackStyle) ?? .gentle
        self.soundEffectsEnabled = try container.decodeIfPresent(Bool.self, forKey: .soundEffectsEnabled) ?? true
        self.automaticallyChecksForUpdates = try container.decodeIfPresent(Bool.self, forKey: .automaticallyChecksForUpdates) ?? false
        self.confirmBeforeQuit = try container.decodeIfPresent(Bool.self, forKey: .confirmBeforeQuit) ?? false
    }

    public static let defaults = GeneralPreferences()
}
