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
    let isInteractive: Bool
    let accentColor: NSColor
    let accessibilityID: String
    let onRequestFocus: @MainActor () -> Void
    let onMoveSelection: @MainActor (Int) -> Void
    let onSubmit: @MainActor () -> Void
    let onSecondarySubmit: (@MainActor () -> Void)?
    let onEscape: @MainActor () -> Void

    public init(
        placeholder: String,
        text: Binding<String>,
        focusToken: UInt64,
        resetToken: UInt64 = 0,
        shouldHoldFocus: Bool,
        isInteractive: Bool = true,
        accentColor: NSColor,
        accessibilityID: String,
        onRequestFocus: @escaping @MainActor () -> Void,
        onMoveSelection: @escaping @MainActor (Int) -> Void,
        onSubmit: @escaping @MainActor () -> Void,
        onSecondarySubmit: (@MainActor () -> Void)? = nil,
        onEscape: @escaping @MainActor () -> Void
    ) {
        self.placeholder = placeholder
        _text = text
        self.focusToken = focusToken
        self.resetToken = resetToken
        self.shouldHoldFocus = shouldHoldFocus
        self.isInteractive = isInteractive
        self.accentColor = accentColor
        self.accessibilityID = accessibilityID
        self.onRequestFocus = onRequestFocus
        self.onMoveSelection = onMoveSelection
        self.onSubmit = onSubmit
        self.onSecondarySubmit = onSecondarySubmit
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
        if let searchField = field as? SearchField {
            searchField.onRequestFocus = onRequestFocus
            searchField.onSecondarySubmit = onSecondarySubmit
            if searchField.isInteractive != isInteractive {
                searchField.isInteractive = isInteractive
                field.setAccessibilityHidden(!isInteractive)
            }
        }

        if field.placeholderString != placeholder {
            field.placeholderString = placeholder
            field.setAccessibilityLabel(placeholder)
        }

        let fieldEditor = field.currentEditor() as? NSTextView
        let hasMarkedText = fieldEditor?.hasMarkedText() == true
        if hasMarkedText && ((queryChanged && text.isEmpty) || resetRequested || !shouldHoldFocus || !isInteractive) {
            coordinator.isUpdatingText = true
            fieldEditor?.unmarkText()
            field.stringValue = text
            fieldEditor?.string = text
            coordinator.isUpdatingText = false
        } else if !hasMarkedText && field.stringValue != text {
            field.stringValue = text
            fieldEditor?.string = text
        }
        fieldEditor?.insertionPointColor = accentColor

        guard let window = field.window else { return }
        if shouldHoldFocus, isInteractive {
            if coordinator.focusToken != focusToken {
                coordinator.focusToken = focusToken
                if fieldEditor == nil || window.firstResponder !== fieldEditor {
                    // Defer `makeFirstResponder` to the next main-runloop turn so frame 0's `CA::Transaction`
                    // submits the opening spring to the GPU before AppKit activates synchronous IMK input-method XPC.
                    let expectedToken = focusToken
                    DispatchQueue.main.async { [weak field, weak window, weak coordinator] in
                        guard let field,
                              let window,
                              let coordinator,
                              field.window === window,
                              coordinator.editor.shouldHoldFocus,
                              coordinator.editor.isInteractive,
                              coordinator.focusToken == expectedToken else { return }
                        let currentEditor = field.currentEditor() as? NSTextView
                        if currentEditor == nil || window.firstResponder !== currentEditor {
                            window.makeFirstResponder(field)
                        }
                    }
                }
            }
        } else {
            // Always clear `coordinator.focusToken` whenever `!shouldHoldFocus || !isInteractive` (even if
            // another responder inside the window held focus) so returning to a searchable state restores focus.
            coordinator.focusToken = nil
            if let fieldEditor, window.firstResponder === fieldEditor, window.canBecomeKey {
                // Only clear `window.firstResponder` when the window still holds key (e.g. switching to a
                // standalone plugin compartment). When `IslandPanel` closes to dormant (`canBecomeKey == false`),
                // retaining `fieldEditor` as the non-key panel's remembered responder avoids synchronous IMK
                // deactivate/reactivate XPC on repeat Island opens.
                DispatchQueue.main.async { [weak fieldEditor, weak window, weak coordinator] in
                    guard let fieldEditor,
                          let window,
                          let coordinator,
                          !coordinator.editor.shouldHoldFocus || !coordinator.editor.isInteractive,
                          window.canBecomeKey,
                          window.firstResponder === fieldEditor else { return }
                    window.makeFirstResponder(nil)
                }
            }
        }
    }

    private final class SearchField: NSTextField {
        var isInteractive: Bool = true
        var onRequestFocus: (@MainActor () -> Void)?
        var onSecondarySubmit: (@MainActor () -> Void)?

        override var canBecomeKeyView: Bool { isInteractive && super.canBecomeKeyView }
        override var acceptsFirstResponder: Bool { isInteractive && super.acceptsFirstResponder }
        override func isAccessibilityElement() -> Bool { isInteractive && super.isAccessibilityElement() }
        override func hitTest(_ point: NSPoint) -> NSView? { isInteractive ? super.hitTest(point) : nil }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { isInteractive }

        override func mouseDown(with event: NSEvent) {
            onRequestFocus?()
            super.mouseDown(with: event)
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if let onSecondarySubmit,
               let fieldEditor = currentEditor() as? NSTextView,
               window?.firstResponder === fieldEditor,
               !fieldEditor.hasMarkedText(),
               event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
               event.keyCode == 36 || event.keyCode == 76 {
                onSecondarySubmit()
                return true
            }
            return super.performKeyEquivalent(with: event)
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
            case #selector(NSResponder.insertNewline(_:)):
                if let onSecondarySubmit = editor.onSecondarySubmit,
                   NSApplication.shared.currentEvent?.modifierFlags.contains(.command) == true {
                    onSecondarySubmit()
                } else {
                    editor.onSubmit()
                }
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

/// Workspace search editor that refuses unsolicited automatic first-responder focus
/// while honoring explicit clicks, programmatic focus tokens, click-outside blur, and Esc/Return.
public struct JadeWorkspaceSearchInput: NSViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    public let prompt: String
    @Binding public var text: String
    @Binding public var focused: Bool
    public let focusRequest: Int
    public let resignFocusRequest: Int
    public let accessibilityID: String

    public init(
        prompt: String,
        text: Binding<String>,
        focused: Binding<Bool>,
        focusRequest: Int,
        resignFocusRequest: Int = 0,
        accessibilityID: String
    ) {
        self.prompt = prompt
        self._text = text
        self._focused = focused
        self.focusRequest = focusRequest
        self.resignFocusRequest = resignFocusRequest
        self.accessibilityID = accessibilityID
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(
            text: $text,
            focused: $focused,
            focusRequest: focusRequest,
            resignFocusRequest: resignFocusRequest
        )
    }

    public func makeNSView(context: Context) -> WorkspaceSearchTextField {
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

    public func updateNSView(_ field: WorkspaceSearchTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.field = field
        coordinator.text = $text
        let desiredTextColor = JadePalette.resolvedSRGB(
            for: .ink,
            isDark: colorScheme == .dark,
            highContrast: contrast == .increased
        ).nsColor
        if field.textColor != desiredTextColor {
            field.textColor = desiredTextColor
            (field.currentEditor() as? NSTextView)?.insertionPointColor = desiredTextColor
        }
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

    public static func dismantleNSView(_ nsView: WorkspaceSearchTextField, coordinator: Coordinator) {
        coordinator.removeOutsideClickMonitor()
    }

    @MainActor
    public final class WorkspaceSearchTextField: NSTextField {
        private var allowsExplicitFirstResponder = false

        public override var acceptsFirstResponder: Bool {
            allowsExplicitFirstResponder
        }

        public override func becomeFirstResponder() -> Bool {
            guard allowsExplicitFirstResponder else { return false }
            return super.becomeFirstResponder()
        }

        public func focusExplicitly() {
            guard let window else { return }
            allowsExplicitFirstResponder = true
            defer { allowsExplicitFirstResponder = false }
            _ = window.makeFirstResponder(self)
        }

        public func resignFocusIfEditing() {
            guard let window else { return }
            if currentEditor() != nil || window.firstResponder === self {
                window.makeFirstResponder(nil)
            }
        }

        public override func mouseDown(with event: NSEvent) {
            allowsExplicitFirstResponder = true
            defer { allowsExplicitFirstResponder = false }
            if currentEditor() == nil {
                _ = window?.makeFirstResponder(self)
            }
            super.mouseDown(with: event)
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextFieldDelegate {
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

        public func controlTextDidBeginEditing(_ notification: Notification) {
            updateFocusedBinding(true)
            installOutsideClickMonitor()
        }

        public func controlTextDidEndEditing(_ notification: Notification) {
            updateFocusedBinding(false)
            removeOutsideClickMonitor()
        }

        public func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { updateQuery(field) }
        }

        public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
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
