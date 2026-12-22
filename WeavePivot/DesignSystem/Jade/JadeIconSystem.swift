import SwiftUI
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Optical rendering styles for the WeavePivot Liquid-Glass Jade Dynamic Icon System (`液态玉器动态图标系统`).
public enum JadeIconStyle: String, CaseIterable, Sendable {
    /// Full sculpted 3-layer Liquid-Glass Jade artifact: back jade stone, ivory content,
    /// translucent liquid-glass jade front flap, outside outlines, subsurface caustic glow, and cast shadow.
    case relief
    /// Compact Liquid-Glass Jade UI style: retains full 3-layer volumetric jade + liquid glass
    /// construction with gentler drop shadows for 15–20 pt navigation, list, and toolbar controls.
    case duoJade
    /// High-contrast monochrome incised style for icons sitting on solid dark/saturated emerald buttons.
    case engraved
}

/// Canonical 7-pattern motion grammar for the WeavePivot Liquid-Glass Jade Dynamic Icon System.
public enum JadeIconMotionKind: String, CaseIterable, Identifiable, Sendable {
    /// Hinged lid, corner peel, or fanned card opening (`启合展卷`).
    case unfold
    /// Axial rotation, celestial dial, or mechanical turn (`旋枢转璧`).
    case revolve
    /// Directional glide, track slide, or vertical lift (`移位轻进`).
    case translate
    /// Symmetric inward pinch-to-lock or outward radial bloom (`榫合聚散`).
    case converge
    /// Scan bar sweep, stroke flourish, or stylus-ink glide (`运墨扫光`).
    case sweep
    /// Damped pendulum swing or 3-half-turn alert rattle returning cleanly to rest (`编钟轻摆`).
    case oscillate
    /// Real-time pulse, blink, or multi-element staggered ripple returning cleanly to rest (`珠涌涟漪`).
    case ripple

    public var id: String { rawValue }

    public var localizationKey: String { "designSystem.motionKind.\(rawValue)" }

    public var localizedTitle: String {
        NSLocalizedString(localizationKey, bundle: .main, comment: "Jade icon motion grammar")
    }

    public var zhTitle: String {
        switch self {
        case .unfold: "启合展卷"
        case .revolve: "旋枢转璧"
        case .translate: "移位轻进"
        case .converge: "榫合聚散"
        case .sweep: "运墨扫光"
        case .oscillate: "编钟轻摆"
        case .ripple: "珠涌涟漪"
        }
    }

    public var enTitle: String {
        switch self {
        case .unfold: "Unfold"
        case .revolve: "Revolve"
        case .translate: "Glide"
        case .converge: "Converge"
        case .sweep: "Sweep"
        case .oscillate: "Oscillate"
        case .ripple: "Ripple"
        }
    }

    /// Whether the icon performs a cyclic oscillation/ripple mid-flight (`u ∈ (0, 1)`)
    /// and returns cleanly to its rest silhouette at `t = 1.0`.
    public var returnsToRestAtEnd: Bool {
        switch self {
        case .oscillate, .ripple: true
        case .unfold, .revolve, .translate, .converge, .sweep: false
        }
    }
}

/// Complete semantic catalog of 247 custom animated Liquid-Glass Jade icons with traditional Chinese motifs.
public enum JadeIconName: String, CaseIterable, Identifiable, Sendable {
    // MARK: - Core Navigation & Workspace Modules (16)
    case brand
    case weaveIsland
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
    case quickNote
    case calendar
    case menuBarStars
    case zhiweiPulse

    // MARK: - Window Toolbar & Common Actions (58)
    case bell
    case help
    case profile
    case search
    case eye
    case eyeSlash
    case sortFilter
    case sortOrder
    case swapHorizontal
    case grid
    case list
    case columns
    case copy
    case copyRichFormat
    case copyPath
    case moveFolder
    case export
    case importFile
    case saveToDesk
    case openExternal
    case pin
    case pinFilled
    case pinOnScreen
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
    case revertOriginal
    case resetTransform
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
    case mergeComma
    case mergeSpace
    case locateFile
    case hourglass
    case skipPrevious
    case skipNext
    case playShuffle
    case playSequential
    case repeatAll
    case repeatOne
    case clearRecent
    case clearUnpinned
    case batteryCharge
    case volume
    case volumeMuted
    case microphone
    case microphoneMuted
    case headphones
    case wifi
    case wifiOffline
    case focusQuiet
    case inputMethod
    case capsLock
    case externalDrive
    case agentBot
    case brightness
    case keyboardBacklight

    // MARK: - Content Types, Files & Smart Groups (42)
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
    case stopwatch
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
    case fileSize
    case cameraLens
    case locationPin
    case goldenWeft
    case islandShelf
    case islandDrop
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

    // MARK: - Flow, Toolbox & Settings Modules (82)
    case ocr
    case textClean
    case textReplace
    case compactLines
    case textUppercase
    case textLowercase
    case textCamelCase
    case urlEncode
    case urlDecode
    case convert
    case dataConvert
    case split
    case compressImage
    case crop
    case eyedropper
    case jsonBraces
    case regexSparkles
    case base64
    case base64Decode
    case jwtToken
    case hashChecksum
    case timestampCron
    case iconSlicer
    case batchRename
    case exifScrub
    case mediaTranscode
    case pdfToImage
    case videoToGif
    case screenRecord
    case videoTrim
    case clickRipple
    case clickThrough
    case dockToEdge
    case translateText
    case engineAppleLocal
    case engineGoogle
    case engineMicrosoft
    case engineOpenAI
    case engineCustomHTTP
    case flowInput
    case flowBranch
    case flowFork
    case folderWatch
    case aiSpark
    case promptFlow
    case recipeAudit
    case terminalBridge
    case runHistory
    case broom
    case power
    case command
    case bolt
    case queue
    case presets
    case actualSize
    case rotateClockwise
    case flipHorizontal
    case flipVertical
    case foldCutHorizontal
    case foldCutVertical
    case pixelRuler
    case scrollCapture
    case subjectCutout
    case imageStitch
    case qrCode
    case textRedact
    case minifyCode
    case sliders
    case layoutSplit
    case cloudSync
    case shield
    case info
    case github
    case warning
    case errorCircle
    case permissionKey
    case accessibility
    case reduceMotion
    case highContrast
    case jadeMaterial
    case activityPulse
    case returnFlight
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

    // MARK: - Screenshot Editor Annotation Tools (16)
    case cursor
    case rectShape
    case ovalShape
    case arrowDiagonal
    case lineStroke
    case pencil
    case stepBadge
    case mosaic
    case gaussianBlur
    case solidRedact
    case eraser
    case spotlight
    case loupeMagnifier
    case highlighter
    case galleryFrame
    case sticker

    public var id: String { rawValue }

    public enum Category: String, CaseIterable, Identifiable, Sendable {
        case modules = "核心模块"
        case actions = "高频操作"
        case content = "内容与文件"
        case tools = "织流与工具箱"
        case settings = "系统与设置"
        case editor = "标注工具"

        public var id: String { rawValue }
    }

