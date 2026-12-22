import Foundation
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

#if DEBUG || WEAVE_DEV_UI
/// Pure Jade debounced search field wrapping `JadeSearchCapsule` and `JadeSearchDebouncer`.
public struct JadeSearchField: View {
    @Binding private var query: String
    private let placeholder: String
    private let clearAccessibilityLabel: String
    private let noResultsMessage: String?
    private let shortcutBadge: String?
    private let externalFocus: FocusState<Bool>.Binding?
    private let onDebouncedChange: @MainActor (String) -> Void

    @FocusState private var localFocused: Bool
    @State private var debouncer = JadeSearchDebouncer()

    public init(
        query: Binding<String>,
        placeholder: String,
        clearAccessibilityLabel: String,
        noResultsMessage: String? = nil,
        shortcutBadge: String? = nil,
        focus: FocusState<Bool>.Binding? = nil,
        onDebouncedChange: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self._query = query
        self.placeholder = placeholder
        self.clearAccessibilityLabel = clearAccessibilityLabel
        self.noResultsMessage = noResultsMessage
        self.shortcutBadge = shortcutBadge
        self.externalFocus = focus
        self.onDebouncedChange = onDebouncedChange
    }

    private var isFocusedBinding: FocusState<Bool>.Binding {
        externalFocus ?? $localFocused
    }

    private var isCurrentlyFocused: Bool {
        externalFocus?.wrappedValue ?? localFocused
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xxs) {
            JadeSearchCapsule(
                hasQuery: !query.isEmpty,
                focused: isCurrentlyFocused,
                clearLabel: clearAccessibilityLabel,
                shortcut: shortcutBadge,
                clear: {
                    query = ""
                    debouncer.flushImmediately("", onCommit: onDebouncedChange)
                }
            ) {
                TextField(placeholder, text: $query)
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.ink)
                    .focused(isFocusedBinding)
                    .onChange(of: query) { _, newValue in
                        if newValue.isEmpty {
                            debouncer.flushImmediately("", onCommit: onDebouncedChange)
                        } else {
                            debouncer.submit(newValue, onCommit: onDebouncedChange)
                        }
                    }
            }
            .contentShape(Capsule())
            .onTapGesture {
                isFocusedBinding.wrappedValue = true
            }

            if let noResultsMessage, !query.isEmpty {
                Text(noResultsMessage)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .padding(.horizontal, JadeSpacing.xs)
            }
        }
    }
}
#endif

