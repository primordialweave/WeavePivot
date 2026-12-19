import Foundation
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

#if DEBUG || WEAVE_DEV_UI
/// Legacy dev/gallery alias; production views use `JadeSearchDebouncer`.
public typealias WeaveSearchDebouncer = JadeSearchDebouncer

/// Prototype-aligned search capsule (`PROTO-DESK-01` / `PROTO-ISL-01`).
/// Supports both Hub light/dark mode and crisp `darkObsidian` mode inside Weave Island (avoiding foggy light glass on `#0B1714`).
public struct WeaveSearchField: View {
    public enum Presentation { case standard, jade }

    @Binding private var query: String
    private let placeholder: String
    private let clearAccessibilityLabel: String
    private let noResultsMessage: String?
    private let shortcutBadge: String?
    private let darkObsidian: Bool
    private let presentation: Presentation
    private let externalFocus: FocusState<Bool>.Binding?
    private let onDebouncedChange: @MainActor (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var localFocused: Bool
    @State private var appKitFocused: Bool = false
    @State private var debouncer = WeaveSearchDebouncer()

    public init(
        query: Binding<String>,
        placeholder: String,
        clearAccessibilityLabel: String,
        noResultsMessage: String? = nil,
        shortcutBadge: String? = nil,
        darkObsidian: Bool = false,
        focus: FocusState<Bool>.Binding? = nil,
        presentation: Presentation = .standard,
        onDebouncedChange: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self._query = query
        self.placeholder = placeholder
        self.clearAccessibilityLabel = clearAccessibilityLabel
        self.noResultsMessage = noResultsMessage
        self.shortcutBadge = shortcutBadge
        self.darkObsidian = darkObsidian
        self.presentation = presentation
        self.externalFocus = focus
        self.onDebouncedChange = onDebouncedChange
    }

    private var isFocusedBinding: FocusState<Bool>.Binding {
        externalFocus ?? $localFocused
    }

    private var isCurrentlyFocused: Bool {
        (externalFocus?.wrappedValue ?? localFocused) || appKitFocused
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.xxs.rawValue)) {
            if presentation == .jade {
                JadeSearchCapsule(hasQuery: !query.isEmpty, focused: isCurrentlyFocused,
                                  clearLabel: clearAccessibilityLabel, shortcut: shortcutBadge,
                                  clear: { query = "" }) { editor }
                    .contentShape(Capsule())
                    .onTapGesture {
                        isFocusedBinding.wrappedValue = true
                    }
            } else {
                standardCapsule
            }

            if let noResultsMessage, !query.isEmpty {
                Text(noResultsMessage)
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(darkObsidian ? Color.white.opacity(0.68) : JadePalette.secondaryInk)
                    .padding(.horizontal, CGFloat(WeaveSpacing.xs.rawValue))
            }
        }
    }

    private var editor: some View {
        TextField(placeholder, text: $query)
            .textFieldStyle(.plain)
            .focusEffectDisabled()
            .font(presentation == .jade ? JadeTypography.caption : WeaveTypography.caption.font)
            .foregroundStyle(presentation == .jade ? JadePalette.ink : (darkObsidian ? Color.white : JadePalette.ink))
            .focused(isFocusedBinding)
            .onChange(of: query) { _, newValue in
                if newValue.isEmpty {
                    debouncer.flushImmediately("", onCommit: onDebouncedChange)
                } else {
                    debouncer.submit(newValue, onCommit: onDebouncedChange)
                }
            }
    }

    private var standardCapsule: some View {
        HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
            JadeIcon(
                name: .search,
                size: 13.5,
                style: .engraved,
                monochromeColor: darkObsidian
                    ? Color.white.opacity(isCurrentlyFocused ? 0.92 : 0.62)
                    : (isCurrentlyFocused ? JadePalette.ink : JadePalette.secondaryInk)
            )

            editor

            if !query.isEmpty {
                Button {
                    query = ""
                    debouncer.flushImmediately("", onCommit: onDebouncedChange)
                } label: {
                    JadeIcon(
                        name: .xmark,
                        size: 12,
                        style: .engraved,
                        monochromeColor: darkObsidian ? Color.white.opacity(0.75) : JadePalette.muted
                    )
                    .frame(width: 22, height: 22)
                }
                .buttonStyle(JadePressableStyle(scale: 0.94))
                .jadeTooltip(clearAccessibilityLabel, icon: .xmark)
                .accessibilityLabel(clearAccessibilityLabel)
            } else if let shortcutBadge, !isCurrentlyFocused {
                WeaveKeycapBadge(shortcutBadge, tone: darkObsidian ? .onDark : .standard)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 30)
        .background {
            ZStack {
                JadeTextFocusTracker(isFocused: $appKitFocused)
                if darkObsidian {
                    Capsule()
                        .fill(Color.white.opacity(isCurrentlyFocused ? 0.11 : 0.08))
                        .overlay(
                            Capsule().strokeBorder(
                                isCurrentlyFocused ? WeaveColorToken.jadePrimary.color : Color.white.opacity(0.14),
                                lineWidth: isCurrentlyFocused ? 1.5 : 0.75
                            )
                        )
                } else {
                    Capsule()
                        .fill(WeaveColorToken.surfaceCard.color)
                        .overlay(
                            Capsule().strokeBorder(
                                isCurrentlyFocused ? WeaveColorToken.borderJadeFocus.color : WeaveColorToken.borderSoft.color,
                                lineWidth: isCurrentlyFocused ? 1.5 : 0.75
                            )
                        )
                }
            }
        }
        .contentShape(Capsule())
        .onTapGesture {
            isFocusedBinding.wrappedValue = true
        }
        .jadeCursor(.text)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isCurrentlyFocused)
    }
}
#endif