    public var category: Category {
        switch self {
        case .brand, .weaveIsland, .desk, .flow, .clipboard, .capture, .files, .toolbox, .settings,
             .plugins, .designSystem, .workspaceProfiles, .mistVeil, .quickNote, .calendar, .menuBarStars, .zhiweiPulse:
            return .modules
        case .bell, .help, .profile, .search, .eye, .eyeSlash, .sortFilter, .sortOrder, .swapHorizontal,
             .grid, .list, .columns, .copy, .copyRichFormat, .copyPath, .moveFolder, .export, .importFile,
             .saveToDesk, .openExternal, .pin, .pinFilled, .pinOnScreen, .star, .starFilled,
             .trash, .more, .plus, .minus, .xmark, .check, .checkCircle, .play, .pause, .stop,
             .undo, .redo, .refresh, .revertOriginal, .resetTransform, .arrowLeft, .arrowRight, .arrowUp, .arrowDown,
             .chevronRight, .chevronDown, .expand, .save, .folderOpen, .merge, .mergeComma, .mergeSpace,
             .locateFile, .hourglass, .skipPrevious, .skipNext, .playShuffle, .playSequential,
             .repeatAll, .repeatOne, .clearRecent, .clearUnpinned,
             .batteryCharge, .volume, .volumeMuted, .microphone, .microphoneMuted,
             .headphones, .wifi, .wifiOffline, .focusQuiet,
             .inputMethod, .capsLock, .externalDrive, .agentBot,
             .brightness, .keyboardBacklight:
            return .actions
        case .text, .image, .video, .code, .link, .document, .archive, .unarchive, .tag, .clock, .stopwatch,
             .desktop, .download, .music, .book, .workBag, .palette, .flask, .numberHash, .sketchGem,
             .mail, .missingFile, .sourceApp, .fileSize, .cameraLens, .locationPin, .goldenWeft,
             .islandShelf, .islandDrop,
             .filePDF, .fileMarkdown, .fileWord, .fileSpreadsheet, .filePresentation, .fileJSON,
             .fileHTML, .fileCode, .fileImage, .fileAudio, .fileVideo, .fileArchive, .fileFont, .fileDatabase:
            return .content
        case .ocr, .textClean, .textReplace, .compactLines, .textUppercase, .textLowercase, .textCamelCase,
             .urlEncode, .urlDecode, .convert, .dataConvert, .split, .compressImage, .crop, .eyedropper,
             .jsonBraces, .regexSparkles, .base64, .base64Decode, .jwtToken, .hashChecksum, .timestampCron,
             .iconSlicer, .batchRename, .exifScrub, .mediaTranscode, .pdfToImage, .videoToGif,
             .screenRecord, .videoTrim, .clickRipple, .clickThrough, .dockToEdge, .translateText,
             .engineAppleLocal, .engineGoogle, .engineMicrosoft, .engineOpenAI, .engineCustomHTTP,
             .flowInput, .flowBranch, .flowFork, .folderWatch, .aiSpark, .promptFlow, .recipeAudit, .terminalBridge, .runHistory, .broom, .power, .command, .bolt, .laptop,
             .queue, .presets, .actualSize,
             .rotateClockwise, .flipHorizontal, .flipVertical, .foldCutHorizontal, .foldCutVertical,
             .pixelRuler, .scrollCapture, .subjectCutout, .imageStitch, .qrCode, .textRedact, .minifyCode:
            return .tools
        case .sliders, .layoutSplit, .cloudSync, .shield, .info, .github, .warning, .errorCircle, .permissionKey,
             .accessibility, .reduceMotion, .highContrast, .jadeMaterial, .activityPulse, .returnFlight,
             .globe, .sunHorizon, .bookmark, .componentBlock, .designTokens, .iconAtlas,
             .lightbulbHint, .feedbackWave, .overlayLayers, .scenarioStage, .formLab:
            return .settings
        case .cursor, .rectShape, .ovalShape, .arrowDiagonal, .lineStroke, .pencil, .stepBadge,
             .mosaic, .gaussianBlur, .solidRedact, .eraser, .spotlight, .loupeMagnifier,
             .highlighter, .galleryFrame, .sticker:
            return .editor
        }
    }

    /// Canonical motion grammar classification for every icon in the catalog.
    public var motionKind: JadeIconMotionKind {
        switch self {
        case .bell, .tag, .broom, .warning, .errorCircle, .locationPin, .github, .headphones:
            return .oscillate
        case .more, .feedbackWave, .palette, .eye, .help, .info, .base64, .mosaic,
             .activityPulse, .jwtToken, .videoToGif, .screenRecord, .clickRipple, .aiSpark,
             .zhiweiPulse, .volume, .microphone, .wifi, .agentBot, .keyboardBacklight:
            return .ripple
        case .weaveIsland, .desk, .files, .toolbox, .workspaceProfiles, .quickNote, .calendar,
             .columns, .copy, .copyRichFormat,
             .moveFolder, .trash, .folderOpen, .image, .document, .book, .workBag, .mail, .missingFile,
             .islandShelf, .filePDF, .fileMarkdown, .fileWord, .fileSpreadsheet, .filePresentation, .fileJSON,
             .fileHTML, .fileCode, .fileImage, .fileAudio, .fileVideo, .fileArchive, .fileFont, .fileDatabase,
             .split, .flowFork, .folderWatch, .laptop, .presets, .designTokens, .scenarioStage, .sticker,
             .base64Decode, .pdfToImage, .translateText, .textUppercase, .textLowercase, .textCamelCase, .urlDecode,
             .focusQuiet, .externalDrive:
            return .unfold
        case .brand, .settings, .star, .starFilled, .plus, .xmark, .undo, .redo, .refresh,
             .revertOriginal, .swapHorizontal, .hourglass, .clock, .stopwatch, .sketchGem, .cameraLens,
             .highContrast, .jadeMaterial, .convert, .dataConvert, .regexSparkles, .command,
             .rotateClockwise, .timestampCron, .mediaTranscode, .runHistory,
             .globe, .permissionKey, .lightbulbHint, .eyedropper, .numberHash, .inputMethod, .brightness,
             .engineGoogle, .engineOpenAI:
            return .revolve
        case .plugins, .capture, .designSystem, .menuBarStars, .minus, .pause, .stop, .expand, .merge,
             .mergeComma, .mergeSpace, .resetTransform, .fileSize, .accessibility, .reduceMotion,
             .video, .code, .link, .compressImage, .crop, .jsonBraces, .actualSize,
             .flipHorizontal, .flipVertical, .foldCutHorizontal, .foldCutVertical,
             .imageStitch, .minifyCode, .iconSlicer, .hashChecksum, .videoTrim, .compactLines,
             .componentBlock, .rectShape, .ovalShape,
             .stepBadge, .gaussianBlur, .spotlight, .loupeMagnifier, .galleryFrame, .recipeAudit,
             .engineAppleLocal, .engineMicrosoft:
            return .converge
        case .flow, .clipboard, .list, .check, .checkCircle, .eyeSlash, .clearRecent, .clearUnpinned,
             .batteryCharge, .volumeMuted, .microphoneMuted, .wifiOffline,
             .goldenWeft, .returnFlight, .ocr, .textClean, .textReplace, .batchRename, .exifScrub, .urlEncode,
             .qrCode, .textRedact, .shield, .lineStroke, .pencil, .solidRedact,
             .eraser, .highlighter, .promptFlow:
            return .sweep
        case .mistVeil, .profile, .search, .sortFilter, .sortOrder, .grid, .export, .importFile,
             .saveToDesk, .copyPath, .openExternal, .pin, .pinFilled, .pinOnScreen, .play, .skipPrevious, .skipNext,
             .playShuffle, .playSequential, .repeatAll, .repeatOne,
             .arrowLeft, .arrowRight, .arrowUp, .arrowDown, .chevronRight, .chevronDown, .save, .locateFile,
             .text, .archive, .unarchive, .desktop, .download, .music, .flask, .sourceApp, .islandDrop,
             .power, .bolt, .queue, .pixelRuler, .scrollCapture, .subjectCutout,
             .clickThrough, .dockToEdge, .flowInput, .flowBranch, .terminalBridge, .engineCustomHTTP,
             .sliders, .layoutSplit, .cloudSync, .sunHorizon, .bookmark, .iconAtlas, .overlayLayers, .formLab,
             .cursor, .arrowDiagonal, .capsLock:
            return .translate
        }
    }

