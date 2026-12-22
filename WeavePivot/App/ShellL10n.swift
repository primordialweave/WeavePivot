import Foundation
import WeavePluginKit

enum ShellL10n {
    private static let pluginTablePrefixes = [
        "clipboard.", "desk.", "plugin.",
    ]

    /// Routes localization keys to their domain String Catalog (`*.xcstrings`) in O(1)
    /// while falling back to the default `Localizable` table if a key is not found there.
    static func tableName(for key: String) -> String? {
        if key.hasPrefix("settings.") || key.hasPrefix("onboarding.") { return "Settings" }
        if key.hasPrefix("toolbox.") { return "Toolbox" }
        if key.hasPrefix("gallery.") { return "Gallery" }
        if key.hasPrefix("flow.") { return "Flow" }
        if key.hasPrefix("zhiwei.") { return "Zhiwei" }
        if key.hasPrefix("media.") { return "Media" }
        if key.hasPrefix("calendar.") { return "Calendar" }
        if key.hasPrefix("capture.") { return "Capture" }
        for prefix in pluginTablePrefixes where key.hasPrefix(prefix) {
            return "Plugins"
        }
        return nil
    }

    static func text(_ key: String, language: ShellLanguage) -> String {
        let code: String?
        switch language {
        case .system: code = nil
        case .en: code = "en"
        case .zhHans: code = "zh-Hans"
        }
        let bundle = code.flatMap { Bundle.main.path(forResource: $0, ofType: "lproj") }.flatMap(Bundle.init(path:)) ?? .main
        if let table = tableName(for: key) {
            let sentinel = "\u{0000}__WEAVE_MISSING__\u{0000}"
            let resolved = bundle.localizedString(forKey: key, value: sentinel, table: table)
            if resolved != sentinel {
                return resolved
            }
        }
        return NSLocalizedString(key, bundle: bundle, comment: "Native shell")
    }
}