/// One visual treatment for the SwiftUI search editor and the toolbar's AppKit responder.
public struct JadeSearchCapsule<Editor: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAccentMaterial) private var accentMaterial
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
        let radius: CGFloat = 17
        let obsidianFocusColor = accentMaterial == .obsidianGold
            ? JadeObsidianPalette.champagne
            : JadeObsidianPalette.accentColor(for: accentMaterial)

        HStack(spacing: 7) {
            if isObsidianGold {
                JadeIcon(
                    name: .search,
                    size: 16.5,
                    style: .engraved,
                    monochromeColor: effectivelyFocused
                        ? obsidianFocusColor
                        : JadeObsidianPalette.secondaryInk.opacity(0.82)
                )
            } else {
                JadeIcon(name: .search, size: 19, style: .duoJade, active: effectivelyFocused)
            }
            editor()
            if hasQuery {
                JadeIconButton(icon: .xmark, title: clearLabel, size: 24, standAlone: false, action: clear)
            } else if let shortcut, !effectivelyFocused {
                JadeKeycapBadge(shortcut)
            }
        }
        .padding(.horizontal, 11)
        .frame(minHeight: 35)
        .background {
            ZStack {
                JadeTextFocusTracker(isFocused: $appKitFocused)
                if isObsidianGold {
                    let cornerRadius = min(20, max(6, radius * CGFloat(appearance.cornerSoftness.radiusMultiplier)))
                    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    let fill: Color = flat
                        ? (effectivelyFocused ? JadeObsidianPalette.tile : JadeObsidianPalette.wellTop)
                        : (effectivelyFocused ? JadeObsidianPalette.tileTranslucentHover : JadeObsidianPalette.wellTranslucent)
                    shape.fill(fill)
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
                    radius: radius,
                    highContrast: highContrast,
                    flat: flat,
                    focused: effectivelyFocused,
                    accentColor: obsidianFocusColor
                )
            }
        }
    }

    private func obsidianGoldBorder(
        radius: CGFloat,
        highContrast: Bool,
        flat: Bool,
        focused: Bool,
        accentColor: Color
    ) -> some View {
        let cornerRadius = min(20, max(6, radius * CGFloat(appearance.cornerSoftness.radiusMultiplier)))
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let rimColor: Color = if focused {
            accentColor.opacity(highContrast ? 1.0 : 0.92)
        } else if flat {
            JadeObsidianPalette.flatOpaqueBorder.opacity(highContrast ? 0.96 : 0.82)
        } else {
            JadeObsidianPalette.specularRim
        }
        let lineWidth: CGFloat = if focused {
            highContrast ? 2.0 : 1.15
        } else {
            flat ? 1.0 : 0.75
        }

        return shape
            .strokeBorder(rimColor, lineWidth: lineWidth)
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
public struct BatchActionItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    #if DEBUG || WEAVE_DEV_UI
    public let systemIcon: WeaveSystemIcon
    #endif
    let jadeIcon: JadeIconName
    public let variant: JadeButton.Variant
    public let isEnabled: Bool
    public let action: @MainActor () -> Void

    #if DEBUG || WEAVE_DEV_UI
    public init(
        id: String,
        title: String,
        systemIcon: WeaveSystemIcon,
        variant: JadeButton.Variant = .secondary,
        isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.systemIcon = systemIcon
        self.jadeIcon = systemIcon.jadeIcon
        self.variant = variant
        self.isEnabled = isEnabled
        self.action = action
    }
    #endif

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
        #if DEBUG || WEAVE_DEV_UI
        self.systemIcon = .clipboardCopy
        #endif
        self.jadeIcon = jadeIcon
        self.variant = variant
        self.isEnabled = isEnabled
        self.action = action
    }
}

