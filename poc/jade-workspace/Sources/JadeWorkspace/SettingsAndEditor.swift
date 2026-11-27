import SwiftUI

struct JadeSettingsPage: View {
    @Environment(\.jadePrototypeQuery) private var query
    @Binding var accentMaterial: JadeMaterial

    init(accentMaterial: Binding<JadeMaterial> = .constant(.imperialEmerald)) {
        _accentMaterial = accentMaterial
    }

    private let categories: [(icon: String, title: String, keywords: [String])] = [
        ("paintpalette", "外观与主题", [
            "Appearance", "主题风格", "色彩风格", "玉石材质", "界面透明度", "圆角强度", "界面密度",
            "应用图标样式", "窗口背景", "字体设置", "随系统深色模式"
        ]),
        ("slider.horizontal.3", "通用设置", ["启动时打开织台", "界面语言"]),
        ("command", "快捷键", ["区域截图", "打开织台", "⇧⌘6", "⇧⌘D"]),
        ("bell", "通知与提醒", ["任务完成提示"]),
        ("rectangle.split.2x1", "窗口与布局", ["圆角强度", "启动时打开织台"]),
        ("icloud.and.arrow.up", "同步与备份", []),
        ("lock.shield", "权限与隐私", []),
        ("info.circle", "关于织枢", ["WeavePivot"])
    ]
    private let themes = [("青玉 · 默认", "温润通透，清雅有序"), ("玄墨 · 深色", "沉稳专注，层次分明"), ("宣纸 · 轻雅", "素净舒展，简约高效")]
    private let accentMaterials = JadeMaterial.accentChoices

    @State private var category = 0
    @State private var theme = 0
    @State private var opacity = 72.0
    @State private var roundness = 16.0
    @State private var density = 0
    @State private var iconStyle = 0
    @State private var backgroundStyle = 0
    @State private var taskNotifications = true
    @State private var followsSystem = true
    @State private var opensDesk = false
    @State private var font = "系统默认（PingFang SC）"
    @State private var language = "简体中文"

