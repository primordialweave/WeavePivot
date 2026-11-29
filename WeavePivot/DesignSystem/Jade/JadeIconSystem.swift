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

/// Complete semantic catalog of 136 custom animated Liquid-Glass Jade icons with traditional Chinese motifs.
enum JadeIconName: String, CaseIterable, Identifiable, Sendable {
    // MARK: - Core Navigation & Workspace Modules (12)
    case brand
    case desk
    case flow
    case clipboard
    case capture
    case files
    case toolbox
    case settings
    case plugins
    case designSystem
    case workspaceProfiles
    case mistVeil

    // MARK: - Window Toolbar & Common Actions (42)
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
    case minus
    case xmark
    case check
    case checkCircle
    case play
    case pause
    case stop
    case undo
    case redo
    case refresh
    case arrowLeft
    case arrowRight
    case arrowUp
    case arrowDown
    case chevronRight
    case chevronDown
    case expand
    case save
    case folderOpen
    case merge
    case locateFile

    // MARK: - Content Types, Files & Smart Groups (36)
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
    case mail
    case missingFile
    case sourceApp
    case filePDF
    case fileMarkdown
    case fileWord
    case fileSpreadsheet
    case filePresentation
    case fileJSON
    case fileHTML
    case fileCode
    case fileImage
    case fileAudio
    case fileVideo
    case fileArchive
    case fileFont
    case fileDatabase

