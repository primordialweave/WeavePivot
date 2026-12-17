import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public struct JadeChoice<ID: Hashable>: Identifiable {
    public let id: ID
    public let title: String
    public var detail = ""
    public var enabled = true

    public init(id: ID, title: String, detail: String = "", enabled: Bool = true) {
        self.id = id
        self.title = title
        self.detail = detail
        self.enabled = enabled
    }
}

#if DEBUG || WEAVE_DEV_UI
enum JadeSelectionScope {
    enum State { case empty, mixed, all }

    static func state<ID: Hashable>(_ scope: Set<ID>, selected: Set<ID>) -> State {
        let count = scope.intersection(selected).count
        if count == 0 { return .empty }
        return count == scope.count ? .all : .mixed
    }

    static func toggled<ID: Hashable>(_ scope: Set<ID>, selected: Set<ID>) -> Set<ID> {
        state(scope, selected: selected) == .all ? selected.subtracting(scope) : selected.union(scope)
    }
}

public struct JadeScopeCheckbox<ID: Hashable>: View {
    public let title: String
    public let scope: Set<ID>
    @Binding public var selection: Set<ID>

    public init(title: String, scope: Set<ID>, selection: Binding<Set<ID>>) {
        self.title = title
        self.scope = scope
        self._selection = selection
    }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accent
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    private var state: JadeSelectionScope.State { JadeSelectionScope.state(scope, selected: selection) }

    public var body: some View {
        let isObsidian = surfacePalette == .obsidianGold
        let accentFG = isObsidian
            ? JadeObsidianPalette.obsidianGlyph
            : accent.resolvedSpec(for: colorScheme).foreground
        Button {
            withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                selection = JadeSelectionScope.toggled(scope, selected: selection)
            }
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    if state == .empty {
                        if isObsidian {
                            shape
                                .fill(JadeObsidianPalette.wellTop)
                                .overlay {
                                    shape.strokeBorder(JadeObsidianPalette.champagne.opacity(isHovered ? 0.56 : 0.36), lineWidth: 1)
                                }
                        } else {
                            shape
                                .fill(
                                    LinearGradient(
                                        colors: [JadePalette.recessedWell.opacity(0.65), JadePalette.milky],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay {
                                    shape.strokeBorder(JadePalette.deep.opacity(isHovered ? 0.52 : 0.32), lineWidth: 1)
                                }
                        }
                    } else {
                        JadeGemSurface(shape: shape, hovered: isHovered)
                        if state == .mixed {
                            Capsule()
                                .fill(accentFG)
                                .frame(width: 11.5, height: 2.4)
                        } else {
                            JadeIcon(
                                name: .check,
                                size: 15,
                                style: .engraved,
                                monochromeColor: accentFG,
                                strokeScale: 1.15
                            )
                        }
                    }
                }
                .frame(width: 22, height: 22)
                Text(title)
                    .font(JadeTypography.controlCompact)
                    .foregroundStyle(JadePalette.ink(for: surfacePalette))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .disabled(scope.isEmpty)
        .accessibilityRepresentation {
            Toggle(sources: Array(scope).map { id in
                Binding(get: { selection.contains(id) }, set: { enabled in
                    if enabled { selection.insert(id) } else { selection.remove(id) }
                })
            }, isOn: \.self) { Text(title) }
        }
    }
}

public struct JadeRadioChoices<ID: Hashable>: View {
    public let label: String
    public let choices: [JadeChoice<ID>]
    @Binding public var selection: ID

    public init(label: String, choices: [JadeChoice<ID>], selection: Binding<ID>) {
        self.label = label
        self.choices = choices
        self._selection = selection
    }
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accent
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredID: ID?

