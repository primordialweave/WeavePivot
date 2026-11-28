import SwiftUI

struct DesignSystemSettingsPage: View {
    private enum Section: Int, CaseIterable {
        case fields, tokens, materials, icons

        var key: String { "designSystem.section.\(self)" }
    }

    let text: (String) -> String
    @State private var section = Section.fields

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            VStack(alignment: .leading, spacing: 0) {
                if width >= 750 {
                    HStack(spacing: 18) {
                        heading
                        Spacer(minLength: 0)
                        sectionTabs.frame(maxWidth: 530)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 14)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        heading
                        sectionTabs
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 12)
                }
                JadeDivider(opacity: 0.14)
                    .padding(.horizontal, 18)
                switch section {
                case .fields:
                    GalleryComponentLibrary(text: text, width: width)
                case .tokens:
                    catalogPage { DesignSystemTokensView(text: text) }
                case .materials:
                    catalogPage { DesignSystemMaterialsView(text: text) }
                case .icons:
                    catalogPage { DesignSystemIconsView(text: text) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .jadeSurface(.shell, radius: 21)
        }
        .foregroundStyle(JadePalette.ink)
    }

    private func catalogPage(@ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            content()
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .id(section)
        .transition(.identity)
        .animation(nil, value: section)
    }

    private var heading: some View {
        HStack(spacing: 11) {
            JadeGlyph(.designSystem, size: 42)
            Text(text("settings.tab.designSystem"))
                .font(JadeTypography.panelTitle)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var sectionTabs: some View {
        JadeSegmentedControl(
            titles: Section.allCases.map { text($0 == .fields ? "gallery.library.components" : $0.key) },
            jadeIcons: [.componentBlock, .designTokens, .sketchGem, .iconAtlas],
            selection: Binding(get: { section.rawValue }, set: { section = Section(rawValue: $0) ?? .fields }),
            height: 37, fontSize: 14,
            accessibilityIdentifiers: Section.allCases.map(\.key)
        )
    }
}

struct DesignSystemFieldsView: View {
    private enum Item: String, CaseIterable {
        case text, image, file
        var key: String { "clipboard.filter.\(rawValue)" }
        var icon: JadeIconName {
            switch self {
            case .text: .text
            case .image: .image
            case .file: .files
            }
        }
    }

    let text: (String) -> String
    let width: CGFloat
    @Environment(\.jadeAccentMaterial) private var accent
    @State private var query = ""
    @State private var toolbarQuery = ""
    @State private var toolbarFocusRequest = 0
    @State private var name = ""
    @State private var note = ""
    @State private var enabled = true
    @State private var checked = true
    @State private var kind = Item.image
    @State private var layout = 0
    @State private var filter: Item?
    @State private var amount = 65.0
    @State private var sampleMaterial: JadeMaterial?
    @FocusState private var focusedInput: Input?

    private enum Input { case name, note }
    private var material: JadeMaterial { sampleMaterial ?? accent }
    private var visibleItems: [Item] {
        ([kind] + Item.allCases.filter { $0 != kind }).filter { item in
            let title = itemTitle(item)
            return (filter == nil || filter == item)
                && [query, toolbarQuery].allSatisfy { $0.isEmpty || title.localizedStandardContains($0) }
        }
    }

    var body: some View {
        Group {
            if width >= 735 {
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 16) {
                        choiceFields
                        inputFields
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 16) {
                        preview
                        readouts
                    }
                    .frame(width: min(310, width * 0.31))
                }
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    choiceFields
                    preview
                    inputFields
                    readouts
                }
            }
        }
        .environment(\.jadeAccentMaterial, material)
        .background {
            Button(text("designSystem.field.toolbarSearch")) { toolbarFocusRequest += 1 }
                .keyboardShortcut("k", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func group(_ key: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            JadeSectionHeader(text(key), showsRule: true)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 9) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 18)
    }

    private func row(_ field: String, @ViewBuilder control: () -> some View) -> some View {
        let fieldControl = control()
        return JadeAdaptiveFormRow(title: text("designSystem.field.\(field)"), labelWidth: 110) {
            fieldControl
                .accessibilityIdentifier("designSystem.field.\(field)")
                .frame(maxWidth: .infinity, minHeight: 35, alignment: .leading)
        }
    }

