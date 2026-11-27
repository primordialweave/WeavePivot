import AppKit
import SwiftUI

enum JadePage: String, CaseIterable, Identifiable {
    case desk, flow, clipboard, editor, files, toolbox, settings

    var id: String { rawValue }

    var navigationTitle: String {
        switch self {
        case .desk: "织台"
        case .flow: "织流"
        case .clipboard: "剪贴板"
        case .editor: "截图"
        case .files: "文件"
        case .toolbox: "工具箱"
        case .settings: "设置"
        }
    }

    var jadeIcon: JadeIconName {
        switch self {
        case .desk: .desk
        case .flow: .flow
        case .clipboard: .clipboard
        case .editor: .capture
        case .files: .files
        case .toolbox: .toolbox
        case .settings: .settings
        }
    }

    var searchPrompt: String.LocalizationValue {
        switch self {
        case .desk: "搜索素材、内容或标题…"
        case .flow: "搜索流程、节点或模板…"
        case .clipboard: "搜索剪贴内容…"
        case .editor: "搜索标注工具…"
        case .files: "搜索文件、文件夹…"
        case .toolbox: "搜索工具、功能…"
        case .settings: "搜索设置项…"
        }
    }
}

private enum WorkspacePanel: String, CaseIterable, Identifiable {
    case notifications, help, about

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .notifications: "通知"
        case .help: "帮助"
        case .about: "关于织枢"
        }
    }

    var jadeIcon: JadeIconName {
        switch self {
        case .notifications: .bell
        case .help: .help
        case .about: .profile
        }
    }
}

extension EnvironmentValues {
    @Entry var jadePrototypeQuery = ""
}

struct JadeBrandMark: View {
    private static let image = Bundle.module.url(forResource: "brand-mark", withExtension: "png")
        .flatMap(NSImage.init(contentsOf:))

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .accessibilityHidden(true)
        } else {
            JadeIcon(name: .brand, size: 36, style: .relief)
        }
    }
}

