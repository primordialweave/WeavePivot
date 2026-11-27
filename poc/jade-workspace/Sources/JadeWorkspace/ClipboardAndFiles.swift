import SwiftUI

struct JadeClipboardPage: View {
    @Environment(\.jadePrototypeQuery) private var query
    @State private var category = "全部"
    @State private var libraryTab = 0
    @State private var isGrid = false
    @State private var reversed = false
    @State private var selectedID = "intro"
    @State private var favorites: Set<String> = ["design"]
    @State private var pinned: Set<String> = []
    @State private var deleted: Set<String> = []
    @State private var copiedID: String?
    @State private var showsPreview = false

    private struct Entry: Identifiable {
        let id: String
        let title: String
        let kind: String
        let detail: String
        let size: String
        let time: String
        let symbol: String
        let artwork: JadeLandscape.Variant?
    }

    private let categories: [(String, String, Int)] = [
        ("t.square", "文本", 56), ("photo", "图片", 28), ("folder", "文件", 12),
        ("chevron.left.forwardslash.chevron.right", "代码", 16), ("link", "链接", 8),
        ("square.grid.2x2", "其它", 8)
    ]

    private let groups: [(String, String, Int)] = [
        ("briefcase", "工作资料", 32), ("paintpalette", "设计素材", 18),
        ("book", "学习笔记", 26), ("clock", "临时内容", 20)
    ]

    private let entries = [
        Entry(id: "intro", title: "织枢 WeavePivot 是一款面向 macOS 的效率工具，融合剪贴板、截图、文件管理与自动化流程，致力于让信息的获取、整理与使用更加高效、优雅。", kind: "文本", detail: "文本 · 2.4 KB · 今天 16:42", size: "2.4 KB", time: "今天 16:42", symbol: "t.square", artwork: nil),
        Entry(id: "design", title: "设计稿_主界面.png", kind: "图片", detail: "图片 · 3.8 MB · 今天 15:27", size: "3.8 MB", time: "今天 15:27", symbol: "photo", artwork: .lake),
        Entry(id: "code", title: "func weave() { return “WeavePivot” }", kind: "代码", detail: "代码 · Swift · 156 B · 今天 14:09", size: "156 B", time: "今天 14:09", symbol: "chevron.left.forwardslash.chevron.right", artwork: nil),
        Entry(id: "link", title: "https://pw.studio", kind: "链接", detail: "链接 · 今天 11:36", size: "17 B", time: "今天 11:36", symbol: "link", artwork: nil),
        Entry(id: "pdf", title: "产品设计方案.pdf", kind: "文件", detail: "文件 · 8.3 MB · 今天 10:21", size: "8.3 MB", time: "今天 10:21", symbol: "doc.fill", artwork: nil),
        Entry(id: "lotus", title: "国风元素_荷花.jpg", kind: "图片", detail: "图片 · 5.1 MB · 昨天 22:18", size: "5.1 MB", time: "昨天 22:18", symbol: "photo", artwork: .branch)
    ]

    private var visibleEntries: [Entry] {
        let matches = entries.filter { item in
            guard !deleted.contains(item.id),
                  query.isEmpty || item.title.localizedCaseInsensitiveContains(query)
                      || item.kind.localizedCaseInsensitiveContains(query) else { return false }
            switch category {
            case "全部": return true
            case "收藏": return favorites.contains(item.id)
            case "工作资料": return ["intro", "link", "pdf"].contains(item.id)
            case "设计素材": return ["design", "lotus"].contains(item.id)
            case "学习笔记": return ["intro", "code"].contains(item.id)
            case "临时内容": return item.id == "link"
            default: return item.kind == category
            }
        }
        return reversed ? Array(matches.reversed()) : matches
    }

    private var selection: Entry? {
        visibleEntries.first { $0.id == selectedID } ?? visibleEntries.first
    }

    var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                library.frame(width: geometry.size.width * JadeLayout.leadingColumnRatio)
                history.frame(maxWidth: .infinity)
                inspector.frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(JadePalette.ink)
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSegmentedControl(
                titles: ["全部 (128)", "收藏 (24)"],
                selection: Binding(
                    get: { category == "收藏" ? 1 : 0 },
                    set: { newValue in
                        libraryTab = newValue
                        category = newValue == 1 ? "收藏" : "全部"
                    }
                ),
                style: .gem,
                height: 36,
                fontSize: 13.5
            )

