import SwiftUI

/// Optical rendering styles for the WeavePivot Liquid-Glass Jade Dynamic Icon System (`液态玉器动态图标系统`).
enum JadeIconStyle: String, CaseIterable, Sendable {
    /// Full sculpted 3-layer Liquid-Glass Jade artifact: back jade stone, ivory content,
    /// translucent liquid-glass jade front flap, outside outlines, subsurface caustic glow, and cast shadow.
    case relief
    /// Compact Liquid-Glass Jade UI style: retains full 3-layer volumetric jade + liquid glass
    /// construction with gentler drop shadows for 15–20 pt navigation, list, and toolbar controls.
    case duoJade
    /// High-contrast monochrome incised style for icons sitting on solid dark/saturated emerald buttons.
    case engraved
}

/// Complete semantic catalog of 91 custom animated Liquid-Glass Jade icons with traditional Chinese motifs.
enum JadeIconName: String, CaseIterable, Identifiable, Sendable {
    // MARK: - Core Navigation & Workspace Modules (7 Pillars + Brand)
    case brand
    case desk
    case flow
    case clipboard
    case capture
    case files
    case toolbox
    case settings

    // MARK: - Window Toolbar & Common Actions
    case bell
    case help
    case profile
    case search
    case eye
    case sortFilter
    case sortOrder
    case grid
    case list
    case columns
    case copy
    case moveFolder
    case export
    case openExternal
    case pin
    case pinFilled
    case star
    case starFilled
    case trash
    case more
    case plus
    case check
    case checkCircle
    case play
    case undo
    case redo
    case refresh
    case arrowLeft
    case arrowRight
    case chevronRight
    case chevronDown
    case expand

    // MARK: - Content Types, Files & Smart Groups
    case text
    case image
    case video
    case code
    case link
    case document
    case archive
    case unarchive
    case tag
    case clock
    case desktop
    case download
    case music
    case book
    case workBag
    case palette
    case flask
    case numberHash
    case sketchGem

    // MARK: - Flow, Toolbox & Settings Modules
    case ocr
    case textClean
    case convert
    case split
    case compressImage
    case crop
    case eyedropper
    case jsonBraces
    case regexSparkles
    case base64
    case broom
    case power
    case command
    case bolt
    case sliders
    case layoutSplit
    case cloudSync
    case shield
    case info
    case globe
    case sunHorizon
    case bookmark
    case laptop

    // MARK: - Screenshot Editor Annotation Tools
    case cursor
    case rectShape
    case ovalShape
    case arrowDiagonal
    case pencil
    case stepBadge
    case mosaic
    case highlighter
    case sticker

    var id: String { rawValue }

    enum Category: String, CaseIterable, Identifiable, Sendable {
        case modules = "核心模块"
        case actions = "高频操作"
        case content = "内容与文件"
        case tools = "织流与工具箱"
        case settings = "系统与设置"
        case editor = "标注工具"

        var id: String { rawValue }
    }

    var category: Category {
        switch self {
        case .brand, .desk, .flow, .clipboard, .capture, .files, .toolbox, .settings:
            return .modules
        case .bell, .help, .profile, .search, .eye, .sortFilter, .sortOrder, .grid, .list, .columns,
             .copy, .moveFolder, .export, .openExternal, .pin, .pinFilled, .star, .starFilled,
             .trash, .more, .plus, .check, .checkCircle, .play, .undo, .redo, .refresh,
             .arrowLeft, .arrowRight, .chevronRight, .chevronDown, .expand:
            return .actions
        case .text, .image, .video, .code, .link, .document, .archive, .unarchive, .tag, .clock,
             .desktop, .download, .music, .book, .workBag, .palette, .flask, .numberHash, .sketchGem:
            return .content
        case .ocr, .textClean, .convert, .split, .compressImage, .crop, .eyedropper, .jsonBraces,
             .regexSparkles, .base64, .broom, .power, .command, .bolt, .laptop:
            return .tools
        case .sliders, .layoutSplit, .cloudSync, .shield, .info, .globe, .sunHorizon, .bookmark:
            return .settings
        case .cursor, .rectShape, .ovalShape, .arrowDiagonal, .pencil, .stepBadge, .mosaic, .highlighter, .sticker:
            return .editor
        }
    }

