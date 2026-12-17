import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Unified Text Input Focus & Outside-Click Blur Coordinator

/// App-wide AppKit coordinator that reliably resigns first-responder focus whenever the user
/// clicks outside the active text input (`NSTextField`, SwiftUI `TextField` / `SecureField`,
/// `TextEditor` / `JadeTextArea`, or `JadeAssetTagEditor`), without swallowing the click event.
@MainActor
public final class JadeTextInputFocusCoordinator {
    public static let shared = JadeTextInputFocusCoordinator()

    private struct WeakAnchor {
        weak var view: JadeTextFocusAnchorView?
    }

    private var outsideClickMonitor: Any?
    private var anchors: [ObjectIdentifier: WeakAnchor] = [:]

    private init() {}

    isolated deinit {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    /// Idempotently installs the local mouse-down monitor used to dismiss text input focus on outside clicks.
    public func ensureInstalled() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            self?.handleMouseDown(event)
            return event
        }
    }

    fileprivate func register(_ view: JadeTextFocusAnchorView) {
        ensureInstalled()
        anchors[ObjectIdentifier(view)] = WeakAnchor(view: view)
    }

    fileprivate func unregister(_ view: JadeTextFocusAnchorView) {
        anchors.removeValue(forKey: ObjectIdentifier(view))
    }

    /// Pure decision helper used both at runtime and in unit tests.
    public static func shouldResignFirstResponder(
        eventLocationInWindow: CGPoint,
        activeContainerRect: CGRect,
        hitViewIsTextInput: Bool
    ) -> Bool {
        guard !activeContainerRect.isEmpty else { return !hitViewIsTextInput }
        if activeContainerRect.contains(eventLocationInWindow) {
            return false
        }
        return !hitViewIsTextInput
    }

    private func handleMouseDown(_ event: NSEvent) {
        guard let window = event.window,
              let textView = window.firstResponder as? NSTextView,
              textView.isEditable,
              textView.window === window else {
            return
        }
        // Canvas inline text editor handles its own click-to-commit lifecycle on the capture canvas.
        if textView is JadeCanvasInlineTextEditor.InlineCanvasNSTextView {
            return
        }

        let activeRect = resolveActiveContainerRect(for: textView, in: window)
        let hitView = window.contentView?.superview?.hitTest(event.locationInWindow)
            ?? window.contentView?.hitTest(event.locationInWindow)
        let hitIsTextInput = Self.isEditableTextInputView(hitView)

        if Self.shouldResignFirstResponder(
            eventLocationInWindow: event.locationInWindow,
            activeContainerRect: activeRect,
            hitViewIsTextInput: hitIsTextInput
        ) {
            window.makeFirstResponder(nil)
        }
    }

    private func resolveActiveContainerRect(for textView: NSTextView, in window: NSWindow) -> CGRect {
        anchors = anchors.filter { $0.value.view != nil }
        for box in anchors.values {
            if let anchor = box.view, anchor.window === window, anchor.owns(textView: textView) {
                return anchor.convert(anchor.bounds, to: nil)
            }
        }
        if let control = textView.delegate as? NSView {
            return control.convert(control.bounds, to: nil).insetBy(dx: -24, dy: -6)
        }
        if let scroll = textView.enclosingScrollView {
            return scroll.convert(scroll.bounds, to: nil).insetBy(dx: -8, dy: -8)
        }
        return textView.convert(textView.bounds, to: nil).insetBy(dx: -6, dy: -6)
    }

    private static func isEditableTextInputView(_ view: NSView?) -> Bool {
        var current = view
        var depth = 0
        while let candidate = current, depth < 6 {
            if let textView = candidate as? NSTextView, textView.isEditable {
                return true
            }
            if let textField = candidate as? NSTextField, textField.isEditable {
                return true
            }
            current = candidate.superview
            depth += 1
        }
        return false
    }
}

/// Zero-hit-test AppKit bridge that observes `NSWindow.firstResponder` + key-window transitions so
/// SwiftUI text inputs (especially `TextEditor` and `NSTextField` wrappers where `@FocusState` is
/// unreliable on macOS) always report exact focus state and register their true container bounds
/// with `JadeTextInputFocusCoordinator`.
/// Defers mounting its `NSViewRepresentable` via an asynchronous `Task.yield()` inside `.task`
/// because `ImageRenderer` runs the initial synchronous pass of `.task` up to the first suspension
/// point during snapshot layout; yielding once guarantees offscreen `ImageRenderer` snapshots stay
/// free of AppKit placeholder red-box artifacts while live windows mount on the next runloop turn.
public struct JadeTextFocusTracker: View {
    @Binding public var isFocused: Bool
    @State private var isMounted = false

    public init(isFocused: Binding<Bool>) {
        self._isFocused = isFocused
    }

    public var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .background {
                if isMounted {
                    JadeTextFocusAnchorRepresentable(isFocused: $isFocused)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .task {
                await Task.yield()
                guard !Task.isCancelled else { return }
                isMounted = true
            }
            .onDisappear {
                isMounted = false
                if isFocused {
                    isFocused = false
                }
            }
    }
}

private struct JadeTextFocusAnchorRepresentable: NSViewRepresentable {
    @Binding var isFocused: Bool

