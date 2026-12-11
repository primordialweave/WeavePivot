#if DEBUG || WEAVE_DEV_UI
import SwiftUI
import WeaveKernelCore
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

struct GalleryOverlaysView: View {
    let text: (String) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GalleryPresentationPair {
                GalleryPresentationCard(key: "overlay.menu", text: text) { GalleryMenuExample(text: text) }
                GalleryPresentationCard(key: "overlay.preview", text: text) { GalleryPreviewExample(text: text) }
            }
            GalleryPresentationPair {
                GalleryPresentationCard(key: "overlay.popover", text: text) { GalleryPopoverExample(text: text) }
                GalleryPresentationCard(key: "overlay.edit", text: text) { GalleryEditExample(text: text) }
            }
            GalleryPresentationPair {
                GalleryPresentationCard(key: "overlay.confirm", text: text) { GalleryConfirmExample(text: text) }
                GalleryPresentationCard(key: "overlay.alert", text: text) { GalleryAlertExample(text: text) }
            }
            GalleryPresentationCard(key: "overlay.system", text: text) { GallerySystemExample(text: text) }
        }
    }
}

private struct GalleryMenuExample: View {
    let text: (String) -> String
    @State private var result: String?
    private let formats = ["Text", "Markdown"]

    var body: some View {
        HStack(spacing: 10) {
            JadeCommandMenu(title: text("gallery.present.copyAs"), optionsLabel: text("gallery.present.copyAs"), icon: .copy) {
                menuEntries
            }
            HStack(spacing: 5) {
                JadeIcon(name: .document, size: 16, style: .duoJade)
                Text(verbatim: "Weave.txt")
                    .font(JadeTypography.controlCompact)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .jadeSurface(.inset, radius: 10)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .jadeContextMenu { menuEntries }
            .jadeTooltip(text("gallery.present.contextHint"), icon: .document)
            .accessibilityHint(text("gallery.present.contextHint"))
            if let result { JadeTagPill(title: result == "Text" ? text("gallery.present.plain") : result, icon: .checkCircle) }
        }
    }

    @JadeMenuBuilder
    private var menuEntries: [JadeMenuEntry] {
        JadeMenuEntry.item(
            text("gallery.present.plain"),
            id: "format.Text",
            icon: .text,
            selected: result == "Text"
        ) {
            result = "Text"
        }
        JadeMenuEntry.item(
            "Markdown",
            id: "format.Markdown",
            icon: .document,
            selected: result == "Markdown"
        ) {
            result = "Markdown"
        }
    }
}

private struct GalleryPopoverExample: View {
    let text: (String) -> String
    @State private var policy = 0
    @State private var selection: Set<Int> = [0]
    @State private var draft: Set<Int> = []
    @State private var restoringFocus = false
    @State private var open = false
    @FocusState private var trigger: Bool
    private let options = ["image", "text", "link"]

    var body: some View {
        let isTriggerFocused = trigger
        VStack(alignment: .leading, spacing: 9) {
            JadeSegmentedControl(titles: [text("gallery.present.immediate"), text("gallery.present.onApply")],
                                 selection: $policy, style: .celadon, height: 30)
                .frame(maxWidth: 350)
            HStack {
                JadePill(text("gallery.present.chooseTypes"), icon: .sortFilter, emphasis: .soft, height: 32) {
                    draft = selection
                    restoringFocus = false
                    open = true
                }
                .focusable()
                .focused($trigger)
                .jadeFocusRing(isTriggerFocused, in: Capsule())
                .jadePopover(isPresented: $open, edge: .bottom) {
                    JadePopoverContent(title: text("gallery.present.chooseTypes")) {
                        ForEach(options.indices, id: \.self) { i in
                            Toggle(text("gallery.present." + options[i]), isOn: Binding(
                                get: { draft.contains(i) },
                                set: { selected in
                                    if selected { draft.insert(i) } else { draft.remove(i) }
                                    if policy == 0 { selection = draft }
                                }
                            ))
                            .toggleStyle(.jadeCheckbox)
                        }
                        HStack {
                            JadePill(text(policy == 0 ? "gallery.present.close" : "gallery.present.cancel"), height: 30) { restoringFocus = true; open = false }
                                .keyboardShortcut(.cancelAction)
                            if policy == 1 {
                                JadePill(text("gallery.present.apply"), emphasis: .soft, height: 30) { selection = draft; restoringFocus = true; open = false }
                            }
                        }
                    }
                }
                .onChange(of: open) { _, presented in if !presented && restoringFocus { trigger = true } }
                Text(selection.sorted().map { text("gallery.present." + options[$0]) }.joined(separator: " · "))
                    .font(JadeTypography.caption)
            }
        }
    }
}

private struct GalleryPreviewExample: View {
    let text: (String) -> String
    @State private var open = false
    @FocusState private var trigger: Bool

