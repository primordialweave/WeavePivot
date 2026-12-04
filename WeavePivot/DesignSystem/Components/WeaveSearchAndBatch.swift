import Foundation
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Pure 150 ms debouncer for `WeaveSearchField` & `SIG-03` (DESIGN_SYSTEM.md section 8, item 3).
@MainActor
public final class WeaveSearchDebouncer {
    public let delayNanoseconds: UInt64
    private var pendingTask: Task<Void, Never>?
    private var latestGeneration: UInt64 = 0
    public private(set) var committedQuery: String = ""

    public init(delayMilliseconds: UInt64 = 150) {
        self.delayNanoseconds = delayMilliseconds * 1_000_000
    }

    deinit {
        pendingTask?.cancel()
    }

    public func submit(_ query: String, onCommit: @escaping @MainActor (String) -> Void) {
        pendingTask?.cancel()
        latestGeneration &+= 1
        let expected = latestGeneration
        if delayNanoseconds == 0 {
            committedQuery = query
            onCommit(query)
            return
        }
        pendingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: self?.delayNanoseconds ?? 0)
            guard !Task.isCancelled, let self, self.latestGeneration == expected else { return }
            self.committedQuery = query
            onCommit(query)
        }
    }

    public func flushImmediately(_ query: String, onCommit: @escaping @MainActor (String) -> Void) {
        pendingTask?.cancel()
        latestGeneration &+= 1
        committedQuery = query
        onCommit(query)
    }

    public func cancel() {
        pendingTask?.cancel()
        latestGeneration &+= 1
    }
}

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
        externalFocus?.wrappedValue ?? localFocused
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.xxs.rawValue)) {
            if presentation == .jade {
                JadeSearchCapsule(hasQuery: !query.isEmpty, focused: isCurrentlyFocused,
                                  clearLabel: clearAccessibilityLabel, shortcut: shortcutBadge,
                                  clear: { query = "" }) { editor }
            } else {
                standardCapsule
            }

            if let noResultsMessage, !query.isEmpty {
                Text(noResultsMessage)
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(darkObsidian ? Color.white.opacity(0.68) : Color.secondary)
                    .padding(.horizontal, CGFloat(WeaveSpacing.xs.rawValue))
            }
        }
    }

    private var editor: some View {
        TextField(placeholder, text: $query)
            .textFieldStyle(.plain)
            .focusEffectDisabled()
            .font(presentation == .jade ? JadeTypography.caption : WeaveTypography.caption.font)
            .foregroundStyle(presentation == .jade ? JadePalette.ink : (darkObsidian ? Color.white : Color.primary))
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
                    : (isCurrentlyFocused ? Color.primary : Color.secondary)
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
            if darkObsidian {
                Capsule()
                    .fill(Color.white.opacity(isCurrentlyFocused ? 0.11 : 0.08))
                    .overlay(
                        Capsule().strokeBorder(
                            isCurrentlyFocused ? WeaveColorToken.jadePrimary.color : Color.white.opacity(0.14),
                            lineWidth: isCurrentlyFocused ? 1.25 : 0.75
                        )
                    )
            } else {
                Capsule()
                    .fill(WeaveColorToken.surfaceCard.color)
                    .overlay(
                        Capsule().strokeBorder(
                            isCurrentlyFocused ? WeaveColorToken.borderJadeFocus.color : WeaveColorToken.borderSoft.color,
                            lineWidth: isCurrentlyFocused ? 1.25 : 0.75
                        )
                    )
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isCurrentlyFocused)
    }
}

/// One visual treatment for the SwiftUI search editor and the toolbar's AppKit responder.
struct JadeSearchCapsule<Editor: View>: View {
    let hasQuery: Bool
    let focused: Bool
    let clearLabel: String
    let shortcut: String?
    let clear: () -> Void
    @ViewBuilder var editor: () -> Editor

    var body: some View {
        HStack(spacing: 7) {
            JadeIcon(name: .search, size: 19, style: .duoJade)
            editor()
            if hasQuery {
                JadeIconButton(icon: .xmark, title: clearLabel, size: 24, standAlone: false, action: clear)
            } else if let shortcut, !focused {
                WeaveKeycapBadge(shortcut)
            }
        }
        .padding(.horizontal, 11)
        .frame(minHeight: 35)
        .jadeSurface(.inset, radius: 18)
        .overlay {
            if focused {
                Capsule().strokeBorder(WeaveColorToken.borderJadeFocus.color, lineWidth: 1.5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

public struct BatchActionItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let systemIcon: WeaveSystemIcon
    let jadeIcon: JadeIconName
    public let variant: JadeButton.Variant
    public let isEnabled: Bool
    public let action: @MainActor () -> Void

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

    init(
        id: String,
        title: String,
        jadeIcon: JadeIconName,
        variant: JadeButton.Variant = .secondary,
        isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.systemIcon = .clipboardCopy
        self.jadeIcon = jadeIcon
        self.variant = variant
        self.isEnabled = isEnabled
        self.action = action
    }
}

public struct BatchActionMenu: Sendable {
    let title: String
    let systemIcon: WeaveSystemIcon
    let jadeIconOverride: JadeIconName?
    let choices: [BatchActionItem]

    public init(title: String, systemIcon: WeaveSystemIcon, choices: [BatchActionItem]) {
        self.title = title
        self.systemIcon = systemIcon
        self.jadeIconOverride = nil
        self.choices = choices
    }

    init(title: String, jadeIcon: JadeIconName, choices: [BatchActionItem]) {
        self.title = title
        self.systemIcon = .clipboardCopy
        self.jadeIconOverride = jadeIcon
        self.choices = choices
    }

    var resolvedJadeIcon: JadeIconName {
        jadeIconOverride ?? systemIcon.jadeIcon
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
                            .foregroundStyle(Color.primary)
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
