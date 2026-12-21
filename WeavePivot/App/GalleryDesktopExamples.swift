#if DEBUG || WEAVE_DEV_UI
import SwiftUI
import WeavePluginKit
import WeaveDesignSystem

struct GalleryFileLocationExample: View {
    let text: (String) -> String
    @State private var selection: String?
    @State private var pending = "Exports"
    @State private var unavailable = false
    @State private var isChoosing = false
    private let directories = ["Exports", "Design", "Archive"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            JadeFileLocationField(
                label: text("gallery.library.destination"), url: selection.map { URL(filePath: "/Gallery/\($0)") },
                isUnavailable: unavailable, placeholder: text("gallery.library.noLocation"),
                unavailableLabel: text("gallery.library.locationError"),
                chooseLabel: text(selection == nil ? "gallery.library.choose" : "gallery.library.change"),
                clearLabel: text("a11y.folder.clear"),
                choose: { pending = selection ?? directories[0]; isChoosing = true },
                clear: { selection = nil; unavailable = false }
            )
            Toggle(text("gallery.library.locationUnavailable"), isOn: $unavailable)
                .toggleStyle(.jadeCheckbox)
                .disabled(selection == nil)
        }
        .jadeModal(isPresented: $isChoosing) {
            VStack(alignment: .leading, spacing: 12) {
                JadeSectionHeader(text("gallery.library.sampleFolders"), showsRule: true)
                ForEach(directories, id: \.self) { directory in
                    JadeSelectableRow(directory, selected: directory == pending, height: 35) {
                        pending = directory
                    } leading: { JadeIcon(name: .folderOpen, size: 20, style: .duoJade) }
                }
                HStack {
                    Spacer()
                    JadePill(text("component.action.cancel"), height: 32) { isChoosing = false }
                        .keyboardShortcut(.cancelAction)
                    JadePill(text("gallery.library.choose"), emphasis: .prominent, height: 32) {
                        selection = pending
                        unavailable = false
                        isChoosing = false
                    }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(minWidth: 320)
            .foregroundStyle(JadePalette.ink)
            .background(JadePalette.milky)
        }
    }
}

struct GalleryShortcutExample: View {
    let text: (String) -> String
    private let occupied = KeyCombination(keyCode: KeyCode.ansiT, modifiers: [.control, .option])
    @State private var draft = JadeShortcutDraft(KeyCombination(keyCode: KeyCode.ansiD, modifiers: [.shift, .command]))

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            JadeShortcutRecorder(draft: $draft, label: text("gallery.library.sampleCommand"), text: text) { candidate in
                candidate == occupied ? .duplicateWithinApp(conflictingAction: .openHub) : nil
            }
            JadeDetailRow(title: text("gallery.library.occupied"), value: occupied.displayString)
        }
    }
}

struct GalleryBatchBarExample: View {
    let text: (String) -> String
    @State private var selection: Set<Int> = [0, 1]
    @State private var pinned = Set<Int>()
    @State private var output = ""
    @State private var compact = false
    private let sampleKeys = ["clipboard.filter.text", "clipboard.filter.image", "clipboard.filter.file"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { choices; Spacer(); widthControl }
                VStack(alignment: .leading, spacing: 6) { choices; widthControl }
            }
            JadeBatchActionBar(
                selectedCount: selection.count,
                selectedLabel: String(format: text("gallery.library.selectedCount"), selection.count),
                actions: [
                    JadeBatchActionItem(id: "copy", title: text("gallery.library.copy"), jadeIcon: .copy,
                                        isEnabled: !selection.isEmpty) { merge(separator: " · ") },
                    JadeBatchActionItem(id: "pin", title: text(allPinned ? "gallery.library.unpin" : "gallery.library.pin"),
                                        jadeIcon: .pin, isEnabled: !selection.isEmpty) {
                        if allPinned { pinned.subtract(selection) } else { pinned.formUnion(selection) }
                    }
                ],
                additionalMenu: JadeBatchActionMenu(title: text("gallery.library.merge"), jadeIcon: .merge, choices: [
                    JadeBatchActionItem(id: "lines", title: text("gallery.library.lines"), jadeIcon: .merge,
                                        isEnabled: selection.count > 1) { merge(separator: "\n") },
                    JadeBatchActionItem(id: "commas", title: text("gallery.library.commas"), jadeIcon: .mergeComma,
                                        isEnabled: selection.count > 1) { merge(separator: ", ") }
                ]),
                overflowTitle: text("gallery.library.more"), showsWhenEmpty: true
            )
            .frame(maxWidth: compact ? 220 : .infinity)
            if !output.isEmpty { Text(verbatim: output).font(JadeTypography.caption).textSelection(.enabled) }
        }
    }

    private var allPinned: Bool { !selection.isEmpty && selection.isSubset(of: pinned) }

    private var choices: some View {
        HStack(spacing: 9) {
            ForEach(sampleKeys.indices, id: \.self) { index in
                Toggle(isOn: Binding(
                    get: { selection.contains(index) },
                    set: { if $0 { selection.insert(index) } else { selection.remove(index) } }
                )) {
                    HStack(spacing: 2) {
                        Text(text(sampleKeys[index]))
                        if pinned.contains(index) { JadeIcon(name: .pinFilled, size: 13, style: .relief) }
                    }
                }
                .toggleStyle(.jadeCheckbox)
                .accessibilityValue(pinned.contains(index) ? text("gallery.library.pinned") : "")
            }
        }
    }

    private var widthControl: some View {
        Toggle(text("gallery.library.compact"), isOn: $compact)
            .toggleStyle(.jadeCheckbox)
            .accessibilityIdentifier("gallery.library.batch.compact")
    }

    private func merge(separator: String) {
        output = selection.sorted().map { text(sampleKeys[$0]) }.joined(separator: separator)
    }
}
#endif
