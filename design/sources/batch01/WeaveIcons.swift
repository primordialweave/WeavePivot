import AppKit
import SwiftUI

/// Place in the macOS target that owns the asset catalog. Requires macOS 11+.
@available(macOS 11.0, *)
enum WeaveIcons {
    /// Resolves a native name against the local macOS version before rendering.
    static func system(
        _ preferred: String,
        fallback: String,
        accessibilityDescription: String? = nil
    ) -> Image {
        for name in [preferred, fallback, "circle"] {
            if let image = NSImage(
                systemSymbolName: name,
                accessibilityDescription: accessibilityDescription
            ) {
                return Image(nsImage: image).renderingMode(.template)
            }
        }
        return Image(systemName: "circle")
    }

    /// Load a custom drawing after adding the included asset catalog to the target.
    /// The default is the app bundle. For an SPM target, pass Bundle.module as appropriate.
    static func feature(_ assetName: String, bundle: Bundle = .main) -> Image {
        Image(assetName, bundle: bundle).renderingMode(.template)
    }
}

/// Usage inside an existing toolbar or button layout:
/// WeaveIcons.system("camera", fallback: "photo")
///     .font(.system(size: 16, weight: .regular))
/// WeaveIcons.feature("wp-icon-island-hub")
///     .resizable()
///     .scaledToFit()
///     .frame(width: 20, height: 20)
/// Use the surrounding Button or Label to provide the localized accessibility name.
