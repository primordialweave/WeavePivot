import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif

/// Reusable Liquid-Glass Jade translation engine selector menu (`ADR-040`, `JUI-15`).
///
/// Shared via `WeaveMediaUI` (Layer 3b) so every translation surface — dialog, split reader,
/// Capture Studio, independent image editor, Jade Pinning 2.0, and Flow Studio — offers one-click
/// switching across all 5 engines with their dedicated Liquid-Glass Jade dynamic icons.
public struct JadeTranslationEngineMenu: View {
    private let selectedEngine: TranslationEngineID?
    private let followDefaultTitle: String?
    private let height: CGFloat
    private let iconOnly: Bool
    private let fullWidth: Bool
    private let localize: (String) -> String
    private let onSelectOptional: @MainActor (TranslationEngineID?) -> Void

    public init(
        selection: Binding<TranslationEngineID>,
        height: CGFloat = 28,
        iconOnly: Bool = false,
        fullWidth: Bool = false,
        localize: @escaping (String) -> String,
        onSelect: (@MainActor (TranslationEngineID) -> Void)? = nil
    ) {
        self.selectedEngine = selection.wrappedValue
        self.followDefaultTitle = nil
        self.height = height
        self.iconOnly = iconOnly
        self.fullWidth = fullWidth
        self.localize = localize
        self.onSelectOptional = { picked in
            guard let picked else { return }
            selection.wrappedValue = picked
            onSelect?(picked)
        }
    }

    public init(
        selection: TranslationEngineID,
        height: CGFloat = 28,
        iconOnly: Bool = false,
        fullWidth: Bool = false,
        localize: @escaping (String) -> String,
        onSelect: @escaping @MainActor (TranslationEngineID) -> Void
    ) {
        self.selectedEngine = selection
        self.followDefaultTitle = nil
        self.height = height
        self.iconOnly = iconOnly
        self.fullWidth = fullWidth
        self.localize = localize
        self.onSelectOptional = { picked in
            guard let picked else { return }
            onSelect(picked)
        }
    }

    public init(
        optionalSelection: TranslationEngineID?,
        followDefaultTitle: String,
        height: CGFloat = 30,
        iconOnly: Bool = false,
        fullWidth: Bool = false,
        localize: @escaping (String) -> String,
        onSelect: @escaping @MainActor (TranslationEngineID?) -> Void
    ) {
        self.selectedEngine = optionalSelection
        self.followDefaultTitle = followDefaultTitle
        self.height = height
        self.iconOnly = iconOnly
        self.fullWidth = fullWidth
        self.localize = localize
        self.onSelectOptional = onSelect
    }

    private var activeIcon: JadeIconName {
        if let selectedEngine {
            return JadeIconName.resolve(selectedEngine.iconName, fallback: .translateText)
        }
        return .translateText
    }

    private var activeTitle: String {
        if let selectedEngine {
            return localize(selectedEngine.displayNameKey)
        }
        return followDefaultTitle ?? localize(TranslationEngineID.appleOffline.displayNameKey)
    }

    public var body: some View {
        JadeCommandMenu(
            title: activeTitle,
            icon: activeIcon,
            material: .muttonFatWhite,
            height: height,
            fullWidth: fullWidth,
            iconOnly: iconOnly,
            useSemanticIconMaterial: true
        ) {
            if let followDefaultTitle {
                JadeMenuEntry.item(
                    followDefaultTitle,
                    id: "translate.engine.followDefault",
                    icon: .translateText,
                    selected: selectedEngine == nil
                ) {
                    onSelectOptional(nil)
                }
                JadeMenuEntry.divider(id: "translate.engine.defaultDivider")
            }
            ForEachEntries.build(
                selectedEngine: selectedEngine,
                localize: localize,
                onSelect: onSelectOptional
            )
        }
        .accessibilityIdentifier("translate.engine.picker")
    }
}

private enum ForEachEntries {
    @MainActor
    static func build(
        selectedEngine: TranslationEngineID?,
        localize: (String) -> String,
        onSelect: @escaping @MainActor (TranslationEngineID?) -> Void
    ) -> [JadeMenuEntry] {
        TranslationEngineID.allCases.map { engine in
            let icon = JadeIconName.resolve(engine.iconName, fallback: .translateText)
            return JadeMenuEntry.item(
                localize(engine.displayNameKey),
                id: "translate.engine.\(engine.rawValue)",
                icon: icon,
                selected: selectedEngine == engine
            ) {
                onSelect(engine)
            }
        }
    }
}