    public var displayName: String {
        switch self {
        case .brand: "织枢"
        case .weaveIsland: "织岛"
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
        case .quickNote: "玉笺"
        case .calendar: "日程日历"
        case .menuBarStars: "敛星"
        case .zhiweiPulse: "知微"
        case .bell: "通知"
        case .help: "帮助"
        case .profile: "关于"
        case .search: "搜索"
        case .eye: "预览"
        case .eyeSlash: "录屏隐身"
        case .sortFilter: "排序筛选"
        case .sortOrder: "反转顺序"
        case .swapHorizontal: "左右互换"
        case .grid: "网格"
        case .list: "列表"
        case .columns: "分栏"
        case .copy: "复制"
        case .copyRichFormat: "复制原格式"
        case .copyPath: "复制路径"
        case .moveFolder: "移动"
        case .export: "导出"
        case .importFile: "导入文件"
        case .saveToDesk: "收入织台"
        case .openExternal: "新窗口"
        case .pin: "固定"
        case .pinFilled: "已固定"
        case .pinOnScreen: "青玉贴屏"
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
        case .revertOriginal: "还原原图"
        case .resetTransform: "重置变换"
        case .arrowLeft: "返回"
        case .arrowRight: "前进"
        case .arrowUp: "上移"
        case .arrowDown: "下移"
        case .chevronRight: "进入"
        case .chevronDown: "展开"
        case .expand: "放大"
        case .save: "保存"
        case .folderOpen: "打开文件夹"
        case .merge: "合并"
        case .mergeComma: "逗号合并"
        case .mergeSpace: "空格合并"
        case .locateFile: "重新定位"
        case .hourglass: "长时暂停"
        case .skipPrevious: "上一曲"
        case .skipNext: "跳过下次"
        case .playShuffle: "随机播放"
        case .playSequential: "顺序播放"
        case .repeatAll: "列表循环"
        case .repeatOne: "单曲循环"
        case .clearRecent: "清理近期"
        case .clearUnpinned: "清理未固定"
        case .batteryCharge: "电源电量"
        case .volume: "音量"
        case .volumeMuted: "静音"
        case .microphone: "麦克风"
        case .microphoneMuted: "麦克风静音"
        case .headphones: "蓝牙耳机"
        case .wifi: "无线网络"
        case .wifiOffline: "网络断开"
        case .focusQuiet: "专注静音"
        case .inputMethod: "输入法"
        case .capsLock: "大写锁定"
        case .externalDrive: "外置磁盘"
        case .agentBot: "智能体"
        case .brightness: "屏幕亮度"
        case .keyboardBacklight: "键盘背光"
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
        case .stopwatch: "秒表计时"
        case .desktop: "桌面"
        case .download: "下载"
        case .music: "音乐"
        case .book: "笔记"
        case .workBag: "工作"
        case .palette: "外观"
        case .flask: "科研"
        case .numberHash: "计数"
        case .sketchGem: "设计稿"
        case .mail: "邮件"
        case .missingFile: "源文件缺失"
        case .sourceApp: "来源应用"
        case .fileSize: "容量大小"
        case .cameraLens: "相机镜头"
        case .locationPin: "地理位置"
        case .goldenWeft: "金纬织线"
        case .islandShelf: "织岛货架"
        case .islandDrop: "织岛直投"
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
        case .textReplace: "文本替换"
        case .compactLines: "合并空行"
        case .textUppercase: "转为大写"
        case .textLowercase: "转为小写"
        case .textCamelCase: "驼峰命名"
        case .urlEncode: "URL 编码"
        case .urlDecode: "URL 解码"
        case .convert: "转换"
        case .dataConvert: "结构化互转"
        case .split: "分割"
        case .compressImage: "压缩图"
        case .crop: "裁剪"
        case .eyedropper: "取色"
        case .jsonBraces: "JSON"
        case .regexSparkles: "正则"
        case .base64: "编解码"
        case .base64Decode: "Base64 解码"
        case .jwtToken: "JWT 令牌"
        case .hashChecksum: "哈希校验"
        case .timestampCron: "时间戳与定时"
        case .iconSlicer: "图标切片"
        case .batchRename: "批量重命名"
        case .exifScrub: "隐私洗白"
        case .mediaTranscode: "音视频转码"
        case .pdfToImage: "PDF 转图"
        case .videoToGif: "视频转 GIF"
        case .screenRecord: "快速录屏"
        case .videoTrim: "视频裁剪"
        case .clickRipple: "点击波纹"
        case .clickThrough: "鼠标穿透"
        case .dockToEdge: "贴边收起"
        case .translateText: "离线翻译"
        case .engineAppleLocal: "Apple 本地"
        case .engineGoogle: "Google 翻译"
        case .engineMicrosoft: "微软翻译"
        case .engineOpenAI: "OpenAI / LLM"
        case .engineCustomHTTP: "自定义 HTTP"
        case .flowInput: "织流输入"
        case .flowBranch: "条件分流"
        case .flowFork: "多路分发"
        case .folderWatch: "目录守望"
        case .aiSpark: "端侧智能"
        case .promptFlow: "言出成流"
        case .recipeAudit: "织方安审"
        case .terminalBridge: "受控终端"
        case .runHistory: "运行记录"
        case .broom: "清理"
        case .power: "启动项"
        case .command: "快捷键"
        case .bolt: "快捷"
        case .queue: "粘贴队列"
        case .presets: "预设中心"
        case .actualSize: "原寸比例"
        case .rotateClockwise: "顺时针旋转"
        case .flipHorizontal: "水平翻转"
        case .flipVertical: "垂直翻转"
        case .foldCutHorizontal: "横向折叠"
        case .foldCutVertical: "纵向折叠"
        case .pixelRuler: "像素标尺"
        case .scrollCapture: "滚动长图"
        case .subjectCutout: "智能抠图"
        case .imageStitch: "图片拼接"
        case .qrCode: "二维码"
        case .textRedact: "敏感脱敏"
        case .minifyCode: "压缩代码"
        case .sliders: "参数"
        case .layoutSplit: "对比"
        case .cloudSync: "同步"
        case .shield: "隐私"
        case .info: "信息"
        case .github: "GitHub"
        case .warning: "警告"
        case .errorCircle: "错误"
        case .permissionKey: "系统授权"
        case .accessibility: "辅助功能"
        case .reduceMotion: "减少动态"
        case .highContrast: "增加对比度"
        case .jadeMaterial: "玉石材质"
        case .activityPulse: "实时动态"
        case .returnFlight: "归岛飞线"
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
        case .lineStroke: "直线"
        case .pencil: "画笔"
        case .stepBadge: "序号"
        case .mosaic: "马赛克"
        case .gaussianBlur: "模糊"
        case .solidRedact: "墨玉遮条"
        case .eraser: "橡皮擦"
        case .spotlight: "聚光灯"
        case .loupeMagnifier: "放大镜"
        case .highlighter: "高亮"
        case .galleryFrame: "宋瓷装裱"
        case .sticker: "贴图"
        }
    }

