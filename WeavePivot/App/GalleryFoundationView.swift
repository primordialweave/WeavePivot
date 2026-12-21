#if DEBUG || WEAVE_DEV_UI
import SwiftUI
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

enum GalleryFoundationGroup: String, CaseIterable, Identifiable {
    case buttons, iconButtons, menus, links, switches, checkboxes, radio, pickers, editors, numbers, tags, colors
    case navigation, toolbar, forms, disclosure, dividers, table, details, inspector, hierarchy

    var id: Self { self }
    var isNavigation: Bool {
        switch self {
        case .navigation, .toolbar, .forms, .disclosure, .dividers, .table, .details, .inspector, .hierarchy: true
        default: false
        }
    }
}

struct GalleryFoundationView: View {
    let text: (String) -> String
    @State private var family = 0
    private var rows: [[GalleryFoundationGroup]] {
        if family == 0 {
            return [[.buttons, .iconButtons], [.menus, .links], [.checkboxes, .radio],
                    [.switches, .colors], [.pickers], [.editors], [.numbers, .tags]]
        }
        return [[.navigation, .disclosure], [.dividers, .details], [.toolbar], [.forms], [.table], [.inspector], [.hierarchy]]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            JadeSegmentedControl(
                titles: [text("gallery.base.actionFamily"), text("gallery.base.navigationFamily")],
                jadeIcons: [.sliders, .layoutSplit],
                selection: $family,
                style: .celadon,
                height: 32,
                fontSize: 13.5,
                accessibilityIdentifiers: ["gallery.base.family.actions", "gallery.base.family.navigation"]
            )
            .frame(maxWidth: 380)

            ForEach(rows, id: \.self) { row in
                if row.count == 1, let group = row.first {
                    section(group)
                } else {
                    GalleryPresentationPair {
                        ForEach(row) { section($0) }
                    }
                }
            }
        }
    }

    private func section(_ group: GalleryFoundationGroup) -> some View {
        let groupID = "gallery.base.group." + group.rawValue
        return GallerySpecimenCard(title: text(groupID)) {
            Group {
                if group.isNavigation { GalleryFoundationNavigation(group: group, text: text) }
                else { GalleryFoundationActions(group: group, text: text) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(groupID)
        }
    }
}

private struct GalleryFoundationActions: View {
    let group: GalleryFoundationGroup
    let text: (String) -> String
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @State private var busy = false
    @State private var task: Task<Void, Never>?
    @State private var count = 0
    @State private var mist = false
    @State private var paused = false
    @State private var eclipseDark = false
    @State private var scope = Set([0])
    @State private var importMode = "reference"
    @State private var format: String? = "png"
    @State private var tab = "light"
    @State private var query = ""
    @State private var search = ""
    @State private var tags: [String] = []
    @State private var filter = "all"
    @State private var material = JadeMaterial.celadonJade
    @State private var feedback = ""
    @State private var editorMode = 0
    @State private var editorDraft = ""
    @State private var showLocation = false
    @State private var showDestination = false
    private func t(_ key: String) -> String { text("gallery.base." + key) }
    private var names: [String] { [t("landscape"), t("draft"), t("notes")] }

    @ViewBuilder var body: some View {
        switch group {
        case .buttons:
            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack { actionButtons }
                    JadeUniformGridLayout(.fixed(2), columnSpacing: 8, rowSpacing: 7) { actionButtons }
                }
                if !feedback.isEmpty { Text(feedback == "items" ? "\(t("items")) \(count)" : t(feedback)).font(JadeTypography.caption).foregroundStyle(JadePalette.muted(for: surfacePalette)) }
            }.onDisappear { task?.cancel(); busy = false }
        case .iconButtons:
            HStack(spacing: 10) {
                JadeIconGroup {
                    JadeIconButton(icon: .copy, title: t("duplicate"), size: 31, standAlone: false) { count += 1 }
                    JadeIconButton(icon: .mistVeil, title: t("mist"), selected: mist, size: 31, standAlone: false) { mist.toggle() }
                        .accessibilityValue(t(mist ? "on" : "off"))
                }
                JadeCircleButton(icon: .undo, label: t("undo")) { count = max(0, count - 1) }
                    .disabled(count == 0)
                JadeBadge(count: count, compact: true).accessibilityLabel(t("copies") + " \(count)")
            }
        case .menus:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    JadeCommandMenu(title: t("pause"), optionsLabel: t("options"), icon: .pause) {
                        JadeMenuEntry.item(t("shortPause"), icon: .clock) { feedback = "shortPause" }
                        JadeMenuEntry.item(t("longPause"), icon: .hourglass) { feedback = "longPause" }
                    }
                    JadeCommandMenu(title: t("merge"), optionsLabel: t("mergeOptions"), icon: .merge, primary: { feedback = "mergedLines" }) {
                        JadeMenuEntry.item(t("byLine"), icon: .merge) { feedback = "mergedLines" }
                        JadeMenuEntry.item(t("bySpace"), icon: .mergeSpace) { feedback = "mergedSpace" }
                    }
                }
                if !feedback.isEmpty { Text(feedback == "items" ? "\(t("items")) \(count)" : t(feedback)).font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk(for: surfacePalette)) }
            }
        case .links:
            VStack(alignment: .leading, spacing: 8) {
                JadeInlineAction(title: t("showLocation")) { showLocation.toggle() }
                if showLocation {
                    HStack(spacing: 6) {
                        JadeIcon(name: .folderOpen, size: 18, style: .relief)
                        Text(t("sampleFolder")).font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
                    }
                }
                JadeInlineAction(title: t("macGuide"), destination: "https://example.invalid/help") { showDestination.toggle() }
                    .jadePopover(isPresented: $showDestination, edge: .bottom, colorScheme: surfacePalette == .obsidianGold ? .dark : nil) {
                        HStack(spacing: 7) {
                            JadeIcon(name: .openExternal, size: 15, style: .duoJade)
                            Text(verbatim: "https://example.invalid/help")
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.ink(for: surfacePalette))
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)
                    }
            }
        case .switches:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(text("nav.appearance.themeMode"))
                        .font(JadeTypography.controlCompact)
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    Spacer(minLength: 8)
                    JadeEclipseThemeToggle(
                        isDark: eclipseDark,
                        size: .regular,
                        title: text("nav.appearance.themeMode"),
                        stateValue: t(eclipseDark ? "dark" : "light"),
                        tooltipPlacement: nil
                    ) { nextDark, _ in
                        eclipseDark = nextDark
                    }
                }
                HStack {
                    Text(t("pause"))
                        .font(JadeTypography.controlCompact)
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    Spacer(minLength: 8)
                    Toggle(t("pause"), isOn: $paused)
                        .toggleStyle(.jadeSwitch)
                        .accessibilityValue(t(paused ? "on" : "off"))
                }
                HStack {
                    Text(t("record"))
                        .font(JadeTypography.controlCompact)
                        .foregroundStyle(paused ? JadePalette.muted(for: surfacePalette) : JadePalette.ink(for: surfacePalette))
                    Spacer(minLength: 8)
                    Toggle(t("record"), isOn: $mist)
                        .toggleStyle(.jadeSwitch)
                        .disabled(paused)
                        .accessibilityValue(t(mist ? "on" : "off"))
                }
                if paused {
                    Text(t("pausedReason"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted(for: surfacePalette))
                }
            }
        case .checkboxes:
            VStack(alignment: .leading, spacing: 8) {
                JadeScopeCheckbox(title: t("selectAll"), scope: Set(names.indices), selection: $scope)
                JadeDivider()
                ForEach(names.indices, id: \.self) { index in
                    Toggle(names[index], isOn: Binding(get: { scope.contains(index) }, set: {
                        if $0 { scope.insert(index) } else { scope.remove(index) }
                    })).toggleStyle(.jadeCheckbox)
                }
            }
        case .radio:
            JadeRadioChoices(label: t("importMode"), choices: [
                JadeChoice(id: "reference", title: t("reference")), JadeChoice(id: "copy", title: t("copyImport")),
                JadeChoice(id: "locked", title: t("unavailable"), enabled: false)
            ], selection: $importMode)
        case .pickers:
            VStack(alignment: .leading, spacing: 9) {
                JadeChoicePicker(label: t("format"), choices: [JadeChoice(id: "png", title: "PNG"), JadeChoice(id: "jpeg", title: "JPEG")],
                                 selection: $format, placeholder: t("choose"))
                JadeStableSegments(choices: [JadeChoice(id: "light", title: t("light")), JadeChoice(id: "dark", title: t("dark")),
                                          JadeChoice(id: "locked", title: t("disabled"), enabled: false)], selection: $tab)
                GalleryFoundationSceneView(kind: .searchablePicker, text: text)
            }
        case .editors:
            VStack(alignment: .leading, spacing: 12) {
                GalleryFoundationSceneView(kind: .validatedInput, text: text)
                JadeSegmentedControl(titles: [t("edit"), t("readOnly"), t("disabled")], selection: $editorMode,
                                     style: .celadon, height: 28, fontSize: 12)
                JadeFoundationEditor(title: t("annotation"), value: $editorDraft, placeholder: t("note"),
                                     readOnly: editorMode == 1)
                    .disabled(editorMode == 2)
                JadeSearchField(query: $query, placeholder: t("search"), clearAccessibilityLabel: t("clear"),
                                noResultsMessage: !search.isEmpty && !names.contains(where: { $0.localizedStandardContains(search) }) ? t("noMatch") : nil) { search = $0 }
                if !search.isEmpty {
                    ForEach(names.filter { $0.localizedStandardContains(search) }, id: \.self) { Text($0).font(JadeTypography.caption) }
                }
            }
        case .numbers:
            GalleryFoundationSceneView(kind: .numericInput, text: text)
        case .tags:
            VStack(alignment: .leading, spacing: 10) {
                JadeAssetTagEditor(tags: $tags, suggestions: names, text: text)
                JadeFilterChipBar(items: [
                    JadeFilterChipItem(id: "all", title: t("all"), count: tags.count),
                    JadeFilterChipItem(id: "matched", title: t("suggestions"), count: tags.filter { names.contains($0) }.count)
                ], selection: $filter)
                let results = filter == "all" ? tags : tags.filter { names.contains($0) }
                Text(results.isEmpty ? t("noMatch") : results.joined(separator: " · "))
                    .font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
            }
        case .colors:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ForEach([JadeMaterial.celadonJade, .roseHibiscus, .blueWater, .amberHoney]) { stone in
                        let label = text("jade.material." + stone.rawValue)
                        JadeColorSwatch(material: stone, selected: material == stone, tooltipLabel: label) {
                            material = stone
                        }
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 9) {
                        JadeBead(material: material, size: 6)
                        JadeBead(material: material, size: 8.5)
                        JadeBead(material: material, size: 11)
                        JadeBead(material: material, size: 9, motion: .breathing)
                            .padding(.leading, 3)
                    }
                }
                HStack {
                    Text(text("jade.material." + material.rawValue))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    Spacer()
                    Text(t("shortcut"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
                    JadeKeycapBadge("⌘K", tone: surfacePalette == .obsidianGold ? .onDark : .standard)
                }
            }
        default: EmptyView()
        }
    }

    @ViewBuilder private var actionButtons: some View {
        JadeBusyAction(title: t("export"), icon: .export, isBusy: busy) {
            guard !busy else { return }
            busy = true
            task = Task { @MainActor in
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                count += 1
                feedback = "exported"
                busy = false
            }
        }
        JadePill(t("add"), icon: JadeIconName.plus, height: 33) { count += 1; feedback = "items" }
        JadeButton(t("reset"), variant: .quiet) { count = 0; feedback = "reset" }.disabled(count == 0 || busy)
        JadeButton(t("remove"), variant: .destructive) { count = max(0, count - 1); feedback = "items" }.disabled(count == 0 || busy)
    }
}
#endif