struct JadeWallpaper: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    private static let image = Bundle.module.url(
        forResource: "bg-celadon-landscape-window-light", withExtension: "png"
    ).flatMap(NSImage.init(contentsOf:))

    var body: some View {
        GeometryReader { proxy in
            if !forceOpaqueFallback, !reduceTransparency, contrast != .increased, let image = Self.image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            } else {
                JadePalette.pearl
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@main
struct JadeWorkspaceApp: App {
    private let initialPage = CommandLine.arguments.dropFirst().first.flatMap(JadePage.init(rawValue:)) ?? .desk

    var body: some Scene {
        WindowGroup("织枢 · 青玉原型") {
            JadeWorkspaceView(page: initialPage)
                .frame(minWidth: 1020, minHeight: 620)
                .preferredColorScheme(.light)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1380, height: 840)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

struct JadeWorkspaceView: View {
    @State private var searchFocusRequest = 0
    @State private var page: JadePage
    @State private var search = ""
    @State private var accentMaterial: JadeMaterial = .imperialEmerald

    init(page: JadePage) {
        _page = State(initialValue: page)
    }

    private static let minimumDetailSize = CGSize(width: 1190, height: 730)
    static let sidebarWidth: CGFloat = 158
    static let windowInset: CGFloat = 8

    var body: some View {
        HStack(spacing: 11) {
            sidebar.frame(width: Self.sidebarWidth)
            detail
        }
        .padding(Self.windowInset)
        .toolbar {
            ToolbarSpacer(.flexible, placement: .primaryAction)
            ToolbarItemGroup(placement: .primaryAction) {
                ForEach(WorkspacePanel.allCases) { panel in
                    WorkspaceActionButton(panel: panel)
                }
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                WorkspaceSearchField(page: page, text: $search, focusRequest: searchFocusRequest)
                    .frame(width: 296, height: 38)
            }
            .sharedBackgroundVisibility(.visible)
        }
        .background {
            HStack {
                focusSearchCommand.keyboardShortcut("f", modifiers: .command)
                focusSearchCommand.keyboardShortcut("k", modifiers: .command)
            }
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .tint(accentMaterial.spec.body)
        .environment(\.jadeAccentMaterial, accentMaterial)
        .containerBackground(for: .window) {
            ZStack(alignment: .leading) {
                JadeWallpaper()
                sidebarSurface
                    .frame(width: Self.sidebarWidth)
                    .padding([.leading, .vertical], Self.windowInset)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var detail: some View {
        GeometryReader { proxy in
            let viewport = proxy.size
            let minimum = Self.minimumDetailSize
            let scale = min(1, viewport.width / minimum.width, viewport.height / minimum.height)

            if scale > 0 {
                pageContent
                    .frame(width: viewport.width / scale, height: viewport.height / scale, alignment: .topLeading)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
            }
        }
        .foregroundStyle(JadePalette.ink)
    }

    private var pageContent: some View {
        Group {
            switch page {
            case .desk: JadeDeskPage(query: search)
            case .flow: JadeFlowPage()
            case .clipboard: JadeClipboardPage()
            case .editor: JadeEditorPage()
            case .files: JadeFilesPage()
            case .toolbox: JadeToolboxPage()
            case .settings: JadeSettingsPage(accentMaterial: $accentMaterial)
            }
        }
        .environment(\.jadePrototypeQuery, search.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var sidebarSurface: some View {
        let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
        return Color.clear
            .background(
                LinearGradient(
                    colors: [JadePalette.milky.opacity(0.66), JadePalette.pearl.opacity(0.56)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: shape
            )
            .nativeJadeGlass(in: shape, tint: JadePalette.milky.opacity(0.68))
    }

    private var sidebar: some View {
        VStack(spacing: 6) {
            VStack(spacing: 2) {
                JadeBrandMark().frame(width: 82, height: 44)
                Text("织枢").font(JadeTypography.brandTitle)
                Text("WeavePivot").font(JadeTypography.brandSubtitle)
                    .foregroundStyle(JadePalette.muted)
            }
            .accessibilityElement(children: .combine)
            .padding(.top, 2)
            .padding(.bottom, 12)

            ForEach(JadePage.allCases.filter { $0 != .settings }) { item in
                sidebarButton(item)
            }

            Spacer(minLength: 0)

            sidebarButton(.settings)
                .padding(.bottom, 4)
        }
        .padding(.horizontal, 7)
        .frame(maxHeight: .infinity)
        .foregroundStyle(JadePalette.ink)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("主导航", bundle: .module))
        .accessibilityIdentifier("workspace-sidebar")
    }

    private func sidebarButton(_ item: JadePage) -> some View {
        let selected = page == item

        return SidebarNavItem(
            title: LocalizedStringKey(item.navigationTitle),
            icon: item.jadeIcon,
            selected: selected
        ) {
            guard !selected else { return }
            page = item
            search = ""
        }
        .accessibilityIdentifier("page-\(item.rawValue)")
    }

    private var focusSearchCommand: some View {
        Button {
            searchFocusRequest += 1
        } label: {
            Text("聚焦搜索", bundle: .module)
        }
    }
}

private struct SidebarNavItem: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @State private var isHovered = false

    let title: LocalizedStringKey
    let icon: JadeIconName
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let selectedInk = accentMaterial.softSelectionSpec.foreground
        Button(action: action) {
            HStack(spacing: 11) {
                JadeIcon(
                    name: icon,
                    size: 27,
                    style: selected || isHovered ? .relief : .duoJade,
                    active: isHovered
                )
                .frame(width: 29)
                Text(title, bundle: .module)
                    .font(selected ? JadeTypography.navItemSelected : JadeTypography.navItem)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .frame(height: 47)
            .foregroundStyle(selected ? selectedInk : JadePalette.ink)
            .background {
                if selected {
                    JadeSelectionLozenge(radius: 15, hovered: isHovered)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(.white.opacity(0.46))
                        .overlay {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(.white.opacity(0.65), lineWidth: 0.8)
                        }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct WorkspaceSearchField: NSViewRepresentable {
    let page: JadePage
    @Binding var text: String
    let focusRequest: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, page: page, focusRequest: focusRequest)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.controlSize = .large
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.updateQuery(_:))
        field.setAccessibilityIdentifier("workspace-search")
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        let coordinator = context.coordinator
        let prompt = String(localized: page.searchPrompt, bundle: .module, locale: context.environment.locale)
        if field.placeholderString != prompt {
            field.placeholderString = prompt
            field.setAccessibilityLabel(prompt)
        }
        if field.stringValue != text { field.stringValue = text }
        if coordinator.page != page {
            coordinator.page = page
            if field.currentEditor() != nil { field.window?.makeFirstResponder(nil) }
        }
        if coordinator.focusRequest != focusRequest, let window = field.window {
            coordinator.focusRequest = focusRequest
            window.makeFirstResponder(field)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        let text: Binding<String>
        var page: JadePage
        var focusRequest: Int

        init(text: Binding<String>, page: JadePage, focusRequest: Int) {
            self.text = text
            self.page = page
            self.focusRequest = focusRequest
        }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { updateQuery(field) }
        }

        @objc func updateQuery(_ field: NSSearchField) {
            if text.wrappedValue != field.stringValue { text.wrappedValue = field.stringValue }
        }
    }
}

private struct WorkspaceActionButton: View {
    let panel: WorkspacePanel
    @State private var isPresented = false
    @State private var isHovered = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            JadeIcon(
                name: panel.jadeIcon,
                size: 25,
                style: isHovered || isPresented ? .relief : .duoJade,
                useSemanticMaterial: true,
                active: isHovered || isPresented
            )
            .frame(width: 29, height: 29)
        }
        .onHover { isHovered = $0 }
        .accessibilityLabel(Text(panel.title, bundle: .module))
        .help(Text(panel.title, bundle: .module))
        .accessibilityIdentifier("workspace-\(panel.rawValue)")
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            VStack(spacing: 8) {
                switch panel {
                case .notifications:
                    Text("暂无通知", bundle: .module)
                        .foregroundStyle(.secondary)
                case .help:
                    LabeledContent {
                        Text("⌘K").monospaced()
                    } label: {
                        Text("聚焦搜索", bundle: .module)
                    }
                    LabeledContent {
                        Text("Esc").monospaced()
                    } label: {
                        Text("清除搜索", bundle: .module)
                    }
                case .about:
                    JadeBrandMark().frame(width: 46, height: 40)
                    Text("织枢 WeavePivot").font(.headline)
                    Text("青玉界面原型", bundle: .module).foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 148)
            .padding(16)
        }
    }
}