    var body: some View {
        let isTriggerFocused = trigger
        JadeSelectableRow("Weave.txt", selected: true, height: 40, radius: 10, action: openPreview) {
            JadeIcon(name: .document, size: 24, style: .relief)
        } trailing: {
            WeaveKeycapBadge("Space")
        }
        .focusable()
        .focused($trigger)
        .jadeFocusRing(isTriggerFocused, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityIdentifier("gallery.present.preview.trigger")
        .onKeyPress(.space) { openPreview(); return .handled }
        .jadeModal(isPresented: $open, onDismiss: {
            Task { @MainActor in
                await Task.yield()
                trigger = true
            }
        }) {
            JadeQuickPreviewSheet(title: "Weave.txt", closeTitle: text("gallery.present.close"),
                                  dismiss: { open = false }) {
                Text(text("gallery.present.previewText")).font(JadeTypography.body).textSelection(.enabled)
            }
        }
    }

    private func openPreview() {
        trigger = false
        open = true
    }

}

private struct GalleryEditExample: View {
    let text: (String) -> String
    @State private var note = "Weave"
    @State private var draft = ""
    @State private var open = false
    @State private var focusRequest = 0
    @FocusState private var trigger: Bool

    var body: some View {
        let isTriggerFocused = trigger
        HStack {
            JadePill(text("gallery.present.edit"), icon: .pencil, emphasis: .soft, height: 32) {
                draft = note
                open = true
            }
            .focusable()
            .focused($trigger)
            .jadeFocusRing(isTriggerFocused, in: Capsule())
            Text(verbatim: note).lineLimit(2).font(JadeTypography.caption)
        }
        .jadeModal(isPresented: $open, onDismiss: { trigger = true }) {
            JadeEditSheet(title: text("gallery.present.editNote"), cancelTitle: text("gallery.present.cancel"),
                          saveTitle: text("gallery.present.save"), canSave: !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          cancel: { open = false }, save: { note = draft; open = false }) {
                JadeFoundationEditor(title: text("gallery.present.sampleText"), value: $draft, multiline: true,
                                     focusRequest: focusRequest)
                JadeHelpPopover(title: text("gallery.present.editHelp"), explanation: text("gallery.present.editKeys"),
                                closeTitle: text("gallery.present.close"))
            }
            .task { await Task.yield(); focusRequest += 1 }
        }
    }
}

private struct GalleryConfirmExample: View {
    let text: (String) -> String
    @State private var entries = ["A", "B", "C"]
    @State private var open = false
    @FocusState private var targetFocused: Bool

    var body: some View {
        let isTargetFocused = targetFocused
        HStack(spacing: 10) {
            JadePill(
                text(entries.isEmpty ? "gallery.present.restoreExamples" : "gallery.present.clearExamples"),
                icon: entries.isEmpty ? .plus : .trash,
                emphasis: entries.isEmpty ? .soft : .prominent,
                material: entries.isEmpty ? nil : .cinnabarRed,
                height: 32
            ) {
                if entries.isEmpty { entries = ["A", "B", "C"] } else { open = true }
            }
            .focusable()
            .focused($targetFocused)
            .jadeFocusRing(isTargetFocused, in: Capsule())
            JadeBadge(count: entries.count, compact: true)
        }
        .jadeModal(isPresented: $open, onDismiss: { targetFocused = true }) {
            ConfirmSheet(model: .init(title: text("gallery.present.confirmTitle"),
                                      scopeSummary: String(format: text("gallery.present.confirmScope"), entries.count),
                                      externalFilesNotice: text("component.confirm.externalSafe"),
                                      confirmTitle: text("gallery.present.clearExamples"), cancelTitle: text("gallery.present.cancel")),
                         safeCancelFocus: true, onCancel: { open = false },
                         onConfirm: { entries.removeAll(); open = false })
        }
    }
}

private struct GalleryAlertExample: View {
    let text: (String) -> String
    @State private var open = false
    @State private var created = false
    @FocusState private var trigger: Bool