    // MARK: - Flow, Toolbox & Settings Modules (37)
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
    case queue
    case presets
    case actualSize
    case sliders
    case layoutSplit
    case cloudSync
    case shield
    case info
    case warning
    case errorCircle
    case permissionKey
    case globe
    case sunHorizon
    case bookmark
    case laptop
    case componentBlock
    case designTokens
    case iconAtlas
    case lightbulbHint
    case feedbackWave
    case overlayLayers
    case scenarioStage
    case formLab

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
        case .brand, .desk, .flow, .clipboard, .capture, .files, .toolbox, .settings,
             .plugins, .designSystem, .workspaceProfiles, .mistVeil:
            return .modules
        case .bell, .help, .profile, .search, .eye, .sortFilter, .sortOrder, .grid, .list, .columns,
             .copy, .moveFolder, .export, .openExternal, .pin, .pinFilled, .star, .starFilled,
             .trash, .more, .plus, .minus, .xmark, .check, .checkCircle, .play, .pause, .stop,
             .undo, .redo, .refresh, .arrowLeft, .arrowRight, .arrowUp, .arrowDown,
             .chevronRight, .chevronDown, .expand, .save, .folderOpen, .merge, .locateFile:
            return .actions
        case .text, .image, .video, .code, .link, .document, .archive, .unarchive, .tag, .clock,
             .desktop, .download, .music, .book, .workBag, .palette, .flask, .numberHash, .sketchGem,
             .mail, .missingFile, .sourceApp,
             .filePDF, .fileMarkdown, .fileWord, .fileSpreadsheet, .filePresentation, .fileJSON,
             .fileHTML, .fileCode, .fileImage, .fileAudio, .fileVideo, .fileArchive, .fileFont, .fileDatabase:
            return .content
        case .ocr, .textClean, .convert, .split, .compressImage, .crop, .eyedropper, .jsonBraces,
             .regexSparkles, .base64, .broom, .power, .command, .bolt, .laptop,
             .queue, .presets, .actualSize:
            return .tools
        case .sliders, .layoutSplit, .cloudSync, .shield, .info, .warning, .errorCircle, .permissionKey,
             .globe, .sunHorizon, .bookmark, .componentBlock, .designTokens, .iconAtlas,
             .lightbulbHint, .feedbackWave, .overlayLayers, .scenarioStage, .formLab:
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
        case .plugins: "插件"
        case .designSystem: "设计系统"
        case .workspaceProfiles: "场景织席"
        case .mistVeil: "雾隐护盾"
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
        case .minus: "减少"
        case .xmark: "关闭"
        case .check: "完成"
        case .checkCircle: "确认"
        case .play: "运行"
        case .pause: "暂停"
        case .stop: "停止"
        case .undo: "撤销"
        case .redo: "重做"
        case .refresh: "刷新"
        case .arrowLeft: "返回"
        case .arrowRight: "前进"
        case .arrowUp: "上移"
        case .arrowDown: "下移"
        case .chevronRight: "进入"
        case .chevronDown: "展开"
        case .expand: "放大"
        case .save: "保存"
        case .folderOpen: "打开目录"
        case .merge: "合并"
        case .locateFile: "重新定位"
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
        case .sketchGem: "材质"
        case .mail: "邮件"
        case .missingFile: "源文件缺失"
        case .sourceApp: "来源应用"
        case .filePDF: "PDF 文档"
        case .fileMarkdown: "Markdown"
        case .fileWord: "Word 文档"
        case .fileSpreadsheet: "表格文件"
        case .filePresentation: "演示文稿"
        case .fileJSON: "JSON 配置"
        case .fileHTML: "网页文件"
        case .fileCode: "源码文件"
        case .fileImage: "图片文件"
        case .fileAudio: "音频文件"
        case .fileVideo: "视频文件"
        case .fileArchive: "压缩归档"
        case .fileFont: "字体文件"
        case .fileDatabase: "数据库"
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
        case .queue: "粘贴队列"
        case .presets: "预设中心"
        case .actualSize: "原寸比例"
        case .sliders: "参数"
        case .layoutSplit: "对比"
        case .cloudSync: "同步"
        case .shield: "隐私"
        case .info: "信息"
        case .warning: "警告"
        case .errorCircle: "错误"
        case .permissionKey: "系统授权"
        case .globe: "语言"
        case .sunHorizon: "深浅色"
        case .bookmark: "书签"
        case .laptop: "办公"
        case .componentBlock: "组件"
        case .designTokens: "设计令牌"
        case .iconAtlas: "图标图鉴"
        case .lightbulbHint: "提示"
        case .feedbackWave: "反馈"
        case .overlayLayers: "弹窗浮层"
        case .scenarioStage: "场景组合"
        case .formLab: "表单预览"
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
        case .brand: "四方青玉云结 · 悬停旋枢"
        case .desk: "三叠如意玉案 · 悬停展层"
        case .flow: "玉珠连环织流 · 悬停珠动"
        case .clipboard: "如意玉夹手札 · 悬停批钩"
        case .capture: "回纹窗棂取景 · 悬停定焦"
        case .files: "青玉书匣卷夹 · 悬停启扉"
        case .toolbox: "百宝青玉匣 · 悬停掀盖"
        case .settings: "宋式梅花玉璧 · 悬停旋璧"
        case .plugins: "榫卯玉件 · 悬停契合"
        case .designSystem: "规矩玉尺 · 悬停度量"
        case .workspaceProfiles: "织席玉盘 · 悬停换席"
        case .mistVeil: "云雾玉屏 · 悬停掩雾"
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
        case .minus: "玉印减号 · 悬停轻收"
        case .xmark: "交玉轻阖 · 悬停轻旋"
        case .check, .checkCircle: "玉印成钩 · 悬停落笔"
        case .play: "玉圭启行 · 悬停前推"
        case .pause: "双柱玉停 · 悬停并峙"
        case .stop: "止步玉印 · 悬停落稳"
        case .undo: "回纹返步 · 悬停回旋"
        case .redo: "回纹进步 · 悬停前旋"
        case .refresh: "双弧玉环 · 悬停半周"
        case .arrowLeft, .arrowRight, .arrowUp, .arrowDown, .chevronRight, .chevronDown: "玉镞指路 · 悬停轻移"
        case .expand: "展卷四方 · 悬停撑展"
        case .save: "藏玉存卷 · 悬停入匣"
        case .folderOpen: "启匣选卷 · 悬停展盖"
        case .merge: "合璧玉扣 · 悬停汇流"
        case .locateFile: "寻卷玉针 · 悬停定标"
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
        case .mail: "青玉信笺 · 悬停启封"
        case .missingFile: "断签残卷 · 悬停微离"
        case .sourceApp: "玉窗溯源 · 悬停映印"
        case .filePDF: "朱砂折页玉卷 · 悬停展印"
        case .fileMarkdown: "青玉墨简折页 · 悬停落矢"
        case .fileWord: "晴水文书折页 · 悬停展行"
        case .fileSpreadsheet: "翠玉算表折页 · 悬停亮格"
        case .filePresentation: "蜜玉幻灯折页 · 悬停展幕"
        case .fileJSON: "紫玉花括折页 · 悬停舒括"
        case .fileHTML: "晴水织网折页 · 悬停展签"
        case .fileCode: "紫玉符码折页 · 悬停浮符"
        case .fileImage: "晴水山水折页 · 悬停浮月"
        case .fileAudio: "芙蓉玉磬折页 · 悬停轻跃"
        case .fileVideo: "晴水影镜折页 · 悬停启映"
        case .fileArchive: "蜜玉封缄折页 · 悬停启链"
        case .fileFont: "芙蓉碑帖折页 · 悬停浮字"
        case .fileDatabase: "紫玉三叠玉缸 · 悬停升层"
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
        case .queue: "玉简序列 · 悬停递进"
        case .presets: "织方玉册 · 悬停展方"
        case .actualSize: "原寸玉尺 · 悬停回正"
        case .sliders: "玉算调珠 · 悬停拨珠"
        case .layoutSplit: "双扉玉窗 · 悬停移扉"
        case .cloudSync: "祥云流转 · 悬停云升"
        case .shield: "玉盾护符 · 悬停落印"
        case .info: "玉璧铭文 · 悬停浮珠"
        case .warning: "悬钟玉警 · 悬停微震"
        case .errorCircle: "朱砂止印 · 悬停微颤"
        case .permissionKey: "玉钥启权 · 悬停转钥"
        case .globe: "浑仪玉球 · 悬停经纬旋"
        case .sunHorizon: "山岚旭日 · 悬停初升"
        case .bookmark: "朱玉流苏签 · 悬停垂穗"
        case .laptop: "折屏玉案 · 悬停展屏"
        case .componentBlock: "玉积构件 · 悬停拼合"
        case .designTokens: "玉律色阶 · 悬停展阶"
        case .iconAtlas: "百印玉谱 · 悬停亮印"
        case .lightbulbHint: "灵犀玉灯 · 悬停生辉"
        case .feedbackWave: "玉磬回响 · 悬停传声"
        case .overlayLayers: "重阁玉窗 · 悬停浮窗"
        case .scenarioStage: "百戏玉台 · 悬停启幕"
        case .formLab: "玉笺联览 · 悬停试调"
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
        case .link, .image, .video, .cloudSync, .desktop, .globe, .eyedropper, .download,
             .mail, .locateFile, .iconAtlas, .fileWord, .fileHTML, .fileImage, .fileVideo:
            return .blueWater
        case .archive, .unarchive, .starFilled, .bolt, .sketchGem, .highlighter, .sunHorizon, .bell,
             .pause, .warning, .missingFile, .permissionKey, .queue, .lightbulbHint,
             .filePresentation, .fileArchive:
            return .amberHoney
        case .palette, .music, .sticker, .designTokens, .fileAudio, .fileFont:
            return .roseHibiscus
        case .code, .jsonBraces, .regexSparkles, .base64, .flask, .presets,
             .fileJSON, .fileCode, .fileDatabase:
            return .lavenderViolet
        case .bookmark, .pinFilled, .stop, .errorCircle, .filePDF:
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
        case "minus": .minus
        case "xmark", "xmark.circle", "xmark.circle.fill": .xmark
        case "checkmark": .check
        case "checkmark.circle": .checkCircle
        case "play.fill": .play
        case "pause.fill", "pause", "pause.circle": .pause
        case "list.number": .queue
        case "stop.fill", "stop": .stop
        case "arrow.uturn.backward": .undo
        case "arrow.uturn.forward": .redo
        case "arrow.clockwise": .refresh
        case "arrow.left": .arrowLeft
        case "arrow.right": .arrowRight
        case "arrow.up": .arrowUp
        case "arrow.down": .arrowDown
        case "chevron.right": .chevronRight
        case "chevron.down": .chevronDown
        case "arrow.up.left.and.arrow.down.right": .expand
        case "envelope", "envelope.fill": .mail
        case "exclamationmark.triangle", "exclamationmark.triangle.fill": .warning
        case "xmark.octagon", "xmark.octagon.fill", "exclamationmark.circle": .errorCircle
        case "key", "key.fill": .permissionKey
        case "puzzlepiece", "puzzlepiece.extension": .plugins
        case "lightbulb": .lightbulbHint
        case "rectangle.stack": .overlayLayers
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