    func makeNSView(context: Context) -> JadeTextFocusAnchorView {
        let view = JadeTextFocusAnchorView()
        view.onFocusChange = { focused in
            if isFocused != focused {
                Task { @MainActor in
                    isFocused = focused
                }
            }
        }
        return view
    }

    func updateNSView(_ nsView: JadeTextFocusAnchorView, context: Context) {
        nsView.onFocusChange = { focused in
            if isFocused != focused {
                Task { @MainActor in
                    isFocused = focused
                }
            }
        }
        nsView.refreshFocusState()
    }
}

@MainActor
public final class JadeTextFocusAnchorView: NSView {
    var onFocusChange: (@MainActor (Bool) -> Void)?
    private var firstResponderObservation: NSKeyValueObservation?
    private var windowObservers: [NSObjectProtocol] = []
    private var lastReportedFocus = false

    isolated deinit {
        tearDownWindowObservers()
        JadeTextInputFocusCoordinator.shared.unregister(self)
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            tearDownWindowObservers()
            JadeTextInputFocusCoordinator.shared.unregister(self)
            reportFocus(false)
        }
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        tearDownWindowObservers()
        guard let window else {
            JadeTextInputFocusCoordinator.shared.unregister(self)
            reportFocus(false)
            return
        }
        JadeTextInputFocusCoordinator.shared.register(self)

        firstResponderObservation = window.observe(\.firstResponder, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.refreshFocusState()
            }
        }

        let center = NotificationCenter.default
        let resignToken = center.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reportFocus(false)
            }
        }
        let becomeToken = center.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshFocusState()
            }
        }
        windowObservers = [resignToken, becomeToken]
        refreshFocusState()
    }

    func owns(textView: NSTextView) -> Bool {
        guard let window, textView.window === window else { return false }
        let containerRect = convert(bounds, to: nil)
        guard !containerRect.isEmpty else { return false }
        let targetView: NSView = (textView.delegate as? NSView) ?? textView.enclosingScrollView ?? textView
        let editorRect = targetView.convert(targetView.bounds, to: nil)
        guard !editorRect.isEmpty else { return false }
        let center = CGPoint(x: editorRect.midX, y: editorRect.midY)
        return containerRect.insetBy(dx: -3, dy: -3).contains(center)
    }

    func refreshFocusState() {
        guard let window,
              let textView = window.firstResponder as? NSTextView,
              textView.window === window else {
            reportFocus(false)
            return
        }
        reportFocus(owns(textView: textView))
    }

    private func reportFocus(_ focused: Bool) {
        guard lastReportedFocus != focused else { return }
        lastReportedFocus = focused
        onFocusChange?(focused)
    }

    private func tearDownWindowObservers() {
        firstResponderObservation?.invalidate()
        firstResponderObservation = nil
        let center = NotificationCenter.default
        for token in windowObservers {
            center.removeObserver(token)
        }
        windowObservers.removeAll()
    }
}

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
    @State private var appKitFocused: Bool = false

    public var body: some View {
        let focus = externalFocus ?? $isFocused
        let effectivelyFocused = focus.wrappedValue || appKitFocused
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if showsSurface {
                field(focus: focus, effectivelyFocused: effectivelyFocused)
                    .padding(.horizontal, 10)
                    .frame(minHeight: height)
                    .background(JadeTextFocusTracker(isFocused: $appKitFocused))
                    .jadeSurface(.inset, radius: radius, selected: effectivelyFocused)
                    .jadeFocusRing(effectivelyFocused, in: shape, outset: 0)
                    .contentShape(shape)
                    .onTapGesture {
                        focus.wrappedValue = true
                    }
                    .jadeCursor(.text)
            } else {
                field(focus: focus, effectivelyFocused: effectivelyFocused)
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

    private func field(focus: FocusState<Bool>.Binding, effectivelyFocused: Bool) -> some View {
        let fieldPrompt = prompt.map(Text.init(verbatim:))
        let font = monospaced ? typography.code : (showsSurface ? typography.controlCompact : typography.body)
        return HStack(spacing: 6.5) {
            if let icon {
                JadeIcon(name: icon, size: 15, style: .duoJade, active: effectivelyFocused)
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
    @State private var appKitFocused: Bool = false

    public var body: some View {
        let effectivelyFocused = isFocused || appKitFocused
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        TextEditor(text: $text)
            .font(monospaced ? typography.code : typography.body)
            .foregroundStyle(JadePalette.ink(for: surfacePalette))
            .scrollContentBackground(.hidden)
            .focusEffectDisabled()
            .focused($isFocused)
            .padding(10)
            .frame(minHeight: minHeight)
            .background(JadeTextFocusTracker(isFocused: $appKitFocused))
            .jadeSurface(.inset, radius: radius, selected: effectivelyFocused)
            .jadeFocusRing(effectivelyFocused, in: shape, outset: 0)
            .contentShape(shape)
            .onTapGesture {
                isFocused = true
            }
            .jadeCursor(.text)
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