            VStack(spacing: 3) {
                ForEach(categories, id: \.1) { icon, title, count in
                    JadeSelectableRow(title, selected: category == title, height: 42, radius: 12, fontSize: 15.5, horizontalPadding: 8, spacing: 8) {
                        category = title
                    } leading: {
                        JadeIcon(
                            name: JadeIconName.fromLegacySymbol(icon),
                            size: 23,
                            style: category == title ? .relief : .duoJade,
                            useSemanticMaterial: true
                        )
                        .frame(width: 24)
                    } trailing: {
                        Text(count, format: .number)
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .monospacedDigit()
                    }
                }
            }
            .padding(5)
            .jadeSurface(.inset, radius: 16)

            HStack(spacing: 6) {
                JadeSectionHeader("智能分组", showsRule: true)
                Menu {
                    ForEach(groups, id: \.1) { group in
                        Button(group.1) { category = group.1 }
                    }
                } label: {
                    JadeIcon(name: .tag, size: 17, style: .duoJade)
                        .frame(width: 28, height: 28)
                        .background { JadeStoneSurface(shape: Circle(), material: .muttonFatWhite, elevation: 0.65) }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("分组")
            }
            .padding(.top, 4)

            VStack(spacing: 7) {
                ForEach(groups, id: \.1) { icon, title, count in
                    JadeSelectableRow(title, selected: category == title, height: 48, radius: 13, fontSize: 15, horizontalPadding: 8, spacing: 8, raised: true) {
                        category = title
                    } leading: {
                        JadeGlyph(icon, size: 32)
                    } trailing: {
                        Text(count, format: .number)
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.muted)
                            .monospacedDigit()
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 9) {
            historyToolbar
            if visibleEntries.isEmpty {
                ContentUnavailableView("暂无匹配内容", systemImage: "tray")
            } else {
                ScrollView {
                    if isGrid {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 154), spacing: 8)], spacing: 8) {
                            ForEach(visibleEntries) { entry in entryRow(entry) }
                        }
                        .padding(2)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            let today = visibleEntries.filter { $0.id != "lotus" }
                            let yesterday = visibleEntries.filter { $0.id == "lotus" }
                            if !today.isEmpty {
                                JadeSectionHeader(category == "全部" ? "今天（5）" : "今天")
                                    .padding(.leading, 3)
                                ForEach(today) { entry in entryRow(entry) }
                            }
                            if !yesterday.isEmpty {
                                JadeSectionHeader(category == "全部" ? "昨天（8）" : "昨天")
                                    .padding(.leading, 3)
                                    .padding(.top, today.isEmpty ? 0 : 10)
                                ForEach(yesterday) { entry in entryRow(entry) }
                            }
                        }
                        .padding(2)
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    private var historyToolbar: some View {
        HStack(spacing: 8) {
            JadeDropdown(
                label: "筛选内容类型",
                value: Binding(
                    get: { category == "全部" ? "全部内容" : category },
                    set: { category = $0 == "全部内容" ? "全部" : $0 }
                ),
                options: ["全部内容"] + categories.map(\.1),
                height: 38,
                radius: 19,
                fontSize: 15.5,
                fixedWidth: 134
            )

            Spacer(minLength: 0)

            JadeIconGroup {
                JadeIconButton(symbol: "list.bullet", title: "列表", selected: !isGrid, size: 35, standAlone: false) { isGrid = false }
                JadeIconButton(symbol: "square.grid.2x2", title: "网格", selected: isGrid, size: 35, standAlone: false) { isGrid = true }
            }

            JadeIconButton(symbol: "arrow.up.arrow.down", title: "反转顺序", selected: reversed, size: 38) {
                reversed.toggle()
            }

            Menu {
                Button("恢复示例记录") {
                    deleted = []
                    category = "全部"
                    selectedID = "intro"
                }
            } label: {
                JadeIcon(name: .more, size: 21, style: .duoJade, monochromeColor: JadePalette.ink)
                    .frame(width: 38, height: 38)
                    .background { JadeStoneSurface(shape: Circle(), material: .muttonFatWhite, elevation: 0.65) }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("更多操作")
        }
    }

    private func entryRow(_ entry: Entry) -> some View {
        let selected = selection?.id == entry.id
        return HStack(spacing: 5) {
            Button {
                selectedID = entry.id
            } label: {
                HStack(spacing: 9) {
                    entryIcon(entry)
                    VStack(alignment: .leading, spacing: 3.5) {
                        Text(entry.title)
                            .font(JadeTypography.cardTitle)
                            .foregroundStyle(JadePalette.ink)
                            .lineLimit(1)
                        Text(entry.detail)
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])

            Button {
                toggleFavorite(entry)
            } label: {
                JadeIcon(
                    name: favorites.contains(entry.id) ? .starFilled : .star,
                    size: 22,
                    style: favorites.contains(entry.id) ? .relief : .duoJade,
                    material: favorites.contains(entry.id) ? .amberHoney : nil,
                    monochromeColor: favorites.contains(entry.id) ? nil : JadePalette.muted
                )
                .frame(width: 32, height: 34)
            }
            .buttonStyle(JadePressableStyle(scale: 0.90))
            .accessibilityLabel(favorites.contains(entry.id) ? "取消收藏" : "收藏")
        }
        .padding(.horizontal, 12)
        .frame(height: 76)
        .jadeSurface(.card, radius: 16, selected: selected)
        .jadeHoverTrigger()
    }

    @ViewBuilder
    private func entryIcon(_ entry: Entry) -> some View {
        if let artwork = entry.artwork {
            JadeLandscape(seed: entry.id == "lotus" ? 9 : 4, variant: artwork)
                .frame(width: 80, height: 54)
                .clipShape(.rect(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.65), lineWidth: 0.8) }
                .accessibilityHidden(true)
        } else if entry.id == "pdf" {
            JadeFileBadge(symbol: "doc.fill", code: "PDF", color: JadePalette.pdfRed, size: 52)
                .frame(width: 56, height: 54)
        } else {
            JadeGlyph(entry.symbol, size: 54, tint: entry.id == "link" ? JadePalette.linkBlue : JadePalette.deep)
        }
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let entry = selection {
                HStack(spacing: 6) {
                    JadeGlyph(entry.symbol, size: 38)
                    Text(entry.kind + "内容")
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    Spacer(minLength: 4)
                    JadePill("在新窗口打开", icon: "arrow.up.right", height: 34, horizontalPadding: 9) {
                        showsPreview = true
                    }
                }

                preview(entry)

                JadeSectionHeader("详细信息", showsRule: true)
                    .padding(.top, 4)

                VStack(spacing: 0) {
                    JadeDetailRow(title: "类型", value: entry.kind, icon: "clipboard")
                    JadeDetailRow(title: "大小", value: entry.size, icon: "doc")
                    JadeDetailRow(title: "时间", value: entry.time, icon: "clock")
                    JadeDetailRow(title: "来源", value: entry.id == "intro" ? "Safari" : "织枢", icon: "folder")
                    if entry.id == "intro" { JadeDetailRow(title: "字数", value: "86 字", icon: "number") }
                }

                HStack(spacing: 4) {
                    JadeCaptionAction(
                        symbol: copiedID == entry.id ? "checkmark" : "document.on.document",
                        title: copiedID == entry.id ? "已复制" : "复制",
                        height: 52,
                        selected: copiedID == entry.id
                    ) {
                        copiedID = entry.id
                    }
                    JadeCaptionAction(
                        symbol: pinned.contains(entry.id) ? "pin.fill" : "pin",
                        title: pinned.contains(entry.id) ? "已置顶" : "置顶",
                        height: 52,
                        selected: pinned.contains(entry.id)
                    ) {
                        if !pinned.insert(entry.id).inserted { pinned.remove(entry.id) }
                    }
                    JadeCaptionAction(
                        symbol: favorites.contains(entry.id) ? "star.fill" : "star",
                        title: "收藏",
                        height: 52,
                        selected: favorites.contains(entry.id)
                    ) {
                        toggleFavorite(entry)
                    }
                    JadeCaptionAction(symbol: "trash", title: "删除", height: 52) {
                        deleted.insert(entry.id)
                    }
                    JadeCaptionAction(symbol: "eye", title: "预览", height: 52) {
                        showsPreview = true
                    }
                }
                .padding(4)
                .jadeSurface(.inset, radius: 13)
                .padding(.top, 6)

                Spacer(minLength: 0)
            } else {
                ContentUnavailableView("选择一条剪贴板记录", systemImage: "clipboard")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
        .sheet(isPresented: $showsPreview) {
            if let entry = selection {
                VStack(alignment: .trailing, spacing: 14) {
                    JadePill("关闭", selected: true) { showsPreview = false }
                    preview(entry)
                }
                .padding(24)
                .frame(width: 530)
            }
        }
    }

    @ViewBuilder
    private func preview(_ entry: Entry) -> some View {
        if let artwork = entry.artwork {
            JadeLandscape(seed: 4, variant: artwork)
                .frame(height: 120)
                .clipShape(.rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.65), lineWidth: 0.9) }
                .accessibilityLabel(entry.title)
        } else {
            Text(entry.title)
                .font(entry.kind == "代码" ? JadeTypography.code : JadeTypography.body)
                .foregroundStyle(JadePalette.ink)
                .textSelection(.enabled)
                .lineSpacing(5)
                .frame(maxWidth: .infinity, minHeight: 94, alignment: .topLeading)
                .padding(12)
                .jadeSurface(.inset, radius: 13)
        }
    }

    private func toggleFavorite(_ entry: Entry) {
        if !favorites.insert(entry.id).inserted { favorites.remove(entry.id) }
    }
}

struct JadeFilesPage: View {
    @Environment(\.jadePrototypeQuery) private var query
    private struct Sample: Identifiable {
        let title: String
        let metadata: String
        let icon: String
        let code: String
        let color: Color
        let artwork: JadeLandscape.Variant?
        let movie: Bool
        var id: String { title }

