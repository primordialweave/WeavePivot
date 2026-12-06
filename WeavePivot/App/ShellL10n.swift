import Foundation
import WeavePluginKit

enum ShellL10n {
    static func text(_ key: String, language: ShellLanguage) -> String {
        let code: String?
        switch language {
        case .system: code = nil
        case .en: code = "en"
        case .zhHans: code = "zh-Hans"
        }
        let selected = code.flatMap { Bundle.main.path(forResource: $0, ofType: "lproj") }.flatMap(Bundle.init(path:))
        return NSLocalizedString(key, bundle: selected ?? .main, comment: "Native shell")
    }
}
