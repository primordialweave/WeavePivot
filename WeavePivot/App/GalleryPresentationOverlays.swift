import SwiftUI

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
        HStack {
            JadeCommandMenu(title: text("gallery.present.copyAs"), optionsLabel: text("gallery.present.copyAs")) { actions }
            Text(verbatim: "Weave.txt")
                .padding(7)
                .contentShape(Rectangle())
                .contextMenu { actions }
                .accessibilityHint(text("gallery.present.contextHint"))
            if let result { JadeTagPill(title: result == "Text" ? text("gallery.present.plain") : result, icon: .check) }
        }
    }

    @ViewBuilder private var actions: some View {
        ForEach(formats, id: \.self) { format in
            Button(format == "Text" ? text("gallery.present.plain") : format) {
                result = format
            }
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
        VStack(alignment: .leading, spacing: 9) {
            JadeSegmentedControl(titles: [text("gallery.present.immediate"), text("gallery.present.onApply")],
                                 selection: $policy, style: .celadon, height: 30)
                .frame(maxWidth: 350)
            HStack {
                JadePill(text("gallery.present.chooseTypes"), icon: .sliders, emphasis: .soft, height: 32) {
                    draft = selection
                    restoringFocus = false
                    open = true
                }
                .focusable()
                .focused($trigger)
                .popover(isPresented: $open) {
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
        JadeSelectableRow("Weave.txt", selected: true, height: 40, radius: 10, action: openPreview) {
            JadeIcon(name: .document, size: 24, style: .relief)
        } trailing: {
            WeaveKeycapBadge("Space")
        }
        .focusable()
        .focused($trigger)
        .accessibilityIdentifier("gallery.present.preview.trigger")
        .onKeyPress(.space) { openPreview(); return .handled }
        .sheet(isPresented: $open, onDismiss: {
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
        HStack {
            JadePill(text("gallery.present.edit"), icon: .pencil, emphasis: .soft, height: 32) {
                draft = note
                open = true
            }
            .focusable()
            .focused($trigger)
            Text(verbatim: note).lineLimit(2).font(JadeTypography.caption)
        }
        .sheet(isPresented: $open, onDismiss: { trigger = true }) {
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
        HStack {
            JadePill(text(entries.isEmpty ? "gallery.present.restoreExamples" : "gallery.present.clearExamples"),
                     icon: entries.isEmpty ? .plus : .trash, height: 32) {
                if entries.isEmpty { entries = ["A", "B", "C"] } else { open = true }
            }
            .focusable()
            .focused($targetFocused)
            JadeBadge(count: entries.count, compact: true)
        }
        .sheet(isPresented: $open, onDismiss: { targetFocused = true }) {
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
        HStack {
            JadePill(text("gallery.present.exportExample"), icon: .export, height: 32) { open = true }
                .focusable()
                .focused($trigger)
                .alert(text("gallery.present.nameExists"), isPresented: $open) {
                    Button(text("gallery.present.keepBoth")) { created = true }
                    Button(text("gallery.present.cancel"), role: .cancel) {}
                } message: {
                    Text(text("gallery.present.collisionMessage"))
                }
                .onChange(of: open) { _, shown in if !shown { trigger = true } }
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
        VStack(alignment: .leading, spacing: 9) {
            Text(text("gallery.present.synthetic")).font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk)
            HStack {
                ForEach([DemoPanel.open, .save]) { mode in
                    JadePill(text("gallery.present.panel." + mode.rawValue), icon: .files, height: 32) {
                        lastOpener = mode
                        draft = mode == .open ? examples[0] : chosen
                        picker = mode
                    }
                    .focusable()
                    .focused($opener, equals: mode)
                }
                Text(verbatim: chosen).lineLimit(1).font(JadeTypography.caption)
                    .accessibilityIdentifier("gallery.present.system.filename")
            }
            JadePill(text("gallery.present.demoPermission"), icon: .shield, height: 32) { showPermission = true }
                .sheet(isPresented: $showPermission) {
                    VStack(alignment: .leading, spacing: 12) {
                        GalleryPermissionExample(text: text)
                        JadePill(text("gallery.present.close"), height: 32) { showPermission = false }.keyboardShortcut(.cancelAction)
                    }
                    .padding(18)
                    .frame(minWidth: 360)
                }
        }
        .sheet(item: $picker, onDismiss: { opener = lastOpener }) { mode in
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
