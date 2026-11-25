import Foundation

/// Semantic colour tokens of DESIGN_SYSTEM.md section 2.1, as pure values: no AppKit, no SwiftUI.
/// The platform bridge lives in WeaveTokenBridge.swift. Views never write hex values themselves.

public struct WeaveRGBA: Equatable, Sendable {
    public let red: UInt8, green: UInt8, blue: UInt8
    public let alpha: Double

    public init(hex: UInt32, alpha: Double = 1) {
        red = UInt8(hex >> 16 & 0xFF); green = UInt8(hex >> 8 & 0xFF); blue = UInt8(hex & 0xFF)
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
        let lighter = max(relativeLuminance, other.relativeLuminance), darker = min(relativeLuminance, other.relativeLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }
}

public enum WeaveAppearance: CaseIterable, Sendable { case light, dark }

/// `increased` is the system "Increase Contrast" setting.
public enum WeaveContrast: CaseIterable, Sendable { case standard, increased }

public enum WeaveColorToken: String, CaseIterable, Sendable {
    case jadePrimary = "color.jade.primary"
    case jadeHover = "color.jade.hover"
    case jadeDeep = "color.jade.deep"
    case jadeGlassTint = "color.jade.glassTint"
    case surfaceCanvas = "color.surface.canvas"
    case surfaceCard = "color.surface.card"
    case surfacePanelSubtle = "color.surface.panelSubtle"
    case surfaceNotchPure = "color.surface.notchPure"
    case borderSoft = "color.border.soft"
    case borderJadeFocus = "color.border.jadeFocus"
    case textPrimary = "color.text.primary"
    case textInkAccent = "color.text.inkAccent"
    case textSecondary = "color.text.secondary"
    case stateSuccess = "color.state.success"
    case stateWarning = "color.state.warning"
    case stateError = "color.state.error"
    case stateInfo = "color.state.info"
    case accentSeal = "color.accent.seal"

    /// What the fallback column of the specification gives for Increase Contrast.
    public enum IncreasedContrastRule: Sendable {
        case explicit                      // a light and a dark hex value
        case sameAsStandard                // no separate value; the state is also carried by an icon or label
        case systemFocusIndicator          // "system keyboard focus ring colour"
        case surfacePanelSubtleWithSoftBorder  // solid panelSubtle fill + 1pt border.soft replacement (ADR-003 2026-11-25)
    }

    private var table: (light: UInt32, dark: UInt32, increased: (light: UInt32, dark: UInt32)?, rule: IncreasedContrastRule) {
        switch self {
        case .jadePrimary: (0x67D0B1, 0x5AC4A5, (0x2F7E6A, 0x7CE0C2), .explicit)
        case .jadeHover: (0x4FB08E, 0x74DAC0, (0x256B59, 0x8EEAD0), .explicit)
        case .jadeDeep: (0x29705E, 0xA8EBD8, (0x173F35, 0xC6F5E7), .explicit)
        case .jadeGlassTint: (0x67D0B1, 0x4FB08E, nil, .surfacePanelSubtleWithSoftBorder)
        case .surfaceCanvas: (0xF7FAF8, 0x111716, (0xFFFFFF, 0x0D1211), .explicit)
        case .surfaceCard: (0xFFFFFF, 0x1A2321, (0xFFFFFF, 0x1E2826), .explicit)
        case .surfacePanelSubtle: (0xE6F2EE, 0x1F2D2A, (0xDCECE7, 0x263733), .explicit)
        case .surfaceNotchPure: (0x000000, 0x000000, (0x000000, 0x000000), .explicit)
        case .borderSoft: (0xC8D1D6, 0x2D3D39, (0x8A9995, 0x526863), .explicit)
        case .borderJadeFocus: (0x4FB08E, 0x67D0B1, nil, .systemFocusIndicator)
        case .textPrimary: (0x1F2D2A, 0xEDF6F0, (0x000000, 0xFFFFFF), .explicit)
        case .textInkAccent: (0x173F35, 0xD4EFE6, (0x0E2922, 0xFFFFFF), .explicit)
        case .textSecondary: (0x4F6966, 0x94ACA8, (0x3D524F, 0xC2D6D2), .explicit)
        case .stateSuccess: (0x34C759, 0x30D158, nil, .sameAsStandard)
        case .stateWarning: (0xFFB400, 0xFFD60A, nil, .sameAsStandard)
        case .stateError: (0xFF5F56, 0xFF6961, nil, .sameAsStandard)
        case .stateInfo: (0x6BA7FF, 0x70B0FF, nil, .sameAsStandard)
        case .accentSeal: (0xC83E37, 0xD9534C, nil, .sameAsStandard)
        }
    }

    public var increasedContrastRule: IncreasedContrastRule { table.rule }

    /// The fixed value for one appearance. Where the specification gives no Increase Contrast
    /// value, the standard one is returned; `increasedContrastRule` says why.
    public func value(_ appearance: WeaveAppearance, contrast: WeaveContrast = .standard) -> WeaveRGBA {
        if self == .jadeGlassTint && contrast == .increased {
            return WeaveColorToken.surfacePanelSubtle.value(appearance, contrast: .increased)
        }
        let entry = table
        let alpha: Double = self == .jadeGlassTint ? (appearance == .light ? 0.10 : 0.14) : 1
        if contrast == .increased, let increased = entry.increased {
            return WeaveRGBA(hex: appearance == .light ? increased.light : increased.dark, alpha: alpha)
        }
        return WeaveRGBA(hex: appearance == .light ? entry.light : entry.dark, alpha: alpha)
    }

    /// Resolves the glass surface fill and optional 1pt border under Reduce Transparency / Increase Contrast.
    /// Enabling Reduce Transparency alone only degrades glass layers to standard-contrast solid surfaces
    /// without forcing high-contrast text/surface values (ADR-003 2026-11-25 ruling).
    public static func glassSurfaceFallback(
        reduceTransparency: Bool,
        contrast: WeaveContrast
    ) -> (fill: WeaveColorToken, border: WeaveColorToken?) {
        if reduceTransparency || contrast == .increased {
            return (.surfacePanelSubtle, .borderSoft)
        }
        return (.jadeGlassTint, nil)
    }
}
