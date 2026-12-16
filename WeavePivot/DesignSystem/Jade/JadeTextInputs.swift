import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Unified Liquid Celadon Jade Text Input Primitives (P1)

/// Sculpted single-line text input with recessed celadon well, Jade focus ring, and optional clear button.
public struct JadeTextField: View {
    public let placeholder: String
    @Binding public var text: String
    public var prompt: String? = nil
    public var icon: JadeIconName? = nil
    public var monospaced: Bool = false
    public var isSecure: Bool = false
    public var height: CGFloat = 34
    public var radius: CGFloat = 10
    public var clearLabel: String? = nil
    public var autoFocusOnAppear: Bool = false
    public var onSubmit: (() -> Void)? = nil
    /// An enclosing capsule can supply the surface while keeping the same shared field.
    public var showsSurface: Bool = true
    private let externalFocus: FocusState<Bool>.Binding?

    public init(
        placeholder: String,
        text: Binding<String>,
        prompt: String? = nil,
        icon: JadeIconName? = nil,
        monospaced: Bool = false,
        isSecure: Bool = false,
        height: CGFloat = 34,
        radius: CGFloat = 10,
        clearLabel: String? = nil,
        autoFocusOnAppear: Bool = false,
        showsSurface: Bool = true,
        focus: FocusState<Bool>.Binding? = nil,
        onSubmit: (() -> Void)? = nil
    ) {
        self.placeholder = placeholder
        self._text = text
        self.prompt = prompt
        self.icon = icon
        self.monospaced = monospaced
        self.isSecure = isSecure
        self.height = height
        self.radius = radius
        self.clearLabel = clearLabel
        self.autoFocusOnAppear = autoFocusOnAppear
        self.onSubmit = onSubmit
        self.showsSurface = showsSurface
        self.externalFocus = focus
    }

    @Environment(\.jadeTypography) private var typography
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @FocusState private var isFocused: Bool

    public var body: some View {
        let focus = externalFocus ?? $isFocused
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if showsSurface {
                field(focus: focus)
                    .padding(.horizontal, 10)
                    .frame(minHeight: height)
                    .jadeSurface(.inset, radius: radius, selected: focus.wrappedValue)
                    .jadeFocusRing(focus.wrappedValue, in: shape, outset: 1.5)
                    .jadeCursor(.text)
            } else {
                field(focus: focus)
            }
        }
        .onAppear {
            if autoFocusOnAppear {
                DispatchQueue.main.async {
                    focus.wrappedValue = true
                }
            }
        }
    }

    private func field(focus: FocusState<Bool>.Binding) -> some View {
        let fieldPrompt = prompt.map(Text.init(verbatim:))
        let font = monospaced ? typography.code : (showsSurface ? typography.controlCompact : typography.body)
        return HStack(spacing: 6.5) {
            if let icon {
                JadeIcon(name: icon, size: 15, style: .duoJade, active: focus.wrappedValue)
            }
            if isSecure {
                SecureField(placeholder, text: $text, prompt: fieldPrompt)
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .focused(focus)
                    .font(font)
                    .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    .onSubmit { onSubmit?() }
            } else {
                TextField(placeholder, text: $text, prompt: fieldPrompt)
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .focused(focus)
                    .font(font)
                    .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    .onSubmit { onSubmit?() }
            }

            if let clearLabel, !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    JadeIcon(name: .xmark, size: 11.5, style: .engraved, monochromeColor: JadePalette.muted(for: surfacePalette))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .focusEffectDisabled()
                .jadeTooltip(clearLabel, icon: .xmark)
                .accessibilityLabel(clearLabel)
            }
        }
    }
}

/// Sculpted multi-line text area with recessed celadon well and Jade focus ring.
public struct JadeTextArea: View {
    @Binding public var text: String
    public var monospaced: Bool = false
    public var minHeight: CGFloat = 140
    public var radius: CGFloat = 12

    public init(
        text: Binding<String>,
        monospaced: Bool = false,
        minHeight: CGFloat = 140,
        radius: CGFloat = 12
    ) {
        self._text = text
        self.monospaced = monospaced
        self.minHeight = minHeight
        self.radius = radius
    }

    @Environment(\.jadeTypography) private var typography
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @FocusState private var isFocused: Bool

    public var body: some View {
        let focused = isFocused
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        TextEditor(text: $text)
            .font(monospaced ? typography.code : typography.body)
            .foregroundStyle(JadePalette.ink(for: surfacePalette))
            .scrollContentBackground(.hidden)
            .focusEffectDisabled()
            .focused($isFocused)
            .padding(10)
            .frame(minHeight: minHeight)
            .jadeSurface(.inset, radius: radius, selected: focused)
            .jadeFocusRing(focused, in: shape, outset: 1.5)
    }
}

// MARK: - Borderless Direct-On-Canvas Inline Text Editor (Zero Input Chrome)

