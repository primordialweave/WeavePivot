#if DEBUG || WEAVE_DEV_UI
import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// The host provides the location and picker action. Rendering a field performs no filesystem I/O.
public struct JadeFileLocationField: View {
    public let label: String
    public let url: URL?
    public let isUnavailable: Bool
    public let placeholder: String
    public let unavailableLabel: String
    public let chooseLabel: String
    public let clearLabel: String
    public let choose: () -> Void
    public let clear: () -> Void

    public init(
        label: String,
        url: URL?,
        isUnavailable: Bool,
        placeholder: String,
        unavailableLabel: String,
        chooseLabel: String,
        clearLabel: String,
        choose: @escaping () -> Void,
        clear: @escaping () -> Void
    ) {
        self.label = label
        self.url = url
        self.isUnavailable = isUnavailable
        self.placeholder = placeholder
        self.unavailableLabel = unavailableLabel
        self.chooseLabel = chooseLabel
        self.clearLabel = clearLabel
        self.choose = choose
        self.clear = clear
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(JadeTypography.captionMedium).foregroundStyle(JadePalette.secondaryInk)
            HStack(spacing: 9) {
                JadeIcon(name: .folderOpen, size: 22, style: .relief)
                Text(verbatim: url?.path(percentEncoded: false) ?? placeholder)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .jadeTooltip(url?.path(percentEncoded: false) ?? placeholder, icon: .folderOpen)
                    .accessibilityLabel(label)
                    .accessibilityValue(url?.path(percentEncoded: false) ?? placeholder)
                    .accessibilityIdentifier("gallery.library.location.value")
                    .font(JadeTypography.caption)
                    .foregroundStyle(url == nil ? JadePalette.muted : JadePalette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if url != nil {
                    JadeIconButton(icon: .xmark, title: clearLabel, size: 28, standAlone: false, action: clear)
                }
                JadePill(chooseLabel, emphasis: .regular, height: 30, horizontalPadding: 12, action: choose)
            }
            .padding(8)
            .jadeSurface(.inset, radius: 14)
            if isUnavailable, url != nil {
                HStack(spacing: 6) {
                    JadeIcon(name: .warning, size: 16, style: .relief, material: .amberHoney)
                    Text(unavailableLabel)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                        .accessibilityIdentifier("gallery.library.location.error")
                }
            }
        }
    }
}

public struct JadeShortcutDraft {
    public var combination: KeyCombination?
    public private(set) var rejected: KeyCombination?
    public private(set) var conflict: ShortcutConflict?

    public init(_ combination: KeyCombination? = nil) { self.combination = combination }

    public mutating func record(_ candidate: KeyCombination, conflictWithHost: (KeyCombination) -> ShortcutConflict?) {
        if !candidate.modifiers.hasPrimaryModifier {
            conflict = .invalidNoPrimaryModifier
        } else if let systemReason = SystemShortcutConflictCatalog.conflict(for: candidate) {
            conflict = .knownSystemReserved(systemReason)
        } else {
            conflict = conflictWithHost(candidate)
        }
        if conflict == nil { combination = candidate }
        rejected = conflict == nil ? nil : candidate
    }
}

public struct JadeShortcutRecorder: View {
    @Binding public var draft: JadeShortcutDraft
    public let label: String
    public let text: (String) -> String
    public let validate: (KeyCombination) -> ShortcutConflict?
    @State private var isRecording = false

    public init(
        draft: Binding<JadeShortcutDraft>,
        label: String,
        text: @escaping (String) -> String,
        validate: @escaping (KeyCombination) -> ShortcutConflict?
    ) {
        self._draft = draft
        self.label = label
        self.text = text
        self.validate = validate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 9) { title; Spacer(minLength: 4); value; buttons }
                VStack(alignment: .leading, spacing: 6) { title; HStack { value; buttons } }
            }
            if let rejected = draft.rejected, let conflict = draft.conflict, !isRecording {
                HStack(spacing: 6) {
                    JadeIcon(name: .warning, size: 16, style: .relief, material: .amberHoney)
                    Text(verbatim: "\(rejected.displayString) · \(text(conflict.localizationKey))")
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(text(conflict.localizationKey))
                .accessibilityValue(rejected.displayString)
                .accessibilityIdentifier("gallery.library.shortcut.conflict")
            }
        }
        .background {
            if isRecording {
                LocalShortcutListener { event in
                    if event.keyCode == UInt16(KeyCode.escape) {
                        isRecording = false
                        return true
                    }
                    if event.keyCode == UInt16(KeyCode.tab), event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
                        isRecording = false
                        return false
                    }
                    draft.record(KeyCombination(event), conflictWithHost: validate)
                    isRecording = false
                    return true
                } resigned: { isRecording = false }
            }
        }
        .onDisappear { isRecording = false }
    }

    private var title: some View { Text(label).font(JadeTypography.controlCompact) }

    @ViewBuilder private var value: some View {
        if isRecording {
            JadeTagPill(title: text("settings.shortcuts.recording"), icon: .command, material: .celadonJade)
        } else if let combination = draft.combination {
            WeaveKeycapBadge(combination.displayString)
                .accessibilityLabel(label)
                .accessibilityValue(combination.displayString)
                .accessibilityIdentifier("gallery.library.shortcut.value")
        } else {
            Text(text("gallery.library.unassigned")).font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
        }
    }

    @ViewBuilder private var buttons: some View {
        JadePill(text(isRecording ? "settings.shortcuts.cancelRecording" : "settings.shortcuts.rebind"),
                 emphasis: .soft, height: 31, horizontalPadding: 12) {
            isRecording.toggle()
        }
        .accessibilityIdentifier("gallery.library.shortcut.record")
        if draft.combination != nil && !isRecording {
            JadeIconButton(icon: .xmark, title: text("gallery.library.clearBinding"), size: 28, standAlone: false) {
                draft = JadeShortcutDraft()
            }
        }
    }
}

private extension KeyCombination {
    init(_ event: NSEvent) {
        var mods: ShortcutModifiers = []
        if event.modifierFlags.contains(.command) { mods.insert(.command) }
        if event.modifierFlags.contains(.shift) { mods.insert(.shift) }
        if event.modifierFlags.contains(.option) { mods.insert(.option) }
        if event.modifierFlags.contains(.control) { mods.insert(.control) }
        self.init(keyCode: UInt32(event.keyCode), modifiers: mods)
    }
}

/// A local key monitor exists only during recording, scoped to the initiating window.
private struct LocalShortcutListener: NSViewRepresentable {
    let receive: (NSEvent) -> Bool
    let resigned: () -> Void

    func makeNSView(context: Context) -> Listener { Listener() }

    func updateNSView(_ view: Listener, context: Context) {
        view.receive = receive
        view.resigned = resigned
    }

    static func dismantleNSView(_ view: Listener, coordinator: ()) { view.stop() }

    @MainActor final class Listener: NSView {
        var receive: ((NSEvent) -> Bool)?
        var resigned: (() -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(resign),
                                                   name: NSWindow.didResignKeyNotification, object: window)
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
                guard let window, event.window === window, let self else { return event }
                return self.receive?(event) == true ? nil : event
            }
        }

        @objc private func resign() { stop(); resigned?() }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        }

        isolated deinit {
            stop()
        }
    }
}
#endif
