import SwiftUI

struct GalleryFoundationNavigation: View {
    let group: GalleryFoundationGroup
    let text: (String) -> String

    @State private var tab = "desk"
    @State private var compact = false
    @State private var expanded = false
    @State private var folder = ""
    @State private var selected = Set(["landscape"])
    @State private var sortKey = "name"
    @State private var ascending = true
    @State private var choice = "draft"
    @State private var drafts: [String: String] = [:]
    @State private var showsInspector = true
    @State private var showsSidebar = true
    @State private var outlineSelection = "root"
    @State private var outlineExpanded = Set(["root", "source"])
    @State private var copiedKey: String?
    @FocusState private var inspectorTrigger: Bool
    @FocusState private var draftFocused: Bool

    private func t(_ key: String) -> String { text("gallery.base." + key) }
    private var items: [String] { ["landscape", "draft", "notes"] }
    private var tabs: [JadeChoice<String>] { ["desk", "notes", "archive"].map { JadeChoice(id: $0, title: t($0)) } }

    @ViewBuilder var body: some View {
        switch group {
        case .navigation:
            VStack(alignment: .leading, spacing: 9) {
                JadeStableSegments(choices: tabs, selection: $tab)
                ForEach(tabs) { item in
                    JadeSelectableRow(item.title, selected: item.id == tab, titleLineLimit: 2, action: { tab = item.id },
                                      leading: { JadeIcon(name: item.id == "desk" ? .desk : item.id == "notes" ? .text : .archive, size: 23, style: .relief) })
                        .accessibilityAddTraits(item.id == tab ? .isSelected : [])
                }
            }
        case .toolbar:
            GalleryBatchBarExample(text: text)
        case .forms:
            VStack(alignment: .leading, spacing: 10) {
                Toggle(t("compact"), isOn: $compact).toggleStyle(.jadeCheckbox)
                JadeAdaptiveFormRow(title: t("destination"), compact: compact) {
                    TextField(t("sampleFolder"), text: $folder).textFieldStyle(.plain)
                        .accessibilityLabel(t("destination")).padding(8).jadeSurface(.inset, radius: 9)
                }
                JadeAdaptiveFormRow(title: t("includeInspector"), compact: compact) {
                    Toggle(t("includeInspector"), isOn: $showsInspector).labelsHidden().toggleStyle(.jadeSwitch)
                }
            }
        case .disclosure:
            JadeFoundationDisclosure(title: t("advanced"), expanded: $expanded,
                                     expandedLabel: t("expanded"), collapsedLabel: t("collapsed")) {
                Toggle(t("includeInspector"), isOn: $showsInspector).toggleStyle(.jadeCheckbox)
            }
        case .table:
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 15) {
                    sortButton("name")
                    JadeBadge(count: selected.count).accessibilityLabel(t("selected") + " \(selected.count)")
                    Spacer()
                    sortButton("date").frame(minWidth: 76, alignment: .trailing)
                }
                List(selection: $selected) {
                    Section(t("assets")) {
                        ForEach(orderedItems, id: \.self) { item in
                            HStack {
                                JadeIcon(name: item == "notes" ? .text : .document, size: 20, style: .duoJade)
                                Text(t(item)).font(JadeTypography.controlCompact)
                                Spacer()
                                if item == "notes" { StatusBadge(kind: .warning, text: t("missing")) }
                                Text(date(for: item), format: .number.grouping(.never)).monospacedDigit()
                                    .foregroundStyle(JadePalette.muted)
                            }.tag(item)
                        }
                    }
                }.listStyle(.inset).scrollContentBackground(.hidden).frame(height: 145)
            }
        case .details:
            VStack(alignment: .leading, spacing: 8) {
                JadeDetailRow(title: t("name"), value: t("landscape"), icon: "doc")
                JadeDetailRow(title: t("annotation"), value: t("longValue"), wrapsValue: true,
                              copy: (t("copyDetails"), { _ in copiedKey = "longValue" }))
                JadeDetailRow(title: t("source"), value: nil, emptyPlaceholder: "—")
                HStack {
                    JadeTagPill(title: t("draft"), icon: .tag)
                    JadeBadge(count: 3, compact: true)
                    StatusBadge(kind: .succeeded, text: t("ready"))
                }
                if let copiedKey { Text(t(copiedKey)).font(JadeTypography.caption).textSelection(.enabled) }
            }
        case .inspector:
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { inspectorControls }
                    VStack(alignment: .leading, spacing: 7) { inspectorControls }
                }
                JadeResponsiveInspector(compact: compact, showsSidebar: showsSidebar, showsInspector: showsInspector) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(items, id: \.self) { id in
                            JadeSelectableRow(t(id), selected: choice == id, titleLineLimit: 2, action: { choice = id },
                                              leading: { JadeIcon(name: .document, size: 17, style: .duoJade) })
                        }
                    }
                } content: {
                    VStack(alignment: .leading, spacing: 6) {
                        JadeGlyph(.desk, size: 35)
                        Text(t(choice)).font(JadeTypography.control)
                    }.frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
                } inspector: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(t("annotation")).font(JadeTypography.captionMedium)
                        TextField(t("note"), text: Binding(get: { drafts[choice] ?? "" }, set: { drafts[choice] = $0 }))
                            .textFieldStyle(.plain).focused($draftFocused).accessibilityLabel(t("annotation"))
                            .padding(7).jadeSurface(.inset, radius: 8)
                    }
                }
                .onChange(of: showsInspector) { _, visible in
                    if visible { draftFocused = true } else { inspectorTrigger = true }
                }
            }
        case .hierarchy:
            JadeHierarchyBrowser(root: JadeOutlineItem(id: "root", title: t("archive"), children: [
                JadeOutlineItem(id: "source", title: t("sampleFolder"), children: [
                    JadeOutlineItem(id: "notes", title: t("notes")), JadeOutlineItem(id: "nested", title: t("draft"), children: [
                        JadeOutlineItem(id: "art", title: t("landscape"))
                    ])
                ]),
                JadeOutlineItem(id: "index", title: t("index"))
            ]), pathLabel: t("path"), expandedLabel: t("expanded"), collapsedLabel: t("collapsed"),
                                 selection: $outlineSelection, expanded: $outlineExpanded)
        default: EmptyView()
        }
    }

    @ViewBuilder private var inspectorControls: some View {
        Toggle(t("compact"), isOn: $compact).toggleStyle(.jadeCheckbox)
        Toggle(t("sidebar"), isOn: $showsSidebar).toggleStyle(.jadeCheckbox)
        Toggle(t("inspector"), isOn: $showsInspector).toggleStyle(.jadeCheckbox).focused($inspectorTrigger)
    }
    private func date(for id: String) -> Int { id == "landscape" ? 20260308 : id == "draft" ? 20260414 : 20260121 }
    private var orderedItems: [String] {
        let sorted = items.sorted {
            sortKey == "date" ? date(for: $0) < date(for: $1) : t($0).localizedStandardCompare(t($1)) == .orderedAscending
        }
        return ascending ? sorted : Array(sorted.reversed())
    }
    private func sortButton(_ key: String) -> some View {
        JadeSortHeader(title: t(key), active: sortKey == key, ascending: ascending,
                       ascendingLabel: t("ascending"), descendingLabel: t("descending")) {
            if sortKey == key { ascending.toggle() } else { sortKey = key; ascending = true }
        }
    }
}