    private var matchingCategories: [Int] {
        guard !query.isEmpty else { return Array(categories.indices) }
        return categories.indices.filter { index in
            let item = categories[index]
            return item.title.localizedCaseInsensitiveContains(query) ||
                item.keywords.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let matches = matchingCategories
            let selection = matches.contains(category) ? category : matches.first

            Group {
                if let selection {
                    HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                        navigation(matches, selection: selection)
                            .frame(width: geometry.size.width * JadeLayout.leadingColumnRatio)
                        Group {
                            if selection == 0 {
                                appearance
                            } else {
                                categoryDetails(selection)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        inspector.frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                    }
                } else {
                    ContentUnavailableView {
                        VStack(spacing: 8) {
                            JadeIcon(name: .search, size: 32, style: .relief)
                            Text("没有匹配的设置", bundle: .module)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .jadeSurface(.shell, radius: 21)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(JadePalette.ink)
    }

    private func navigation(_ matches: [Int], selection: Int) -> some View {
        VStack(spacing: 6) {
            ForEach(matches, id: \.self) { index in
                JadeSelectableRow(
                    categories[index].title,
                    selected: selection == index,
                    height: 46,
                    radius: 14,
                    fontSize: 15.5,
                    horizontalPadding: 9,
                    spacing: 8
                ) {
                    category = index
                } leading: {
                    JadeIcon(
                        name: JadeIconName.fromLegacySymbol(categories[index].icon),
                        size: 24,
                        style: selection == index ? .relief : .duoJade,
                        useSemanticMaterial: true
                    )
                    .frame(width: 25)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.top, 16)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 21)
    }

    private var appearance: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                JadeGlyph("paintpalette", size: 42)
                Text("外观与主题").font(JadeTypography.panelTitle)
                Text("Appearance")
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.muted)
            }
            .frame(height: 42)

            JadeSectionHeader("主题风格", showsRule: true)
            themeCards

            JadeSectionHeader("界面外观", showsRule: true)
                .padding(.top, 4)

            VStack(spacing: 11) {
                settingsRow("色彩风格") { accentPalette }
                settingsRow("界面透明度") {
                    JadeSlider(label: "界面透明度", value: $opacity, range: 0...100, display: "\(Int(opacity))%")
                }
                settingsRow("圆角强度") {
                    JadeSlider(label: "圆角强度", value: $roundness, range: 0...48, display: "\(Int(roundness)) px")
                }
                settingsRow("界面密度") {
                    JadeSegmentedControl(
                        titles: ["舒适", "标准", "紧凑"],
                        icons: ["rectangle.split.2x2", "square.grid.2x2", "list.bullet"],
                        selection: $density,
                        style: .celadon,
                        height: 36
                    )
                }
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 21)
    }

    private var themeCards: some View {
        HStack(spacing: 10) {
            ForEach(themes.indices, id: \.self) { index in
                let isSelected = theme == index
                Button {
                    theme = index
                } label: {
                    VStack(spacing: 5) {
                        ZStack(alignment: .topTrailing) {
                            Group {
                                if index == 0 {
                                    JadeWallpaper()
                                } else {
                                    JadeLandscape(seed: 1 + index, variant: .mountain)
                                        .saturation(0)
                                        .overlay {
                                            let wash = index == 1
                                                ? Color(red: 0.02, green: 0.10, blue: 0.16).opacity(0.72)
                                                : Color(red: 0.92, green: 0.73, blue: 0.46).opacity(0.42)
                                            wash.blendMode(.multiply)
                                        }
                                }
                            }
                            .frame(height: 108)
                            .clipShape(.rect(cornerRadius: 12))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(isSelected ? JadePalette.selectionStroke : .white.opacity(0.75), lineWidth: isSelected ? 1.8 : 1)
                            }

                            JadeCheckBadge(selected: isSelected, size: 24)
                                .padding(6)
                        }
                        Text(themes[index].0).font(JadeTypography.cardTitle).foregroundStyle(JadePalette.ink)
                        Text(themes[index].1)
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.86)
                    }
                    .padding(7)
                    .padding(.bottom, 5)
                    .frame(maxWidth: .infinity)
                    .jadeSurface(.card, radius: 13, selected: isSelected)
                }
                .buttonStyle(JadePressableStyle(scale: 0.98))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private var accentPalette: some View {
        HStack(spacing: 11) {
            ForEach(accentMaterials) { stone in
                JadeColorSwatch(
                    material: stone,
                    selected: accentMaterial == stone
                ) {
                    accentMaterial = stone
                }
            }
            Spacer(minLength: 4)
            JadeTagPill(title: accentMaterial.displayName, material: accentMaterial)
        }
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 12) {
            JadeSectionHeader("主题预览", showsRule: true)
            themePreview
                .frame(height: 196)

            JadeSectionHeader("其他个性化", showsRule: true)
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        JadeIcon(name: JadeIconName.fromLegacySymbol("plus.app"), size: 22, style: .relief, useSemanticMaterial: true)
                            .frame(width: 24)
                        Text("应用图标样式")
                            .font(JadeTypography.label)
                            .foregroundStyle(JadePalette.ink)
                    }
                    appIcons
                }
                .jadeHoverTrigger()

                personalRow("rectangle.split.2x2", "窗口背景", labelWidth: 64) {
                    JadeSegmentedControl(
                        titles: ["山水意境", "纯色/渐变"],
                        icons: ["photo", "square.fill"],
                        selection: $backgroundStyle,
                        style: .celadon,
                        height: 34,
                        fontSize: 13
                    )
                }
                personalRow("gearshape", "字体设置", labelWidth: 64) {
                    JadeDropdown(
                        label: "字体设置",
                        value: $font,
                        options: ["系统默认（PingFang SC）", "Songti SC", "Heiti SC"],
                        height: 35,
                        radius: 17.5,
                        fontSize: 13,
                        horizontalPadding: 9
                    )
                }
                personalRow("globe.asia.australia", "界面语言", labelWidth: 64) {
                    JadeDropdown(
                        label: "界面语言",
                        value: $language,
                        options: ["简体中文", "English"],
                        height: 35,
                        radius: 17.5,
                        fontSize: 13.5,
                        horizontalPadding: 9
                    )
                }
                personalRow("sun.and.horizon", "随系统深色模式") {
                    Spacer(minLength: 0)
                    Toggle("随系统深色模式", isOn: $followsSystem).toggleStyle(.jadeSwitch).labelsHidden()
                }
                personalRow("display", "启动时打开织台") {
                    Spacer(minLength: 0)
                    Toggle("启动时打开织台", isOn: $opensDesk).toggleStyle(.jadeSwitch).labelsHidden()
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
    }

    private var appIcons: some View {
        let iconMaterials: [JadeMaterial] = [accentMaterial, .muttonFatWhite, .obsidianInk, .celadonJade]
        return HStack(spacing: 12) {
            ForEach(iconMaterials.indices, id: \.self) { index in
                let stone = iconMaterials[index]
                let isSelected = iconStyle == index
                Button {
                    iconStyle = index
                } label: {
                    ZStack {
                        JadeStoneSurface(
                            shape: RoundedRectangle(cornerRadius: 11, style: .continuous),
                            material: stone,
                            hovered: isSelected,
                            elevation: 0.85
                        )
                        JadeIcon(
                            name: .brand,
                            size: 25,
                            style: .engraved,
                            monochromeColor: stone.spec.foreground
                        )
                    }
                    .frame(width: 42, height: 42)
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(isSelected ? accentMaterial.spec.body : .clear, lineWidth: 1.8)
                    }
                }
                .buttonStyle(JadePressableStyle(scale: 0.94))
                .accessibilityLabel([stone.displayName, "羊脂白玉", "玄墨玉", "冰种青玉"][index])
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var themePreview: some View {
        let tint = accentMaterial.spec.body
        let spacing: CGFloat = density == 0 ? 6 : (density == 1 ? 4 : 3)
        return ZStack(alignment: .top) {
            if backgroundStyle == 0 {
                JadeWallpaper()
                    .opacity(opacity / 100)
                    .saturation(theme == 0 ? 1 : 0)
            } else {
                LinearGradient(colors: [tint.opacity(0.06), tint.opacity(0.50)], startPoint: .top, endPoint: .bottom)
            }
            if theme == 1 {
                Color(red: 0.02, green: 0.10, blue: 0.16).opacity(0.55).blendMode(.multiply)
            } else if theme == 2 {
                Color(red: 0.92, green: 0.74, blue: 0.45).opacity(0.40).blendMode(.multiply)
            }
            VStack(spacing: 6) {
                previewToolbar

                HStack(alignment: .top, spacing: 8) {
                    previewSidebar
                    VStack(spacing: spacing) {
                        HStack(spacing: 5) {
                            ForEach(0..<3) { _ in Capsule().fill(tint.opacity(0.35)).frame(height: 10) }
                        }
                        HStack(spacing: 5) {
                            ForEach(0..<4) { index in
                                JadeIcon(
                                    name: [JadeIconName.desk, .sliders, .play, .clipboard][index],
                                    size: 12,
                                    style: .engraved,
                                    monochromeColor: .white
                                )
                                .frame(height: 19)
                                .frame(maxWidth: .infinity)
                                .background(tint.opacity(0.78), in: .rect(cornerRadius: 4))
                            }
                        }
                        .padding(6)
                        .background(.white.opacity(0.54), in: .rect(cornerRadius: 7))
                    }
                    .padding(8)
                    .background(.white.opacity(0.64), in: .rect(cornerRadius: max(5, roundness / 2)))
                }
            }
            .background(alignment: .leading) {
                Color.clear.frame(width: Self.previewSidebarWidth).jadeSurface(.shell, radius: 8)
            }
            .foregroundStyle(JadePalette.deep)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .clipShape(.rect(cornerRadius: 13))
        .padding(6)
        .jadeSurface(.card, radius: 17)
        .accessibilityHidden(true)
    }

    private static let previewSidebarWidth: CGFloat = 48

    private var previewSidebar: some View {
        VStack(spacing: 1) {
            VStack(spacing: 1) {
                JadeBrandMark().frame(width: 13, height: 11)
                Text("织枢")
                    .font(.system(size: 6.5, weight: .bold))
                Text("WeavePivot")
                    .font(.system(size: 4.5, weight: .semibold))
            }
            .padding(.vertical, 4)

            ForEach(JadePage.allCases) { page in
                if page == .settings {
                    Spacer(minLength: 1)
                }

                HStack(spacing: 4) {
                    JadeIcon(name: page.jadeIcon, size: 7, style: .engraved, monochromeColor: JadePalette.deep)
                        .frame(width: 7)
                    Text(LocalizedStringKey(page.navigationTitle), bundle: .module)
                        .lineLimit(1)
                }
                .font(.system(size: 5.5, weight: .medium))
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 11)
                .background(
                    page == .desk ? JadePalette.selectionBottom.opacity(0.65) : .clear,
                    in: .rect(cornerRadius: 3)
                )
            }
        }
        .padding(3)
        .frame(width: Self.previewSidebarWidth)
    }

    private var previewToolbar: some View {
        HStack(spacing: 5) {
            HStack(spacing: 3) {
                Circle().fill(.red).frame(width: 5, height: 5)
                Circle().fill(.yellow).frame(width: 5, height: 5)
                Circle().fill(.green).frame(width: 5, height: 5)
            }
            .padding(.leading, 5)
            .frame(width: Self.previewSidebarWidth, alignment: .leading)
            Spacer(minLength: 0)

            HStack(spacing: 4) {
                JadeIcon(name: .bell, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                JadeIcon(name: .help, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                JadeIcon(name: .profile, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
            }
            .padding(.horizontal, 5)
            .frame(height: 12)
            .background(.white.opacity(0.68), in: Capsule())

            HStack(spacing: 3) {
                JadeIcon(name: .search, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                Capsule()
                    .fill(JadePalette.deep.opacity(0.28))
                    .frame(width: 12, height: 2)
            }
            .padding(.horizontal, 5)
            .frame(height: 12)
            .background(.white.opacity(0.68), in: Capsule())
        }
        .font(.system(size: 5.5, weight: .semibold))
        .padding(.horizontal, 2)
    }

    private func categoryDetails(_ category: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                JadeGlyph(categories[category].icon, size: 30)
                Text(categories[category].title).font(JadeTypography.panelTitle)
            }
            switch category {
            case 1:
                toggleRow("启动时打开织台", value: $opensDesk)
                settingsRow("界面语言") {
                    JadeDropdown(label: "界面语言", value: $language, options: ["简体中文", "English"])
                }
            case 2:
                settingsRow("区域截图") { Text("⇧⌘6").monospaced() }
                settingsRow("打开织台") { Text("⇧⌘D").monospaced() }
            case 3:
                toggleRow("任务完成提示", value: $taskNotifications)
            case 4:
                settingsRow("圆角强度") {
                    JadeSlider(label: "圆角强度", value: $roundness, range: 0...48, display: "\(Int(roundness)) px")
                }
                toggleRow("启动时打开织台", value: $opensDesk)
            case 5:
                Text("此原型的设置仅在当前窗口中生效。").font(JadeTypography.label).foregroundStyle(JadePalette.secondaryInk)
            case 6:
                Text("此原型使用演示素材，无需系统权限。").font(JadeTypography.label).foregroundStyle(JadePalette.secondaryInk)
            default:
                HStack(spacing: 10) {
                    JadeGlyph("infinity", size: 36)
                    Text("织枢 WeavePivot").font(JadeTypography.panelTitle)
                }
            }
            Spacer(minLength: 0)
        }
        .font(JadeTypography.label)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
    }

    private func settingsRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 9) {
            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.secondaryInk)
                .frame(width: 102, alignment: .leading)
            content()
        }
        .frame(height: 40)
    }

    private func personalRow<Content: View>(_ icon: String, _ title: String, labelWidth: CGFloat? = nil, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 6) {
            JadeIcon(name: JadeIconName.fromLegacySymbol(icon), size: 22, style: .relief, useSemanticMaterial: true)
                .frame(width: 23)
            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
                .lineLimit(1)
                .frame(width: labelWidth, alignment: .leading)
            content()
        }
        .frame(height: 39)
        .jadeHoverTrigger()
    }

    private func toggleRow(_ title: String, value: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(JadeTypography.label)
            Spacer()
            Toggle(title, isOn: value).toggleStyle(.jadeSwitch).labelsHidden()
        }
        .frame(height: 29)
    }
}

struct JadeEditorPage: View {
    @Environment(\.jadePrototypeQuery) private var query

    private let tools: [(JadeIconName, String)] = [
        (.cursor, "选择"), (.rectShape, "矩形"), (.ovalShape, "椭圆"), (.arrowDiagonal, "箭头"),
        (.pencil, "画笔"), (.text, "文字"), (.stepBadge, "序号"),
        (.mosaic, "马赛克"), (.highlighter, "高亮"), (.crop, "裁剪"), (.sticker, "贴图")
    ]
    private let styles: [Color] = [JadePalette.deep, JadePalette.gemMid, JadePalette.gemTop, JadePalette.starGold, Color(red: 0.96, green: 0.36, blue: 0.34)]

    @State private var tool = 0
    @State private var tab = 0
    @State private var zoom = 100
    @State private var thumbnail = 0
    @State private var style = 0
    @State private var fillOpacity = 30.0
    @State private var cornerRadius = 12.0
    @State private var strokeWidth = "2 px"
    @State private var lineStyle = "━"
    @State private var shadow = true
    @State private var shadowBlur = 16.0
    @State private var shadowOffset = 0.0
    @State private var shadowColor = JadePalette.gemMid
    @State private var fontSize = 17.0
    @State private var strokeColor = JadePalette.deep
    @State private var comparing = false
    @State private var annotations = true
    @State private var status: String?

    private var annotationStrokeWidth: CGFloat {
        switch strokeWidth {
        case "1 px": 1
        case "4 px": 4
        default: 2
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let toolsWidth = geometry.size.width * JadeLayout.leadingColumnRatio
            let inspectorWidth = geometry.size.width * JadeLayout.trailingColumnRatio
            VStack(spacing: 12) {
                HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                    toolLibrary.frame(width: toolsWidth)
                    editor.frame(maxWidth: .infinity)
                    inspector.frame(width: inspectorWidth)
                }
                .frame(maxHeight: .infinity)
                filmstrip.frame(height: 112)
            }
            .padding(.bottom, 4)
        }
        .foregroundStyle(JadePalette.ink)
    }

    private var toolLibrary: some View {
        let matches = tools.indices.filter {
            query.isEmpty || tools[$0].1.localizedCaseInsensitiveContains(query)
        }
        let visibleTools = tools.indices.filter { $0 == tool || matches.contains($0) }

        return VStack(spacing: 3) {
            ForEach(visibleTools, id: \.self) { index in
                JadeSelectableRow(
                    tools[index].1,
                    selected: tool == index,
                    height: 43,
                    radius: 12,
                    fontSize: 15.5,
                    horizontalPadding: 8,
                    spacing: 8
                ) {
                    tool = index
                    if index == 5 { tab = 1 }
                    if index == 3 { tab = 2 }
                    if index == 1 || index == 2 { tab = 3 }
                } leading: {
                    JadeIcon(
                        name: tools[index].0,
                        size: 24,
                        style: tool == index ? .relief : .duoJade,
                        useSemanticMaterial: true
                    )
                    .frame(width: 26)
                }
            }
            if matches.isEmpty {
                Text("没有匹配的工具", bundle: .module)
                    .font(.system(size: 11))
                    .foregroundStyle(JadePalette.muted)
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.top, 16)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
    }

    private var editor: some View {
        VStack(spacing: 10) {
            editorToolbar
            GeometryReader { geometry in
                let previewWidth = min(geometry.size.width - 74, (geometry.size.height - 62) * 1.92)
                let displayedWidth = max(0, min(geometry.size.width - 36, previewWidth * CGFloat(zoom) / 100))
                let displayedHeight = min(geometry.size.height - 24, displayedWidth / 1.92)
                screenshotCanvas
                    .frame(width: displayedWidth, height: max(0, displayedHeight))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .jadeSurface(.inset, radius: 18)
        }
        .padding(.horizontal, 7)
        .padding(.top, 9)
        .padding(.bottom, 7)
        .frame(maxHeight: .infinity)
        .jadeSurface(.shell, radius: 21)
    }

    private var editorToolbar: some View {
        HStack(spacing: 10) {
            JadeIconGroup {
                JadeIconButton(symbol: "arrow.uturn.backward", title: "撤销", size: 35, standAlone: false) { annotations = false }
                    .disabled(!annotations)
                JadeIconButton(symbol: "arrow.uturn.forward", title: "重做", size: 35, standAlone: false) { annotations = true }
                    .disabled(annotations)
            }

            JadeDropdown(
                label: "缩放比例",
                value: Binding(
                    get: { "\(zoom)%" },
                    set: { zoom = Int($0.replacingOccurrences(of: "%", with: "")) ?? 100 }
                ),
                options: ["50%", "75%", "100%", "125%"],
                height: 38,
                radius: 19,
                fontSize: 15,
                horizontalPadding: 11,
                fixedWidth: 104
            )

            JadeIconButton(symbol: "viewfinder", title: "适合窗口", size: 38) { zoom = 100 }

            Spacer(minLength: 0)

            JadePill("对比", icon: "rectangle.split.2x1", selected: comparing, height: 38, horizontalPadding: 13) {
                comparing.toggle()
            }

            Menu {
                Button("恢复标注样式") {
                    style = 0
                    fillOpacity = 30
                    cornerRadius = 12
                    shadow = true
                    strokeColor = JadePalette.deep
                }
                Button("清除标注") { annotations = false }
            } label: {
                JadeIcon(name: .more, size: 21, style: .duoJade, monochromeColor: JadePalette.ink)
                    .frame(width: 38, height: 38)
                    .background { JadeStoneSurface(shape: Capsule(), material: .muttonFatWhite, elevation: 0.65) }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("更多编辑选项")

            JadePill("完成并保存", icon: "checkmark", selected: true, height: 38, horizontalPadding: 16) {
                status = "已保存编辑预览"
            }
        }
    }

    private var screenshotCanvas: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack {
                Group {
                    if thumbnail == 0 || thumbnail == 5 {
                        JadeLandscape(seed: thumbnail == 0 ? 1 : 8, variant: .lake)
                    } else {
                        JadeEditorFixture(index: thumbnail)
                    }
                }
                .clipped()
                if annotations && !comparing && thumbnail == 0 {
                    annotationOverlay
                }
                if tool == 0 && !comparing {
                    Rectangle().strokeBorder(JadePalette.deep, lineWidth: 1.4)
                    ForEach(0..<8) { index in
                        let positions: [(CGFloat, CGFloat)] = [(0, 0), (0.5, 0), (1, 0), (0, 0.5), (1, 0.5), (0, 1), (0.5, 1), (1, 1)]
                        let position = positions[index]
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(JadePalette.milky)
                            .strokeBorder(JadePalette.deep, lineWidth: 1.4)
                            .frame(width: 13, height: 13)
                            .shadow(color: JadePalette.deep.opacity(0.24), radius: 3, y: 1.5)
                            .position(x: position.0 * width, y: position.1 * height)
                    }
                }
                if let status {
                    HStack {
                        Spacer()
                        JadeStatusPill(text: status, active: true)
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(10)
                    .task(id: status) {
                        try? await Task.sleep(for: .seconds(1.3))
                        guard !Task.isCancelled else { return }
                        self.status = nil
                    }
                }
            }
        }
        .accessibilityLabel("截图编辑预览")
    }

    private var annotationOverlay: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let tint = styles[style]
            RoundedRectangle(cornerRadius: cornerRadius * 0.65, style: .continuous)
                .fill(tint.opacity(fillOpacity / 100))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius * 0.65, style: .continuous)
                        .strokeBorder(.white.opacity(0.96), style: StrokeStyle(lineWidth: annotationStrokeWidth, dash: [7, 6]))
                }
                .frame(width: width * 0.30, height: height * 0.23)
                .position(x: width * 0.335, y: height * 0.465)

            Path { path in
                path.move(to: CGPoint(x: width * 0.288, y: height * 0.164))
                path.addQuadCurve(to: CGPoint(x: width * 0.384, y: height * 0.330), control: CGPoint(x: width * 0.365, y: height * 0.194))
                path.move(to: CGPoint(x: width * 0.374, y: height * 0.306))
                path.addLine(to: CGPoint(x: width * 0.384, y: height * 0.330))
                path.addLine(to: CGPoint(x: width * 0.391, y: height * 0.290))
            }
            .stroke(
                strokeColor,
                style: StrokeStyle(lineWidth: annotationStrokeWidth + 1, lineCap: .round, lineJoin: .round, dash: lineStyle == "┄" ? [7, 5] : [])
            )

            Text("重点区域")
                .font(.system(size: fontSize, weight: .bold))
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .background(JadePalette.milky, in: .rect(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(JadePalette.gemMid, lineWidth: 1.5) }
                .shadow(color: shadowColor.opacity(shadow ? 0.34 : 0), radius: shadowBlur / 3, y: shadowOffset)
                .position(x: width * 0.225, y: height * 0.16)

            Path { path in
                path.move(to: CGPoint(x: width * 0.68, y: height * 0.62))
                path.addLine(to: CGPoint(x: width * 0.632, y: height * 0.79))
            }
            .stroke(strokeColor, lineWidth: 2)
            Circle().fill(.white).strokeBorder(strokeColor, lineWidth: 1.5)
                .frame(width: 12, height: 12)
                .position(x: width * 0.632, y: height * 0.79)
            Text("1")
                .font(.system(size: 19, weight: .semibold).monospacedDigit())
                .frame(width: 31, height: 31)
                .background(JadePalette.milky.opacity(0.94), in: Circle())
                .overlay { Circle().strokeBorder(strokeColor, lineWidth: 2.2) }
                .shadow(color: JadePalette.deep.opacity(0.18), radius: 4, y: 2)
                .position(x: width * 0.68, y: height * 0.62)
        }
        .allowsHitTesting(false)
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 11) {
            JadeSegmentedControl(titles: ["样式", "文字", "箭头", "形状"], selection: $tab, style: .gem, height: 37)
            switch tab {
            case 1:
                JadeSectionHeader("文字", showsRule: true)
                annotationRow("字号") {
                    JadeSlider(label: "字号", value: $fontSize, range: 11...28, display: "\(Int(fontSize)) px")
                }
            case 2:
                JadeSectionHeader("箭头", showsRule: true)
                annotationRow("颜色") { ColorPicker("箭头颜色", selection: $strokeColor).labelsHidden() }
            case 3:
                JadeSectionHeader("形状", showsRule: true)
                annotationRow("圆角") {
                    JadeSlider(label: "圆角", value: $cornerRadius, range: 0...48, display: "\(Int(cornerRadius)) px")
                }
            default:
                styleInspector
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
    }

    private var styleInspector: some View {
        VStack(alignment: .leading, spacing: 8) {
            JadeSectionHeader("填充与描边", showsRule: true)
                .padding(.top, 3)

            annotationRow("填充") {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(styles[style].opacity(0.32))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(styles[style].opacity(0.60), lineWidth: 1)
                    }
                    .frame(width: 21, height: 21)
                JadeSlider(label: "填充", value: $fillOpacity, range: 0...100, display: "\(Int(fillOpacity))%")
            }

            annotationRow("描边") {
                JadeDropdown(label: "描边类型", value: $lineStyle, options: ["━", "┄"], height: 33, radius: 16.5, fontSize: 14, horizontalPadding: 8, fixedWidth: 58)
                JadeDropdown(label: "描边宽度", value: $strokeWidth, options: ["1 px", "2 px", "4 px"], height: 33, radius: 16.5, fontSize: 14, horizontalPadding: 8, fixedWidth: 80)
                ColorPicker("描边颜色", selection: $strokeColor).labelsHidden().frame(width: 26)
            }

            annotationRow("圆角") {
                JadeSlider(label: "圆角", value: $cornerRadius, range: 0...48, display: "\(Int(cornerRadius)) px")
            }

            Divider().overlay(JadePalette.divider.opacity(0.14))

            HStack {
                JadeSectionHeader("阴影", showsRule: true)
                Toggle("阴影", isOn: $shadow).toggleStyle(.jadeSwitch).labelsHidden()
            }

            annotationRow("颜色") {
                ColorPicker("阴影颜色", selection: $shadowColor).labelsHidden().frame(width: 24)
                Spacer(minLength: 0)
            }

            annotationRow("模糊") {
                JadeSlider(label: "模糊", value: $shadowBlur, range: 0...42, display: "\(Int(shadowBlur)) px")
            }

            annotationRow("偏移") {
                JadeSlider(label: "偏移", value: $shadowOffset, range: -16...24, display: "\(Int(shadowOffset)) px")
            }

            Divider().overlay(JadePalette.divider.opacity(0.14))
            JadeSectionHeader("常用样式", showsRule: true)

            HStack(spacing: 7) {
                ForEach(styles.indices, id: \.self) { index in
                    let isSelected = style == index
                    Button {
                        style = index
                        strokeColor = styles[index]
                    } label: {
                        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
                        shape.fill(styles[index].opacity(index == 0 || index == 2 ? 0.14 : 0.56))
                            .overlay {
                                shape.strokeBorder(styles[index], style: StrokeStyle(lineWidth: 1.25, dash: index == 2 ? [4, 2] : []))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 24)
                            .padding(2)
                            .overlay {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(isSelected ? JadePalette.gemMid : .clear, lineWidth: 1.4)
                            }
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.94))
                    .accessibilityLabel("样式 \(index + 1)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            JadePill("保存为自定义样式", icon: "bookmark", height: 40, fullWidth: true) {
                status = "已保存为自定义样式"
            }
            .padding(.top, 4)
        }
    }

    private func annotationRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.secondaryInk)
                .frame(width: 42, alignment: .leading)
            content()
        }
        .frame(height: 33)
        .padding(.horizontal, 2)
    }

    private var filmstrip: some View {
        HStack(spacing: 12) {
                JadeDropdown(
                    label: "最近截图",
                    value: Binding(
                        get: { "最近截图 (6)" },
                        set: { value in
                            if let last = value.split(separator: " ").last, let number = Int(last) {
                                thumbnail = max(0, min(5, number - 1))
                            }
                        }
                    ),
                    options: (1...6).map { "截图 \($0)" },
                    height: 40,
                    radius: 20,
                    fontSize: 15,
                    fixedWidth: 146
                )

                HStack(spacing: 10) {
                    ForEach(0..<6) { index in
                        let isSelected = thumbnail == index
                        Button {
                            thumbnail = index
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                if index == 0 || index == 5 {
                                    JadeLandscape(seed: index == 0 ? 1 : 8, variant: .lake)
                                } else {
                                    JadeEditorFixture(index: index)
                                }
                                if isSelected {
                                    JadeCheckBadge(selected: true, size: 22)
                                        .padding(5)
                                }
                            }
                            .clipShape(.rect(cornerRadius: 10))
                            .frame(maxWidth: 104)
                            .frame(height: 70)
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isSelected ? JadePalette.gemMid : .white.opacity(0.76), lineWidth: isSelected ? 2 : 1)
                            }
                            .shadow(color: (isSelected ? JadePalette.gemShadow : JadePalette.deep).opacity(0.18), radius: 4, y: 2)
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.96))
                        .accessibilityLabel("截图 \(index + 1)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(JadePalette.divider.opacity(0.16))
                    .frame(width: 1, height: 54)

                JadeCaptionAction(symbol: "document.on.document", title: "复制", height: 64, elevated: false) { status = "已模拟复制" }
                JadeCaptionAction(symbol: "square.and.arrow.up", title: "导出", height: 64, elevated: false) { status = "已模拟导出" }
                JadeCaptionAction(symbol: "square.3.layers.3d", title: "贴到织台", height: 64, elevated: false) { status = "已模拟贴到织台" }

                JadeIconButton(symbol: "ellipsis", title: "更多操作", size: 42) {
                    status = "截图 \(thumbnail + 1) / 6"
                }
                .padding(.trailing, 2)
        }
        .padding(.horizontal, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .jadeSurface(.shell, radius: 21)
    }
}

