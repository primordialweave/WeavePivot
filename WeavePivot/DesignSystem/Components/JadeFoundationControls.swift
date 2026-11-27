import AppKit
import SwiftUI

struct JadeChoice<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    var detail = ""
    var enabled = true
}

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

struct JadeScopeCheckbox<ID: Hashable>: View {
    let title: String
    let scope: Set<ID>
    @Binding var selection: Set<ID>
    @Environment(\.jadeAccentMaterial) private var accent
    private var state: JadeSelectionScope.State { JadeSelectionScope.state(scope, selected: selection) }

    var body: some View {
        Button {
            selection = JadeSelectionScope.toggled(scope, selected: selection)
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    let shape = RoundedRectangle(cornerRadius: 6)
                    if state == .empty {
                        shape.fill(JadePalette.pearl).overlay { shape.strokeBorder(JadePalette.muted, lineWidth: 1) }
                    } else {
                        JadeGemSurface(shape: shape)
                        if state == .mixed {
                            Capsule().fill(accent.spec.foreground).frame(width: 11, height: 2)
                        } else {
                            JadeIcon(name: .check, size: 15, style: .engraved, monochromeColor: accent.spec.foreground)
                        }
                    }
                }.frame(width: 22, height: 22)
                Text(title)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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

struct JadeRadioChoices<ID: Hashable>: View {
    let label: String
    let choices: [JadeChoice<ID>]
    @Binding var selection: ID
    @FocusState private var focused: Bool
    @Environment(\.jadeAccentMaterial) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(choices) { choice in
                HStack(spacing: 8) {
                    ZStack {
                        Circle().strokeBorder(choice.id == selection ? accent.spec.deepEdge : JadePalette.muted, lineWidth: 1.3)
                        if choice.id == selection { JadeGemSurface(shape: Circle()).padding(4) }
                    }.frame(width: 18, height: 18)
                    Text(choice.title).font(JadeTypography.controlCompact)
                }
                .opacity(choice.enabled ? 1 : 0.48)
                .contentShape(Rectangle())
                .onTapGesture { if choice.enabled { selection = choice.id; focused = true } }
            }
        }
        .padding(5)
        .focusable().focused($focused)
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

struct JadeStableSegments<ID: Hashable>: View {
    let choices: [JadeChoice<ID>]
    @Binding var selection: ID
    var body: some View {
        JadeSegmentedControl(
            titles: choices.map(\.title),
            selection: Binding(get: { choices.firstIndex { $0.id == selection } ?? -1 }, set: {
                if choices.indices.contains($0), choices[$0].enabled { selection = choices[$0].id }
            }), style: .celadon, height: 30, fontSize: 13,
            disabledIndices: Set(choices.indices.filter { !choices[$0].enabled })
        )
    }
}

/// Short and searchable choice lists share a selected ID; distinct options can have the same title.
struct JadeChoicePicker<ID: Hashable>: View {
    let label: String
    let choices: [JadeChoice<ID>]
    @Binding var selection: ID?
    let placeholder: String
    var searchLabel: String?
    var clearLabel = ""
    var clearSelectionLabel: String?
    var emptyLabel = ""
    @State private var presented = false
    @State private var query = ""
    @State private var highlighted: ID?
    @FocusState private var triggerFocused: Bool
    @State private var searchFocused = false
    private var visible: [JadeChoice<ID>] {
        query.isEmpty ? choices : choices.filter { $0.title.localizedStandardContains(query) || $0.detail.localizedStandardContains(query) }
    }

    var body: some View {
        let selected = choices.first { $0.id == selection }
        Button {
            query = ""
            highlighted = selection
            presented = true
        } label: {
            HStack {
                Text(selected?.title ?? placeholder).font(JadeTypography.controlCompact)
                if let selected, !selected.detail.isEmpty {
                    Text(selected.detail).font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                }
                Spacer(minLength: 8)
                JadeIcon(name: .chevronDown, size: 15, style: .engraved, monochromeColor: JadePalette.muted)
            }
            .padding(.horizontal, 13).frame(minHeight: 36)
            .background { JadeStoneSurface(shape: Capsule(), material: .muttonFatWhite) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focused($triggerFocused)
        .accessibilityLabel(label)
        .accessibilityValue([selected?.title, selected?.detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .popover(isPresented: $presented) {
            VStack(alignment: .leading, spacing: 8) {
                if let searchLabel {
                    JadeSearchCapsule(hasQuery: !query.isEmpty, focused: searchFocused, clearLabel: clearLabel,
                                      shortcut: nil, clear: { query = "" }) {
                        JadeChoiceQueryEditor(query: $query, focused: $searchFocused, label: searchLabel,
                                              move: moveHighlight, submit: commitHighlighted, cancel: { presented = false })
                    }.frame(width: 235)
                    if visible.isEmpty { Text(emptyLabel).font(JadeTypography.caption).foregroundStyle(JadePalette.muted) }
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(visible) { choice in
                                JadeSelectableRow(choice.title, selected: choice.id == highlighted, height: 36, action: {
                                    choose(choice.id)
                                }, leading: {
                                    JadeIcon(name: selection == choice.id ? .checkCircle : .document, size: 19, style: .duoJade)
                                }, trailing: {
                                    Text(choice.detail).font(WeaveTypography.caption.font).foregroundStyle(JadePalette.muted)
                                })
                                .disabled(!choice.enabled)
                                .accessibilityAddTraits(choice.id == selection ? .isSelected : [])
                                .id(choice.id)
                            }
                        }
                    }
                    .frame(width: 235, height: min(210, CGFloat(visible.count) * 39))
                    .onChange(of: highlighted) { _, id in if let id { proxy.scrollTo(id) } }
                }
                if searchLabel != nil, selection != nil {
                    JadePill(clearSelectionLabel ?? clearLabel, icon: JadeIconName.broom, emphasis: .regular, height: 29) {
                        selection = nil
                        presented = false
                    }
                }
            }
            .padding(10)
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
        guard !JadeFoundationEditor.hasMarkedText,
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

struct JadeFoundationEditor: View {
    let title: String
    @Binding var value: String
    var placeholder = ""
    var multiline = false
    var readOnly = false
    var help = ""
    var focusRequest = 0
    var validate: (String) -> String? = { _ in nil }
    var onSubmit: () -> Void = {}
    @State private var error: String?
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled

    static var hasMarkedText: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(JadeTypography.captionMedium).foregroundStyle(JadePalette.secondaryInk)
            Group {
                if readOnly {
                    Text(verbatim: value).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                } else if multiline {
                    TextEditor(text: $value).scrollContentBackground(.hidden).frame(minHeight: 54)
                } else {
                    TextField(placeholder, text: $value).textFieldStyle(.plain)
                        .onSubmit { if validateValue() { onSubmit() } }
                }
            }
            .accessibilityLabel(title)
            .accessibilityHint(error ?? help)
            .font(JadeTypography.controlCompact).focused($focused)
            .padding(.horizontal, 11).padding(.vertical, 7)
            .frame(minHeight: 35).jadeSurface(.inset, radius: 11)
            .overlay {
                if error != nil || focused {
                    RoundedRectangle(cornerRadius: 11)
                        .strokeBorder(error != nil ? JadeMaterial.cinnabarRed.spec.deepEdge : WeaveColorToken.borderJadeFocus.color, lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
            .opacity(enabled ? 1 : 0.55)
            if let error { Text(error).font(WeaveTypography.caption.font).foregroundStyle(JadeMaterial.cinnabarRed.spec.deepEdge) }
            else if !help.isEmpty { Text(help).font(WeaveTypography.caption.font).foregroundStyle(JadePalette.muted) }
        }
        .onChange(of: focused) { was, now in if was && !now { _ = validateValue() } }
        .onChange(of: value) { _, _ in if error != nil && !Self.hasMarkedText { error = validate(value) } }
        .onChange(of: title) { _, _ in if error != nil && !Self.hasMarkedText { error = validate(value) } }
        .onChange(of: focusRequest) { _, _ in focused = true; _ = validateValue() }
    }

    private func validateValue() -> Bool {
        guard !Self.hasMarkedText else { return false }
        error = validate(value)
        return error == nil
    }
}

struct JadeIntegerScale {
    let range: ClosedRange<Int>
    let step: Int

    init(_ range: ClosedRange<Int>, step: Int) {
        precondition(step > 0)
        self.range = range
        self.step = step
    }

    func accepted(_ draft: String) -> Int? {
        guard let number = Int(draft.trimmingCharacters(in: .whitespaces)), range.contains(number),
              (number - range.lowerBound).isMultiple(of: step) else { return nil }
        return number
    }
}

struct JadePreciseNumber: View {
    let label: String
    @Binding var value: Int
    let scale: JadeIntegerScale
    let unit: String
    let minusLabel: String
    let plusLabel: String
    let invalidHint: String
    @State private var draft = ""
    @State private var invalid = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(label).font(JadeTypography.controlCompact)
                Spacer(minLength: 4)
                Button("−") { change(to: value - scale.step) }
                    .font(JadeTypography.control).frame(width: 29, height: 29)
                    .buttonStyle(.plain).jadeSurface(.inset, radius: 14)
                    .accessibilityLabel(minusLabel)
                    .disabled(value - scale.step < scale.range.lowerBound)
                TextField("", text: $draft).textFieldStyle(.plain).monospacedDigit()
                    .accessibilityLabel(label).accessibilityHint(invalidHint)
                    .focused($focused).frame(width: 42).multilineTextAlignment(.trailing)
                    .padding(6).jadeSurface(.inset, radius: 7)
                    .onSubmit { commit() }
                    .onExitCommand { draft = String(value); invalid = false; focused = false }
                Text(unit)
                JadeIconButton(icon: .plus, title: plusLabel) { change(to: value + scale.step) }
                    .disabled(value + scale.step > scale.range.upperBound)
            }
            if invalid { Text(invalidHint).font(WeaveTypography.caption.font).foregroundStyle(JadeMaterial.cinnabarRed.spec.deepEdge) }
            let steps = (scale.range.upperBound - scale.range.lowerBound) / scale.step
            JadeSlider(label: label, value: Binding(
                get: { Double(value - scale.range.lowerBound) / Double(scale.step) },
                set: { change(to: scale.range.lowerBound + Int($0.rounded()) * scale.step) }
            ), range: 0...Double(steps), display: "\(value)\(unit)")
        }
        .onAppear { draft = String(value) }
        .onChange(of: focused) { was, now in if was && !now { commit() } }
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
