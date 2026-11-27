import SwiftUI

struct JadeBusyAction: View {
    let title: String
    let icon: JadeIconName
    let isBusy: Bool
    let action: () -> Void
    @Environment(\.jadeAccentMaterial) private var accent

    var body: some View {
        Button {
            guard !isBusy else { return }
            action()
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    if isBusy {
                        ProgressView().controlSize(.small).tint(accent.spec.foreground)
                    } else {
                        JadeIcon(name: icon, size: 17, style: .engraved, monochromeColor: accent.spec.foreground)
                    }
                }.frame(width: 18, height: 18).accessibilityHidden(true)
                Text(title).font(JadeTypography.controlCompact)
            }
            .padding(.horizontal, 14).frame(height: 34)
            .foregroundStyle(accent.spec.foreground)
            .background { JadeGemSurface(shape: Capsule()) }.contentShape(Capsule())
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .disabled(isBusy)
        .accessibilityLabel(title)
    }
}

struct JadeCommandMenu<Commands: View>: View {
    let title: String
    var optionsLabel = ""
    var icon: JadeIconName?
    var primary: (() -> Void)?
    @ViewBuilder var commands: () -> Commands

    var body: some View {
        HStack(spacing: 1) {
            if let primary {
                Button(title, action: primary)
                    .buttonStyle(.plain).padding(.horizontal, 11)
                Divider().frame(height: 16)
            }
            Menu { commands() } label: {
                HStack(spacing: 5) {
                    if let icon { JadeIcon(name: icon, size: 17, style: .duoJade) }
                    if primary == nil { Text(title) }
                    JadeIcon(name: .chevronDown, size: 12, style: .engraved, monochromeColor: JadePalette.deep)
                }
                .padding(.horizontal, 8).frame(minWidth: 30, minHeight: 32).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(primary == nil ? title : optionsLabel)
        }
        .font(JadeTypography.controlCompact)
        .padding(.horizontal, 4)
        .background { JadeStoneSurface(shape: Capsule(), material: .muttonFatWhite) }
    }
}

struct JadeInlineAction: View {
    let title: String
    var destination: String?
    let action: () -> Void
    @FocusState private var focused: Bool
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).underline()
                if destination != nil { JadeIcon(name: .openExternal, size: 14, style: .engraved, monochromeColor: JadePalette.deep) }
            }
        }
        .buttonStyle(.plain).foregroundStyle(JadePalette.deep)
        .focused($focused)
        .overlay { if focused { RoundedRectangle(cornerRadius: 3).strokeBorder(WeaveColorToken.borderJadeFocus.color) } }
        .accessibilityHint(destination ?? "")
        .help(destination ?? title)
    }
}

struct JadeFormGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(title, showsRule: true).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(13).jadeSurface(.card, radius: 15)
        }
    }
}

struct JadeAdaptiveFormRow<Control: View>: View {
    let title: String
    var labelWidth: CGFloat = 114
    var compact = false
    @ViewBuilder var control: () -> Control

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if !compact {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title).font(JadeTypography.captionMedium).frame(width: labelWidth, alignment: .leading)
                    control().frame(minWidth: 155, maxWidth: .infinity, alignment: .leading)
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(JadeTypography.captionMedium)
                control()
            }
        }
    }
}

struct JadeFoundationDisclosure<Content: View>: View {
    let title: String
    @Binding var expanded: Bool
    let expandedLabel: String
    let collapsedLabel: String
    @ViewBuilder var content: () -> Content
    @FocusState private var headerFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { expanded.toggle() } label: {
                HStack {
                    JadeSectionHeader(title, showsRule: true)
                    JadeIcon(name: .chevronDown, size: 17, style: .engraved, monochromeColor: JadePalette.deep)
                        .rotationEffect(.degrees(expanded ? 0 : -90))
                }.frame(maxWidth: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain).focused($headerFocused)
            .accessibilityValue(expanded ? expandedLabel : collapsedLabel)
            if expanded { Divider(); content() }
        }
        .onChange(of: expanded) { _, open in if !open { headerFocused = true } }
    }
}

struct JadeSortHeader: View {
    let title: String
    let active: Bool
    let ascending: Bool
    let ascendingLabel: String
    let descendingLabel: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                if active {
                    JadeIcon(name: .chevronDown, size: 12, style: .engraved, monochromeColor: JadePalette.deep)
                        .rotationEffect(.degrees(ascending ? 180 : 0))
                }
            }
            .font(JadeTypography.captionMedium)
            .foregroundStyle(active ? JadePalette.deep : JadePalette.secondaryInk)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .accessibilityValue(active ? (ascending ? ascendingLabel : descendingLabel) : "")
    }
}

struct JadeResponsiveInspector<Sidebar: View, Content: View, Inspector: View>: View {
    var compact = false
    var showsSidebar = true
    var showsInspector = true
    @ViewBuilder var sidebar: () -> Sidebar
    @ViewBuilder var content: () -> Content
    @ViewBuilder var inspector: () -> Inspector
    @State private var availableWidth: CGFloat = 0