    var body: some View {
        let isTriggerFocused = trigger
        HStack {
            JadePill(text("gallery.present.exportExample"), icon: .export, height: 32) { open = true }
                .focusable()
                .focused($trigger)
                .jadeFocusRing(isTriggerFocused, in: Capsule())
                .jadeModal(isPresented: $open, onDismiss: { trigger = true }) {
                    JadeAlertDialog(
                        tone: .warning,
                        title: text("gallery.present.nameExists"),
                        message: text("gallery.present.collisionMessage"),
                        confirmTitle: text("gallery.present.keepBoth"),
                        cancelTitle: text("gallery.present.cancel"),
                        onCancel: { open = false },
                        onConfirm: { created = true; open = false }
                    )
                }
            if created { Text(verbatim: "Weave 2.txt").font(JadeTypography.caption) }
        }
    }
}

private struct GallerySystemExample: View {
    let text: (String) -> String
    @State private var picker: DemoPanel?
    @State private var chosen = "Weave.txt"
    @State private var draft = ""
    @State private var showPermission = false
    @FocusState private var opener: DemoPanel?
    @State private var lastOpener = DemoPanel.open
    private enum DemoPanel: String, Identifiable { case open, save; var id: String { rawValue } }
    private let examples = ["Weave.txt", "Jade.txt"]

    var body: some View {
        let activeOpener = opener
        VStack(alignment: .leading, spacing: 10) {
            Text(text("gallery.present.synthetic")).font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk)
            HStack(spacing: 8) {
                ForEach([DemoPanel.open, .save]) { mode in
                    JadePill(
                        text("gallery.present.panel." + mode.rawValue),
                        icon: mode == .open ? .folderOpen : .save,
                        height: 32
                    ) {
                        lastOpener = mode
                        draft = mode == .open ? examples[0] : chosen
                        picker = mode
                    }
                    .focusable()
                    .focused($opener, equals: mode)
                    .jadeFocusRing(activeOpener == mode, in: Capsule())
                }
                Text(verbatim: chosen)
                    .lineLimit(1)
                    .font(JadeTypography.captionMedium)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .accessibilityIdentifier("gallery.present.system.filename")
            }
            JadePill(text("gallery.present.demoPermission"), icon: .permissionKey, emphasis: .soft, height: 32) { showPermission = true }
                .jadeModal(isPresented: $showPermission) {
                    JadeSheetContainer(
                        title: text("gallery.present.demoPermission"),
                        icon: .permissionKey,
                        minWidth: 380
                    ) {
                        GalleryPermissionExample(text: text)
                    } footer: {
                        Spacer()
                        JadePill(text("gallery.present.close"), height: 32) { showPermission = false }.keyboardShortcut(.cancelAction)
                    }
                }
        }
        .jadeModal(item: $picker, onDismiss: { opener = lastOpener }) { mode in
            JadeEditSheet(title: text("gallery.present.panel." + mode.rawValue), cancelTitle: text("gallery.present.cancel"),
                          saveTitle: text("gallery.present.useSelection"), canSave: !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          cancel: { picker = nil }, save: { chosen = draft; picker = nil }) {
                if mode == .open {
                    ForEach(examples, id: \.self) { name in
                        JadeSelectableRow(name, selected: draft == name, height: 34, action: { draft = name }) {
                            JadeIcon(name: .document)
                        }
                    }
                } else {
                    JadeFoundationEditor(title: text("gallery.present.outputName"), value: $draft)
                }
            }
        }
    }
}
#endif
