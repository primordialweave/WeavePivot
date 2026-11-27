import SwiftUI

struct JadeFlowPage: View {
    @Environment(\.jadePrototypeQuery) private var query
    private struct Node: Identifiable, Equatable {
        let id = UUID()
        let icon: String
        let title: String
        let detail: String
    }

    private struct Revision {
        let nodes: [Node]
        let selected: Int
    }

    private let categories: [(String, String, Int)] = [
        ("folder", "全部流程", 12), ("star", "常用流程", 5), ("photo", "图片处理", 3),
        ("folder", "文件整理", 2), ("text.alignleft", "文本处理", 2), ("flask", "科研辅助", 2),
        ("square.grid.2x2", "自定义", 1)
    ]

    private let presets: [(String, String, String)] = [
        ("text.viewfinder", "截图提取文字", "截图 → OCR → 复制"),
        ("arrow.down.right.and.arrow.up.left", "批量图片压缩", "图片 → 压缩 → 保存"),
        ("folder.badge.gearshape", "文档格式转换", "文件 → 转换 → 导出")
    ]

    @State private var selectedLibrary = 0
    @State private var selectedCategory = "全部流程"
    @State private var flowTitle = "截图提取文字"
    @State private var activeNode = 1
    @State private var selectedInspector = 0
    @State private var editingTitle = false
    @State private var ranWorkflow = false
    @State private var outputSettingsExpanded = true
    @State private var language = "中文（简体）"
    @State private var recognitionMode = "通用文本"
    @State private var outputFormat = "纯文本（.txt）"
    @State private var outputTarget = "复制到剪贴板"
    @State private var autoCorrect = true
    @State private var removeDuplicates = false
    @State private var keepOriginal = true
    @State private var applied = false
    @State private var previousRevision: Revision?
    @State private var nextRevision: Revision?
    @State private var nodes = JadeFlowPage.screenshotNodes

    private static let screenshotNodes = [
        Node(icon: "viewfinder", title: "触发：截图", detail: String(localized: "快捷键 ⇧⌘6", bundle: .module)),
        Node(icon: "text.viewfinder", title: "OCR 识别", detail: "提取图片中的文字"),
        Node(icon: "text.alignleft", title: "文本清洗", detail: "去除多余空格、换行与特殊符号"),
        Node(icon: "list.clipboard", title: "复制到剪贴板", detail: "自动复制识别结果")
    ]