    /// Resolves a common file extension (with or without leading dot) to a dedicated
    /// Liquid-Glass Jade file-format icon, falling back to `.document` for unknown extensions.
    static func forFileExtension(_ rawExtension: String) -> JadeIconName {
        let ext = rawExtension
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()
        switch ext {
        case "pdf":
            return .filePDF
        case "md", "markdown", "mdx", "txt", "rtf", "org":
            return .fileMarkdown
        case "doc", "docx", "pages", "odt":
            return .fileWord
        case "xls", "xlsx", "csv", "tsv", "numbers", "ods":
            return .fileSpreadsheet
        case "ppt", "pptx", "key", "odp":
            return .filePresentation
        case "json", "jsonc", "yaml", "yml", "toml", "plist", "ini", "env":
            return .fileJSON
        case "html", "htm", "xml", "xhtml", "css", "scss", "less":
            return .fileHTML
        case "swift", "py", "js", "ts", "tsx", "jsx", "rs", "go", "c", "cc", "cpp", "h", "hpp",
             "m", "mm", "java", "kt", "kts", "sh", "zsh", "bash", "rb", "php", "vue", "svelte", "lua":
            return .fileCode
        case "png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tiff", "tif", "bmp", "ico",
             "raw", "psd", "ai", "fig", "sketch", "svg", "icns":
            return .fileImage
        case "mp3", "wav", "flac", "m4a", "aac", "ogg", "aiff", "opus", "wma":
            return .fileAudio
        case "mp4", "mov", "mkv", "avi", "webm", "m4v", "wmv", "flv":
            return .fileVideo
        case "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "pkg", "iso", "jar", "ipa":
            return .fileArchive
        case "ttf", "otf", "ttc", "woff", "woff2":
            return .fileFont
        case "db", "sqlite", "sqlite3", "sql", "realm", "parquet":
            return .fileDatabase
        default:
            return .document
        }
    }

    /// Resolves a filename or path to its dedicated file-format Jade icon.
    static func forFileName(_ nameOrPath: String) -> JadeIconName {
        let ext = URL(fileURLWithPath: nameOrPath).pathExtension
        guard !ext.isEmpty else { return .document }
        return forFileExtension(ext)
    }

    /// Resolves a `WeaveAsset` to the most specific Liquid-Glass Jade icon (format-aware for files).
    static func forAsset(_ asset: WeaveAsset) -> JadeIconName {
        switch asset.kind {
        case .text:
            return .text
        case .image:
            return .image
        case .link:
            return .link
        case .file:
            switch asset.payloadLocation {
            case .externalReference(_, let path):
                let fromPath = forFileName(path)
                if fromPath != .document { return fromPath }
            case .managedBlob(_, let ext):
                let fromBlob = forFileExtension(ext)
                if fromBlob != .document { return fromBlob }
            case .inlineText:
                break
            }
            return forFileName(asset.defaultDisplayTitle)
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
