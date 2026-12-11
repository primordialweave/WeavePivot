import AppKit
import SwiftUI

/// A borderless text editor for search capsules in non-activating panels.
/// Keeps AppKit's field editor for input-method composition while the capsule owns the visible treatment.
public struct JadeResponderSearchField: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let focusToken: UInt64
    let resetToken: UInt64
    let shouldHoldFocus: Bool
    let accentColor: NSColor
    let accessibilityID: String
    let onRequestFocus: @MainActor () -> Void
    let onMoveSelection: @MainActor (Int) -> Void
    let onSubmit: @MainActor () -> Void
    let onEscape: @MainActor () -> Void

    public init(
        placeholder: String,
        text: Binding<String>,
        focusToken: UInt64,
        resetToken: UInt64 = 0,
        shouldHoldFocus: Bool,
        accentColor: NSColor,
        accessibilityID: String,
        onRequestFocus: @escaping @MainActor () -> Void,
        onMoveSelection: @escaping @MainActor (Int) -> Void,
        onSubmit: @escaping @MainActor () -> Void,
        onEscape: @escaping @MainActor () -> Void
    ) {
        self.placeholder = placeholder
        _text = text
        self.focusToken = focusToken
        self.resetToken = resetToken
        self.shouldHoldFocus = shouldHoldFocus
        self.accentColor = accentColor
        self.accessibilityID = accessibilityID
        self.onRequestFocus = onRequestFocus
        self.onMoveSelection = onMoveSelection
        self.onSubmit = onSubmit
        self.onEscape = onEscape
    }

    public func makeCoordinator() -> Coordinator { Coordinator(self) }

    public func makeNSView(context: Context) -> NSTextField {
        let field = SearchField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.font = .systemFont(ofSize: 13, weight: .regular)
        field.textColor = .labelColor
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.commitAction(_:))
        field.setAccessibilityIdentifier(accessibilityID)
        return field
    }

    public func updateNSView(_ field: NSTextField, context: Context) {
        let coordinator = context.coordinator
        let queryChanged = coordinator.lastQuery != text
        let resetRequested = coordinator.editor.resetToken != resetToken
        coordinator.editor = self
        coordinator.lastQuery = text
        (field as? SearchField)?.onRequestFocus = onRequestFocus

        if field.placeholderString != placeholder {
            field.placeholderString = placeholder
            field.setAccessibilityLabel(placeholder)
        }

        let fieldEditor = field.currentEditor() as? NSTextView
        let hasMarkedText = fieldEditor?.hasMarkedText() == true
        if hasMarkedText && ((queryChanged && text.isEmpty) || resetRequested) {
            coordinator.isUpdatingText = true
            fieldEditor?.unmarkText()
            field.stringValue = ""
            fieldEditor?.string = ""
            coordinator.isUpdatingText = false
        } else if !hasMarkedText && field.stringValue != text {
            field.stringValue = text
            fieldEditor?.string = text
        }
        fieldEditor?.insertionPointColor = accentColor

        guard let window = field.window else { return }
        if shouldHoldFocus, coordinator.focusToken != focusToken {
            coordinator.focusToken = focusToken
            if fieldEditor == nil || window.firstResponder !== fieldEditor {
                window.makeFirstResponder(field)
            }
        } else if !shouldHoldFocus, let fieldEditor, window.firstResponder === fieldEditor {
            coordinator.focusToken = nil
            window.makeFirstResponder(nil)
        }
    }

    private final class SearchField: NSTextField {
        var onRequestFocus: (@MainActor () -> Void)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            onRequestFocus?()
            super.mouseDown(with: event)
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextFieldDelegate {
        var editor: JadeResponderSearchField
        var lastQuery: String
        var focusToken: UInt64?
        var isUpdatingText = false

        init(_ editor: JadeResponderSearchField) {
            self.editor = editor
            lastQuery = editor.text
        }

        public func controlTextDidChange(_ notification: Notification) {
            guard !isUpdatingText, let field = notification.object as? NSTextField,
                  (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            if editor.text != field.stringValue {
                lastQuery = field.stringValue
                editor.text = field.stringValue
            }
        }

        public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch selector {
            case #selector(NSResponder.moveUp(_:)): editor.onMoveSelection(-1)
            case #selector(NSResponder.moveDown(_:)): editor.onMoveSelection(1)
            case #selector(NSResponder.insertNewline(_:)): editor.onSubmit()
            case #selector(NSResponder.cancelOperation(_:)): editor.onEscape()
            default: return false
            }
            return true
        }

        @objc func commitAction(_ field: NSTextField) {
            guard (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            editor.onSubmit()
        }
    }
}