    public var body: some View {
        let isFocused = focused
        let isObsidian = surfacePalette == .obsidianGold
        let accentSpec = isObsidian ? JadeObsidianPalette.prominentGoldSpec : accent.resolvedSpec(for: colorScheme)
        VStack(alignment: .leading, spacing: 5) {
            ForEach(choices) { choice in
                let isSelected = choice.id == selection
                let isHovered = hoveredID == choice.id && choice.enabled
                HStack(spacing: 9) {
                    ZStack {
                        if isSelected {
                            JadeGemSurface(shape: Circle(), hovered: isHovered)
                            Circle()
                                .fill(accentSpec.foreground)
                                .frame(width: 7.5, height: 7.5)
                                .shadow(color: accentSpec.deepEdge.opacity(0.32), radius: 1, y: 0.5)
                        } else if isObsidian {
                            Circle()
                                .fill(JadeObsidianPalette.wellTop)
                                .overlay {
                                    Circle()
                                        .strokeBorder(JadeObsidianPalette.champagne.opacity(isHovered ? 0.56 : 0.36), lineWidth: 1)
                                }
                        } else {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [JadePalette.recessedWell.opacity(0.65), JadePalette.milky],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay {
                                    Circle()
                                        .strokeBorder(JadePalette.deep.opacity(isHovered ? 0.52 : 0.32), lineWidth: 1)
                                }
                        }
                    }
                    .frame(width: 20, height: 20)
                    Text(choice.title)
                        .font(JadeTypography.controlCompact)
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background {
                    if isHovered {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isObsidian ? JadeObsidianPalette.warmWashHover : JadePalette.celadonMist.opacity(0.55))
                    }
                }
                .opacity(choice.enabled ? 1 : 0.48)
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onHover { hovering in
                    if hovering, JadeScrollActivity.shared.isScrolling { return }
                    hoveredID = hovering ? choice.id : (hoveredID == choice.id ? nil : hoveredID)
                }
                .onTapGesture {
                    guard choice.enabled else { return }
                    withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                        selection = choice.id
                    }
                    focused = true
                }
            }
        }
        .padding(4)
        .focusable().focused($focused)
        .jadeFocusRing(isFocused, in: RoundedRectangle(cornerRadius: 10, style: .continuous), outset: 1)
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { key in
            let ids = choices.filter(\.enabled).map(\.id)
            guard !ids.isEmpty else { return .ignored }
            let direction = key.key == .upArrow || key.key == .leftArrow ? -1 : 1
            let index = ids.firstIndex(of: selection) ?? (direction > 0 ? -1 : 0)
            selection = ids[(index + ids.count + direction) % ids.count]
            return .handled
        }
        .accessibilityRepresentation {
            Picker(label, selection: $selection) {
                ForEach(choices) { Text($0.title).tag($0.id).disabled(!$0.enabled) }
            }.pickerStyle(.radioGroup)
        }
    }
}

public struct JadeStableSegments<ID: Hashable>: View {
    public let choices: [JadeChoice<ID>]
    @Binding public var selection: ID

    public init(choices: [JadeChoice<ID>], selection: Binding<ID>) {
        self.choices = choices
        self._selection = selection
    }

    public var body: some View {
        JadeSegmentedControl(
            titles: choices.map(\.title),
            selection: Binding(get: { choices.firstIndex { $0.id == selection } ?? -1 }, set: {
                if choices.indices.contains($0), choices[$0].enabled { selection = choices[$0].id }
            }), style: .celadon, height: 30, fontSize: 13,
            disabledIndices: Set(choices.indices.filter { !choices[$0].enabled })
        )
    }
}

#endif