        init(_ title: String, _ metadata: String, icon: String = "doc.fill", code: String = "",
             color: Color = JadePalette.linkBlue, artwork: JadeLandscape.Variant? = nil, movie: Bool = false) {
            self.title = title
            self.metadata = metadata
            self.icon = icon
            self.code = code
            self.color = color
            self.artwork = artwork
            self.movie = movie
        }
    }

    @State private var selectedLocation = "我的文件"
    @State private var selectedID = "主视觉.png"
    @State private var focusedFolder = "设计素材"
    @State private var mode = 0
    @State private var showingPreview = false
    @State private var hidden: Set<String> = []
    @State private var tagged: Set<String> = ["主视觉.png"]

    private let fileLocations: [(String, String)] = [
        ("folder", "我的文件"), ("clock", "最近使用"), ("star", "收藏"), ("arrow.down.to.line", "下载"),
        ("display", "桌面"), ("doc.text", "文稿"), ("photo", "图片"), ("play.rectangle", "视频"),
        ("music.note", "音乐"), ("trash", "回收站")
    ]

    private let labels: [(String, Int, Color)] = [
        ("工作", 12, JadePalette.gemMid), ("设计", 8, JadePalette.linkBlue),
        ("学习", 6, JadePalette.starGold), ("临时", 3, Color(red: 0.95, green: 0.45, blue: 0.68))
    ]