    /// Traditional Chinese jade artifact metaphor & hover motion summary.
    public var artifactMotif: String {
        switch self {
        case .brand: "四方青玉云结 · 悬停旋枢"
        case .weaveIsland: "玄墨玉屏灵岛 · 悬停展岛"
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
        case .quickNote: "竹简青玉便签 · 悬停揭角"
        case .calendar: "月令青玉历牌 · 悬停翻笺"
        case .menuBarStars: "玉檐敛星 · 悬停收星入檐"
        case .zhiweiPulse: "观微浑仪玉璧 · 悬停涌脉"
        case .bell: "青玉编钟 · 悬停轻摆"
        case .help: "玉璧问津 · 悬停轻跃"
        case .profile: "玉佩人影 · 悬停昂首"
        case .search: "玉柄观镜 · 悬停移览"
        case .eye: "青玉明眸 · 悬停凝视"
        case .eyeSlash: "掩眸云遮 · 悬停划隐"
        case .sortFilter: "青玉漏筛 · 悬停滤落"
        case .sortOrder: "阴阳双矢 · 悬停错移"
        case .swapHorizontal: "双羽对易 · 悬停互换"
        case .grid: "四格博古架 · 悬停浮格"
        case .list: "竹玉简条 · 悬停展行"
        case .columns: "三扇玉屏风 · 悬停舒展"
        case .copy: "双叠玉简 · 悬停错出"
        case .copyRichFormat: "锦笺双叠 · 悬停展纹"
        case .copyPath: "径碑玉拓 · 悬停拓径"
        case .moveFolder: "青玉书匣移矢 · 悬停滑入"
        case .export: "玉盘升云 · 悬停腾升"
        case .importFile: "迎卷入匣 · 悬停滑入"
        case .saveToDesk: "玉盘纳卷 · 悬停落盘"
        case .openExternal: "破窗展卷 · 悬停跃出"
        case .pin, .pinFilled: "玉簪定针 · 悬停轻簪"
        case .pinOnScreen: "悬屏玉钉 · 悬停定屏"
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
        case .revertOriginal: "溯初玉环 · 悬停返原"
        case .resetTransform: "归正四隅 · 悬停回正"
        case .arrowLeft, .arrowRight, .arrowUp, .arrowDown, .chevronRight, .chevronDown: "玉镞指路 · 悬停轻移"
        case .expand: "展卷四方 · 悬停撑展"
        case .save: "藏玉存卷 · 悬停入匣"
        case .folderOpen: "启匣选卷 · 悬停展盖"
        case .merge: "合璧玉扣 · 悬停汇流"
        case .mergeComma: "玉珠逗号合 · 悬停合简"
        case .mergeSpace: "留白玉桥合 · 悬停合简"
        case .locateFile: "寻卷玉针 · 悬停定标"
        case .hourglass: "流沙玉漏 · 悬停转漏"
        case .skipPrevious: "回简轻跃 · 悬停回推"
        case .skipNext: "越简轻跃 · 悬停飞越"
        case .playShuffle: "交织玉带 · 悬停轻交"
        case .playSequential: "序简玉行 · 悬停顺进"
        case .repeatAll: "连环玉轨 · 悬停流转"
        case .repeatOne: "独韵玉环 · 悬停凝一"
        case .clearRecent: "拂晷净刻 · 悬停扫刻"
        case .clearUnpinned: "释簪净卷 · 悬停划清"
        case .batteryCharge: "琥珀玉匣蓄能 · 悬停充盈"
        case .volume: "青玉音盂声波 · 悬停涌声"
        case .volumeMuted: "静默玉盂 · 悬停斜缄"
        case .microphone: "玉管司声筒 · 悬停拾音"
        case .microphoneMuted: "缄声玉管 · 悬停斜缄"
        case .headphones: "玉磬双耳 · 悬停合音"
        case .wifi: "玉扇涟波 · 悬停散韵"
        case .wifiOffline: "断波玉扇 · 悬停斜缄"
        case .focusQuiet: "玄月静息 · 悬停敛光"
        case .inputMethod: "玉印字简 · 悬停换文"
        case .capsLock: "青玉升符 · 悬停定格"
        case .externalDrive: "玄玉行匣 · 悬停启卸"
        case .agentBot: "灵枢玉傀 · 悬停运机"
        case .brightness: "朝阳玉轮 · 悬停舒芒"
        case .keyboardBacklight: "键灯玉辉 · 悬停映芒"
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
        case .stopwatch: "鎏金玉表刻漏 · 悬停行秒"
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
        case .fileSize: "玉量衡筒 · 悬停升度"
        case .cameraLens: "玉瞳光圈 · 悬停旋叶"
        case .locationPin: "朱砂地标 · 悬停轻摇"
        case .goldenWeft: "金纬悬玉 · 悬停流光"
        case .islandShelf: "双层玉架 · 悬停展匣"
        case .islandDrop: "灵岛纳珠 · 悬停直投"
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
        case .textReplace: "易字玉简 · 悬停替行"
        case .compactLines: "收行聚简 · 悬停紧合"
        case .textUppercase: "升楷玉印 · 悬停昂升"
        case .textLowercase: "落楷玉印 · 悬停轻降"
        case .textCamelCase: "峰韵玉印 · 悬停起伏"
        case .urlEncode: "链码玉印 · 悬停扫编"
        case .urlDecode: "链译玉印 · 悬停展链"
        case .convert: "太极流转 · 悬停旋换"
        case .dataConvert: "双简互译 · 悬停流转"
        case .split: "玉屏分卷 · 悬停双分"
        case .compressImage: "缩卷聚玉 · 悬停收拢"
        case .crop: "雕窗裁框 · 悬停紧裁"
        case .eyedropper: "玉露滴管 · 悬停凝滴"
        case .jsonBraces: "花括玉印 · 悬停舒展"
        case .regexSparkles: "灵犀星芒 · 悬停旋耀"
        case .base64: "玉码方印 · 悬停翻码"
        case .base64Decode: "玉码启译 · 悬停展文"
        case .jwtToken: "三节玉符 · 悬停验纹"
        case .hashChecksum: "密纹校验印 · 悬停核印"
        case .timestampCron: "玉历刻晷 · 悬停转刻"
        case .iconSlicer: "方璧裁片 · 悬停分倍"
        case .batchRename: "联签更名 · 悬停游标"
        case .exifScrub: "净影去痕 · 悬停拭隐"
        case .mediaTranscode: "影卷流转 · 悬停转码"
        case .pdfToImage: "赤卷化图 · 悬停展画"
        case .videoToGif: "走马动帧 · 悬停连帧"
        case .screenRecord: "朱瞳录屏 · 悬停跃光"
        case .videoTrim: "玉夹裁影 · 悬停合钳"
        case .clickRipple: "点羽漾波 · 悬停生涟"
        case .clickThrough: "透屏飞矢 · 悬停穿幕"
        case .dockToEdge: "玉片归缘 · 悬停靠边"
        case .translateText: "双文玉笺 · 悬停互译"
        case .engineAppleLocal: "青玉端核芯片 · 悬停脉启"
        case .engineGoogle: "晴蓝玉环译徽 · 悬停转枢"
        case .engineMicrosoft: "四格玉棂窗 · 悬停启扉"
        case .engineOpenAI: "六瓣盘长智玉 · 悬停旋华"
        case .engineCustomHTTP: "金玉双环通桥 · 悬停传讯"
        case .flowInput: "纳流玉斗 · 悬停入流"
        case .flowBranch: "玉岐分脉 · 悬停分流"
        case .flowFork: "玉杈并行 · 悬停展支"
        case .folderWatch: "玉匣守望 · 悬停启眸"
        case .aiSpark: "灵犀玉星 · 悬停熠耀"
        case .promptFlow: "玉言织脉 · 悬停成流"
        case .recipeAudit: "玉印审契 · 悬停核验"
        case .terminalBridge: "玉符通契 · 悬停传令"
        case .runHistory: "溯录玉笺 · 悬停回览"
        case .broom: "玉柄拂尘 · 悬停轻拂"
        case .power: "玉环启枢 · 悬停凝光"
        case .command: "盘长中国结 · 悬停旋结"
        case .bolt: "蜜玉雷纹 · 悬停疾闪"
        case .queue: "玉简序列 · 悬停递进"
        case .presets: "织方玉册 · 悬停展方"
        case .actualSize: "原寸玉尺 · 悬停回正"
        case .rotateClockwise: "旋玉九十度 · 悬停右旋"
        case .flipHorizontal: "对镜左右翻 · 悬停合翼"
        case .flipVertical: "对镜上下翻 · 悬停合翼"
        case .foldCutHorizontal: "横折裁玉刃 · 悬停收缝"
        case .foldCutVertical: "纵折裁玉刃 · 悬停收缝"
        case .pixelRuler: "玉度直尺 · 悬停游标"
        case .scrollCapture: "卷轴长图截 · 悬停展卷"
        case .subjectCutout: "玉剪灵抠影 · 悬停离底"
        case .imageStitch: "双璧拼图版 · 悬停合缝"
        case .qrCode: "玄玉方阵码 · 悬停扫格"
        case .textRedact: "密文玉遮印 · 悬停掩密"
        case .minifyCode: "收括凝码印 · 悬停聚拢"
        case .sliders: "玉算调珠 · 悬停拨珠"
        case .layoutSplit: "双扉玉窗 · 悬停移扉"
        case .cloudSync: "祥云流转 · 悬停云升"
        case .shield: "玉盾护符 · 悬停落印"
        case .info: "玉璧铭文 · 悬停浮珠"
        case .github: "玉璧灵猫 · 悬停曳尾"
        case .warning: "悬钟玉警 · 悬停微震"
        case .errorCircle: "朱砂止印 · 悬停微颤"
        case .permissionKey: "玉钥启权 · 悬停转钥"
        case .accessibility: "圆璧通达 · 悬停舒展"
        case .reduceMotion: "敛波归静 · 悬停定心"
        case .highContrast: "阴阳玉璧 · 悬停转明"
        case .jadeMaterial: "八面琢玉 · 悬停流彩"
        case .activityPulse: "灵脉玉波 · 悬停涌动"
        case .returnFlight: "金弧归岛 · 悬停飞掠"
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
        case .lineStroke: "直尺玉墨线 · 悬停延线"
        case .pencil: "狼毫玉管笔 · 悬停运墨"
        case .stepBadge: "玉珠序号 · 悬停漾环"
        case .mosaic: "冰裂青瓷纹 · 悬停流光"
        case .gaussianBlur: "水墨玉滴晕 · 悬停散晕"
        case .solidRedact: "玄墨封条印 · 悬停压封"
        case .eraser: "羊脂玉擦块 · 悬停轻拭"
        case .spotlight: "玉镜聚光圆 · 悬停亮瞳"
        case .loupeMagnifier: "光学玉放大镜 · 悬停增倍"
        case .highlighter: "朱砂蜜玉笔 · 悬停抹亮"
        case .galleryFrame: "宋瓷画框轴 · 悬停展框"
        case .sticker: "雕玉花贴 · 悬停翘角"
        }
    }

    /// Semantic jade stone material naturally associated with this icon, or `nil` to follow
    /// the workspace's active `jadeAccentMaterial`.
    public var semanticMaterial: JadeMaterial? {
        switch self {
        case .link, .image, .video, .cloudSync, .desktop, .globe, .eyedropper, .download,
             .mail, .locateFile, .iconAtlas, .fileWord, .fileHTML, .fileImage, .fileVideo,
             .gaussianBlur, .loupeMagnifier, .imageStitch,
             .copyRichFormat, .copyPath, .fileSize, .cameraLens, .accessibility,
             .urlEncode, .urlDecode, .iconSlicer, .mediaTranscode, .clickRipple, .translateText, .terminalBridge, .volume,
             .headphones, .wifi, .inputMethod, .externalDrive, .engineGoogle, .engineMicrosoft:
            return .blueWater
        case .archive, .unarchive, .starFilled, .bolt, .sketchGem, .highlighter, .sunHorizon, .bell,
             .pause, .warning, .missingFile, .permissionKey, .queue, .lightbulbHint,
             .filePresentation, .fileArchive, .spotlight, .textRedact,
             .revertOriginal, .clearRecent, .hourglass, .skipPrevious, .skipNext, .goldenWeft, .activityPulse,
             .returnFlight, .highContrast, .timestampCron, .exifScrub, .videoTrim, .recipeAudit,
             .batteryCharge, .stopwatch, .capsLock, .brightness, .keyboardBacklight, .engineCustomHTTP:
            return .amberHoney
        case .palette, .music, .sticker, .designTokens, .fileAudio, .fileFont,
             .eraser, .subjectCutout, .pinOnScreen, .videoToGif, .microphone:
            return .roseHibiscus
        case .code, .jsonBraces, .regexSparkles, .base64, .flask, .presets,
             .fileJSON, .fileCode, .fileDatabase, .minifyCode,
             .eyeSlash, .reduceMotion, .base64Decode, .jwtToken, .hashChecksum, .dataConvert, .clickThrough, .aiSpark,
             .volumeMuted, .focusQuiet, .agentBot, .engineOpenAI:
            return .lavenderViolet
        case .bookmark, .pinFilled, .stop, .errorCircle, .filePDF,
             .clearUnpinned, .locationPin, .pdfToImage, .screenRecord, .microphoneMuted, .wifiOffline:
            return .cinnabarRed
        default:
            return nil
        }
    }

    /// Resolves either a canonical `JadeIconName.rawValue` or a legacy SF Symbol name,
    /// returning `fallback` only when unknown.
    public static func resolve(_ identifier: String, fallback: JadeIconName = .plugins) -> JadeIconName {
        if let direct = JadeIconName(rawValue: identifier) {
            return direct
        }
        return fromLegacySymbolOptional(identifier) ?? fallback
    }