    var displayName: String {
        switch self {
        case .brand: "织枢"
        case .desk: "织台"
        case .flow: "织流"
        case .clipboard: "剪贴板"
        case .capture: "截图"
        case .files: "文件"
        case .toolbox: "工具箱"
        case .settings: "设置"
        case .bell: "通知"
        case .help: "帮助"
        case .profile: "关于"
        case .search: "搜索"
        case .eye: "预览"
        case .sortFilter: "排序筛选"
        case .sortOrder: "反转顺序"
        case .grid: "网格"
        case .list: "列表"
        case .columns: "分栏"
        case .copy: "复制"
        case .moveFolder: "移动"
        case .export: "导出"
        case .openExternal: "新窗口"
        case .pin: "置顶"
        case .pinFilled: "已置顶"
        case .star: "收藏"
        case .starFilled: "已收藏"
        case .trash: "删除"
        case .more: "更多"
        case .plus: "新建"
        case .check: "完成"
        case .checkCircle: "确认"
        case .play: "运行"
        case .undo: "撤销"
        case .redo: "重做"
        case .refresh: "刷新"
        case .arrowLeft: "返回"
        case .arrowRight: "前进"
        case .chevronRight: "进入"
        case .chevronDown: "展开"
        case .expand: "放大"
        case .text: "文本"
        case .image: "图片"
        case .video: "视频"
        case .code: "代码"
        case .link: "链接"
        case .document: "文档"
        case .archive: "压缩包"
        case .unarchive: "解压"
        case .tag: "标签"
        case .clock: "时间"
        case .desktop: "桌面"
        case .download: "下载"
        case .music: "音乐"
        case .book: "笔记"
        case .workBag: "工作"
        case .palette: "外观"
        case .flask: "科研"
        case .numberHash: "计数"
        case .sketchGem: "设计稿"
        case .ocr: "OCR"
        case .textClean: "清洗"
        case .convert: "转换"
        case .split: "分割"
        case .compressImage: "压缩图"
        case .crop: "裁剪"
        case .eyedropper: "取色"
        case .jsonBraces: "JSON"
        case .regexSparkles: "正则"
        case .base64: "编解码"
        case .broom: "清理"
        case .power: "启动项"
        case .command: "快捷键"
        case .bolt: "快捷"
        case .sliders: "参数"
        case .layoutSplit: "对比"
        case .cloudSync: "同步"
        case .shield: "隐私"
        case .info: "信息"
        case .globe: "语言"
        case .sunHorizon: "深浅色"
        case .bookmark: "书签"
        case .laptop: "办公"
        case .cursor: "选择"
        case .rectShape: "矩形"
        case .ovalShape: "椭圆"
        case .arrowDiagonal: "箭头"
        case .pencil: "画笔"
        case .stepBadge: "序号"
        case .mosaic: "马赛克"
        case .highlighter: "高亮"
        case .sticker: "贴图"
        }
    }