/// Transparent, zero-chrome AppKit `NSTextView` wrapper for typing directly inside a dashed
/// bounding rectangle on a screenshot canvas (supports live font size, live color, Chinese IME
/// composition, `Shift/Option+Return` newlines, plain `Return` commit, and `Escape` exit).
public struct JadeCanvasInlineTextEditor: NSViewRepresentable {
    @Binding public var text: String
    public let fontSize: CGFloat
    public let textColor: NSColor
    public let castsShadow: Bool
    public var onCommit: () -> Void
    public var onCancelOrCommit: () -> Void
    public var onRequestWindowFocus: (() -> Void)? = nil

    public init(
        text: Binding<String>,
        fontSize: CGFloat,
        textColor: NSColor,
        castsShadow: Bool,
        onCommit: @escaping () -> Void,
        onCancelOrCommit: @escaping () -> Void,
        onRequestWindowFocus: (() -> Void)? = nil
    ) {
        self._text = text
        self.fontSize = fontSize
        self.textColor = textColor
        self.castsShadow = castsShadow
        self.onCommit = onCommit
        self.onCancelOrCommit = onCancelOrCommit
        self.onRequestWindowFocus = onRequestWindowFocus
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> InlineCanvasNSTextView {
        let tv = InlineCanvasNSTextView()
        tv.delegate = context.coordinator
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.isRichText = false
        tv.importsGraphics = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.allowsUndo = true
        tv.focusRingType = .none
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = false
        tv.string = text
        applyTypography(to: tv)
        tv.onDidMoveToWindow = { [weak tv] in
            onRequestWindowFocus?()
            DispatchQueue.main.async {
                guard let tv, let win = tv.window else { return }
                win.makeKey()
                win.makeFirstResponder(tv)
                tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            }
        }
        return tv
    }

    public func updateNSView(_ tv: InlineCanvasNSTextView, context: Context) {
        context.coordinator.parent = self
        if !tv.hasMarkedText(), tv.string != text {
            let sel = tv.selectedRange()
            tv.string = text
            let len = (text as NSString).length
            tv.setSelectedRange(NSRange(location: min(sel.location, len), length: 0))
        }
        applyTypography(to: tv)
    }

    private func applyTypography(to tv: InlineCanvasNSTextView) {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        tv.font = font
        tv.textColor = textColor
        tv.insertionPointColor = textColor
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor
        ]
        if castsShadow {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 2.5
            attrs[.shadow] = shadow
        }
        tv.typingAttributes = attrs
        if !tv.hasMarkedText(), let storage = tv.textStorage, storage.length > 0 {
            storage.setAttributes(attrs, range: NSRange(location: 0, length: storage.length))
        }
    }

    public final class InlineCanvasNSTextView: NSTextView {
        public var onDidMoveToWindow: (() -> Void)?

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                onDidMoveToWindow?()
            }
        }

        public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        public var parent: JadeCanvasInlineTextEditor

        public init(parent: JadeCanvasInlineTextEditor) {
            self.parent = parent
        }

        public func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if parent.text != tv.string {
                parent.text = tv.string
            }
        }

        public func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            // Respect active IME composition (e.g. Chinese Pinyin candidate selection) first.
            if textView.hasMarkedText() {
                return false
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let flags = NSApp?.currentEvent?.modifierFlags ?? []
                if flags.contains(.shift) || flags.contains(.option) {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                    return true
                }
                parent.onCommit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancelOrCommit()
                return true
            }
            return false
        }
    }
}

/// Circular Jade swatch button for selecting colors or jade materials with focus/selection ring.
public struct JadeColorSwatchButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @FocusState private var isFocused: Bool

    public let color: Color
    public let selected: Bool
    public let size: CGFloat
    public let accessibilityLabel: String
    public let tooltip: String?
    public let action: () -> Void

    public init(
        color: Color,
        selected: Bool = false,
        size: CGFloat = 24,
        accessibilityLabel: String,
        tooltip: String? = nil,
        action: @escaping () -> Void
    ) {
        self.color = color
        self.selected = selected
        self.size = size
        self.accessibilityLabel = accessibilityLabel
        self.tooltip = tooltip
        self.action = action
    }

    public var body: some View {
        let base = Button(action: action) {
            Circle()
                .fill(color)
                .frame(width: size, height: size)
                .overlay {
                    Circle().strokeBorder(JadePalette.divider.opacity(0.32), lineWidth: 0.8)
                }
                .overlay {
                    if selected {
                        Circle()
                            .strokeBorder(accentMaterial.resolvedSpec(for: colorScheme).body, lineWidth: 2.2)
                            .padding(-3)
                    }
                }
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .jadeCursor(.pointer)
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Circle(), outset: 3)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])

        if let tooltip {
            base.jadeTooltip(tooltip)
        } else {
            base
        }
    }
}
