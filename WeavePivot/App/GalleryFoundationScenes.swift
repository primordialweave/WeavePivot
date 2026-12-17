#if DEBUG || WEAVE_DEV_UI
import Foundation
import SwiftUI
import WeaveDesignSystem

struct GalleryFoundationSceneView: View {
    enum Kind { case validatedInput, searchablePicker, numericInput }
    let kind: Kind
    let text: (String) -> String

    @State private var alias = ""
    @State private var note = ""
    @State private var pattern = ""
    @State private var aliasFocus = 0
    @State private var ruleFocus = 0
    @State private var saved = false
    @State private var chosen: String? = "desk"
    @State private var quality = 70
    private func t(_ key: String) -> String { text("gallery.base." + key) }

    var body: some View {
        switch kind {
        case .validatedInput:
            VStack(alignment: .leading, spacing: 12) {
                JadeFoundationEditor(title: t("alias"), value: $alias, placeholder: t("aliasHint"), focusRequest: aliasFocus,
                                     validate: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? t("nameError") : nil },
                                     onSubmit: save)
                JadeFoundationEditor(title: t("rule"), value: $pattern, placeholder: "[0-9]+",
                                     help: t("ruleHelp"), focusRequest: ruleFocus, validate: error, onSubmit: save)
                JadeFoundationEditor(title: t("note"), value: $note, placeholder: t("note"), multiline: true)
                HStack {
                    Spacer()
                    JadePill(t(saved ? "saved" : "save"), icon: saved ? .checkCircle : .save, emphasis: .prominent, height: 32, action: save)
                }
            }
            .onChange(of: alias) { saved = false }.onChange(of: pattern) { saved = false }.onChange(of: note) { saved = false }
        case .searchablePicker:
            JadeChoicePicker(label: t("application"), choices: [
                JadeChoice(id: "desk", title: t("desk"), detail: "01"),
                JadeChoice(id: "notes.a", title: t("notes"), detail: "A"),
                JadeChoice(id: "notes.b", title: t("notes"), detail: "B"),
                JadeChoice(id: "archive", title: t("archive"), enabled: false)
            ], selection: $chosen, placeholder: t("choose"), searchLabel: t("search"), clearLabel: t("clear"),
                             clearSelectionLabel: t("clearSelection"), emptyLabel: t("noMatch"))
        case .numericInput:
            JadePreciseNumber(label: t("quality"), value: $quality, scale: JadeIntegerScale(20...100, step: 5), unit: "%",
                              minusLabel: t("decrease"), plusLabel: t("increase"), invalidHint: t("numericError"))
        }
    }

    private func error(_ pattern: String) -> String? {
        if pattern.isEmpty { return nil }
        do { _ = try NSRegularExpression(pattern: pattern); return nil }
        catch {
            return pattern.contains("[") && !pattern.contains("]") ? t("bracketError") : t("regexError")
        }
    }

    private func save() {
        guard !JadeFoundationEditor.hasMarkedText else { return }
        if alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { aliasFocus += 1 }
        else if error(pattern) != nil { ruleFocus += 1 }
        else { saved = true }
    }
}
#endif