    /// Traditional Chinese jade artifact metaphor & hover motion summary.
    var artifactMotif: String {
        switch self {
        case .brand: "双环织枢玉结 · 悬停合扣"
        case .desk: "三叠如意玉案 · 悬停展层"
        case .flow: "玉珠连环织流 · 悬停珠动"
        case .clipboard: "如意玉夹手札 · 悬停批钩"
        case .capture: "回纹窗棂取景 · 悬停定焦"
        case .files: "青玉书匣卷夹 · 悬停启扉"
        case .toolbox: "百宝青玉匣 · 悬停掀盖"
        case .settings: "宋式梅花玉璧 · 悬停旋璧"
        case .bell: "青玉编钟 · 悬停轻摆"
        case .help: "玉璧问津 · 悬停轻跃"
        case .profile: "玉佩人影 · 悬停昂首"
        case .search: "玉柄观镜 · 悬停移览"
        case .eye: "青玉明眸 · 悬停凝视"
        case .sortFilter: "青玉漏筛 · 悬停滤落"
        case .sortOrder: "阴阳双矢 · 悬停错移"
        case .grid: "四格博古架 · 悬停浮格"
        case .list: "竹玉简条 · 悬停展行"
        case .columns: "三扇玉屏风 · 悬停舒展"
        case .copy: "双叠玉简 · 悬停错出"
        case .moveFolder: "青玉书匣加印 · 悬停启印"
        case .export: "玉盘升云 · 悬停腾升"
        case .openExternal: "破窗展卷 · 悬停跃出"
        case .pin, .pinFilled: "玉簪定针 · 悬停轻簪"
        case .star, .starFilled: "海棠玉星 · 悬停旋绽"
        case .trash: "青玉鼎簏 · 悬停掀盖"
        case .more: "三珠玉串 · 悬停涌动"
        case .plus: "玉印加号 · 悬停旋展"
        case .check, .checkCircle: "玉印成钩 · 悬停落笔"
        case .play: "玉圭启行 · 悬停前推"
        case .undo: "回纹返步 · 悬停回旋"
        case .redo: "回纹进步 · 悬停前旋"
        case .refresh: "双弧玉环 · 悬停半周"
        case .arrowLeft, .arrowRight, .chevronRight, .chevronDown: "玉镞指路 · 悬停轻移"
        case .expand: "展卷四方 · 悬停撑展"
        case .text: "雕版字帖 · 悬停浮字"
        case .image: "青绿山水画 · 悬停展卷"
        case .video: "走马影匣 · 悬停开镜"
        case .code: "紫玉符码 · 悬停展括"
        case .link: "双环玉扣 · 悬停紧扣"
        case .document: "玉签折页 · 悬停翻角"
        case .archive: "封缄蜜玉匣 · 悬停扣封"
        case .unarchive: "启封蜜玉匣 · 悬停开匣"
        case .tag: "青玉腰佩 · 悬停轻晃"
        case .clock: "玉璧日晷 · 悬停行针"
        case .desktop: "玉屏画案 · 悬停弹卡"
        case .download: "落玉入盘 · 悬停沉降"
        case .music: "芙蓉玉磬 · 悬停轻跃"
        case .book: "线装古籍 · 悬停翻页"
        case .workBag: "玉扣公文匣 · 悬停轻提"
        case .palette: "青玉砚盘 · 悬停色珠涌动"
        case .flask: "青瓷梅瓶 · 悬停玉液涌泡"
        case .numberHash: "井田玉印 · 悬停紧合"
        case .sketchGem: "琢玉宝钻 · 悬停折光"
        case .ocr: "窗棂拓字 · 悬停扫光"
        case .textClean: "玉简理行 · 悬停星拭"
        case .convert: "太极流转 · 悬停旋换"
        case .split: "玉屏分卷 · 悬停双分"
        case .compressImage: "缩卷聚玉 · 悬停收拢"
        case .crop: "雕窗裁框 · 悬停紧裁"
        case .eyedropper: "玉露滴管 · 悬停凝滴"
        case .jsonBraces: "花括玉印 · 悬停舒展"
        case .regexSparkles: "灵犀星芒 · 悬停旋耀"
        case .base64: "玉码方印 · 悬停翻码"
        case .broom: "玉柄拂尘 · 悬停轻拂"
        case .power: "玉环启枢 · 悬停凝光"
        case .command: "盘长中国结 · 悬停旋结"
        case .bolt: "蜜玉雷纹 · 悬停疾闪"
        case .sliders: "玉算调珠 · 悬停拨珠"
        case .layoutSplit: "双扉玉窗 · 悬停移扉"
        case .cloudSync: "祥云流转 · 悬停云升"
        case .shield: "玉盾护符 · 悬停落印"
        case .info: "玉璧铭文 · 悬停浮珠"
        case .globe: "浑仪玉球 · 悬停经纬旋"
        case .sunHorizon: "山岚旭日 · 悬停初升"
        case .bookmark: "朱玉流苏签 · 悬停垂穗"
        case .laptop: "折屏玉案 · 悬停展屏"
        case .cursor: "玉羽指针 · 悬停点落"
        case .rectShape: "雕窗方框 · 悬停显点"
        case .ovalShape: "玉环椭镜 · 悬停倾光"
        case .arrowDiagonal: "飞羽玉矢 · 悬停疾飞"
        case .pencil: "狼毫玉管笔 · 悬停运墨"
        case .stepBadge: "玉珠序号 · 悬停漾环"
        case .mosaic: "冰裂青瓷纹 · 悬停流光"
        case .highlighter: "朱砂蜜玉笔 · 悬停抹亮"
        case .sticker: "雕玉花贴 · 悬停翘角"
        }
    }