    /// Maps legacy SF Symbol names to `JadeIconName`,
    /// returning `nil` when unrecognized so callers and tests can detect unmapped identifiers.
    public static func fromLegacySymbolOptional(_ symbol: String) -> JadeIconName? {
        switch symbol {
        case "infinity": .brand
        case "square.3.layers.3d": .desk
        case "point.3.connected.trianglepath.dotted", "arrow.triangle.branch": .flow
        case "document.on.clipboard", "doc.on.clipboard", "clipboard", "list.clipboard",
             "clock.arrow.circlepath": .clipboard
        case "viewfinder", "camera": .capture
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
        case "list.bullet.rectangle": .presets
        case "rectangle.split.3x1": .columns
        case "document.on.document", "doc.on.doc": .copy
        case "folder.badge.plus": .moveFolder
        case "square.and.arrow.up": .export
        case "arrow.up.right", "arrow.up.right.square": .openExternal
        case "pin": .pin
        case "pin.fill": .pinFilled
        case "star": .star
        case "star.fill": .starFilled
        case "trash": .trash
        case "ellipsis": .more
        case "plus", "plus.circle": .plus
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
        case "doc.zipper", "rectangle.compress.vertical", "archivebox": .archive
        case "lock.open", "arrow.down.app": .unarchive
        case "tag": .tag
        case "clock": .clock
        case "calendar", "calendar.badge.clock": .calendar
        case "note.text", "square.and.pencil", "sticky.note": .quickNote
        case "display": .desktop
        case "arrow.down.to.line", "square.and.arrow.down", "tray.and.arrow.down": .download
        case "music.note": .music
        case "backward.end.fill", "backward.fill": .skipPrevious
        case "forward.end.fill", "forward.fill": .skipNext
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
        case "rectangle.split.2x1", "macwindow": .layoutSplit
        case "icloud.and.arrow.up": .cloudSync
        case "lock.shield", "lock": .shield
        case "info.circle": .info
        case "globe.asia.australia": .globe
        case "sun.and.horizon": .sunHorizon
        case "bookmark": .bookmark
        case "laptopcomputer": .laptop
        case "cursorarrow": .cursor
        case "rectangle", "square.fill": .rectShape
        case "circle": .ovalShape
        case "pencil", "pencil.tip": .pencil
        case "1.circle": .stepBadge
        case "highlighter": .highlighter
        case "photo.badge.plus", "plus.app": .sticker
        default: nil
        }
    }

    /// Maps legacy SF Symbol names (or canonical `JadeIconName` raw values) to the Liquid-Glass Jade Dynamic Icon catalog.
    public static func fromLegacySymbol(_ symbol: String) -> JadeIconName {
        resolve(symbol, fallback: .desk)
    }

    /// Resolves a common file extension (with or without leading dot) to a dedicated
    /// Liquid-Glass Jade file-format icon, falling back to `.document` for unknown extensions.
    public static func forFileExtension(_ rawExtension: String) -> JadeIconName {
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
    public static func forFileName(_ nameOrPath: String) -> JadeIconName {
        let ext = URL(fileURLWithPath: nameOrPath).pathExtension
        guard !ext.isEmpty else { return .document }
        return forFileExtension(ext)
    }

    /// Resolves a `WeaveAsset` to the most specific Liquid-Glass Jade icon (format-aware for files).
    public static func forAsset(_ asset: WeaveAsset) -> JadeIconName {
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
    /// (parent-container interactive hover propagation).
    @Entry public var jadeIconHovered: Bool = false
    /// Deterministic animation progress override (`0.0` rest … `1.0` hover) for visual testing, atlases & Inspector scrubbing.
    @Entry public var jadeIconPreviewProgress: CGFloat? = nil
    /// Controls whether `jadeIconPreviewProgress` animates along `JadeIcon.enterCurve` / `retreatCurve` (`true` for Replay)
    /// or tracks instantaneously (`false` during continuous slider scrubbing).
    @Entry public var jadeIconPreviewAnimated: Bool = true
    /// Selects `JadeIcon.retreatCurve` (260 ms) instead of `enterCurve` (460 ms) during animated preview retreat playback.
    @Entry public var jadeIconPreviewRetreating: Bool = false
    /// Optional optical diagnostics overlay (keylines, crosshair, content bounds) used by the Icon Inspector.
    @Entry public var jadeIconDiagnostics: JadeIconDiagnosticOptions = []
    /// Suppresses per-icon `.onHover` tracking areas when an enclosing container already drives
    /// `.environment(\.jadeIconHovered, ...)` across the icon's bounds (avoids redundant NSTrackingAreas).
    @Entry public var jadeIconSuppressLocalHover: Bool = false
}

private struct JadeHoverTriggerModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let cardLift: Bool
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let lifted = cardLift && isHovered && !reduceMotion
        content
            .scaleEffect(lifted ? 1.009 : 1.0)
            .offset(y: lifted ? -1.5 : 0)
            .animation(
                cardLift ? JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion) : nil,
                value: lifted
            )
            .environment(\.jadeIconHovered, isHovered)
            .environment(\.jadeIconSuppressLocalHover, true)
            .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
    }
}

struct JadeOptionalHoverModifier: ViewModifier {
    let enabled: Bool
    let onHover: (Bool) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.onHover(perform: onHover)
        } else {
            content
        }
    }
}

extension View {
    /// Broadcasts hover state to any descendant `JadeIcon` or `JadeGlyph` from an interactive parent container.
    /// Set `cardLift: true` on interactive cards to apply unified subtle GPU hover micro-lift (`1.009×`, `-1.5 pt`).
    public func jadeHoverTrigger(cardLift: Bool = false) -> some View {
        modifier(JadeHoverTriggerModifier(cardLift: cardLift))
    }
}

// MARK: - Animated Liquid-Glass Jade Icon View

