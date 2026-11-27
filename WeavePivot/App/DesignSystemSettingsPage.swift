import SwiftUI

struct DesignSystemSettingsPage: View {
    private enum Section: String, CaseIterable {
        case fields, tokens, materials, icons
    }

    let text: (String) -> String
    @State private var section = Section.fields

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) {
                    heading
                    Spacer(minLength: 0)
                    sectionPicker
                }
                VStack(alignment: .leading, spacing: 10) {
                    heading
                    sectionPicker
                }
            }
            .padding(WeaveSpacing.md.rawValue)
            Divider()
            ScrollView {
                Group {
                    switch section {
                    case .fields: DesignSystemFieldsView(text: text)
                    case .tokens: DesignSystemTokensView(text: text)
                    case .materials: DesignSystemMaterialsView(text: text)
                    case .icons: DesignSystemIconsView(text: text)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(WeaveSpacing.lg.rawValue)
            }
            .id(section)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(JadePalette.ink)
        .background(JadePalette.milky, in: .rect(cornerRadius: WeaveRadius.lg.value))
        .overlay {
            RoundedRectangle(cornerRadius: WeaveRadius.lg.value)
                .strokeBorder(WeaveColorToken.borderSoft.color, lineWidth: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .clipShape(.rect(cornerRadius: WeaveRadius.lg.value))
    }

    private var heading: some View {
        HStack(spacing: 10) {
            JadeGlyph(.sketchGem, size: 38)
            Text(text("settings.tab.designSystem"))
                .font(JadeTypography.panelTitle)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var sectionPicker: some View {
        Picker(text("settings.tab.designSystem"), selection: $section) {
            ForEach(Section.allCases, id: \.self) { section in
                Text(text("designSystem.section.\(section.rawValue)")).tag(section)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .fixedSize()
        .accessibilityIdentifier("designSystem.section")
    }
}

/// Sample edits stay in this view. The gallery has no binding to user preferences or workspace data.
private struct DesignSystemFieldsView: View {
    let text: (String) -> String
    @Environment(\.jadeAccentMaterial) private var accent
    @State private var query = ""
    @State private var toolbarQuery = ""
    @State private var name = ""
    @State private var note = ""
    @State private var enabled = true
    @State private var checked = true
    @State private var kind = "clipboard.filter.text"
    @State private var layout = 0
    @State private var filter = "clipboard.filter.all"
    @State private var amount = 65.0
    @State private var sampleMaterial: JadeMaterial?

    private let kinds = ["clipboard.filter.text", "clipboard.filter.image", "clipboard.filter.file"]
    private let filters = ["clipboard.filter.all", "clipboard.filter.text", "clipboard.filter.image"]
    private let columns = [GridItem(.adaptive(minimum: 228), spacing: 14, alignment: .topLeading)]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            selectionFields
            inputFields
            readouts
        }
        .environment(\.jadeAccentMaterial, sampleMaterial ?? accent)
    }

    @ViewBuilder private var selectionFields: some View {
        JadeSectionHeader(text("designSystem.fields.selection"), showsRule: true)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            field("designSystem.field.dropdown") {
                JadeDropdown(label: text("designSystem.field.dropdown"), value: Binding(
                    get: { text(kind) },
                    set: { title in
                        if let selected = kinds.first(where: { text($0) == title }) { kind = selected }
                    }
                ), options: kinds.map(text))
            }
            field("designSystem.field.segments") {
                JadeSegmentedControl(titles: [text("desk.view.grid"), text("desk.view.list")],
                                     selection: $layout, style: .celadon)
            }
            field("designSystem.field.switch") {
                Toggle(text("designSystem.field.switch"), isOn: $enabled)
                    .toggleStyle(.jadeSwitch)
                    .accessibilityValue(text(enabled ? "designSystem.field.on" : "designSystem.field.off"))
            }
            field("designSystem.field.checkbox") {
                Toggle(text("designSystem.field.selected"), isOn: $checked)
                    .toggleStyle(.jadeCheckbox)
                    .accessibilityLabel(text("designSystem.field.checkbox"))
            }
            field("designSystem.field.filter") {
                FilterChipBar(items: filters.map { FilterChipItem(id: $0, title: text($0)) }, selection: $filter)
            }
            field("designSystem.field.color") {
                HStack(spacing: 4) {
                    ForEach(JadeMaterial.accentChoices) { material in
                        let label = text("jade.material.\(material.rawValue)")
                        JadeColorSwatch(material: material, selected: material == (sampleMaterial ?? accent)) {
                            sampleMaterial = material
                        }
                        .help(label)
                        .accessibilityLabel(label)
                    }
                }
            }
        }
        field("designSystem.field.slider") {
            JadeSlider(label: text("designSystem.field.slider"), value: $amount, range: 0...100,
                       display: (amount / 100).formatted(.percent))
        }
    }

    @ViewBuilder private var inputFields: some View {
        JadeSectionHeader(text("designSystem.fields.input"), showsRule: true)
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
            field("designSystem.field.text") {
                TextField(text("designSystem.field.namePlaceholder"), text: $name)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(text("designSystem.field.text"))
            }
            field("designSystem.field.search") {
                WeaveSearchField(query: $query, placeholder: text("designSystem.field.searchPlaceholder"),
                                 clearAccessibilityLabel: text("component.search.clear"))
            }
            field("designSystem.field.toolbarSearch") {
                ShellWorkspaceSearchField(prompt: text("designSystem.field.searchPlaceholder"),
                                          text: $toolbarQuery, focusRequest: 0,
                                          accessibilityID: "designSystem.field.toolbarSearch")
            }
            field("designSystem.field.multiline") {
                TextEditor(text: $note)
                    .font(JadeTypography.body)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .frame(height: 58)
                    .background(WeaveColorToken.surfaceCanvas.color, in: .rect(cornerRadius: WeaveRadius.xs.value))
                    .accessibilityLabel(text("designSystem.field.multiline"))
            }
        }
    }

    @ViewBuilder private var readouts: some View {
        JadeSectionHeader(text("designSystem.fields.readouts"), showsRule: true)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            field("designSystem.field.tag") {
                JadeTagPill(title: name.isEmpty ? text(kind) : name, icon: .tag)
            }
            field("designSystem.field.count") {
                JadeBadge(count: Int(amount), style: .accent)
            }
            field("designSystem.field.status") {
                JadeStatusPill(text: text(enabled ? "designSystem.field.on" : "designSystem.field.off"),
                               active: enabled)
            }
            field("designSystem.field.keycap") { WeaveKeycapBadge("⌘K") }
        }
        field("designSystem.field.detail") {
            JadeDetailRow(title: text("designSystem.field.color"),
                          value: text("jade.material.\((sampleMaterial ?? accent).rawValue)"))
        }
    }

    private func field(_ key: String, @ViewBuilder control: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text(key))
                .font(JadeTypography.captionMedium)
                .foregroundStyle(JadePalette.secondaryInk)
            control()
                .accessibilityIdentifier(key)
                .frame(minHeight: 36, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WeaveColorToken.surfaceCard.color, in: .rect(cornerRadius: WeaveRadius.sm.value))
        .overlay {
            RoundedRectangle(cornerRadius: WeaveRadius.sm.value)
                .strokeBorder(WeaveColorToken.borderSoft.color, lineWidth: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