    /// Semantic jade stone material naturally associated with this icon, or `nil` to follow
    /// the workspace's active `jadeAccentMaterial`.
    var semanticMaterial: JadeMaterial? {
        switch self {
        case .link, .image, .video, .cloudSync, .desktop, .globe, .eyedropper, .download:
            return .blueWater
        case .archive, .unarchive, .starFilled, .bolt, .sketchGem, .highlighter, .sunHorizon, .bell:
            return .amberHoney
        case .palette, .music, .sticker:
            return .roseHibiscus
        case .code, .jsonBraces, .regexSparkles, .base64, .flask:
            return .lavenderViolet
        case .bookmark, .pinFilled:
            return .cinnabarRed
        default:
            return nil
        }
    }

    /// Maps legacy SF Symbol names to the Liquid-Glass Jade Dynamic Icon catalog.
    static func fromLegacySymbol(_ symbol: String) -> JadeIconName {
        switch symbol {
        case "infinity": .brand
        case "square.3.layers.3d": .desk
        case "point.3.connected.trianglepath.dotted": .flow
        case "document.on.clipboard", "clipboard", "list.clipboard": .clipboard
        case "viewfinder": .capture
        case "text.viewfinder": .ocr
        case "folder", "folder.fill": .files
        case "briefcase": .toolbox
        case "gearshape": .settings
        case "bell": .bell
        case "questionmark.circle": .help
        case "person.crop.circle": .profile
        case "magnifyingglass": .search
        case "eye": .eye
        case "line.3.horizontal.decrease": .sortFilter
        case "arrow.up.arrow.down": .sortOrder
        case "square.grid.2x2": .grid
        case "list.bullet": .list
        case "rectangle.split.3x1": .columns
        case "document.on.document": .copy
        case "folder.badge.plus": .moveFolder
        case "square.and.arrow.up": .export
        case "arrow.up.right", "arrow.up.right.square": .openExternal
        case "pin": .pin
        case "pin.fill": .pinFilled
        case "star": .star
        case "star.fill": .starFilled
        case "trash": .trash
        case "ellipsis": .more
        case "plus": .plus
        case "checkmark": .check
        case "checkmark.circle": .checkCircle
        case "play.fill": .play
        case "arrow.uturn.backward": .undo
        case "arrow.uturn.forward": .redo
        case "arrow.clockwise": .refresh
        case "arrow.left": .arrowLeft
        case "arrow.right": .arrowRight
        case "chevron.right": .chevronRight
        case "chevron.down": .chevronDown
        case "arrow.up.left.and.arrow.down.right": .expand
        case "t.square", "textformat": .text
        case "photo": .image
        case "play.rectangle", "video": .video
        case "chevron.left.forwardslash.chevron.right": .code
        case "link": .link
        case "doc", "doc.fill", "doc.text", "app.fill": .document
        case "doc.zipper", "rectangle.compress.vertical": .archive
        case "lock.open", "arrow.down.app": .unarchive
        case "tag": .tag
        case "clock": .clock
        case "display": .desktop
        case "arrow.down.to.line": .download
        case "music.note": .music
        case "book": .book
        case "paintpalette": .palette
        case "flask": .flask
        case "number": .numberHash
        case "diamond.fill": .sketchGem
        case "text.alignleft": .textClean
        case "folder.badge.gearshape", "arrow.trianglehead.clockwise", "photo.on.rectangle.angled": .convert
        case "rectangle.split.2x2": .split
        case "photo.badge.arrow.down", "arrow.down.right.and.arrow.up.left": .compressImage
        case "crop": .crop
        case "eyedropper": .eyedropper
        case "curlybraces": .jsonBraces
        case "sparkles": .regexSparkles
        case "number.square": .base64
        case "paintbrush": .broom
        case "power": .power
        case "command": .command
        case "bolt": .bolt
        case "slider.horizontal.3": .sliders
        case "rectangle.split.2x1": .layoutSplit
        case "icloud.and.arrow.up": .cloudSync
        case "lock.shield": .shield
        case "info.circle": .info
        case "globe.asia.australia": .globe
        case "sun.and.horizon": .sunHorizon
        case "bookmark": .bookmark
        case "laptopcomputer": .laptop
        case "cursorarrow": .cursor
        case "rectangle", "square.fill": .rectShape
        case "circle": .ovalShape
        case "pencil": .pencil
        case "1.circle": .stepBadge
        case "highlighter": .highlighter
        case "photo.badge.plus", "plus.app": .sticker
        default: .desk
        }
    }
}

