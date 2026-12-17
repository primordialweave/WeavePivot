#if DEBUG || WEAVE_DEV_UI
import SwiftUI
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

struct GalleryFoundationNavigation: View {
    let group: GalleryFoundationGroup
    let text: (String) -> String

    @Environment(\.jadeSurfacePalette) private var surfacePalette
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
                                      leading: { JadeIcon(name: tabIcon(item.id), size: 22, style: .relief) })
                        .accessibilityAddTraits(item.id == tab ? .isSelected : [])
                }
            }
        case .toolbar:
            GalleryBatchBarExample(text: text)
        case .forms:
            VStack(alignment: .leading, spacing: 10) {
                Toggle(t("compact"), isOn: $compact).toggleStyle(.jadeCheckbox)
                JadeAdaptiveFormRow(title: t("destination"), compact: compact) {
                    JadeTextField(
                        placeholder: t("sampleFolder"),
                        text: $folder,
                        height: 32,
                        radius: 9
                    )
                    .accessibilityLabel(t("destination"))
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
        case .dividers:
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("divider.filigree"))
                        .font(JadeTypography.micro)
                        .foregroundStyle(JadePalette.muted(for: surfacePalette))
                    JadeDivider()
                }
                JadeDivider(label: t("divider.labeled"))
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("divider.hairline"))
                        .font(JadeTypography.micro)
                        .foregroundStyle(JadePalette.muted(for: surfacePalette))
                    JadeDivider(style: .hairline)
                }
                HStack(spacing: 12) {
                    Text(t("desk"))
                        .font(JadeTypography.controlCompact)
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    JadeDivider(orientation: .vertical)
                        .frame(height: 30)
                    Text(t("notes"))
                        .font(JadeTypography.controlCompact)
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    JadeDivider(orientation: .vertical, style: .hairline)
                        .frame(height: 22)
                    Text(t("archive"))
                        .font(JadeTypography.controlCompact)
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .jadeSurface(.inset, radius: 11)
            }
        case .table:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    sortButton("name")
                    JadeBadge(count: selected.count).accessibilityLabel(t("selected") + " \(selected.count)")
                    Spacer()
                    sortButton("date").frame(minWidth: 76, alignment: .trailing)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("assets"))
                        .font(JadeTypography.micro)
                        .foregroundStyle(JadePalette.muted(for: surfacePalette))
                        .padding(.horizontal, 6)
                        .padding(.top, 2)
                    ForEach(orderedItems, id: \.self) { item in
                        let isSelected = selected.contains(item)
                        Button {
                            if isSelected { selected.remove(item) } else { selected.insert(item) }
                        } label: {
                            HStack(spacing: 8) {
                                JadeCheckBadge(selected: isSelected, size: 17, unselectedShape: .roundedSquare)
                                JadeIcon(name: itemIcon(item), size: 19, style: isSelected ? .relief : .duoJade)
                                Text(t(item))
                                    .font(JadeTypography.controlCompact)
                                    .foregroundStyle(JadePalette.ink(for: surfacePalette))
                                Spacer()
                                if item == "notes" { StatusBadge(kind: .missingSource, text: t("missing")) }
                                Text(date(for: item), format: .number.grouping(.never))
                                    .font(JadeTypography.caption.monospacedDigit())
                                    .foregroundStyle(JadePalette.muted(for: surfacePalette))
                            }
                            .padding(.horizontal, 8)
                            .frame(minHeight: 34)
                            .background {
                                if isSelected {
                                    JadeSelectionLozenge(radius: 9)
                                }
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(7)
                .jadeSurface(.inset, radius: 12)
            }
        case .details:
            VStack(alignment: .leading, spacing: 8) {
                JadeDetailRow(title: t("name"), value: t("landscape"), jadeIcon: .image)
                JadeDetailRow(title: t("annotation"), value: t("longValue"), wrapsValue: true,
                              copy: (t("copyDetails"), { _ in copiedKey = "longValue" }))
                JadeDetailRow(title: t("source"), value: nil, emptyPlaceholder: "—")
                HStack(spacing: 8) {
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
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(items, id: \.self) { id in
                            JadeSelectableRow(t(id), selected: choice == id, titleLineLimit: 2, action: { choice = id },
                                              leading: { JadeIcon(name: itemIcon(id), size: 17, style: .duoJade) })
                        }
                    }
                    .padding(6)
                    .jadeSurface(.inset, radius: 12)
                } content: {
                    VStack(alignment: .leading, spacing: 7) {
                        JadeGlyph(itemIcon(choice), size: 36)
                        Text(t(choice)).font(JadeTypography.control)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
                    .jadeSurface(.inset, radius: 12)
                } inspector: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(t("annotation")).font(JadeTypography.captionMedium).foregroundStyle(JadePalette.secondaryInk)
                        JadeTextField(
                            placeholder: t("note"),
                            text: Binding(get: { drafts[choice] ?? "" }, set: { drafts[choice] = $0 }),
                            height: 30,
                            radius: 9,
                            focus: $draftFocused
                        )
                        .accessibilityLabel(t("annotation"))
                    }
                    .padding(10)
                    .jadeSurface(.inset, radius: 12)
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
        let isInspectorFocused = inspectorTrigger
        Toggle(t("compact"), isOn: $compact).toggleStyle(.jadeCheckbox)
        Toggle(t("sidebar"), isOn: $showsSidebar).toggleStyle(.jadeCheckbox)
        Toggle(t("inspector"), isOn: $showsInspector)
            .toggleStyle(.jadeCheckbox)
            .focused($inspectorTrigger)
            .jadeFocusRing(isInspectorFocused, in: RoundedRectangle(cornerRadius: 8, style: .continuous), outset: 2)
    }
    private func tabIcon(_ id: String) -> JadeIconName {
        switch id {
        case "desk": .desk
        case "notes": .book
        default: .archive
        }
    }

    private func itemIcon(_ id: String) -> JadeIconName {
        switch id {
        case "landscape": .image
        case "notes": .text
        default: .document
        }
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
#endif