    private let files = [
        Sample("项目方案", "6 项", icon: "folder.fill"),
        Sample("界面设计", "12 项", icon: "folder.fill"),
        Sample("素材资源", "8 项", icon: "folder.fill"),
        Sample("主视觉.png", "8.4 MB", icon: "photo", artwork: .lake),
        Sample("图标集.sketch", "45.6 MB", icon: "diamond.fill", color: .orange),
        Sample("组件规范.pdf", "12.8 MB", code: "PDF", color: JadePalette.pdfRed),
        Sample("动效示例.mov", "38.2 MB", icon: "play.rectangle", artwork: .lake, movie: true),
        Sample("源码示例.zip", "27.5 MB", icon: "doc.zipper", code: "ZIP", color: .orange),
        Sample("配色方案.sketch", "5.6 MB", icon: "diamond.fill", color: .orange),
        Sample("字体清单.txt", "4.2 KB", code: "T", color: Color(red: 0.34, green: 0.46, blue: 0.54)),
        Sample("插画素材.jpg", "6.9 MB", icon: "photo", artwork: .lake),
        Sample("背景图.jpg", "9.8 MB", icon: "photo", artwork: .mountain),
        Sample("Logo.ai", "3.1 MB", icon: "app.fill", code: "Ai", color: Color(red: 0.25, green: 0.14, blue: 0.06)),
        Sample("README.md", "12.4 KB", code: "M↓", color: Color(red: 0.24, green: 0.38, blue: 0.48)),
        Sample("需求文档.docx", "29.6 KB", code: "W", color: JadePalette.linkBlue)
    ]