/// Native SwiftUI animated icon view rendering any `JadeIconName` through the 3-layer
/// Liquid-Glass × Jade engine with a 460 ms `cubic-bezier(0.22, 1, 0.36, 1)` motion curve,
/// smooth hover-out retreat (zero backwards rewind on cyclic icons), and tactile active/pulse feedback.
public struct JadeIcon: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeIconHovered) private var parentHovered
    @Environment(\.jadeIconSuppressLocalHover) private var suppressLocalHover
    @Environment(\.jadeIconPreviewProgress) private var previewProgress
    @Environment(\.jadeIconPreviewAnimated) private var previewAnimated
    @Environment(\.jadeIconPreviewRetreating) private var previewRetreating
    @Environment(\.jadeIconDiagnostics) private var diagnostics

    @State private var localHovered = false
    @State private var cycleCount = 0
    @State private var lastCycleTrigger: ContinuousClock.Instant? = nil
    @State private var pulseCount = 0
    @State private var animationResetToken = 0

    public let name: JadeIconName
    public var size: CGFloat = 18
    public var style: JadeIconStyle = .duoJade
    public var material: JadeMaterial? = nil
    public var useSemanticMaterial: Bool = false
    public var monochromeColor: Color? = nil
    public var strokeScale: CGFloat = 1.0
    public var active: Bool = false
    public var pulse: Int = 0

    public init(
        name: JadeIconName,
        size: CGFloat = 18,
        style: JadeIconStyle = .duoJade,
        material: JadeMaterial? = nil,
        useSemanticMaterial: Bool = false,
        monochromeColor: Color? = nil,
        strokeScale: CGFloat = 1.0,
        active: Bool = false,
        pulse: Int = 0
    ) {
        self.name = name
        self.size = size
        self.style = style
        self.material = material
        self.useSemanticMaterial = useSemanticMaterial
        self.monochromeColor = monochromeColor
        self.strokeScale = strokeScale
        self.active = active
        self.pulse = pulse
    }

    private enum CanvasMode: Hashable {
        case preview
        case cyclic
        case persistent
    }

    private struct CanvasIdentity: Hashable {
        let name: JadeIconName
        let mode: CanvasMode
        let resetToken: Int
    }

    /// Signature 460 ms smooth ease-out enter timing curve (`cubic-bezier(0.22, 1, 0.36, 1)`).
    static let enterCurve = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.46)
    /// Backward-compatible alias for `enterCurve`.
    static let motionCurve = enterCurve
    /// Crisp 260 ms hover-out settle curve for active luminescence (`cubic-bezier(0.32, 0, 0.22, 1)`).
    static let retreatCurve = Animation.timingCurve(0.32, 0.0, 0.22, 1.0, duration: 0.26)
    /// Unified 460 ms linear clock for live icon geometry so all 247 icons share one smooth tempo
    /// via `sceneProgress(for:linearTime:)` without front-loaded `4.55×` snapping or retreat cliffs.
    static let liveEnterCurve = Animation.linear(duration: 0.46)
    /// Unified 280 ms linear clock for live persistent icon hover-out settle.
    static let liveRetreatCurve = Animation.linear(duration: 0.28)
    /// Smooth 340 ms jade-seal compression-release curve for explicit `pulse` clicks.
    static let pulseCurve = Animation.timingCurve(0.25, 0.1, 0.25, 1.0, duration: 0.34)

    /// Icons whose persistent path builders internally invert `rease` via `unease` helpers
    /// (`span`, `bump`, `springSettle`, `dampedCosine`, `dampedWave`, `rattle`).
    nonisolated static let persistentLinearHelperIcons: Set<JadeIconName> = [
        .batteryCharge, .brightness, .calendar, .capsLock,
        .engineAppleLocal, .engineCustomHTTP, .engineGoogle, .engineMicrosoft, .engineOpenAI,
        .externalDrive, .fileCode, .flask, .flow, .flowBranch, .flowFork, .focusQuiet,
        .inputMethod, .list, .menuBarStars, .ocr, .quickNote, .sortFilter,
        .stopwatch, .weaveIsland,
    ]

    /// Converts live linear animation time `u ∈ [0, 1]` into the scene's expected `progress` space:
    /// - Icons using `unease`-based choreography receive `rease(u)` so `unease(rease(u)) == u`
    ///   across both hover-in (460 ms) and hover-out (280 ms) with zero `retreatCurve` cliff.
    /// - All other icons receive `unifiedSmoothProgress(u)` so their tempo matches the 460 ms
    ///   smooth choreography instead of snapping 77% in the first 115 ms.
    nonisolated public static func sceneProgress(for name: JadeIconName, linearTime: CGFloat) -> CGFloat {
        let u = min(1, max(0, linearTime))
        if u <= 0 { return 0 }
        if u >= 1 { return 1 }
        if name.motionKind.returnsToRestAtEnd || persistentLinearHelperIcons.contains(name) {
            return JadeIconGeo.rease(u)
        }
        return JadeIconGeo.unifiedSmoothProgress(u)
    }

    /// Wraps a monotonic cyclic `progress` counter (`0 -> 1 -> 2 -> ...`) into `[0, 1)` so cyclic
    /// icons settle seamlessly forward to rest on integer boundaries with zero backwards rewind.
    nonisolated static func wrappedCyclicProgress(_ rawProgress: CGFloat) -> CGFloat {
        guard rawProgress.isFinite else { return 0 }
        let rem = rawProgress.truncatingRemainder(dividingBy: 1.0)
        let normalized = rem < 0 ? rem + 1.0 : rem
        if normalized < 1e-5 || normalized > 1.0 - 1e-5 {
            return 0
        }
        return normalized
    }

    /// Evaluates tactile compression-release scale and subsurface caustic boost for a monotonic `pulsePhase`.
    /// Integer boundaries (`0, 1, 2, ...`) map strictly to `(scale: 1.0, glowBoost: 0.0)`.
    nonisolated static func pulseMetrics(for rawPhase: CGFloat) -> (scale: CGFloat, glowBoost: CGFloat) {
        let f = wrappedCyclicProgress(rawPhase)
        guard f > 0 else { return (scale: 1.0, glowBoost: 0.0) }
        let scale = 1.0 - 0.07 * sin(2.0 * .pi * f) * (1.0 - f)
        let glowBoost = 0.35 * sin(.pi * f)
        return (scale: scale, glowBoost: max(0, glowBoost))
    }

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    private var resolvedMaterial: JadeMaterial {
        if let material { return material }
        if useSemanticMaterial, let semantic = name.semanticMaterial { return semantic }
        return accentMaterial
    }

    private var isEngaged: Bool {
        localHovered || parentHovered || active
    }

    private var canvasMode: CanvasMode {
        if previewProgress != nil { return .preview }
        return name.motionKind.returnsToRestAtEnd ? .cyclic : .persistent
    }

    private var canvasProgress: CGFloat {
        switch canvasMode {
        case .preview:
            return min(1, max(0, previewProgress ?? 0))
        case .cyclic:
            return CGFloat(cycleCount)
        case .persistent:
            return isEngaged ? 1.0 : 0.0
        }
    }

    private var targetActiveGlow: CGFloat {
        active ? 1.0 : 0.0
    }

    private var progressAnimation: Animation? {
        if reduceMotion { return nil }
        switch canvasMode {
        case .preview:
            guard previewAnimated else { return nil }
            return previewRetreating ? Self.retreatCurve : Self.enterCurve
        case .cyclic:
            return Self.liveEnterCurve
        case .persistent:
            return isEngaged ? Self.liveEnterCurve : Self.liveRetreatCurve
        }
    }

    private var activeAnimation: Animation? {
        if reduceMotion { return nil }
        return active ? Self.enterCurve : Self.retreatCurve
    }

    private var pulseAnimation: Animation? {
        if reduceMotion { return nil }
        return Self.pulseCurve
    }

    private func triggerCyclicMotion() {
        guard canvasMode == .cyclic else { return }
        let now = ContinuousClock.now
        if let last = lastCycleTrigger, last.duration(to: now) < .milliseconds(460) {
            return
        }
        lastCycleTrigger = now
        cycleCount += 1
    }

    public var body: some View {
        JadeAnimatableScalar(value: CGFloat(pulseCount)) { interpolatedPulse in
            JadeAnimatableScalar(value: targetActiveGlow) { interpolatedActiveGlow in
                JadeAnimatedIconCanvas(
                    name: name,
                    size: size,
                    displayScale: displayScale,
                    progress: canvasProgress,
                    activeGlow: interpolatedActiveGlow,
                    pulsePhase: interpolatedPulse,
                    wrapsCyclicProgress: canvasMode == .cyclic,
                    isPreview: canvasMode == .preview,
                    style: style,
                    material: resolvedMaterial,
                    monochromeColor: monochromeColor,
                    flat: flat,
                    strokeScale: strokeScale,
                    colorScheme: colorScheme,
                    diagnostics: diagnostics
                )
                .id(CanvasIdentity(name: name, mode: canvasMode, resetToken: animationResetToken))
                .animation(progressAnimation, value: canvasProgress)
            }
            .animation(activeAnimation, value: targetActiveGlow)
        }
        .animation(pulseAnimation, value: pulseCount)
        .frame(width: size, height: size)
        .onChange(of: isEngaged) { oldValue, newValue in
            if !oldValue && newValue && !active {
                triggerCyclicMotion()
            }
        }
        .onChange(of: active) { oldValue, newValue in
            if !oldValue && newValue {
                triggerCyclicMotion()
            }
        }
        .onChange(of: pulse) { oldValue, newValue in
            guard oldValue != newValue else { return }
            pulseCount += 1
            triggerCyclicMotion()
        }
        .onChange(of: name) { _, _ in
            cycleCount = 0
            lastCycleTrigger = nil
        }
        .onChange(of: previewAnimated) { oldValue, newValue in
            if oldValue && !newValue && previewProgress != nil {
                animationResetToken += 1
            }
        }
        .modifier(JadeOptionalHoverModifier(enabled: !suppressLocalHover) { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &localHovered)
        })
        .accessibilityHidden(true)
    }
}

/// Independent single-scalar `Animatable` wrapper so `pulse` (320 ms), `active` luminescence,
/// and hover/retreat `progress` (460 ms / 260 ms) each keep their own SwiftUI timing curve.
private struct JadeAnimatableScalar<Content: View>: View, Animatable {
    nonisolated var value: CGFloat
    let content: (CGFloat) -> Content

    nonisolated var animatableData: CGFloat {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        content(value)
    }
}

/// Bounded resting-state `CGImage` cache for static `JadeIcon` renders (`progress == 0`,
/// `activeIntensity == 0`, `pulse.scale == 1`, no diagnostics). Eliminates repeated multi-layer
/// SwiftUI `Canvas` tessellation across dense icon grids, toolbars, and list rows while animated
/// hover/active/pulse states continue to render live via Metal-backed `Canvas`.
@MainActor
final class JadeRestingIconCache {
    static let shared = JadeRestingIconCache()

    private final class Box: NSObject {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private let cache: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.countLimit = 1024
        c.totalCostLimit = 36 * 1024 * 1024
        return c
    }()

    private struct PendingRequest {
        let key: String
        let name: JadeIconName
        let size: CGFloat
        let displayScale: CGFloat
        let style: JadeIconStyle
        let material: JadeMaterial
        let flat: Bool
        let strokeScale: CGFloat
        let colorScheme: ColorScheme
        let progress: CGFloat
        let activeIntensity: CGFloat
    }

    private static let maxPendingQueueCount = 512

    private var isRendering = false
    private(set) var hitCount: Int = 0
    private(set) var missCount: Int = 0
    private var prewarmTask: Task<Void, Never>?
    private var pendingQueue: [PendingRequest] = []
    private var pendingKeys: Set<String> = []
    private var queueDrainTask: Task<Void, Never>?

    var pendingRasterizationCount: Int { pendingQueue.count }

    func clear() {
        prewarmTask?.cancel()
        prewarmTask = nil
        queueDrainTask?.cancel()
        queueDrainTask = nil
        pendingQueue.removeAll()
        pendingKeys.removeAll()
        cache.removeAllObjects()
        hitCount = 0
        missCount = 0
    }

