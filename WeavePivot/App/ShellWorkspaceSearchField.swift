import AppKit
import SwiftUI

struct ShellWorkspaceSearchField: View {
    let prompt: String
    let clearLabel: String
    @Binding var text: String
    let focusRequest: Int
    var accessibilityID = "workspace-search"

    @State private var focused = false

    var body: some View {
        JadeSearchCapsule(hasQuery: !text.isEmpty, focused: focused, clearLabel: clearLabel,
                          shortcut: "⌘K", clear: { text = "" }) {
            WorkspaceSearchEditor(prompt: prompt, text: $text, focused: $focused,
                                  focusRequest: focusRequest, accessibilityID: accessibilityID)
        }
    }
}

private struct WorkspaceSearchEditor: NSViewRepresentable {
    let prompt: String
    @Binding var text: String
    @Binding var focused: Bool
    let focusRequest: Int
    let accessibilityID: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, focused: $focused, focusRequest: focusRequest)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14)
        field.textColor = NSColor(JadePalette.ink)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if let cell = field.cell as? NSSearchFieldCell {
            cell.searchButtonCell = nil
            cell.cancelButtonCell = nil
        }
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.updateQuery(_:))
        field.setAccessibilityIdentifier(accessibilityID)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        let coordinator = context.coordinator
        // SwiftUI reuses this toolbar editor when the active workspace changes.
        coordinator.text = $text
        if field.placeholderString != prompt {
            field.placeholderString = prompt
            field.setAccessibilityLabel(prompt)
        }
        if field.stringValue != text { field.stringValue = text }
        if coordinator.focusRequest != focusRequest, let window = field.window {
            coordinator.focusRequest = focusRequest
            window.makeFirstResponder(field)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var text: Binding<String>
        let focused: Binding<Bool>
        var focusRequest: Int

        init(text: Binding<String>, focused: Binding<Bool>, focusRequest: Int) {
            self.text = text
            self.focused = focused
            self.focusRequest = focusRequest
        }

        func controlTextDidBeginEditing(_ notification: Notification) { focused.wrappedValue = true }
        func controlTextDidEndEditing(_ notification: Notification) { focused.wrappedValue = false }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { updateQuery(field) }
        }

        @objc func updateQuery(_ field: NSSearchField) {
            if text.wrappedValue != field.stringValue { text.wrappedValue = field.stringValue }
        }
    }
}