@MainActor private var jadeFoundationEditorHasMarkedText: Bool {
    (NSApp?.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
}

/// Short and searchable choice lists share a selected ID; distinct options can have the same title.
public struct JadeChoicePicker<ID: Hashable>: View {
    public let label: String
    public let choices: [JadeChoice<ID>]
    @Binding public var selection: ID?
    public let placeholder: String
    public var searchLabel: String?
    public var clearLabel = ""
    public var clearSelectionLabel: String?
    public var emptyLabel = ""

    public init(
        label: String,
        choices: [JadeChoice<ID>],
        selection: Binding<ID?>,
        placeholder: String,
        searchLabel: String? = nil,
        clearLabel: String = "",
        clearSelectionLabel: String? = nil,
        emptyLabel: String = ""
    ) {
        self.label = label
        self.choices = choices
        self._selection = selection
        self.placeholder = placeholder
        self.searchLabel = searchLabel
        self.clearLabel = clearLabel
        self.clearSelectionLabel = clearSelectionLabel
        self.emptyLabel = emptyLabel
    }
    @State private var presented = false
    @State private var query = ""
    @State private var highlighted: ID?
    @State private var isHovered = false
    @FocusState private var triggerFocused: Bool
    @State private var searchFocused = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accent
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    private var visible: [JadeChoice<ID>] {
        query.isEmpty ? choices : choices.filter { $0.title.localizedStandardContains(query) || $0.detail.localizedStandardContains(query) }
    }

    public var body: some View {
        let selected = choices.first { $0.id == selection }
        let isTriggerFocused = triggerFocused
        let isObsidian = surfacePalette == .obsidianGold
        Button {
            query = ""
            highlighted = selection
            presented = true
        } label: {
            HStack(spacing: 6) {
                Text(selected?.title ?? placeholder)
                    .font(JadeTypography.controlCompact)
                    .foregroundStyle(selected == nil ? JadePalette.muted(for: surfacePalette) : JadePalette.ink(for: surfacePalette))
                    .lineLimit(1)
                if let selected, !selected.detail.isEmpty {
                    Text(selected.detail)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted(for: surfacePalette))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                JadeIcon(
                    name: .chevronDown,
                    size: 14.5,
                    style: .engraved,
                    monochromeColor: isObsidian ? JadeObsidianPalette.champagne : JadePalette.muted,
                    active: isHovered || presented
                )
            }
            .padding(.horizontal, 13)
            .frame(minHeight: 35)
            .background {
                if isObsidian {
                    JadeObsidianSculptedSurface(
                        shape: Capsule(),
                        tone: .regular,
                        hovered: isHovered || presented
                    )
                } else {
                    JadeStoneSurface(
                        shape: Capsule(),
                        material: .muttonFatWhite,
                        hovered: isHovered || presented,
                        elevation: 0.72
                    )
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .focused($triggerFocused)
        .jadeFocusRing(isTriggerFocused, in: Capsule())
        .accessibilityLabel(label)
        .accessibilityValue([selected?.title, selected?.detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .jadePopover(isPresented: $presented, edge: .bottom, colorScheme: isObsidian ? .dark : nil) {
            VStack(alignment: .leading, spacing: 8) {
                if let searchLabel {
                    JadeSearchCapsule(hasQuery: !query.isEmpty, focused: searchFocused, clearLabel: clearLabel,
                                      shortcut: nil, clear: { query = "" }) {
                        JadeChoiceQueryEditor(query: $query, focused: $searchFocused, label: searchLabel,
                                              move: moveHighlight, submit: commitHighlighted, cancel: { presented = false })
                    }.frame(width: 240)
                    if visible.isEmpty { Text(emptyLabel).font(JadeTypography.caption).foregroundStyle(JadePalette.muted(for: surfacePalette)) }
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 3) {
                            ForEach(visible) { choice in
                                let isChosen = selection == choice.id
                                JadeSelectableRow(choice.title, selected: choice.id == highlighted, height: 34, action: {
                                    choose(choice.id)
                                }, leading: {
                                    JadeIcon(
                                        name: .check,
                                        size: 14,
                                        style: .engraved,
                                        monochromeColor: isObsidian
                                            ? JadeObsidianPalette.champagneBright
                                            : accent.resolvedSoftSelectionSpec(for: colorScheme).foreground
                                    )
                                    .opacity(isChosen ? 1 : 0)
                                    .frame(width: 16)
                                }, trailing: {
                                    Text(choice.detail).font(JadeTypography.caption).foregroundStyle(JadePalette.muted(for: surfacePalette))
                                })
                                .disabled(!choice.enabled)
                                .accessibilityAddTraits(isChosen ? .isSelected : [])
                                .id(choice.id)
                            }
                        }
                    }
                    .frame(width: 240, height: min(210, CGFloat(visible.count) * 37))
                    .onChange(of: highlighted) { _, id in if let id { proxy.scrollTo(id) } }
                }
                if searchLabel != nil, selection != nil {
                    JadePill(clearSelectionLabel ?? clearLabel, icon: JadeIconName.xmark, emphasis: .regular, height: 29) {
                        selection = nil
                        presented = false
                    }
                }
            }
            .padding(10)
            .foregroundStyle(JadePalette.ink(for: surfacePalette))
            .onMoveCommand { direction in
                guard !searchFocused, direction == .down || direction == .up else { return }
                moveHighlight(direction == .down ? 1 : -1)
            }
            .onChange(of: query) { _, _ in highlighted = visible.first(where: \.enabled)?.id }
            .onExitCommand { presented = false }
        }
        .onChange(of: presented) { _, open in if !open { triggerFocused = true } }
    }

    private func choose(_ id: ID) { selection = id; presented = false }
    private func moveHighlight(_ offset: Int) {
        let ids = visible.filter(\.enabled).map(\.id)
        guard !ids.isEmpty else { return }
        let index = ids.firstIndex { $0 == highlighted } ?? (offset > 0 ? -1 : ids.count)
        highlighted = ids[max(0, min(ids.count - 1, index + offset))]
    }
    private func commitHighlighted() {
        guard !jadeFoundationEditorHasMarkedText,
              let choice = visible.first(where: { $0.enabled && $0.id == highlighted }) ?? visible.first(where: \.enabled) else { return }
        choose(choice.id)
    }
}

/// The field editor handles composition and ordinary text editing. Only choice-list commands
/// are intercepted, since AppKit consumes the arrow keys before SwiftUI's onMoveCommand.
struct JadeChoiceQueryEditor: NSViewRepresentable {
    @Binding var query: String
    @Binding var focused: Bool
    let label: String
    let move: (Int) -> Void
    let submit: () -> Void
    let cancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSTextField {
        let field = QueryField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14)
        field.textColor = NSColor(JadePalette.ink)
        field.delegate = context.coordinator
        return field
    }
    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.owner = self
        field.placeholderString = label
        field.setAccessibilityLabel(label)
        if field.stringValue != query, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.stringValue = query
        }
    }
    final class QueryField: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(self)
            }
        }
    }
    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var owner: JadeChoiceQueryEditor
        init(_ owner: JadeChoiceQueryEditor) { self.owner = owner }
        func controlTextDidBeginEditing(_ note: Notification) { owner.focused = true }
        func controlTextDidEndEditing(_ note: Notification) { owner.focused = false }
        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { owner.query = field.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch command {
            case #selector(NSResponder.moveDown(_:)): owner.move(1)
            case #selector(NSResponder.moveUp(_:)): owner.move(-1)
            case #selector(NSResponder.insertNewline(_:)): owner.submit()
            case #selector(NSResponder.cancelOperation(_:)): owner.cancel()
            default: return false
            }
            return true
        }
    }
}

