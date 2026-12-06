import AppKit
import SwiftUI
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

struct ShellWorkspaceSearchField: View {
    let prompt: String
    let clearLabel: String
    @Binding var text: String
    let focusRequest: Int
    var resignFocusRequest: Int = 0
    var accessibilityID = "workspace-search"

    @State private var focused = false
    @State private var tapFocusRequest = 0

    var body: some View {
        JadeSearchCapsule(hasQuery: !text.isEmpty, focused: focused, clearLabel: clearLabel,
                          shortcut: "⌘K", clear: { text = "" }) {
            WorkspaceSearchEditor(prompt: prompt, text: $text, focused: $focused,
                                  focusRequest: focusRequest + tapFocusRequest,
                                  resignFocusRequest: resignFocusRequest,
                                  accessibilityID: accessibilityID)
        }
        .contentShape(Capsule())
        .onTapGesture {
            if !focused {
                tapFocusRequest += 1
            }
        }
    }
}

/// Custom `NSTextField` that refuses unsolicited AppKit automatic key-view focus (window open, activation,
/// or sidebar tab switch) while honoring explicit clicks, `⌘F`/`⌘K`, click-outside blur, and `Esc`/`Return` resignation.
@MainActor
private final class WorkspaceSearchTextField: NSTextField {
    private var allowsExplicitFirstResponder = false

    override var acceptsFirstResponder: Bool {
        allowsExplicitFirstResponder
    }

    override func becomeFirstResponder() -> Bool {
        guard allowsExplicitFirstResponder else { return false }
        return super.becomeFirstResponder()
    }

    func focusExplicitly() {
        guard let window else { return }
        allowsExplicitFirstResponder = true
        defer { allowsExplicitFirstResponder = false }
        _ = window.makeFirstResponder(self)
    }

    func resignFocusIfEditing() {
        guard let window else { return }
        if currentEditor() != nil || window.firstResponder === self {
            window.makeFirstResponder(nil)
        }
    }

    override func mouseDown(with event: NSEvent) {
        allowsExplicitFirstResponder = true
        defer { allowsExplicitFirstResponder = false }
        if currentEditor() == nil {
            _ = window?.makeFirstResponder(self)
        }
        super.mouseDown(with: event)
    }
}

private struct WorkspaceSearchEditor: NSViewRepresentable {
    let prompt: String
    @Binding var text: String
    @Binding var focused: Bool
    let focusRequest: Int
    let resignFocusRequest: Int
    let accessibilityID: String

    func makeCoordinator() -> Coordinator {
        Coordinator(
            text: $text,
            focused: $focused,
            focusRequest: focusRequest,
            resignFocusRequest: resignFocusRequest
        )
    }

    func makeNSView(context: Context) -> WorkspaceSearchTextField {
        let field = WorkspaceSearchTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.font = .systemFont(ofSize: 14)
        field.textColor = NSColor(JadePalette.ink)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.updateQuery(_:))
        field.setAccessibilityIdentifier(accessibilityID)
        context.coordinator.field = field
        return field
    }

    func updateNSView(_ field: WorkspaceSearchTextField, context: Context) {
        let coordinator = context.coordinator
        // SwiftUI reuses this top-bar editor when the active workspace changes.
        coordinator.field = field
        coordinator.text = $text
        if field.placeholderString != prompt {
            field.placeholderString = prompt
            field.setAccessibilityLabel(prompt)
        }
        let editor = field.currentEditor() as? NSTextView
        let editorHasMarkedText = editor?.hasMarkedText() == true
        if text.isEmpty {
            if !field.stringValue.isEmpty || editor?.string.isEmpty == false || editorHasMarkedText {
                editor?.unmarkText()
                field.stringValue = ""
                editor?.string = ""
            }
        } else if !editorHasMarkedText {
            if field.stringValue != text {
                field.stringValue = text
                editor?.string = text
            } else if let editor, editor.string != text {
                editor.string = text
            }
        }
        coordinator.isUpdatingNSView = true
        defer { coordinator.isUpdatingNSView = false }
        if coordinator.resignFocusRequest != resignFocusRequest {
            coordinator.resignFocusRequest = resignFocusRequest
            field.resignFocusIfEditing()
        }
        if coordinator.focusRequest != focusRequest, field.window != nil {
            coordinator.focusRequest = focusRequest
            field.focusExplicitly()
        }
    }

    static func dismantleNSView(_ nsView: WorkspaceSearchTextField, coordinator: Coordinator) {
        coordinator.removeOutsideClickMonitor()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        let focused: Binding<Bool>
        var focusRequest: Int
        var resignFocusRequest: Int
        var isUpdatingNSView: Bool = false
        weak var field: WorkspaceSearchTextField?
        private var outsideClickMonitor: Any?

        init(
            text: Binding<String>,
            focused: Binding<Bool>,
            focusRequest: Int,
            resignFocusRequest: Int
        ) {
            self.text = text
            self.focused = focused
            self.focusRequest = focusRequest
            self.resignFocusRequest = resignFocusRequest
        }

        isolated deinit {
            removeOutsideClickMonitor()
        }

        private func updateFocusedBinding(_ value: Bool) {
            if isUpdatingNSView {
                Task { @MainActor [weak self] in
                    self?.focused.wrappedValue = value
                }
            } else {
                focused.wrappedValue = value
            }
        }

        func controlTextDidBeginEditing(_ notification: Notification) {
            updateFocusedBinding(true)
            installOutsideClickMonitor()
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            updateFocusedBinding(false)
            removeOutsideClickMonitor()
        }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { updateQuery(field) }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard let field = control as? WorkspaceSearchTextField else { return false }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                if !field.stringValue.isEmpty {
                    field.stringValue = ""
                    textView.string = ""
                    text.wrappedValue = ""
                } else {
                    field.resignFocusIfEditing()
                }
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                field.resignFocusIfEditing()
                return true
            }
            return false
        }

        @objc func updateQuery(_ field: NSTextField) {
            if text.wrappedValue != field.stringValue { text.wrappedValue = field.stringValue }
        }

        private func installOutsideClickMonitor() {
            guard outsideClickMonitor == nil else { return }
            outsideClickMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] event in
                guard let self,
                      let field = self.field,
                      let window = field.window,
                      event.window === window else {
                    return event
                }
                let fieldRectInWindow = field.convert(field.bounds, to: nil)
                let capsuleRectInWindow = fieldRectInWindow.insetBy(dx: -42, dy: -10)
                if !capsuleRectInWindow.contains(event.locationInWindow) {
                    field.resignFocusIfEditing()
                }
                return event
            }
        }

        func removeOutsideClickMonitor() {
            if let outsideClickMonitor {
                NSEvent.removeMonitor(outsideClickMonitor)
                self.outsideClickMonitor = nil
            }
        }
    }
}