    private var visiblePresets: [(String, String, String)] {
        let options: [(String, String, String)] = switch selectedCategory {
        case "图片处理": [presets[1]]
        case "文件整理": [presets[2]]
        case "文本处理", "科研辅助": [presets[0]]
        case "自定义": []
        default: presets
        }
        return options.filter {
            query.isEmpty || $0.1.localizedCaseInsensitiveContains(query) || $0.2.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                library.frame(width: geometry.size.width * JadeLayout.leadingColumnRatio)
                workflow.frame(maxWidth: .infinity)
                inspector.frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(JadePalette.ink)
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSegmentedControl(titles: ["我的流程", "模板广场"], selection: $selectedLibrary, style: .gem, height: 36, fontSize: 13.5)

            VStack(spacing: 2) {
                ForEach(categories, id: \.1) { icon, title, count in
                    JadeSelectableRow(title, selected: selectedCategory == title, height: 40, radius: 11, fontSize: 15, horizontalPadding: 8, spacing: 7) {
                        selectedCategory = title
                    } leading: {
                        JadeIcon(
                            name: JadeIconName.fromLegacySymbol(icon),
                            size: 21,
                            style: selectedCategory == title ? .relief : .duoJade,
                            useSemanticMaterial: true
                        )
                        .frame(width: 22)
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
                JadeSectionHeader(selectedLibrary == 0 ? "快速创建" : "流程模板", showsRule: true)
                JadeIconButton(symbol: "plus", title: "新建流程", size: 28) {
                    selectWorkflow("未命名流程", nodes: [
                        Node(icon: "bolt", title: "触发流程", detail: "手动运行工作流"),
                        Node(icon: "plus", title: "新节点", detail: "配置此步骤的处理方式")
                    ])
                    editingTitle = true
                }
            }

            VStack(spacing: 8) {
                ForEach(visiblePresets, id: \.1) { icon, title, subtitle in
                    Button {
                        selectPreset(title)
                    } label: {
                        HStack(spacing: 8) {
                            JadeGlyph(icon, size: 34)
                            VStack(alignment: .leading, spacing: 2.5) {
                                Text(title)
                                    .font(.system(size: 14.5, weight: .medium))
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.88)
                                Text(subtitle)
                                    .font(.system(size: 12, weight: .regular))
                                    .foregroundStyle(JadePalette.muted)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .jadeSurface(.card, radius: 14)
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.98))
                    .jadeHoverTrigger()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 20)
    }

    private func selectPreset(_ title: String) {
        switch title {
        case "批量图片压缩":
            selectWorkflow(title, nodes: [
                Node(icon: "photo", title: "导入图片", detail: "选取需要压缩的图片"),
                Node(icon: "arrow.down.right.and.arrow.up.left", title: "压缩图片", detail: "调整图片质量与尺寸"),
                Node(icon: "folder", title: "保存到织台", detail: "整理压缩后的图片")
            ])
        case "文档格式转换":
            selectWorkflow(title, nodes: [
                Node(icon: "doc", title: "导入文档", detail: "选取需要转换的文档"),
                Node(icon: "arrow.trianglehead.clockwise", title: "转换格式", detail: "选择目标文档格式"),
                Node(icon: "square.and.arrow.up", title: "导出文件", detail: "保存转换后的文档")
            ])
        default:
            selectWorkflow(title, nodes: Self.screenshotNodes)
        }
    }

    private func selectWorkflow(_ title: String, nodes: [Node]) {
        flowTitle = title
        self.nodes = nodes
        activeNode = 1
        previousRevision = nil
        nextRevision = nil
        editingTitle = false
        ranWorkflow = false
        applied = false
    }

    private var workflow: some View {
        VStack(spacing: 10) {
            workflowBar
            ZStack(alignment: .top) {
                Canvas { context, size in
                    for x in stride(from: 8.0, to: Double(size.width), by: 13) {
                        for y in stride(from: 9.0, to: Double(size.height), by: 13) {
                            let dot = CGRect(x: x, y: y, width: 1.2, height: 1.2)
                            context.fill(Path(ellipseIn: dot), with: .color(JadePalette.gemMid.opacity(0.22)))
                        }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                VStack(spacing: 0) {
                    ForEach(Array(nodes.enumerated()), id: \.element.id) { offset, node in
                        workflowNode(node, at: offset)
                        if offset < nodes.count - 1 {
                            connector(after: offset)
                        }
                    }
                }
                .padding(.top, 24)
                .padding(.horizontal, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .jadeSurface(.inset, radius: 19)
            .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 22)
    }

    private var workflowBar: some View {
        HStack(spacing: 6) {
            JadeGlyph("doc.text", size: 38)

            if editingTitle {
                TextField("流程名称", text: $flowTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { editingTitle = false }
                    .frame(maxWidth: 140)
            } else {
                Text(flowTitle)
                    .font(JadeTypography.panelTitle)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            Button {
                editingTitle.toggle()
            } label: {
                JadeIcon(name: editingTitle ? .check : .pencil, size: 20, style: .duoJade, monochromeColor: JadePalette.secondaryInk)
            }
            .buttonStyle(JadePressableStyle(scale: 0.92))
            .accessibilityLabel(editingTitle ? "完成重命名" : "重命名流程")

            JadeStatusPill(text: ranWorkflow ? "已运行" : "已保存 今天 16:42", active: true)
                .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 4)

            JadeIconGroup {
                JadeIconButton(symbol: "arrow.uturn.backward", title: "撤销修改", size: 33, standAlone: false) {
                    guard let previousRevision else { return }
                    nextRevision = Revision(nodes: nodes, selected: activeNode)
                    nodes = previousRevision.nodes
                    activeNode = previousRevision.selected
                    self.previousRevision = nil
                }
                .disabled(previousRevision == nil)

                JadeIconButton(symbol: "arrow.uturn.forward", title: "重做修改", size: 33, standAlone: false) {
                    guard let nextRevision else { return }
                    previousRevision = Revision(nodes: nodes, selected: activeNode)
                    nodes = nextRevision.nodes
                    activeNode = nextRevision.selected
                    self.nextRevision = nil
                }
                .disabled(nextRevision == nil)

                JadeIconButton(symbol: "document.on.document", title: "复制节点", size: 33, standAlone: false) {
                    guard nodes.count < 5, nodes.indices.contains(activeNode) else { return }
                    let node = nodes[activeNode]
                    insertNode(Node(icon: node.icon, title: node.title, detail: node.detail), after: activeNode)
                }
                .disabled(nodes.count >= 5)

                JadeIconButton(symbol: "trash", title: "删除节点", size: 33, standAlone: false, action: deleteNode)
                    .disabled(nodes.count <= 1)
            }

            JadePill(
                ranWorkflow ? "完成" : "运行",
                icon: ranWorkflow ? "checkmark" : "play.fill",
                selected: true,
                height: 38,
                horizontalPadding: 14
            ) {
                ranWorkflow.toggle()
            }
            .fixedSize()
        }
        .frame(height: 40)
    }

    private func deleteNode() {
        guard nodes.count > 1, nodes.indices.contains(activeNode) else { return }
        recordRevision()
        nodes.remove(at: activeNode)
        activeNode = min(activeNode, nodes.count - 1)
    }

    private func insertNode(_ node: Node, after offset: Int) {
        guard nodes.count < 5 else { return }
        recordRevision()
        nodes.insert(node, at: offset + 1)
        activeNode = offset + 1
    }

    private func recordRevision() {
        previousRevision = Revision(nodes: nodes, selected: activeNode)
        nextRevision = nil
        ranWorkflow = false
    }

    private func workflowNode(_ node: Node, at offset: Int) -> some View {
        let selected = offset == activeNode
        return Button {
            activeNode = offset
            selectedInspector = 0
            applied = false
        } label: {
            HStack(spacing: 14) {
                JadeGlyph(node.icon, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(node.title).font(JadeTypography.sectionHeader).foregroundStyle(JadePalette.ink)
                    Text(node.detail).font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                }
                Spacer(minLength: 4)
                if offset == 0 || offset == nodes.count - 1 || ranWorkflow {
                    JadeCheckBadge(selected: true, size: 26)
                }
            }
            .padding(.horizontal, 14)
            .frame(width: 356, height: 78)
            .jadeSurface(.card, radius: 19, selected: selected)
        }
        .buttonStyle(JadePressableStyle(scale: 0.985))
        .jadeHoverTrigger()
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func connector(after offset: Int) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(JadePalette.gemMid.opacity(0.75)).frame(width: 1.8, height: 10)
            Button {
                insertNode(Node(icon: "plus", title: "新节点", detail: "配置此步骤的处理方式"), after: offset)
            } label: {
                JadeIcon(name: .plus, size: 13, style: .engraved, monochromeColor: JadePalette.deep)
                    .frame(width: 23, height: 23)
                    .background { JadeStoneSurface(shape: Circle(), material: .muttonFatWhite, elevation: 0.55) }
            }
            .buttonStyle(JadePressableStyle(scale: 0.90))
            .accessibilityLabel("插入节点")
            .disabled(nodes.count >= 5)
            Rectangle().fill(JadePalette.gemMid.opacity(0.75)).frame(width: 1.8, height: 8)
            JadeIcon(name: .chevronDown, size: 12, style: .engraved, monochromeColor: JadePalette.gemMid)
        }
        .frame(height: 52)
    }

    private var inspector: some View {
        let node = nodes.indices.contains(activeNode) ? nodes[activeNode] : nil
        return VStack(spacing: 12) {
            JadeSegmentedControl(
                titles: ["节点设置", "流程设置"],
                icons: ["slider.horizontal.3", "gearshape"],
                selection: $selectedInspector,
                style: .gem,
                height: 37
            )

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    JadeGlyph(
                        selectedInspector == 0 ? JadeIconName.fromLegacySymbol(node?.icon ?? "text.viewfinder") : .settings,
                        size: 44
                    )
                    Text(selectedInspector == 0 ? (node?.title ?? "OCR 识别") : "流程设置")
                        .font(JadeTypography.sectionHeader)
                    Spacer()
                    JadeIcon(name: .help, size: 21, style: .duoJade)
                        .frame(width: 30, height: 30)
                        .background { JadeStoneSurface(shape: Circle(), material: .muttonFatWhite, elevation: 0.55) }
                }
                if selectedInspector == 0 {
                    inspectorMenu("识别语言", value: $language, choices: ["中文（简体）", "中文（繁體）", "English"])
                    inspectorMenu("识别模式", value: $recognitionMode, choices: ["通用文本", "精确识别"])
                    inspectionToggle("自动校正版面", value: $autoCorrect)
                    inspectionToggle("识别后自动去重", value: $removeDuplicates)
                } else {
                    TextField("流程名称", text: $flowTitle).textFieldStyle(.roundedBorder)
                    inspectionToggle("运行后保留原图", value: $keepOriginal)
                }

                Divider().overlay(JadePalette.divider.opacity(0.14))

                Button {
                    outputSettingsExpanded.toggle()
                } label: {
                    HStack {
                        JadeSectionHeader("输出设置")
                        Spacer()
                        JadeIcon(name: outputSettingsExpanded ? .chevronDown : .chevronRight, size: 12, style: .engraved, monochromeColor: JadePalette.secondaryInk)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if outputSettingsExpanded {
                    inspectorMenu("输出格式", value: $outputFormat, choices: ["纯文本（.txt）", "Markdown（.md）"])
                    inspectorMenu("输出位置", value: $outputTarget, choices: ["复制到剪贴板", "保存到织台"])
                    Toggle("识别失败时保留原图", isOn: $keepOriginal)
                        .toggleStyle(.jadeCheckbox)
                        .font(JadeTypography.label)
                        .onChange(of: keepOriginal) { applied = false }
                }

                Spacer(minLength: 8)

                JadePill(
                    applied ? "已应用" : "应用到流程",
                    icon: "checkmark.circle",
                    emphasis: applied ? .prominent : .soft,
                    height: 45,
                    fullWidth: true
                ) {
                    applied = true
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 18)
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 22)
    }

    private func inspectorMenu(_ title: String, value: Binding<String>, choices: [String]) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.secondaryInk)
                .frame(width: 72, alignment: .leading)
            JadeDropdown(label: title, value: value, options: choices, height: 35, radius: 17.5, fontSize: 14.5) {
                applied = false
            }
        }
    }

    private func inspectionToggle(_ title: String, value: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
            Spacer()
            Toggle(title, isOn: value)
                .toggleStyle(.jadeSwitch)
                .labelsHidden()
        }
        .onChange(of: value.wrappedValue) { applied = false }
    }
}

struct JadeToolboxPage: View {
    @Environment(\.jadePrototypeQuery) private var query

    private struct Tool: Identifiable, Hashable {
        let name: String
        let summary: String
        let symbol: String
        var id: String { name }
    }

    private struct Group: Identifiable {
        let title: String
        let summary: String
        let total: Int
        let symbol: String
        let tools: [Tool]
        var id: String { title }
    }

    private static let groups = [
        Group(title: "效率办公", summary: "高效处理日常工作", total: 8, symbol: "laptopcomputer", tools: [
            Tool(name: "OCR 文字识别", summary: "提取图片中的文字", symbol: "text.viewfinder"),
            Tool(name: "文本清洗", summary: "去除空格与特殊符号", symbol: "text.alignleft"),
            Tool(name: "格式转换", summary: "文档格式互转", symbol: "folder.badge.gearshape"),
            Tool(name: "批量重命名", summary: "按规则重命名文件", symbol: "tag")
        ]),
        Group(title: "文件处理", summary: "文件的整理、压缩与解压", total: 5, symbol: "folder", tools: [
            Tool(name: "压缩文件", summary: "多格式压缩与加密", symbol: "doc.zipper"),
            Tool(name: "解压文件", summary: "支持多种压缩格式", symbol: "arrow.down.app"),
            Tool(name: "文件分割", summary: "按大小或页数分割", symbol: "rectangle.split.2x2"),
            Tool(name: "文件合并", summary: "合并多个文件为一个", symbol: "square.3.layers.3d")
        ]),
        Group(title: "图像设计", summary: "截图、编辑与格式处理", total: 5, symbol: "photo", tools: [
            Tool(name: "截图编辑", summary: "标注、马赛克、裁剪", symbol: "crop"),
            Tool(name: "图片转换", summary: "格式转换与批量处理", symbol: "photo.on.rectangle.angled"),
            Tool(name: "图片压缩", summary: "减小体积、保持清晰", symbol: "photo.badge.arrow.down"),
            Tool(name: "配色取色", summary: "取色、生成配色方案", symbol: "eyedropper")
        ]),
        Group(title: "开发辅助", summary: "面向开发与科研的实用工具", total: 3, symbol: "chevron.left.forwardslash.chevron.right", tools: [
            Tool(name: "代码格式化", summary: "一键规范代码格式", symbol: "chevron.left.forwardslash.chevron.right"),
            Tool(name: "JSON 格式化", summary: "美化与校验 JSON", symbol: "curlybraces"),
            Tool(name: "正则测试", summary: "在线测试正则表达式", symbol: "sparkles"),
            Tool(name: "Base64 编解码", summary: "文本与文件的编码转换", symbol: "number.square")
        ]),
        Group(title: "系统增强", summary: "提升系统使用体验", total: 3, symbol: "square.3.layers.3d", tools: [
            Tool(name: "应用清理", summary: "清理缓存与冗余文件", symbol: "paintbrush"),
            Tool(name: "启动项管理", summary: "管理开机自启动项目", symbol: "power"),
            Tool(name: "快捷键助手", summary: "查看与自定义快捷键", symbol: "command"),
            Tool(name: "显示取色器", summary: "屏幕取色与色值复制", symbol: "display")
        ])
    ]

    private let quickActions: [(String, String, String)] = [
        ("截图", "crop", "截图编辑"), ("OCR", "text.viewfinder", "OCR 文字识别"), ("压缩", "doc.zipper", "压缩文件"),
        ("格式转换", "photo.on.rectangle.angled", "格式转换"), ("取色器", "eyedropper", "配色取色"), ("文本清洗", "text.alignleft", "文本清洗")
    ]

    private struct Recent: Identifiable {
        let name: String
        let symbol: String
        let time: String
        var id: String { name }
    }

    @State private var category: String?
    @State private var selected = "OCR 文字识别"
    @State private var recent = [
        Recent(name: "OCR 文字识别", symbol: "text.viewfinder", time: "今天 16:42"),
        Recent(name: "截图编辑", symbol: "crop", time: "今天 15:27"),
        Recent(name: "文件压缩", symbol: "doc.zipper", time: "今天 11:36"),
        Recent(name: "格式转换", symbol: "folder.badge.gearshape", time: "昨天 22:18"),
        Recent(name: "JSON 格式化", symbol: "curlybraces", time: "昨天 20:04")
    ]

    private var visibleGroups: [Group] {
        Self.groups.compactMap { group in
            guard category == nil || group.title == category else { return nil }
            let matches = group.tools.filter {
                query.isEmpty || group.title.localizedCaseInsensitiveContains(query)
                    || $0.name.localizedCaseInsensitiveContains(query) || $0.summary.localizedCaseInsensitiveContains(query)
            }
            guard !matches.isEmpty else { return nil }
            return Group(title: group.title, summary: group.summary, total: group.total, symbol: group.symbol, tools: matches)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                catalog
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                shortcutRail
                    .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(JadePalette.ink)
    }

    private var catalog: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                JadePill("全部工具 (24)", selected: category == nil, height: 37, horizontalPadding: 11) { category = nil }
                ForEach(Self.groups) { group in
                    JadePill("\(group.title) (\(group.total))", icon: group.symbol, selected: category == group.title, height: 37, horizontalPadding: 9) {
                        category = group.title
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(7)
            .jadeSurface(.shell, radius: 20)

            VStack(alignment: .leading, spacing: 11) {
                if visibleGroups.isEmpty {
                    Text("没有匹配的工具")
                        .foregroundStyle(JadePalette.muted)
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    ForEach(visibleGroups) { group in
                        catalogGroup(group)
                    }
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .jadeSurface(.shell, radius: 20)
        }
    }

    private func catalogGroup(_ group: Group) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            JadeSectionHeader(group.title, subtitle: group.summary)

            HStack(spacing: 10) {
                ForEach(group.tools) { tool in
                    toolTile(tool)
                }
            }
        }
    }

    private func toolTile(_ tool: Tool) -> some View {
        let isSelected = selected == tool.name
        return Button {
            select(tool.name, icon: tool.symbol)
        } label: {
            HStack(spacing: 9) {
                JadeGlyph(tool.symbol, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tool.name).font(JadeTypography.cardTitle).foregroundStyle(JadePalette.ink).lineLimit(1).minimumScaleFactor(0.90)
                    Text(tool.summary)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.86)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: 78, maxHeight: 78, alignment: .leading)
            .jadeSurface(.card, radius: 16, selected: isSelected)
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .jadeHoverTrigger()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shortcutRail: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 11) {
                railHeader("快捷工具", symbol: "bolt")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 9) {
                    ForEach(quickActions, id: \.0) { label, icon, toolName in
                        Button {
                            select(toolName, icon: icon)
                        } label: {
                            VStack(spacing: 5) {
                                JadeGlyph(icon, size: 46)
                                Text(label).font(JadeTypography.captionMedium).foregroundStyle(JadePalette.ink).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 86, maxHeight: 86)
                            .jadeSurface(.card, radius: 15, selected: selected == toolName)
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.96))
                        .jadeHoverTrigger()
                    }
                }
            }
            .padding(14)
            .jadeSurface(.shell, radius: 20)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    railHeader("最近使用", symbol: "clock")
                    Spacer(minLength: 3)
                    Button("清空") { recent.removeAll() }
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.muted)
                        .buttonStyle(.plain)
                        .disabled(recent.isEmpty)
                }

                if recent.isEmpty {
                    Text("暂无使用记录")
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.muted)
                        .frame(maxWidth: .infinity, minHeight: 72)
                } else {
                    ForEach(recent) { item in
                        Button {
                            select(item.name, icon: item.symbol)
                        } label: {
                            HStack(spacing: 10) {
                                JadeGlyph(item.symbol, size: 32)
                                Text(item.name).font(JadeTypography.control).foregroundStyle(JadePalette.ink).lineLimit(1)
                                Spacer(minLength: 3)
                                Text(item.time)
                                    .font(JadeTypography.caption)
                                    .foregroundStyle(JadePalette.muted)
                                    .monospacedDigit()
                            }
                            .frame(height: 42)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .jadeHoverTrigger()

                        if item.id != recent.last?.id {
                            Rectangle()
                                .fill(JadePalette.divider.opacity(0.11))
                                .frame(height: 0.6)
                        }
                    }
                }
            }
            .padding(14)
            .jadeSurface(.shell, radius: 20)
        }
        .padding(.top, 2)
    }

    private func railHeader(_ title: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            JadeIcon(name: JadeIconName.fromLegacySymbol(symbol), size: 23, style: .relief, useSemanticMaterial: true)
            Text(title).font(JadeTypography.sectionHeader)
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func select(_ name: String, icon: String) {
        let normalizedName = name == "文件压缩" ? "压缩文件" : name
        selected = normalizedName
        recent.removeAll { $0.name == normalizedName || ($0.name == "文件压缩" && normalizedName == "压缩文件") }
        recent.insert(Recent(name: normalizedName, symbol: icon, time: "刚刚"), at: 0)
        if recent.count > 5 { recent.removeLast() }
    }
}