#if DEBUG || WEAVE_DEV_UI
public struct JadeFoundationEditor: View {
    public let title: String
    @Binding public var value: String
    public var placeholder = ""
    public var multiline = false
    public var readOnly = false
    public var help = ""
    public var focusRequest = 0
    public var validate: (String) -> String? = { _ in nil }
    public var onSubmit: () -> Void = {}

    public init(
        title: String,
        value: Binding<String>,
        placeholder: String = "",
        multiline: Bool = false,
        readOnly: Bool = false,
        help: String = "",
        focusRequest: Int = 0,
        validate: @escaping (String) -> String? = { _ in nil },
        onSubmit: @escaping () -> Void = {}
    ) {
        self.title = title
        self._value = value
        self.placeholder = placeholder
        self.multiline = multiline
        self.readOnly = readOnly
        self.help = help
        self.focusRequest = focusRequest
        self.validate = validate
        self.onSubmit = onSubmit
    }
    @State private var error: String?
    @FocusState private var focused: Bool
    @State private var appKitFocused: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.isEnabled) private var enabled

    public static var hasMarkedText: Bool {
        jadeFoundationEditorHasMarkedText
    }

    public var body: some View {
        let isFocused = focused || appKitFocused
        let isObsidian = surfacePalette == .obsidianGold
        let fieldShape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(JadeTypography.captionMedium).foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
            editorContainer(isFocused: isFocused, fieldShape: fieldShape)
            editorFootnote(isObsidian: isObsidian)
        }
        .onChange(of: isFocused) { was, now in if was && !now { _ = validateValue() } }
        .onChange(of: value) { _, _ in if error != nil && !Self.hasMarkedText { error = validate(value) } }
        .onChange(of: title) { _, _ in if error != nil && !Self.hasMarkedText { error = validate(value) } }
        .onChange(of: focusRequest) { _, _ in focused = true; _ = validateValue() }
    }

    @ViewBuilder
    private func editorContainer(isFocused: Bool, fieldShape: RoundedRectangle) -> some View {
        HStack(alignment: multiline ? .top : .center, spacing: 6) {
            inputField
                .accessibilityLabel(title)
                .accessibilityHint(error ?? help)
                .font(JadeTypography.controlCompact)
                .focusEffectDisabled()
                .focused($focused)

            if error != nil, !multiline {
                JadeIcon(name: .errorCircle, size: 16, style: .relief, material: .cinnabarRed)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .frame(minHeight: 35)
        .background(JadeTextFocusTracker(isFocused: $appKitFocused))
        .jadeSurface(.inset, radius: 11, selected: isFocused && error == nil)
        .jadeFocusRing(isFocused && error == nil, in: fieldShape, outset: 0)
        .overlay {
            if error != nil {
                fieldShape
                    .strokeBorder(JadeMaterial.cinnabarRed.spec.deepEdge, lineWidth: 1.6)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(fieldShape)
        .onTapGesture {
            if !readOnly {
                focused = true
            }
        }
        .jadeCursor(readOnly ? .automatic : .text)
        .opacity(enabled ? 1 : 0.55)
    }

    @ViewBuilder
    private var inputField: some View {
        if readOnly {
            Text(verbatim: value)
                .foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if multiline {
            TextEditor(text: $value)
                .foregroundStyle(JadePalette.ink(for: surfacePalette))
                .scrollContentBackground(.hidden)
                .frame(minHeight: 54)
        } else {
            TextField(placeholder, text: $value)
                .textFieldStyle(.plain)
                .foregroundStyle(JadePalette.ink(for: surfacePalette))
                .onSubmit { if validateValue() { onSubmit() } }
        }
    }

    @ViewBuilder
    private func editorFootnote(isObsidian: Bool) -> some View {
        if let error {
            HStack(spacing: 5) {
                if multiline {
                    JadeIcon(name: .errorCircle, size: 14, style: .relief, material: .cinnabarRed)
                }
                Text(error)
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(isObsidian ? JadeObsidianPalette.cinnabar : JadeMaterial.destructiveForeground(for: colorScheme))
            }
        } else if !help.isEmpty {
            Text(help)
                .font(WeaveTypography.caption.font)
                .foregroundStyle(JadePalette.muted(for: surfacePalette))
        }
    }

    private func validateValue() -> Bool {
        guard !Self.hasMarkedText else { return false }
        error = validate(value)
        return error == nil
    }
}

public struct JadeIntegerScale {
    public let range: ClosedRange<Int>
    public let step: Int

    public init(_ range: ClosedRange<Int>, step: Int) {
        precondition(step > 0)
        self.range = range
        self.step = step
    }

    public func accepted(_ draft: String) -> Int? {
        guard let number = Int(draft.trimmingCharacters(in: .whitespaces)), range.contains(number),
              (number - range.lowerBound).isMultiple(of: step) else { return nil }
        return number
    }
}

public struct JadePreciseNumber: View {
    public let label: String
    @Binding public var value: Int
    public let scale: JadeIntegerScale
    public let unit: String
    public let minusLabel: String
    public let plusLabel: String
    public let invalidHint: String

    public init(
        label: String,
        value: Binding<Int>,
        scale: JadeIntegerScale,
        unit: String,
        minusLabel: String,
        plusLabel: String,
        invalidHint: String
    ) {
        self.label = label
        self._value = value
        self.scale = scale
        self.unit = unit
        self.minusLabel = minusLabel
        self.plusLabel = plusLabel
        self.invalidHint = invalidHint
    }
    @State private var draft = ""
    @State private var invalid = false
    @FocusState private var focused: Bool
    @State private var appKitFocused: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public var body: some View {
        let isFocused = focused || appKitFocused
        let isObsidian = surfacePalette == .obsidianGold
        let fieldShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(label)
                    .font(JadeTypography.controlCompact)
                    .foregroundStyle(JadePalette.ink(for: surfacePalette))
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    JadeIconButton(icon: .minus, title: minusLabel, size: 28, standAlone: false) {
                        change(to: value - scale.step)
                    }
                    .disabled(value - scale.step < scale.range.lowerBound)

                    HStack(spacing: 2) {
                        TextField("", text: $draft)
                            .textFieldStyle(.plain)
                            .font(JadeTypography.controlCompact.monospacedDigit())
                            .foregroundStyle(JadePalette.ink(for: surfacePalette))
                            .accessibilityLabel(label)
                            .accessibilityHint(invalidHint)
                            .focusEffectDisabled()
                            .focused($focused)
                            .frame(width: 38)
                            .multilineTextAlignment(.trailing)
                            .onSubmit { commit() }
                            .onExitCommand { draft = String(value); invalid = false; focused = false }
                        if !unit.isEmpty {
                            Text(unit)
                                .font(JadeTypography.captionMedium)
                                .foregroundStyle(JadePalette.muted(for: surfacePalette))
                        }
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 28)
                    .background {
                        ZStack {
                            JadeTextFocusTracker(isFocused: $appKitFocused)
                            fieldShape
                                .fill(isObsidian ? JadeObsidianPalette.wellBottom : JadePalette.milky.opacity(0.94))
                                .overlay {
                                    fieldShape
                                        .strokeBorder(
                                            invalid
                                                ? JadeMaterial.cinnabarRed.spec.deepEdge
                                                : (isObsidian ? JadeObsidianPalette.champagne.opacity(0.24) : JadePalette.deep.opacity(0.14)),
                                            lineWidth: invalid ? 1.5 : 0.8
                                        )
                                }
                        }
                    }
                    .jadeFocusRing(isFocused && !invalid, in: fieldShape, outset: 0)
                    .contentShape(fieldShape)
                    .onTapGesture { focused = true }
                    .jadeCursor(.text)

                    JadeIconButton(icon: .plus, title: plusLabel, size: 28, standAlone: false) {
                        change(to: value + scale.step)
                    }
                    .disabled(value + scale.step > scale.range.upperBound)
                }
                .padding(3)
                .jadeSurface(.inset, radius: 17)
            }
            if invalid {
                HStack(spacing: 5) {
                    JadeIcon(name: .errorCircle, size: 14, style: .relief, material: .cinnabarRed)
                    Text(invalidHint)
                        .font(WeaveTypography.caption.font)
                        .foregroundStyle(JadeMaterial.destructiveForeground(for: colorScheme))
                }
            }
            let steps = (scale.range.upperBound - scale.range.lowerBound) / scale.step
            JadeSlider(
                label: label,
                value: Binding(
                    get: { Double(value - scale.range.lowerBound) / Double(scale.step) },
                    set: { change(to: scale.range.lowerBound + Int($0.rounded()) * scale.step) }
                ),
                range: 0...Double(steps),
                display: "\(value)\(unit)",
                showsReadout: false
            )
        }
        .onAppear { draft = String(value) }
        .onChange(of: isFocused) { was, now in if was && !now { commit() } }
        .onChange(of: value) { _, number in draft = String(number); invalid = false }
    }

    private func change(to number: Int) {
        guard scale.range.contains(number) else { return }
        value = number
        draft = String(number)
        invalid = false
    }
    private func commit() {
        guard !JadeFoundationEditor.hasMarkedText else { return }
        if let number = scale.accepted(draft) { change(to: number) }
        else { invalid = true }
    }
}
#endif