    /// Non-blocking cache lookup for live SwiftUI `body` evaluation.
    ///
    /// On cache hit, returns the pre-baked `CGImage` immediately in O(1) so scrolling and redraws
    /// render a single Metal texture quad. On cache miss, returns `nil` immediately (zero
    /// synchronous `ImageRenderer` stall on Frame 0) and queues the icon for cooperative,
    /// time-budgeted idle rasterization once active scrolling and tab transitions settle.
    func cachedOrEnqueueRestingImage(
        name: JadeIconName,
        size: CGFloat,
        displayScale: CGFloat,
        style: JadeIconStyle,
        material: JadeMaterial,
        flat: Bool,
        strokeScale: CGFloat,
        colorScheme: ColorScheme,
        progress: CGFloat = 0,
        activeIntensity: CGFloat = 0
    ) -> CGImage? {
        guard size > 0, size <= 128 else { return nil }
        let clampedScale = max(1.0, min(3.0, displayScale))
        let snappedProgress: CGFloat = progress > 0.5 ? 1.0 : 0.0
        let snappedActive: CGFloat = activeIntensity > 0.5 ? 1.0 : 0.0
        let keyString = Self.cacheKey(
            name: name,
            size: size,
            displayScale: clampedScale,
            style: style,
            material: material,
            flat: flat,
            strokeScale: strokeScale,
            colorScheme: colorScheme,
            progress: snappedProgress,
            activeIntensity: snappedActive
        )
        if let hit = cache.object(forKey: keyString as NSString) {
            hitCount += 1
            return hit.image
        }
        if !pendingKeys.contains(keyString), pendingQueue.count < Self.maxPendingQueueCount {
            pendingKeys.insert(keyString)
            pendingQueue.append(
                PendingRequest(
                    key: keyString,
                    name: name,
                    size: size,
                    displayScale: clampedScale,
                    style: style,
                    material: material,
                    flat: flat,
                    strokeScale: strokeScale,
                    colorScheme: colorScheme,
                    progress: snappedProgress,
                    activeIntensity: snappedActive
                )
            )
            scheduleQueueDrainIfNeeded()
        }
        return nil
    }

    private func scheduleQueueDrainIfNeeded() {
        guard queueDrainTask == nil, !pendingQueue.isEmpty else { return }
        queueDrainTask = Task { @MainActor [weak self] in
            // Let Frame 0 and any active tab-switch GPU spring complete completely before rasterizing.
            try? await Task.sleep(for: .milliseconds(320), tolerance: .milliseconds(30))
            guard !Task.isCancelled, let self else { return }
            let budgetSeconds = 0.002
            var sliceStart = CFAbsoluteTimeGetCurrent()
            while !Task.isCancelled, !self.pendingQueue.isEmpty {
                if JadeScrollActivity.shared.isScrolling
                    || JadeTransitionActivity.shared.isTransitioning
                    || !JadeTransitionActivity.shared.hasBeenQuiet(for: 0.45) {
                    try? await Task.sleep(for: .milliseconds(64), tolerance: .milliseconds(12))
                    sliceStart = CFAbsoluteTimeGetCurrent()
                    continue
                }
                let request = self.pendingQueue.removeFirst()
                self.pendingKeys.remove(request.key)
                if self.cache.object(forKey: request.key as NSString) != nil {
                    continue
                }
                _ = self.restingImage(
                    name: request.name,
                    size: request.size,
                    displayScale: request.displayScale,
                    style: request.style,
                    material: request.material,
                    flat: request.flat,
                    strokeScale: request.strokeScale,
                    colorScheme: request.colorScheme,
                    progress: request.progress,
                    activeIntensity: request.activeIntensity
                )
                if CFAbsoluteTimeGetCurrent() - sliceStart >= budgetSeconds {
                    try? await Task.sleep(for: .milliseconds(24), tolerance: .milliseconds(6))
                    sliceStart = CFAbsoluteTimeGetCurrent()
                }
            }
            if !Task.isCancelled {
                self.queueDrainTask = nil
                if !self.pendingQueue.isEmpty {
                    self.scheduleQueueDrainIfNeeded()
                }
            }
        }
    }

    func contains(
        name: JadeIconName,
        size: CGFloat,
        displayScale: CGFloat,
        style: JadeIconStyle,
        material: JadeMaterial,
        flat: Bool = false,
        strokeScale: CGFloat = 1.0,
        colorScheme: ColorScheme,
        progress: CGFloat = 0,
        activeIntensity: CGFloat = 0
    ) -> Bool {
        let clampedScale = max(1.0, min(3.0, displayScale))
        let snappedProgress: CGFloat = progress > 0.5 ? 1.0 : 0.0
        let snappedActive: CGFloat = activeIntensity > 0.5 ? 1.0 : 0.0
        let key = Self.cacheKey(
            name: name,
            size: size,
            displayScale: clampedScale,
            style: style,
            material: material,
            flat: flat,
            strokeScale: strokeScale,
            colorScheme: colorScheme,
            progress: snappedProgress,
            activeIntensity: snappedActive
        ) as NSString
        return cache.object(forKey: key) != nil
    }

    /// Time-budgeted idle prewarming for static resting icons so cold pages (e.g. toolbars,
    /// list rows, icon atlas) hit the cached `CGImage` instead of bursting `ImageRenderer` on Frame 0.
    func prewarm(
        icons: [JadeIconName],
        size: CGFloat,
        displayScale: CGFloat,
        style: JadeIconStyle,
        accentMaterial: JadeMaterial,
        useSemanticMaterial: Bool = true,
        colorScheme: ColorScheme,
        budgetMilliseconds: Double = 3.5,
        pauseMilliseconds: UInt64 = 12
    ) {
        prewarmBatches(
            [
                JadeIconPrewarmer.Batch(
                    icons: icons,
                    size: size,
                    style: style,
                    accentMaterial: accentMaterial,
                    useSemanticMaterial: useSemanticMaterial,
                    colorScheme: colorScheme
                )
            ],
            displayScale: displayScale,
            budgetMilliseconds: budgetMilliseconds,
            pauseMilliseconds: pauseMilliseconds
        )
    }

    func prewarmBatches(
        _ batches: [JadeIconPrewarmer.Batch],
        displayScale: CGFloat,
        budgetMilliseconds: Double = 3.0,
        pauseMilliseconds: UInt64 = 16
    ) {
        prewarmTask?.cancel()
        guard !batches.isEmpty else { return }
        let clampedScale = max(1.0, min(3.0, displayScale))
        let budgetSeconds = max(0.001, budgetMilliseconds / 1000.0)
        prewarmTask = Task { @MainActor [weak self] in
            var sliceStart = CFAbsoluteTimeGetCurrent()
            for batch in batches where !batch.icons.isEmpty && batch.size > 0 && batch.size <= 128 {
                for icon in batch.icons {
                    guard !Task.isCancelled, let self else { return }
                    while !Task.isCancelled &&
                        (JadeScrollActivity.shared.isScrolling
                         || JadeTransitionActivity.shared.isTransitioning
                         || !JadeTransitionActivity.shared.hasBeenQuiet(for: 0.45)) {
                        try? await Task.sleep(for: .milliseconds(64), tolerance: .milliseconds(12))
                        sliceStart = CFAbsoluteTimeGetCurrent()
                    }
                    guard !Task.isCancelled else { return }
                    let material = (batch.useSemanticMaterial ? icon.semanticMaterial : nil) ?? batch.accentMaterial
                    if self.contains(
                        name: icon,
                        size: batch.size,
                        displayScale: clampedScale,
                        style: batch.style,
                        material: material,
                        colorScheme: batch.colorScheme
                    ) {
                        continue
                    }
                    _ = self.restingImage(
                        name: icon,
                        size: batch.size,
                        displayScale: clampedScale,
                        style: batch.style,
                        material: material,
                        flat: false,
                        strokeScale: 1.0,
                        colorScheme: batch.colorScheme
                    )
                    if CFAbsoluteTimeGetCurrent() - sliceStart >= budgetSeconds {
                        try? await Task.sleep(nanoseconds: pauseMilliseconds * 1_000_000)
                        sliceStart = CFAbsoluteTimeGetCurrent()
                    }
                }
            }
        }
    }

    static func cacheKey(
        name: JadeIconName,
        size: CGFloat,
        displayScale: CGFloat,
        style: JadeIconStyle,
        material: JadeMaterial,
        flat: Bool,
        strokeScale: CGFloat,
        colorScheme: ColorScheme,
        progress: CGFloat = 0,
        activeIntensity: CGFloat = 0
    ) -> String {
        let sizeKey = Int((size * 2).rounded())
        let scaleKey = Int((max(1.0, min(3.0, displayScale)) * 10).rounded())
        let strokeKey = Int((strokeScale * 100).rounded())
        let schemeKey = colorScheme == .dark ? 1 : 0
        let flatKey = flat ? 1 : 0
        let progKey = progress > 0.5 ? 1 : 0
        let activeKey = activeIntensity > 0.5 ? 1 : 0
        if progKey == 0 && activeKey == 0 {
            return "\(name.rawValue)|\(sizeKey)|\(scaleKey)|\(style)|\(material.rawValue)|\(flatKey)|\(strokeKey)|\(schemeKey)"
        }
        return "\(name.rawValue)|\(sizeKey)|\(scaleKey)|\(style)|\(material.rawValue)|\(flatKey)|\(strokeKey)|\(schemeKey)|p\(progKey)a\(activeKey)"
    }