extension EnvironmentValues {
    /// Propagates hover state from interactive parent buttons/rows/cards into nested `JadeIcon` instances
    /// (matching Kubai's `trigger="parent"` interactive motion).
    @Entry var jadeIconHovered: Bool = false
    /// Deterministic animation progress override (`0.0` rest … `1.0` hover) for visual testing & atlases.
    @Entry var jadeIconPreviewProgress: CGFloat? = nil
}

private struct JadeHoverTriggerModifier: ViewModifier {
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .environment(\.jadeIconHovered, isHovered)
            .onHover { isHovered = $0 }
    }
}

extension View {
    /// Broadcasts hover state to any descendant `JadeIcon` or `JadeGlyph` (Kubai-style parent trigger).
    func jadeHoverTrigger() -> some View {
        modifier(JadeHoverTriggerModifier())
    }
}

// MARK: - Animated Liquid-Glass Jade Icon View

/// Native SwiftUI animated icon view rendering any `JadeIconName` through the 3-layer
/// Liquid-Glass × Jade engine with Kubai's 460 ms `cubic-bezier(0.22, 1, 0.36, 1)` motion curve.
struct JadeIcon: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeIconHovered) private var parentHovered
    @Environment(\.jadeIconPreviewProgress) private var previewProgress

    @State private var localHovered = false

    let name: JadeIconName
    var size: CGFloat = 18
    var style: JadeIconStyle = .duoJade
    var material: JadeMaterial? = nil
    var useSemanticMaterial: Bool = false
    var monochromeColor: Color? = nil
    var strokeScale: CGFloat = 1.0
    var active: Bool = false

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    private var resolvedMaterial: JadeMaterial {
        if let material { return material }
        if useSemanticMaterial, let semantic = name.semanticMaterial { return semantic }
        return accentMaterial
    }

    private var targetProgress: CGFloat {
        if let previewProgress { return min(1, max(0, previewProgress)) }
        return (localHovered || parentHovered || active) ? 1.0 : 0.0
    }

    /// Kubai Icons' signature 460 ms smooth ease-out timing curve (reversible mid-flight).
    private static let motionCurve = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.46)

    var body: some View {
        JadeAnimatedIconCanvas(
            name: name,
            progress: targetProgress,
            style: style,
            material: resolvedMaterial,
            monochromeColor: monochromeColor,
            flat: flat,
            strokeScale: strokeScale
        )
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : Self.motionCurve, value: targetProgress)
        .onHover { hovering in
            localHovered = hovering
        }
        .accessibilityHidden(true)
    }
}

/// SwiftUI `Animatable` wrapper driving smooth per-frame vector interpolation on Metal
/// ONLY during the 460 ms active transition (0% idle CPU when at rest).
private struct JadeAnimatedIconCanvas: View, Animatable {
    let name: JadeIconName
    nonisolated var progress: CGFloat
    let style: JadeIconStyle
    let material: JadeMaterial
    let monochromeColor: Color?
    let flat: Bool
    let strokeScale: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let scene = JadeIconScene.forIcon(name, progress: progress)
        Canvas { context, canvasSize in
            var ctx = context
            JadeIconRenderer.render(
                scene: scene,
                in: &ctx,
                size: canvasSize,
                style: style,
                material: material,
                monochromeColor: monochromeColor,
                flat: flat,
                strokeScale: strokeScale
            )
        }
    }
}