private struct JadeEditorFixture: View {
    let index: Int

    var body: some View {
        Canvas { context, size in
            let dark = index == 4
            let background = dark ? Color(red: 0.12, green: 0.17, blue: 0.20) : Color(red: 0.97, green: 0.99, blue: 0.98)
            let frame = CGRect(origin: .zero, size: size)
            context.fill(Path(frame), with: .color(background))
            let header = CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.14)
            context.fill(Path(header), with: .color(dark ? .white.opacity(0.07) : JadePalette.gemMid.opacity(0.15)))

            for item in 0..<3 {
                let dot = CGRect(x: size.width * (0.05 + Double(item) * 0.035), y: size.height * 0.052, width: size.height * 0.035, height: size.height * 0.035)
                context.fill(Path(ellipseIn: dot), with: .color([.red.opacity(0.7), .yellow, .green][item]))
            }
            if index == 3 {
                let heights: [Double] = [0.24, 0.36, 0.29, 0.48, 0.67, 0.51, 0.69]
                for (item, height) in heights.enumerated() {
                    let bar = CGRect(x: size.width * (0.13 + 0.11 * Double(item)), y: size.height * (0.88 - height), width: size.width * 0.062, height: size.height * height)
                    context.fill(Path(roundedRect: bar, cornerRadius: size.height * 0.025), with: .color(item.isMultiple(of: 2) ? .blue.opacity(0.61) : .cyan.opacity(0.75)))
                }
            } else {
                for item in 0..<6 {
                    let y = size.height * (0.24 + Double(item) * 0.105)
                    let line = CGRect(x: size.width * (dark && item.isMultiple(of: 3) ? 0.17 : 0.096), y: y, width: size.width * (0.24 + Double((item * 13) % 33) / 100), height: max(1, size.height * 0.027))
                    let color: Color = dark ? [Color.mint, .orange, .blue, .purple][item % 4] : JadePalette.deep.opacity(item.isMultiple(of: 3) ? 0.43 : 0.24)
                    context.fill(Path(roundedRect: line, cornerRadius: size.height * 0.015), with: .color(color))
                    if index == 1 {
                        let indicator = CGRect(x: size.width * 0.67, y: y, width: size.width * (0.14 + Double((item * 7) % 9) / 100), height: size.height * 0.032)
                        context.fill(Path(indicator), with: .color(.cyan.opacity(0.49)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
