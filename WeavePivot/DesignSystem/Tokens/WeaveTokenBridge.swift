import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

#if DEBUG || WEAVE_DEV_UI
/// Platform side of the colour tokens.
extension WeaveColorToken {
    /// The fixed colour for one appearance and contrast setting.
    public func nsColor(_ appearance: WeaveAppearance, contrast: WeaveContrast) -> NSColor {
        if contrast == .increased, increasedContrastRule == .systemFocusIndicator { return .keyboardFocusIndicatorColor }
        let value = value(appearance, contrast: contrast)
        return NSColor(srgbRed: CGFloat(value.red) / 255, green: CGFloat(value.green) / 255, blue: CGFloat(value.blue) / 255, alpha: value.alpha)
    }

    /// Follows the appearance it is drawn in and the system Increase Contrast setting.
    /// The setting is read from NSWorkspace rather than from the appearance name: an appearance
    /// created by a high-contrast name reports the plain name while the setting is off, so the
    /// name cannot be relied on (measured on macOS 27.2.1).
    public var nsColor: NSColor {
        NSColor(name: NSColor.Name(rawValue)) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let increased = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            return self.nsColor(dark ? .dark : .light, contrast: increased ? .increased : .standard)
        }
    }

    public var color: Color { Color(nsColor: nsColor) }

    /// Resolves the solid glass fallback colour under Reduce Transparency / Increase Contrast.
    /// Enabling Reduce Transparency alone returns standard-contrast `surfacePanelSubtle`.
    public static func glassFallbackNSColor(
        _ appearance: WeaveAppearance,
        contrast: WeaveContrast,
        reduceTransparency: Bool
    ) -> NSColor {
        let resolved = glassSurfaceFallback(reduceTransparency: reduceTransparency, contrast: contrast)
        return resolved.fill.nsColor(appearance, contrast: contrast)
    }
}
#endif

extension WeaveRGBA {
    public var swiftUIColor: Color {
        Color(
            red: Double(red) / 255.0,
            green: Double(green) / 255.0,
            blue: Double(blue) / 255.0,
            opacity: alpha
        )
    }
}