public struct BatchActionMenu: Sendable {
    let title: String
    #if DEBUG || WEAVE_DEV_UI
    let systemIcon: WeaveSystemIcon
    #endif
    let jadeIconOverride: JadeIconName?
    let choices: [BatchActionItem]

    #if DEBUG || WEAVE_DEV_UI
    public init(title: String, systemIcon: WeaveSystemIcon, choices: [BatchActionItem]) {
        self.title = title
        self.systemIcon = systemIcon
        self.jadeIconOverride = nil
        self.choices = choices
    }
    #endif

    public init(title: String, jadeIcon: JadeIconName, choices: [BatchActionItem]) {
        self.title = title
        #if DEBUG || WEAVE_DEV_UI
        self.systemIcon = .clipboardCopy
        #endif
        self.jadeIconOverride = jadeIcon
        self.choices = choices
    }

    var resolvedJadeIcon: JadeIconName {
        if let jadeIconOverride { return jadeIconOverride }
        #if DEBUG || WEAVE_DEV_UI
        return systemIcon.jadeIcon
        #else
        return .clipboard
        #endif
    }
}

/// Layer 1 bottom floating Liquid Glass batch action island.
public struct BatchActionBar: View {
    private let selectedCount: Int
    private let selectedLabel: String
    private let actions: [BatchActionItem]
    private let additionalMenu: BatchActionMenu?
    private let overflowTitle: String?
    private let showsWhenEmpty: Bool

    public init(selectedCount: Int, selectedLabel: String, actions: [BatchActionItem]) {
        self.selectedCount = selectedCount
        self.selectedLabel = selectedLabel
        self.actions = actions
        self.additionalMenu = nil
        self.overflowTitle = nil
        self.showsWhenEmpty = false
    }

    public init(
        selectedCount: Int,
        selectedLabel: String,
        actions: [BatchActionItem],
        additionalMenu: BatchActionMenu? = nil,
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
        if let overflowTitle, selectedCount > 0 || showsWhenEmpty {
            JadeFloatingBar {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        selectionLabel
                        ForEach(actions) { item in
                            JadePill(item.title, icon: item.jadeIcon, emphasis: .regular, height: 30,
                                     horizontalPadding: 10, action: item.action)
                                .disabled(!item.isEnabled)
                        }
                        if let additionalMenu {
                            JadeCommandMenu(title: additionalMenu.title, icon: additionalMenu.resolvedJadeIcon, height: 30) {
                                menuEntries(additionalMenu.choices)
                            }
                            .disabled(!additionalMenu.choices.contains(where: \.isEnabled))
                        }
                    }.fixedSize()
                    HStack {
                        selectionLabel
                        Spacer(minLength: 4)
                        if let primary = actions.first {
                            JadeIconButton(icon: primary.jadeIcon, title: primary.title,
                                           size: 30, standAlone: false, action: primary.action)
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
                                        icon: additionalMenu.resolvedJadeIcon,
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
        } else if selectedCount > 0 {
            WeaveGlassGroup(spacing: 8) {
                HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                    HStack(spacing: 6) {
                        JadeCheckBadge(selected: true, size: 16)
                        Text(selectedLabel)
                            .font(WeaveTypography.caption.monospacedDigitFont.weight(.semibold))
                            .foregroundStyle(JadePalette.ink)
                    }

                    JadeDivider(orientation: .vertical)
                        .frame(height: 18)

                    ForEach(actions) { item in
                        JadeButton(
                            item.title,
                            jadeIcon: item.jadeIcon,
                            variant: item.variant,
                            surfaceStyle: .solid,
                            action: item.action
                        )
                        .disabled(!item.isEnabled)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .weaveGlassSurface(in: Capsule(), tinted: true, interactive: true)
                .shadow(color: Color.black.opacity(0.12), radius: 18, x: 0, y: 8)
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

    private func menuEntries(_ items: [BatchActionItem]) -> [JadeMenuEntry] {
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