    func restingImage(
        name: JadeIconName,
        size: CGFloat,
        displayScale: CGFloat,
        style: JadeIconStyle,
        material: JadeMaterial,
        flat: Bool,
        strokeScale: CGFloat,
        colorScheme: ColorScheme,
        progress: CGFloat = 0,
        activeIntensity: CGFloat = 0
    ) -> CGImage? {
        guard size > 0, size <= 128, !isRendering else { return nil }
        let clampedScale = max(1.0, min(3.0, displayScale))
        let snappedProgress: CGFloat = progress > 0.5 ? 1.0 : 0.0
        let snappedActive: CGFloat = activeIntensity > 0.5 ? 1.0 : 0.0
        let key = Self.cacheKey(
            name: name,
            size: size,
            displayScale: clampedScale,
            style: style,
            material: material,
            flat: flat,
            strokeScale: strokeScale,
            colorScheme: colorScheme,
            progress: snappedProgress,
            activeIntensity: snappedActive
        ) as NSString

        if let hit = cache.object(forKey: key) {
            hitCount += 1
            return hit.image
        }

        isRendering = true
        defer { isRendering = false }

        let scene = JadeIconScene.forIcon(name, progress: snappedProgress)
        let staticCanvas = Canvas { context, canvasSize in
            var ctx = context
            JadeIconRenderer.render(
                scene: scene,
                in: &ctx,
                size: canvasSize,
                style: style,
                material: material,
                monochromeColor: nil,
                flat: flat,
                strokeScale: strokeScale,
                colorScheme: colorScheme,
                activeIntensity: snappedActive
            )
        }
        .frame(width: size, height: size)

        let renderer = ImageRenderer(content: staticCanvas)
        renderer.scale = clampedScale
        guard let cgImage = renderer.cgImage else { return nil }
        missCount += 1
        let byteCost = max(1, cgImage.width * cgImage.height * 4)
        cache.setObject(Box(cgImage), forKey: key, cost: byteCost)
        return cgImage
    }
}

/// Public entry point for time-budgeted idle prewarming of static resting `JadeIcon` / `JadeGlyph`
/// bitmaps so heavy toolbars and dense icon grids hit `JadeRestingIconCache` on Frame 0.
@MainActor
public enum JadeIconPrewarmer {
    public struct Batch: Sendable {
        public let icons: [JadeIconName]
        public let size: CGFloat
        public let style: JadeIconStyle
        public let accentMaterial: JadeMaterial
        public let useSemanticMaterial: Bool
        public let colorScheme: ColorScheme

        public init(
            icons: [JadeIconName],
            size: CGFloat,
            style: JadeIconStyle = .relief,
            accentMaterial: JadeMaterial = .celadonJade,
            useSemanticMaterial: Bool = true,
            colorScheme: ColorScheme
        ) {
            self.icons = icons
            self.size = size
            self.style = style
            self.accentMaterial = accentMaterial
            self.useSemanticMaterial = useSemanticMaterial
            self.colorScheme = colorScheme
        }
    }

    public static func prewarm(
        icons: [JadeIconName],
        size: CGFloat,
        displayScale: CGFloat = NSScreen.main?.backingScaleFactor ?? 2.0,
        style: JadeIconStyle = .relief,
        accentMaterial: JadeMaterial = .celadonJade,
        useSemanticMaterial: Bool = true,
        colorScheme: ColorScheme,
        budgetMilliseconds: Double = 3.5,
        pauseMilliseconds: UInt64 = 12
    ) {
        JadeRestingIconCache.shared.prewarm(
            icons: icons,
            size: size,
            displayScale: displayScale,
            style: style,
            accentMaterial: accentMaterial,
            useSemanticMaterial: useSemanticMaterial,
            colorScheme: colorScheme,
            budgetMilliseconds: budgetMilliseconds,
            pauseMilliseconds: pauseMilliseconds
        )
    }

    public static func prewarmBatches(
        _ batches: [Batch],
        displayScale: CGFloat = NSScreen.main?.backingScaleFactor ?? 2.0,
        budgetMilliseconds: Double = 3.0,
        pauseMilliseconds: UInt64 = 16
    ) {
        JadeRestingIconCache.shared.prewarmBatches(
            batches,
            displayScale: displayScale,
            budgetMilliseconds: budgetMilliseconds,
            pauseMilliseconds: pauseMilliseconds
        )
    }
}

/// Bounded `NSCache` for `NSWorkspace.shared.icon(forFile:)` lookups so SwiftUI list/plaque renders
/// avoid repeated synchronous LaunchServices / IconServices IPC on the main thread.
@MainActor
public final class JadeFileIconCache {
    public static let shared = JadeFileIconCache()

    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 256
        return c
    }()

    public private(set) var hitCount: Int = 0
    public private(set) var missCount: Int = 0

    public init() {}

    public func icon(forFilePath path: String) -> NSImage {
        let key = path as NSString
        if let cached = cache.object(forKey: key) {
            hitCount += 1
            return cached
        }
        missCount += 1
        let icon: NSImage
        if FileManager.default.fileExists(atPath: path) {
            icon = NSWorkspace.shared.icon(forFile: path)
        } else {
            let ext = URL(fileURLWithPath: path).pathExtension
            if !ext.isEmpty, let utType = UTType(filenameExtension: ext) {
                icon = NSWorkspace.shared.icon(for: utType)
            } else {
                icon = NSWorkspace.shared.icon(forFile: path)
            }
        }
        cache.setObject(icon, forKey: key)
        return icon
    }

    public func icon(for contentType: UTType) -> NSImage {
        let key = "uttype:\(contentType.identifier)" as NSString
        if let cached = cache.object(forKey: key) {
            hitCount += 1
            return cached
        }
        missCount += 1
        let icon = NSWorkspace.shared.icon(for: contentType)
        cache.setObject(icon, forKey: key)
        return icon
    }

    public static func icon(forFilePath path: String) -> NSImage {
        shared.icon(forFilePath: path)
    }

    public static func icon(for contentType: UTType) -> NSImage {
        shared.icon(for: contentType)
    }

    public func clear() {
        cache.removeAllObjects()
        hitCount = 0
        missCount = 0
    }
}

/// SwiftUI `Animatable` wrapper driving smooth per-frame vector interpolation on Metal
/// ONLY during active hover/retreat transitions (0% idle CPU when at rest).
private struct JadeAnimatedIconCanvas: View, Animatable {
    let name: JadeIconName
    let size: CGFloat
    let displayScale: CGFloat
    nonisolated var progress: CGFloat
    let activeGlow: CGFloat
    let pulsePhase: CGFloat
    let wrapsCyclicProgress: Bool
    let isPreview: Bool
    let style: JadeIconStyle
    let material: JadeMaterial
    let monochromeColor: Color?
    let flat: Bool
    let strokeScale: CGFloat
    let colorScheme: ColorScheme
    let diagnostics: JadeIconDiagnosticOptions

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let linearU = wrapsCyclicProgress
            ? JadeIcon.wrappedCyclicProgress(progress)
            : min(1, max(0, progress))
        let resolvedProgress = isPreview
            ? min(1, max(0, progress))
            : JadeIcon.sceneProgress(for: name, linearTime: linearU)
        let pulse = JadeIcon.pulseMetrics(for: pulsePhase)
        let activeIntensity = min(1.0, max(0.0, activeGlow + pulse.glowBoost))
        let isEndpointProgress = resolvedProgress == 0 || resolvedProgress == 1
        let isEndpointActive = activeIntensity == 0 || activeIntensity == 1
        let isAtRest = isEndpointProgress
            && isEndpointActive
            && abs(pulse.scale - 1.0) < 1e-4
            && diagnostics.isEmpty
            && monochromeColor == nil
        let clampedScale = max(1.0, min(3.0, displayScale))

        if isAtRest,
           let cached = JadeRestingIconCache.shared.cachedOrEnqueueRestingImage(
               name: name,
               size: size,
               displayScale: clampedScale,
               style: style,
               material: material,
               flat: flat,
               strokeScale: strokeScale,
               colorScheme: colorScheme,
               progress: resolvedProgress,
               activeIntensity: activeIntensity
           ) {
            Image(decorative: cached, scale: clampedScale)
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            let scene = JadeIconScene.forIcon(name, progress: resolvedProgress)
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
                    strokeScale: strokeScale,
                    colorScheme: colorScheme,
                    activeIntensity: activeIntensity
                )
                if !diagnostics.isEmpty {
                    JadeIconRenderer.renderDiagnostics(
                        scene: scene,
                        in: &ctx,
                        size: canvasSize,
                        options: diagnostics,
                        colorScheme: colorScheme
                    )
                }
            }
            .scaleEffect(pulse.scale)
        }
    }
}