    private var visibleFiles: [Sample] {
        files.filter { file in
            guard query.isEmpty || file.title.localizedCaseInsensitiveContains(query) else { return false }
            if selectedLocation == "回收站" { return hidden.contains(file.id) }
            guard !hidden.contains(file.id) else { return false }
            switch selectedLocation {
            case "图片": return file.icon == "photo"
            case "视频": return file.movie
            case "文稿": return file.icon == "doc.fill"
            case "收藏", "设计", "工作", "学习", "临时": return tagged.contains(file.id)
            case "音乐": return false
            default: return true
            }
        }
    }

    private var selection: Sample? {
        visibleFiles.first { $0.id == selectedID } ?? visibleFiles.first
    }

    var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                locations.frame(width: geometry.size.width * JadeLayout.leadingColumnRatio)
                workspace.frame(maxWidth: .infinity)
                inspector.frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(JadePalette.ink)
    }

    private var locations: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("位置").font(JadeTypography.control).foregroundStyle(JadePalette.muted).padding(.leading, 4)
            VStack(spacing: 1) {
                ForEach(fileLocations, id: \.1) { icon, title in
                    locationButton(title, icon: icon)
                }
            }
            Divider().overlay(JadePalette.divider.opacity(0.14)).padding(.vertical, 3)
            Text("标签").font(JadeTypography.control).foregroundStyle(JadePalette.muted).padding(.leading, 4)
            VStack(spacing: 1) {
                ForEach(labels, id: \.0) { title, count, color in
                    JadeSelectableRow(title, selected: selectedLocation == title, height: 34, radius: 10, fontSize: 15) {
                        selectedLocation = title
                    } leading: {
                        Circle()
                            .fill(RadialGradient(colors: [color.opacity(0.75), color], center: .topLeading, startRadius: 0, endRadius: 8))
                            .frame(width: 12, height: 12)
                            .shadow(color: color.opacity(0.32), radius: 1.5, y: 1)
                    } trailing: {
                        Text(count, format: .number)
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .monospacedDigit()
                    }
                }
                locationButton("新建标签", icon: "plus")
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    private func locationButton(_ title: String, icon: String) -> some View {
        JadeSelectableRow(title, selected: selectedLocation == title, height: 37, radius: 10, fontSize: 15.2) {
            selectedLocation = title
            focusedFolder = title == "我的文件" ? "设计素材" : title
        } leading: {
            JadeIcon(
                name: JadeIconName.fromLegacySymbol(icon),
                size: 23,
                style: selectedLocation == title ? .relief : .duoJade,
                useSemanticMaterial: true
            )
            .frame(width: 25)
        }
    }

    private var workspace: some View {
        VStack(alignment: .leading, spacing: 9) {
            filesToolbar
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text(focusedFolder)
                        .font(JadeTypography.panelTitle)
                        .accessibilityAddTraits(.isHeader)
                    Text(selectedLocation == "我的文件" && hidden.isEmpty ? "共 24 项（3 个文件夹，21 个文件）" : "共 \(visibleFiles.count) 项")
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .monospacedDigit()
                }
                .padding(.horizontal, 2)
                Divider().overlay(JadePalette.divider.opacity(0.12))

                if visibleFiles.isEmpty {
                    ContentUnavailableView("暂无文件", systemImage: "folder")
                } else {
                    ScrollView {
                        if mode == 0 {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 12) {
                                ForEach(visibleFiles) { file in fileTile(file) }
                            }
                            .padding(2)
                        } else {
                            VStack(spacing: 5) {
                                ForEach(visibleFiles) { file in fileRow(file) }
                            }
                            .padding(2)
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .jadeSurface(.inset, radius: 17)
        }
        .padding(7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    private var filesToolbar: some View {
        HStack(spacing: 6) {
            JadeIconGroup {
                JadeIconButton(symbol: "arrow.left", title: "返回", size: 33, standAlone: false) {
                    selectedLocation = "我的文件"
                    focusedFolder = "设计素材"
                }
                JadeIconButton(symbol: "arrow.right", title: "前进", size: 33, standAlone: false) {
                    if let selection, selection.icon == "folder.fill" { focusedFolder = selection.title }
                }
            }

            JadeIconGroup {
                ForEach(Array(["square.grid.2x2", "list.bullet", "rectangle.split.3x1"].enumerated()), id: \.offset) { index, symbol in
                    JadeIconButton(
                        symbol: symbol,
                        title: ["网格", "列表", "分栏"][index],
                        selected: mode == index,
                        size: 33,
                        standAlone: false
                    ) { mode = index }
                }
            }

            HStack(spacing: 6) {
                JadeIcon(name: .files, size: 20, style: .relief)
                Text("我的文件")
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                JadeIcon(name: .chevronRight, size: 13, style: .engraved, monochromeColor: JadePalette.muted)
                Text(focusedFolder)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .font(JadeTypography.controlCompact)
            .foregroundStyle(JadePalette.secondaryInk)
            .padding(.horizontal, 11)
            .frame(height: 37)
            .background { JadeStoneSurface(shape: Capsule(), material: .muttonFatWhite, elevation: 0.65) }

            Spacer(minLength: 0)

            JadeIconButton(symbol: "arrow.clockwise", title: "刷新", size: 36) { hidden = [] }

            Menu {
                Button("新建文件夹") { focusedFolder = "新建文件夹" }
            } label: {
                HStack(spacing: 5) {
                    JadeIcon(name: .plus, size: 16, style: .engraved, monochromeColor: JadePalette.ink)
                    Text("新建")
                }
                .font(JadeTypography.controlCompact)
                .foregroundStyle(JadePalette.ink)
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background { JadeStoneSurface(shape: Capsule(), material: .muttonFatWhite, elevation: 0.65) }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            JadePill("压缩", icon: .archive, height: 36, horizontalPadding: 10) { showingPreview = selection != nil }
            JadePill("解压", icon: .unarchive, height: 36, horizontalPadding: 10) { showingPreview = selection != nil }

            Menu {
                Button("恢复示例文件") { hidden = [] }
            } label: {
                JadeIcon(name: .more, size: 20, style: .duoJade, monochromeColor: JadePalette.ink)
                    .frame(width: 36, height: 36)
                    .background { JadeStoneSurface(shape: Circle(), material: .muttonFatWhite, elevation: 0.65) }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("更多操作")
        }
        .padding(.horizontal, 3)
        .padding(.top, 2)
    }

    private func fileTile(_ file: Sample) -> some View {
        let selected = selection?.id == file.id
        return Button {
            selectedID = file.id
        } label: {
            VStack(spacing: 5) {
                fileArt(file)
                    .frame(maxWidth: .infinity)
                    .frame(height: 82)
                Text(file.title)
                    .font(JadeTypography.control)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                Text(file.metadata)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .monospacedDigit()
            }
            .padding(9)
            .frame(maxWidth: .infinity)
            .frame(height: 154)
            .jadeSurface(.card, radius: 16, selected: selected)
            .overlay(alignment: .topLeading) {
                JadeCheckBadge(selected: selected, size: 23)
                    .padding(8)
            }
        }
        .buttonStyle(JadePressableStyle(scale: 0.975))
        .jadeHoverTrigger()
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func fileRow(_ file: Sample) -> some View {
        let selected = selection?.id == file.id
        return Button {
            selectedID = file.id
        } label: {
            HStack(spacing: 10) {
                JadeCheckBadge(selected: selected, size: 20)
                JadeIcon(name: JadeIconName.fromLegacySymbol(file.icon), size: 20, style: .relief, useSemanticMaterial: true)
                Text(file.title).font(JadeTypography.control).lineLimit(1)
                Spacer()
                Text(file.metadata).font(JadeTypography.caption).foregroundStyle(JadePalette.muted).monospacedDigit()
            }
            .padding(.horizontal, 11)
            .frame(height: 38)
            .jadeSurface(.card, radius: 11, selected: selected)
        }
        .buttonStyle(JadePressableStyle(scale: 0.99))
        .jadeHoverTrigger()
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func fileArt(_ file: Sample) -> some View {
        if let variant = file.artwork {
            JadeLandscape(seed: file.movie ? 7 : 4, variant: variant)
                .clipShape(.rect(cornerRadius: 8))
                .overlay {
                    if file.movie {
                        ZStack {
                            Circle().fill(.ultraThinMaterial).frame(width: 28, height: 28)
                            JadeIcon(name: .play, size: 14, style: .engraved, monochromeColor: .white)
                                .offset(x: 1)
                        }
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if file.movie {
                        Text("02:46").font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .foregroundStyle(.white)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(3)
                    }
                }
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.65), lineWidth: 0.7) }
                .accessibilityHidden(true)
        } else if file.icon == "folder.fill" {
            JadeFolderGlyph(width: 66, height: 52)
        } else if file.icon == "diamond.fill" {
            JadeIcon(name: .sketchGem, size: 52, style: .relief, material: .amberHoney)
        } else if file.code == "ZIP" {
            JadeArchiveBadge(width: 52, height: 56)
        } else {
            JadeFileBadge(symbol: file.icon, code: file.code, color: file.color, size: 54)
        }
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let file = selection {
                fileArt(file)
                    .frame(maxWidth: .infinity)
                    .frame(height: 186)
                    .overlay(alignment: .topTrailing) {
                        GlassEffectContainer {
                            JadeCircleButton(symbol: "arrow.up.left.and.arrow.down.right", label: "放大预览", size: 38) {
                                showingPreview = true
                            }
                        }
                        .padding(8)
                    }

                HStack(spacing: 10) {
                    JadeGlyph(file.icon, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(file.title).font(JadeTypography.sectionHeader).lineLimit(1)
                        Text(file.artwork == nil ? file.metadata : "PNG 图像 · " + file.metadata)
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .monospacedDigit()
                    }
                }

                HStack(spacing: 5) {
                    JadeCaptionAction(symbol: "arrow.up.right.square", title: "打开", height: 52) { showingPreview = true }
                    JadeCaptionAction(symbol: "eye", title: "预览", height: 52) { showingPreview = true }
                    JadeCaptionAction(symbol: "pencil", title: "重命名", height: 52) { selectedID = file.id }
                    JadeCaptionAction(symbol: "folder", title: "移动", height: 52) { selectedID = file.id }
                    JadeCaptionAction(symbol: "trash", title: "删除", height: 52) { hidden.insert(file.id) }
                }
                .padding(4)
                .jadeSurface(.inset, radius: 13)

                JadeSectionHeader("详细信息", showsRule: true)
                    .padding(.top, 2)

                VStack(spacing: 0) {
                    JadeDetailRow(title: "位置", value: "我的文件 / " + focusedFolder)
                    JadeDetailRow(title: "尺寸", value: file.artwork == nil ? file.metadata : "3840 × 2160")
                    JadeDetailRow(title: "创建时间", value: "2026-11-25 10:24")
                    JadeDetailRow(title: "修改时间", value: "2026-11-25 16:42")
                    HStack(spacing: 6) {
                        Text("标签").font(JadeTypography.label).foregroundStyle(JadePalette.muted)
                        Spacer(minLength: 2)
                        if tagged.contains(file.id) {
                            JadeTagPill(title: "设计")
                            JadeTagPill(title: "主视觉")
                        }
                        JadeIconButton(symbol: "plus", title: "切换标签", size: 24) {
                            if !tagged.insert(file.id).inserted { tagged.remove(file.id) }
                        }
                    }
                    .padding(.top, 5)
                }
                Spacer(minLength: 0)
            } else {
                ContentUnavailableView("选择一个文件", systemImage: "folder")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
        .sheet(isPresented: $showingPreview) {
            if let file = selection {
                VStack(alignment: .trailing, spacing: 14) {
                    JadePill("关闭", selected: true) { showingPreview = false }
                    Text(file.title).font(.headline)
                    fileArt(file).frame(width: 520, height: 290)
                }
                .padding(22)
            }
        }
    }
}