/// One visual treatment for the SwiftUI search editor and the toolbar's AppKit responder.
public struct JadeSearchCapsule<Editor: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.islandSurfaceStyle) private var islandSurfaceStyle
    @Environment(\.jadeAppearance) private var appearance
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var appKitFocused: Bool = false
    public let hasQuery: Bool
    public let focused: Bool
    public let clearLabel: String
    public let shortcut: String?
    public let showsFiligree: Bool
    public let clear: () -> Void
    @ViewBuilder public var editor: () -> Editor

    public init(
        hasQuery: Bool,
        focused: Bool,
        clearLabel: String,
        shortcut: String? = nil,
        showsFiligree: Bool = true,
        clear: @escaping () -> Void,
        @ViewBuilder editor: @escaping () -> Editor
    ) {
        self.hasQuery = hasQuery
        self.focused = focused
        self.clearLabel = clearLabel
        self.shortcut = shortcut
        self.showsFiligree = showsFiligree
        self.clear = clear
        self.editor = editor
    }

    public var body: some View {
        let highContrast = contrast == .increased
        let flat = forceOpaqueFallback || reduceTransparency || highContrast
        let isObsidianGold = surfacePalette == .obsidianGold
        let effectivelyFocused = focused || appKitFocused
        let radius: CGFloat = isObsidianGold ? 16 : 17
        let deckPalette = JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency,
            islandSurfaceStyle: islandSurfaceStyle
        )
        let obsidianFocusColor = deckPalette.accent

        HStack(spacing: isObsidianGold ? 8 : 7) {
            if isObsidianGold {
                JadeIcon(
                    name: .search,
                    size: 14.5,
                    style: .engraved,
                    monochromeColor: effectivelyFocused
                        ? obsidianFocusColor
                        : deckPalette.secondaryInk.opacity(0.76)
                )
            } else {
                JadeIcon(name: .search, size: 19, style: .duoJade, active: effectivelyFocused)
            }
            editor()
            if hasQuery {
                JadeIconButton(icon: .xmark, title: clearLabel, size: 22, standAlone: false, action: clear)
            } else if let shortcut, !effectivelyFocused {
                JadeKeycapBadge(shortcut)
            }
        }
        .padding(.horizontal, isObsidianGold ? 12 : 11)
        .frame(minHeight: isObsidianGold ? 32 : 35)
        .background {
            ZStack {
                JadeTextFocusTracker(isFocused: $appKitFocused)
                if isObsidianGold {
                    obsidianSearchFill(
                        flat: flat,
                        focused: effectivelyFocused,
                        palette: deckPalette
                    )
                }
            }
        }
        .modifier(
            JadeSearchCapsuleSurfaceModifier(
                isObsidianGold: isObsidianGold,
                radius: radius,
                focused: effectivelyFocused,
                showsFiligree: showsFiligree
            )
        )
        .jadeFocusRing(effectivelyFocused && !isObsidianGold, in: Capsule(), outset: 0)
        .jadeCursor(.text)
        .overlay {
            if isObsidianGold {
                obsidianGoldBorder(
                    highContrast: highContrast,
                    flat: flat,
                    focused: effectivelyFocused,
                    accentColor: obsidianFocusColor
                )
            }
        }
    }

    @ViewBuilder
    private func obsidianSearchFill(
        flat: Bool,
        focused: Bool,
        palette: JadeDeckPalette
    ) -> some View {
        let shape = Capsule(style: .continuous)
        if flat {
            shape.fill(focused ? Color(red: 0.12, green: 0.125, blue: 0.132) : palette.wellTop)
        } else {
            switch islandSurfaceStyle {
            case .obsidianGlass:
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.black.opacity(focused ? 0.36 : 0.24),
                            Color.white.opacity(focused ? 0.085 : 0.048)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            case .pureObsidian:
                shape.fill(
                    focused
                        ? Color(red: 0.095, green: 0.100, blue: 0.108)
                        : Color(red: 0.068, green: 0.072, blue: 0.078)
                )
            case .celadonLustre:
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.055, green: 0.135, blue: 0.122).opacity(focused ? 0.56 : 0.42),
                            Color(red: 0.075, green: 0.165, blue: 0.148).opacity(focused ? 0.44 : 0.30)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
    }

    private func obsidianGoldBorder(
        highContrast: Bool,
        flat: Bool,
        focused: Bool,
        accentColor: Color
    ) -> some View {
        let shape = Capsule(style: .continuous)
        let lineWidth: CGFloat = if focused {
            highContrast ? 1.8 : 1.05
        } else {
            flat ? 0.95 : 0.72
        }

        return Group {
            if focused {
                shape.strokeBorder(accentColor.opacity(highContrast ? 1.0 : 0.84), lineWidth: lineWidth)
            } else if flat {
                shape.strokeBorder(
                    JadeObsidianPalette.flatOpaqueBorder.opacity(highContrast ? 0.96 : 0.78),
                    lineWidth: lineWidth
                )
            } else {
                let topColor: Color = islandSurfaceStyle == .celadonLustre
                    ? accentColor.opacity(0.28)
                    : Color.white.opacity(islandSurfaceStyle == .pureObsidian ? 0.10 : 0.16)
                let bottomColor: Color = islandSurfaceStyle == .celadonLustre
                    ? Color.white.opacity(0.10)
                    : Color.white.opacity(islandSurfaceStyle == .pureObsidian ? 0.04 : 0.065)
                shape.strokeBorder(
                    LinearGradient(
                        colors: [topColor, bottomColor],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: lineWidth
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct JadeSearchCapsuleSurfaceModifier: ViewModifier {
    let isObsidianGold: Bool
    let radius: CGFloat
    let focused: Bool
    let showsFiligree: Bool

    func body(content: Content) -> some View {
        if isObsidianGold {
            content
        } else {
            content.jadeSurface(.inset, radius: radius, selected: focused, filigree: showsFiligree)
        }
    }
}

#if DEBUG || WEAVE_DEV_UI
public struct JadeBatchActionItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let jadeIcon: JadeIconName
    public let variant: JadeButton.Variant
    public let isEnabled: Bool
    public let action: @MainActor () -> Void

    public init(
        id: String,
        title: String,
        jadeIcon: JadeIconName,
        variant: JadeButton.Variant = .secondary,
        isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.jadeIcon = jadeIcon
        self.variant = variant
        self.isEnabled = isEnabled
        self.action = action
    }
}

public struct JadeBatchActionMenu: Sendable {
    let title: String
    let jadeIcon: JadeIconName
    let choices: [JadeBatchActionItem]

    public init(title: String, jadeIcon: JadeIconName, choices: [JadeBatchActionItem]) {
        self.title = title
        self.jadeIcon = jadeIcon
        self.choices = choices
    }
}

/// Layer 1 floating Liquid Celadon Glass batch action bar (`JadeFloatingBar`).
public struct JadeBatchActionBar: View {
    private let selectedCount: Int
    private let selectedLabel: String
    private let actions: [JadeBatchActionItem]
    private let additionalMenu: JadeBatchActionMenu?
    private let overflowTitle: String
    private let showsWhenEmpty: Bool

    public init(
        selectedCount: Int,
        selectedLabel: String,
        actions: [JadeBatchActionItem],
        additionalMenu: JadeBatchActionMenu? = nil,
        overflowTitle: String,
        showsWhenEmpty: Bool = false
    ) {
        self.selectedCount = selectedCount
        self.selectedLabel = selectedLabel
        self.actions = actions
        self.additionalMenu = additionalMenu
        self.overflowTitle = overflowTitle
        self.showsWhenEmpty = showsWhenEmpty
    }

    public var body: some View {
        if selectedCount > 0 || showsWhenEmpty {
            JadeFloatingBar {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        selectionLabel
                        ForEach(actions) { item in
                            JadePill(
                                item.title,
                                icon: item.jadeIcon,
                                emphasis: .regular,
                                height: 30,
                                horizontalPadding: 10,
                                action: item.action
                            )
                            .disabled(!item.isEnabled)
                        }
                        if let additionalMenu {
                            JadeCommandMenu(title: additionalMenu.title, icon: additionalMenu.jadeIcon, height: 30) {
                                menuEntries(additionalMenu.choices)
                            }
                            .disabled(!additionalMenu.choices.contains(where: \.isEnabled))
                        }
                    }
                    .fixedSize()

                    HStack {
                        selectionLabel
                        Spacer(minLength: 4)
                        if let primary = actions.first {
                            JadeIconButton(
                                icon: primary.jadeIcon,
                                title: primary.title,
                                size: 30,
                                standAlone: false,
                                action: primary.action
                            )
                            .disabled(!primary.isEnabled)
                            .accessibilityIdentifier("batchAction.primary." + primary.id)
                        }
                        if actions.count > 1 || additionalMenu != nil {
                            JadeCommandMenu(title: overflowTitle, icon: .more, height: 30) {
                                menuEntries(Array(actions.dropFirst()))
                                if let additionalMenu {
                                    JadeMenuEntry.divider(id: "batch.additional.divider")
                                    JadeMenuEntry.submenu(
                                        additionalMenu.title,
                                        id: "batch.additional.\(additionalMenu.title)",
                                        icon: additionalMenu.jadeIcon,
                                        enabled: additionalMenu.choices.contains(where: \.isEnabled),
                                        items: menuEntries(additionalMenu.choices)
                                    )
                                }
                            }
                            .accessibilityIdentifier("batchAction.overflow")
                        }
                    }
                }
            }
        }
    }

    private var selectionLabel: some View {
        HStack(spacing: 5) {
            JadeCheckBadge(selected: selectedCount > 0, size: 16)
            Text(selectedLabel)
                .lineLimit(1)
                .fixedSize()
        }
        .font(JadeTypography.captionMedium)
        .accessibilityElement(children: .combine)
    }

    private func menuEntries(_ items: [JadeBatchActionItem]) -> [JadeMenuEntry] {
        items.map { item in
            JadeMenuEntry.item(
                item.title,
                id: "batch.\(item.id)",
                icon: item.jadeIcon,
                role: item.variant == .destructive ? .destructive : .standard,
                enabled: item.isEnabled,
                action: item.action
            )
        }
    }
}
#endif
