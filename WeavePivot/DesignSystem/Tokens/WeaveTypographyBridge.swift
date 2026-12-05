#if DEBUG || WEAVE_DEV_UI
import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Platform font bridge for `WeaveTypography` (DESIGN_SYSTEM.md section 4).
/// Uses system native PingFang SC / SF Pro / SF Mono exclusively — no bundled font files (ADR-010).
extension WeaveTypography.Weight {
    public var nsFontWeight: NSFont.Weight {
        switch self {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        }
    }

    public var swiftUIWeight: Font.Weight {
        switch self {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        }
    }
}

extension WeaveTypography {
    public var nsFont: NSFont {
        let m = metrics
        if m.monospaced {
            return .monospacedSystemFont(ofSize: CGFloat(m.size), weight: m.weight.nsFontWeight)
        }
        return .systemFont(ofSize: CGFloat(m.size), weight: m.weight.nsFontWeight)
    }

    /// Fixed-width digits variant for counters, file sizes, percentages, and timestamps.
    public var monospacedDigitNSFont: NSFont {
        let m = metrics
        if m.monospaced {
            return nsFont
        }
        return .monospacedDigitSystemFont(ofSize: CGFloat(m.size), weight: m.weight.nsFontWeight)
    }

    public var font: Font {
        let m = metrics
        return .system(
            size: CGFloat(m.size),
            weight: m.weight.swiftUIWeight,
            design: m.monospaced ? .monospaced : .default
        )
    }

    /// SwiftUI font with tabular (monospaced) digits enabled.
    public var monospacedDigitFont: Font {
        font.monospacedDigit()
    }

    /// Extra line spacing (`lineHeight - size`) derived from the token metrics.
    public var lineSpacing: CGFloat {
        let m = metrics
        return max(0, CGFloat(m.lineHeight - m.size))
    }
}
#endif