    var body: some View {
        let minimum = 140 + (showsSidebar ? 94 + JadeLayout.columnSpacing : 0)
            + (showsInspector ? 145 + JadeLayout.columnSpacing : 0)
        let inline = !compact && availableWidth >= minimum
        let layout = inline ? AnyLayout(HStackLayout(alignment: .top, spacing: JadeLayout.columnSpacing))
                            : AnyLayout(VStackLayout(alignment: .leading, spacing: JadeLayout.columnSpacing))
        layout {
            if showsSidebar {
                sidebar().frame(minWidth: inline ? 94 : nil, maxWidth: inline ? 122 : .infinity, alignment: .topLeading)
            }
            content().frame(minWidth: inline ? 140 : nil, maxWidth: .infinity, alignment: .topLeading)
            if showsInspector {
                inspector().frame(minWidth: inline ? 145 : nil, maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
    }
}

struct JadeOutlineItem: Identifiable, Hashable {
    let id: String
    let title: String
    var children: [JadeOutlineItem] = []

    func path(to target: String) -> [JadeOutlineItem]? {
        if id == target { return [self] }
        for child in children {
            if let path = child.path(to: target) { return [self] + path }
        }
        return nil
    }

    func visible(expanded: Set<String>) -> [JadeOutlineItem] {
        [self] + (expanded.contains(id) ? children.flatMap { $0.visible(expanded: expanded) } : [])
    }
}

struct JadeHierarchyBrowser: View {
    let root: JadeOutlineItem
    let pathLabel: String
    let expandedLabel: String
    let collapsedLabel: String
    @Binding var selection: String
    @Binding var expanded: Set<String>
    @FocusState private var focused: Bool

    var body: some View {
        let path = root.path(to: selection) ?? [root]
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                if path.count > 2 {
                    pathButton(path[0])
                    Menu("…") {
                        ForEach(path.dropFirst().dropLast()) { item in Button(item.title) { select(item) } }
                    }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel(pathLabel)
                    pathButton(path[path.count - 1])
                } else {
                    ForEach(path) { pathButton($0) }
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 3) {
                ForEach(root.visible(expanded: expanded)) { item in
                    let isFolder = !item.children.isEmpty
                    HStack(spacing: 5) {
                        if isFolder {
                            Button { toggle(item) } label: {
                                JadeIcon(name: .chevronDown, size: 14, style: .engraved, monochromeColor: JadePalette.deep)
                                    .rotationEffect(.degrees(expanded.contains(item.id) ? 0 : -90))
                                    .frame(width: 23, height: 25)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.title)
                            .accessibilityValue(expanded.contains(item.id) ? expandedLabel : collapsedLabel)
                        } else { Spacer().frame(width: 23) }
                        Button { select(item) } label: {
                            HStack(spacing: 6) {
                                JadeIcon(name: isFolder ? .files : .document, size: 19, style: .duoJade)
                                Text(item.title).font(JadeTypography.controlCompact)
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(selection == item.id ? .isSelected : [])
                    }
                    .padding(.leading, CGFloat((root.path(to: item.id)?.count ?? 1) - 1) * 13)
                    .padding(.horizontal, 5).frame(minHeight: 29)
                    .background { if item.id == selection { JadeSelectionLozenge(radius: 8) } }
                }
            }
            .focusable().focused($focused)
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { key in
                let visible = root.visible(expanded: expanded)
                guard let index = visible.firstIndex(where: { $0.id == selection }) else { select(root); return .handled }
                let item = visible[index]
                switch key.key {
                case .upArrow: select(visible[max(0, index - 1)])
                case .downArrow: select(visible[min(visible.count - 1, index + 1)])
                case .rightArrow:
                    if item.children.isEmpty { return .ignored }
                    if !expanded.contains(item.id) { expanded.insert(item.id) }
                    else if let child = item.children.first { select(child) }
                default:
                    if !item.children.isEmpty, expanded.contains(item.id) { expanded.remove(item.id) }
                    else if let parent = root.path(to: item.id)?.dropLast().last { select(parent) }
                }
                return .handled
            }
        }
    }

    private func pathButton(_ item: JadeOutlineItem) -> some View {
        Button(item.title) { select(item) }.buttonStyle(.plain)
            .font(JadeTypography.captionMedium).foregroundStyle(JadePalette.deep)
    }
    private func toggle(_ item: JadeOutlineItem) {
        if expanded.contains(item.id) {
            expanded.remove(item.id)
            if item.path(to: selection) != nil { selection = item.id }
        } else { expanded.insert(item.id) }
        focused = true
    }
    private func select(_ item: JadeOutlineItem) {
        selection = item.id
        for ancestor in (root.path(to: item.id) ?? []).dropLast() { expanded.insert(ancestor.id) }
        focused = true
    }
}
