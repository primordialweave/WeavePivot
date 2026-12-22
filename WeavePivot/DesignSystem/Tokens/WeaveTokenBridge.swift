import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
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