    private var choiceFields: some View {
        group("designSystem.fields.selection") {
            row("color") {
                HStack(spacing: 6) {
                    ForEach(JadeMaterial.accentChoices) { stone in
                        let label = text("jade.material.\(stone.rawValue)")
                        JadeColorSwatch(material: stone, selected: stone == material, tooltipLabel: label) {
                            sampleMaterial = stone
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            row("slider") {
                JadeSlider(label: text("designSystem.field.slider"), value: $amount, range: 0...100,
                           display: (amount / 100).formatted(.percent))
            }
            row("segments") {
                JadeSegmentedControl(titles: [text("desk.view.grid"), text("desk.view.list")],
                                     jadeIcons: [.grid, .list], selection: $layout,
                                     style: .celadon, height: 32, fontSize: 13.5)
            }
            row("dropdown") {
                JadeDropdown(label: text("designSystem.field.dropdown"), value: Binding(
                    get: { text(kind.key) },
                    set: { selected in
                        if let item = Item.allCases.first(where: { text($0.key) == selected }) { kind = item }
                    }
                ), options: Item.allCases.map { text($0.key) })
            }
            row("filter") {
                FilterChipBar(
                    items: ([nil] + Item.allCases.map(Optional.some)).map { item in
                        FilterChipItem(id: item, title: text(item?.key ?? "clipboard.filter.all"))
                    },
                    selection: $filter,
                    jadeStyle: true
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            row("switch") {
                Toggle(text("designSystem.field.switch"), isOn: $enabled)
                    .toggleStyle(.jadeSwitch)
                    .accessibilityValue(text(enabled ? "designSystem.field.on" : "designSystem.field.off"))
            }
            row("checkbox") {
                Toggle(text("designSystem.field.selected"), isOn: $checked)
                    .toggleStyle(.jadeCheckbox)
            }
        }
    }

    private var inputFields: some View {
        group("designSystem.fields.input") {
            row("text") {
                TextField(text("designSystem.field.namePlaceholder"), text: $name)
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .font(JadeTypography.caption)
                    .focused($focusedInput, equals: .name)
                    .padding(.horizontal, 13)
                    .frame(minHeight: 35)
                    .modifier(JadeEditorWell(focused: focusedInput == .name, radius: 14))
                    .accessibilityLabel(text("designSystem.field.text"))
            }
            row("search") {
                WeaveSearchField(query: $query, placeholder: text("designSystem.field.searchPlaceholder"),
                                 clearAccessibilityLabel: text("component.search.clear"), presentation: .jade)
            }
            row("toolbarSearch") {
                ShellWorkspaceSearchField(prompt: text("designSystem.field.searchPlaceholder"),
                                          clearLabel: text("component.search.clear"), text: $toolbarQuery,
                                          focusRequest: toolbarFocusRequest, accessibilityID: "designSystem.field.toolbarSearch")
            }
            row("multiline") {
                TextEditor(text: $note)
                    .font(JadeTypography.caption)
                    .focusEffectDisabled()
                    .focused($focusedInput, equals: .note)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 58)
                    .modifier(JadeEditorWell(focused: focusedInput == .note, radius: 12))
                    .accessibilityLabel(text("designSystem.field.multiline"))
            }
        }
    }

    private func itemTitle(_ item: Item) -> String {
        item == kind && !name.isEmpty ? name : text(item.key)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 11) {
            JadeSectionHeader(text("designSystem.fields.preview"), showsRule: true)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 8) {
                if visibleItems.isEmpty {
                    JadeGlyph(.search, size: 38)
                    Text(text("designSystem.fields.noMatches")).font(JadeTypography.caption)
                } else if layout == 0 {
                    HStack(alignment: .top, spacing: 6) {
                        ForEach(visibleItems, id: \.self) { item in
                            VStack(spacing: 6) {
                                sampleIcon(item)
                                Text(itemTitle(item)).font(JadeTypography.captionMedium).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    ForEach(visibleItems, id: \.self) { item in
                        HStack(spacing: 10) {
                            sampleIcon(item)
                            Text(itemTitle(item)).font(JadeTypography.captionMedium).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                }
                if !note.isEmpty {
                    Text(note).font(JadeTypography.caption).lineLimit(2)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 150)
            .background { JadeWallpaper() }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(JadePalette.deep.opacity(0.14), lineWidth: 0.9)
                    .allowsHitTesting(false)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 18)
    }

    private func sampleIcon(_ item: Item) -> some View {
        JadeGlyph(item.icon, size: (layout == 0 ? 36 : 18) + amount * 0.20, material: material)
            .overlay(alignment: .topTrailing) {
                if checked && item == kind {
                    JadeCheckBadge(selected: true, size: 15)
                }
            }
    }

    private var readouts: some View {
        group("designSystem.fields.readouts") {
            readout("tag") { JadeTagPill(title: itemTitle(kind), icon: .tag) }
            readout("count") { JadeBadge(count: visibleItems.count, style: .accent) }
            readout("status") {
                JadeStatusPill(text: text(enabled ? "designSystem.field.on" : "designSystem.field.off"), active: enabled)
            }
            readout("keycap") { WeaveKeycapBadge("⌘K") }
            JadeDetailRow(title: text("designSystem.field.detail"), value: text("jade.material.\(material.rawValue)"))
                .accessibilityIdentifier("designSystem.field.detail")
        }
    }

    private func readout(_ field: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: 6) {
            Text(text("designSystem.field.\(field)")).font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk)
            Spacer(minLength: 4)
            value().accessibilityIdentifier("designSystem.field.\(field)")
        }
        .frame(minHeight: 29)
    }
}

private struct JadeEditorWell: ViewModifier {
    let focused: Bool
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.jadeSurface(.inset, radius: radius)
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: radius)
                        .strokeBorder(WeaveColorToken.borderJadeFocus.color, lineWidth: 1.5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}
