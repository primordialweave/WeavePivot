#if DEBUG || WEAVE_DEV_UI
import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

struct JadeAssetTagDraft: Equatable {
    var input = ""
    var selectedTag: String?
    var highlightedSuggestion: String?
    var suggestionsDismissed = false

    var canonicalInput: String { WeaveAsset.normalizedTags([input]).first ?? "" }

    mutating func changeInput(_ newValue: String) {
        input = newValue
        selectedTag = nil
        highlightedSuggestion = nil
        suggestionsDismissed = false
    }

    mutating func commit(_ value: String, tags: inout [String]) {
        guard let tag = WeaveAsset.normalizedTags([value]).first else { return }
        if let existing = tags.first(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
            selectedTag = existing
        } else {
            tags.append(tag)
            selectedTag = nil
        }
        input = ""
        highlightedSuggestion = nil
        suggestionsDismissed = true
    }

    mutating func backspace(tags: inout [String]) -> Bool {
        guard input.isEmpty, let last = tags.last else { return false }
        if selectedTag == last {
            tags.removeLast()
            selectedTag = nil
        } else {
            selectedTag = last
        }
        return true
    }

    mutating func moveSuggestion(by offset: Int, choices: [String]) -> Bool {
        guard !choices.isEmpty else { return false }
        let current = highlightedSuggestion.flatMap { choices.firstIndex(of: $0) } ?? (offset > 0 ? -1 : choices.count)
        highlightedSuggestion = choices[min(max(current + offset, 0), choices.count - 1)]
        suggestionsDismissed = false
        return true
    }
}

private struct TagLineLayout: Layout {
    private func arrange(width: CGFloat, views: Subviews) -> ([CGPoint], CGSize) {
        var origins = [CGPoint]()
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0, used: CGFloat = 0
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += height + 6; height = 0 }
            origins.append(CGPoint(x: x, y: y))
            used = max(used, x + size.width)
            x += size.width + 6
            height = max(height, size.height)
        }
        return (origins, CGSize(width: used, height: y + height))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let size = arrange(width: proposal.width ?? .infinity, views: subviews).1
        return CGSize(width: proposal.width ?? size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let origins = arrange(width: bounds.width, views: subviews).0
        for (view, point) in zip(subviews, origins) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
}

public struct JadeAssetTagEditor: View {
    @Binding public var tags: [String]
    public let suggestions: [String]
    public let text: (String) -> String
    @State private var draft = JadeAssetTagDraft()

    public init(tags: Binding<[String]>, suggestions: [String], text: @escaping (String) -> String) {
        self._tags = tags
        self.suggestions = suggestions
        self.text = text
    }

    private var matching: [String] {
        WeaveAsset.normalizedTags(suggestions).filter { suggestion in
            !tags.contains(where: { $0.caseInsensitiveCompare(suggestion) == .orderedSame })
                && (draft.input.isEmpty || suggestion.localizedCaseInsensitiveContains(draft.input))
        }
    }

    @State private var isTagInputFocused: Bool = false

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        VStack(alignment: .leading, spacing: 9) {
            TagLineLayout {
                ForEach(tags, id: \.self) { tag in
                    JadeTagPill(title: tag, icon: .tag, emphasis: draft.selectedTag == tag ? .prominent : .soft) { remove(tag) }
                        .accessibilityRepresentation {
                            Button(String(format: text("gallery.asset.tag.remove"), tag)) { remove(tag) }
                                .accessibilityAddTraits(draft.selectedTag == tag ? .isSelected : [])
                        }
                }
                TagInput(
                    value: Binding(get: { draft.input }, set: { draft.changeInput($0) }),
                    isFocused: $isTagInputFocused,
                    label: text("gallery.asset.tag.input"),
                    handle: handleCommand
                )
                    .frame(width: 125, height: 28)
            }
            .padding(8)
            .background(JadeTextFocusTracker(isFocused: $isTagInputFocused))
            .jadeSurface(.inset, radius: 11, selected: isTagInputFocused)
            .jadeFocusRing(isTagInputFocused, in: shape, outset: 0)
            .jadeCursor(.text)

            if !draft.suggestionsDismissed, !matching.isEmpty {
                TagLineLayout {
                    ForEach(matching, id: \.self) { candidate in
                        JadePill(candidate, icon: JadeIconName.plus, selected: draft.highlightedSuggestion == candidate,
                                 height: 29, horizontalPadding: 9) {
                            draft.commit(candidate, tags: &tags)
                        }
                        .accessibilityAddTraits(draft.highlightedSuggestion == candidate ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func remove(_ tag: String) {
        tags.removeAll { $0 == tag }
        draft.selectedTag = nil
    }

    private func handleCommand(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            let tag = draft.highlightedSuggestion ?? draft.canonicalInput
            guard !tag.isEmpty else { return false }
            draft.commit(tag, tags: &tags)
            return true
        case #selector(NSResponder.deleteBackward(_:)):
            return draft.backspace(tags: &tags)
        case #selector(NSResponder.moveDown(_:)):
            return draft.moveSuggestion(by: 1, choices: matching)
        case #selector(NSResponder.moveUp(_:)):
            return draft.moveSuggestion(by: -1, choices: matching)
        case #selector(NSResponder.cancelOperation(_:)):
            guard !draft.suggestionsDismissed, !matching.isEmpty else { return false }
            draft.suggestionsDismissed = true
            draft.highlightedSuggestion = nil
            return true
        default:
            return false
        }
    }

    private struct TagInput: NSViewRepresentable {
        @Binding var value: String
        @Binding var isFocused: Bool
        let label: String
        let handle: (Selector) -> Bool

        func makeCoordinator() -> Coordinator { Coordinator(self) }
        func makeNSView(context: Context) -> NSTextField {
            let field = NSTextField()
            field.isBordered = false
            field.drawsBackground = false
            field.focusRingType = .none
            field.font = .systemFont(ofSize: 14)
            field.delegate = context.coordinator
            field.setAccessibilityIdentifier("gallery.asset.tag.input")
            return field
        }
        func updateNSView(_ field: NSTextField, context: Context) {
            context.coordinator.input = self
            field.placeholderString = label
            field.setAccessibilityLabel(label)
            if field.stringValue != value, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
                field.stringValue = value
            }
        }
        @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
            var input: TagInput
            init(_ input: TagInput) { self.input = input }
            func controlTextDidBeginEditing(_ note: Notification) {
                input.isFocused = true
            }
            func controlTextDidEndEditing(_ note: Notification) {
                input.isFocused = false
            }
            func controlTextDidChange(_ note: Notification) {
                if let field = note.object as? NSTextField { input.value = field.stringValue }
            }
            func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
                guard !textView.hasMarkedText() else { return false }
                return input.handle(selector)
            }
        }
    }
}
#endif
