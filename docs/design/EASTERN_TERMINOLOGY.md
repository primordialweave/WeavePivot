# 织枢 WeavePivot — 东方美学与中国特色专有名词辞典（Eastern Terminology Registry）

> **文档状态**：正式维护辞典（V1.2） · **最后更新**：2026-12-15
> **上位权威**：[AGENTS.md](../../AGENTS.md) · [DECISIONS.md](../decisions/DECISIONS.md) · [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md) · [JADE_UI_STANDARD.md](JADE_UI_STANDARD.md) · [TERMINOLOGY_STANDARD.md](TERMINOLOGY_STANDARD.md) · [WEAVE_WEFT_INTERACTION_SPEC.md](WEAVE_WEFT_INTERACTION_SPEC.md)
> **双语真源**：`WeavePivot/Resources/*.xcstrings`（`Localizable` / `Plugins` / `Settings` / `Toolbox` / `Gallery` / `InfoPlist`）
> **自动化护栏**：[TERMINOLOGY_STANDARD.md](TERMINOLOGY_STANDARD.md) §6 规则真源 + [scripts/check-engineering-standards.py](../../scripts/check-engineering-standards.py)（`L10N-01..04`）
>
> **维护目的**：统一收录并约束织枢（WeavePivot）全仓使用的东方美学、宋韵器物、悟空陪伴与「织」字族专有名词，建立**中文专名 ↔ 英文原生译名 ↔ 代码/L10n 标识 ↔ 文化出处与使用边界**的唯一映射真源，防止产品文案、视觉稿、代码注释与 AI 协作中出现术语漂移、生硬直译或过度古风化。

---

## 1. 品牌与核心世界观（「织」字族架构体系）

以传统丝织「纵经横纬、以枢统织」为产品隐喻，形成从顶边感知到多步编排的完整心智闭环：

| 中文专名 | 英文规范译名 | 代码 / L10n 标识 | 文化意象与器物出处 | 产品语义与使用边界 |
|---|---|---|---|---|
| **原初织界** | Primordial Weave | `settings.about.copyright` | 出品方品牌世界观，意指万物经纬初生之界 | 仅用于关于页版权、品牌声明与文档扉页，不作功能入口名 |
| **织枢** | WeavePivot | `app.name` | 「织」为联结流转，「枢」为户枢中轴；*以织为枢 · 事随心成* | 应用正式中文/英文名；中文简称「织枢」，不缩写为「WP」给终端用户 |
| **织岛** | Weave Island | `designSystem.feature.island-hub` / `IslandStageHost` | 悬于屏幕顶边如孤屿映水，融合硬件刘海 | 顶边感知与快捷中枢，内分三舱：**枢台（Hub）**、**货架（Shelf）**、**动态（Activity）** |
| **金纬** | Golden Weft / Weave Weft | `settings.weft.section` / `WeaveWeftHost` | 丝织「纵经横纬」+ 结绳记事与七夕晒书晾锦；*一梭引金纬，万象悬玉笺* | 自织岛展开的屏幕顶边悬垂快取索，承载高频剪贴板与即时截图 |
| **织台** | Weave Desk | `designSystem.feature.weave-desk` / `DeskPlugin` | 案台席面，供素材静置、整理与跨应用取用 | 主窗口统一素材暂存工作席，独立于剪贴板滚动过期策略 |
| **织流** | Weave Flow | `designSystem.feature.weave-flow` / `FlowPlugin` | 丝线经纬成脉，流水不腐 | 串行多步处理与自动化流转引擎及主窗口标签；禁用「工作流」混称 |
| **织流工坊** | Flow Studio | `flow.studio.*` | 织造作坊，起经纬而织成器 | 可视化织流编排与步骤参数编辑器；禁用「编排工坊」「织流编排工坊」 |
| **场景织席** | Workspace Profiles | `settings.plugins.profilesSection` | 古人依礼设席、随事易席 | 一键切换插件与快捷组合的工作场景预设，含 **编码研发席（Coding）**、**视觉采集席（Visual Capture）**、**专注演示席（Focus Demo）** |
| **月令 / 清音 / 玉笺 / 敛星 / 知微** | Yueling / Qingyin / Yujian / Lianxing / Zhiwei Live | `builtin.calendar` / `builtin.media` / `builtin.quicknote` / `builtin.menubar` / `builtin.zhiwei` | 五大织岛东方意象内置插件：月令司历、清音司乐、玉笺司记、敛星司菜单栏、**知微**出自《周易》「知微知彰」司系统实时活动与专注脉搏（`ADR-034`） | 织岛 Bento 小组件、独立顶翼舱室与插件展示名；中文简称二字，英文保持简明可读 |
| **温润青玉 × 液态玻璃** | Liquid Celadon Glass | `DESIGN_SYSTEM.md` | 宋代龙泉窑粉青/梅子青温润釉质与 macOS 26+ 原生光学玻璃相融 | 全产品核心美学语言，严守「温润克制、拒绝荧光」 |
| **四方宋瓷青玉云结 × 暖香槟金菱枢** | Brand V3 Emblem | `designSystem.brand.brand-jade-mark` / `JadeBrandMark` | 四方盘长云结象征四向流转，中央菱形金枢（`#DFBE7A`）定轴 | Brand V3 品牌主徽记结构描述；菜单栏为纯闭合无遮罩 `20×18 pt` C4 模板 |

---

## 2. 九品玉石材质谱系（`JadeMaterial`）

代码真源：[JadeMaterials.swift](../../WeavePivot/DesignSystem/Jade/JadeMaterials.swift) · `Localizable.xcstrings` 前缀 `jade.material.*`。
区分两类物理光学质感：**油脂光泽（Waxy Luster，温润内敛）** 与 **冰种玻璃光泽（Vitreous Luster，清透微光）**。

| 中文专名 | 英文规范译名 | 枚举名 / L10n Key | 玉质光学特征 | 语义角色与使用边界 |
|---|---|---|---|---|
| **羊脂白玉** | Mutton-fat White Jade | `.muttonFatWhite` / `jade.material.muttonFatWhite` | 脂白微暖、柔润油脂光泽 | 默认胶囊底面、滑块玉珠、浅色内容卡与下拉控件基底 |
| **冰种青玉** | Ice Celadon Jade | `.celadonJade` / `jade.material.celadonJade` | 清透冰感粉青、含蓄玻璃光泽 | 侧栏激活高亮胶囊、柔和次操作、文件夹徽标与阴刻玉纹图标 |
| **帝王绿翡翠** | Imperial Emerald | `.imperialEmerald` / `jade.material.imperialEmerald` | 浓正翠绿、饱和蛋面光泽 | 默认品牌主强调色、主 CTA 按钮、激活开关与复选框 |
| **晴水蓝玉** | Blue Water Jade | `.blueWater` / `jade.material.blueWater` | 晴空映水般的澄澈蓝青 | 链接与网页类元素、金纬削肩青玉牌底色、信息语义强调 |
| **黄沁蜜玉** | Amber Honey Jade | `.amberHoney` / `jade.material.amberHoney` | 温醇蜜糖沁色 | 压缩归档包与金纬封缄锦匣色系、收藏与暖色警示辅助 |
| **芙蓉粉玉** | Rose Hibiscus Jade | `.roseHibiscus` / `jade.material.roseHibiscus` | 淡雅芙蓉浅粉、冰润通透 | 柔和标签色板与外观个性玉色 |
| **春彩紫玉** | Lavender Violet Jade | `.lavenderViolet` / `jade.material.lavenderViolet` | 翡翠「春带彩」淡紫罗兰韵 | 创意分类标签与外观个性玉色 |
| **朱砂红玉** | Cinnabar Red Jade | `.cinnabarRed` / `jade.material.cinnabarRed` | 沉稳朱砂珊瑚红 | PDF 文档徽标、朱砂闲章与印记点缀（**不代替系统破坏性错误警示语义**） |
| **玄墨玉** | Ink Jade | `.obsidianInk` / `jade.material.obsidianInk` | 深沉墨翠泛青、冷润内敛 | 玄墨深色主题核心墨玉基底、深色徽标与高对比沉稳点缀 |

---

## 3. 外观主题、窗口意境与工艺参数

代码真源：[AssetAndFlowModels.swift](../../WeavePivot/WeavePluginKit/AssetAndFlowModels.swift) · [GeneralAndAppearanceSettingsViews.swift](../../WeavePivot/App/Settings/GeneralAndAppearanceSettingsViews.swift)。

| 类别 | 中文专名 | 英文规范译名 | 代码 / L10n 标识 | 说明与使用边界 |
|---|---|---|---|---|
| **主题风格** | **青玉·浅色** | Celadon Light | `.celadonLight` / `settings.appearance.theme.celadonLight` | 织枢默认浅色主题，温润清雅 |
| **主题风格** | **玄墨·深色** | Obsidian Dark | `.obsidianDark` / `settings.appearance.theme.obsidianDark` | 织枢深色主题，墨玉泛青而非纯黑死灰 |
| **窗口背景** | **山水意境** | Landscape | `.landscape` / `settings.appearance.backdrop.landscape` | 淡青水墨远山留白背景（默认） |
| **窗口背景** | **竹影留白** | Bamboo Mist | `.bamboo` / `settings.appearance.backdrop.bamboo` | 疏竹清影低对比意境背景 |
| **窗口背景** | **青瓷釉面** | Celadon Glaze | `.celadonGlaze` / `settings.appearance.backdrop.glaze` | 宋代龙泉青瓷柔和开片釉光背景 |
| **窗口背景** | **纯净渐变** | Pure Gradient | `.pureGradient` / `settings.appearance.backdrop.gradient` | 无具象纹饰的极简青玉/玄墨渐变 |
| **抠图替换底色** | **宣纸暖底 / 天青瓷底 / 玄墨暗底** | Xuan Paper / Celadon Glaze / Obsidian | `toolbox.cutout.bg.xuan` / `.celadon` / `.obsidian` | 工具箱一键抠图内置三款东方质感替换背景 |
| **表面通透度** | **清透 / 温润 / 凝实** | Airy / Balanced / Solid | `SurfaceTranslucencyLevel` | 控制液态玻璃与玉壳表面不透明度三档 |
| **圆角柔度** | **利落 / 温润 / 饱满** | Crisp / Balanced / Plump | `CornerSoftness` | 控制同心圆角曲率三档 |
| **动效节奏** | **温润 / 干脆 / 极简** | Fluid / Crisp / Minimal | `MotionRhythm` | 温润（青玉弹簧）、干脆（短阻尼）、极简（关闭摆动与冗余动效） |
| **字体风韵** | **宋韵衬线** | Serif | `.serif` / `settings.appearance.fontStyle.serif` | 触发系统原生衬线字族（零内嵌第三方字体文件） |
| **应用图标** | **青玉 / 玄墨 / 羊脂白** | Celadon / Obsidian / Ivory | `AppIconStyle` | 三款 Dock / 应用图标釉色（另含「随主题 / Auto」） |
| **菜单栏图标** | **青玉彩标 / 黑白模板** | Celadon / Monochrome | `MenuBarIconStyle` | 菜单栏品牌图标着色样式；配 **菜单栏状态微点（Menu Bar Status Dot）** |
| **装饰工艺** | **玉雕纹饰** | Jade Filigree | `showsFiligree` / `settings.appearance.filigree` | 控制 `JadeDivider(.filigree)` 与边缘微菱纹开关 |
| **分隔线纹样** | **青玉盘长纹样** | Celadon Weave Knot | `gallery.base.divider.filigree` / `JadeDivider` | 业务面板标准分隔线默认样式（双翼微线 + 居中盘长菱结） |
| **品牌落款** | **朱砂闲章 / 朱砂印** | Maker’s Seal / Vermilion Seal | `designSystem.badge.seal` / `brand-weavepivot-seal-vermilion` | 仅用于关于页、设计系统图鉴与宋瓷装裱阁可选落款印 |

---

## 4. 织岛、悟空陪伴与金纬器物词表（`ADR-021` / `ADR-034`）

代码真源：[WeaveWeftModels.swift](../../WeavePivot/WeaveKernel/StageHosts/WeaveWeftModels.swift) · [WeaveWeftView.swift](../../WeavePivot/WeaveKernel/StageHosts/WeaveWeftView.swift) · 规格：[WEAVE_WEFT_INTERACTION_SPEC.md](WEAVE_WEFT_INTERACTION_SPEC.md)。

### 4.1 织岛交互器物与悟空陪伴体系

| 中文专名 | 英文规范译名 | 代码 / L10n 标识 | 文化意象与产品定义 |
|---|---|---|---|
| **悟空** | Wukong | `settings.island.companion.wukong` | 织岛专属东方灵猴陪伴形态，随系统事件、播控、充电与 AI 智能体状态切换神态 |
| **如意棒** | Ruyi Staff | `settings.island.companion.goldenZen` | 极简金箍如意棒几何陪伴形态（另含「极简 / Minimal」） |
| **悟空经典** | Wukong Classic | `settings.island.scenario.warmJade` | 织岛默认经典预设方案（另含「极简专注 / Minimal Focus」「高效收集 / Power Collector」） |
| **灵猴化身** | Wukong Avatar | `island.v4.widget.wukongStage` | 织岛 Bento 展台中的悟空动态化身小组件 |
| **暂存囊** | Drop Pouch | `settings.island.cursorShakePouch` | 拖拽文件时晃动光标在指针旁唤出的即放收纳囊 |
| **暂存叠扇** | Tray Stack | `island.v4.widget.trayMini` | 织岛内以折扇叠层呈现的快捷暂存素材微卡小组件 |
| **归岛飞线** | Return Flight | `designSystem.icon.returnFlight` | 素材收纳回织岛或织台时的弧形收束飞行轨迹 |
| **织岛拖放槽** | Island Drop Dock | `flow.islandDrop.*` | 固定于织岛的可拖入素材直接触发织流执行的快捷槽（最多 3 个） |
| **静候清音** | Awaiting Sound | `media.empty.idle` | 清音播控小组件在当前无音乐播放时的东方空态提示 |

**悟空心境状态语（`island.v4.mood.*`，28 态选录）**：
- **日常与情绪**：`灵台澄明`（Calm）· `好奇凝视`（Curious）· `火眼洞悉`（Fiery Sight）· `大圣翻天`（Somersault）· `紧箍微眩`（Dizzy）· `警觉护法`（Sentinel）· `吞宝满足`（Savoring）· `瞌睡打盹`（Dozing）· `喜笑颜开`（Joyful）· `狡黠挤眼`（Sly Wink）
- **声画与专注**：`顺风听音`（Listening）· `掩耳静听`（Muted）· `聆音律动`（Grooving）· `凝神司时`（Focus Timer）· `玄月入定`（Zen Quiet Focus）· `金睛映日`（Sunlit Gaze / 亮度）· `键辉点星`（Key Glow / 键盘背光）· `文心切韵`（Input Source Switched）
- **硬件与流转**：`蓄雷充盈`（Charging）· `倦息告急`（Low Battery）· `袖里纳流`（Downloading）· `玉耳合鸣`（Wireless Earbuds Linked）· `行匣纳藏`（External Drive Mounted）· `双境开瞳`（Dual Display Linked）· `灵网通脉`（Network Pulse Connected）· `断脉寻讯`（Searching for Signal）
- **端侧与智能体**：`灵猴炼码`（AI Agent Working）· `待命请示`（AI Agent Needs Approval）

### 4.2 金纬悬垂快取索词表

| 中文专名 | 英文规范译名 | 代码 / L10n 标识 | 文化意象与视觉/交互定义 |
|---|---|---|---|
| **盘纬绕岛** | Dormant Gold Rim | `DormantGoldRimStyle` | 静默态下沿织岛刘海外缘勾勒的 `1.0 pt` 暖赤金丝线，寓意金纬未展时盘绕于枢 |
| **微金触光** | Subtle Gold & Event Pulse | `.pulseOnEvent` / `settings.weft.goldRim.pulse` | 默认静默流光档位：平时低调静置，有新素材入库或光标靠近时掠过一缕柔和金芒 |
| **全天候低频缓流** | Ambient Shimmer | `.ambientFlow` / `settings.weft.goldRim.ambient` | 约 8 秒一周低频缓流，全屏/低电量/减少动态效果时自动静止 |
| **纯黑隐匿** | Pure Obsidian (Hidden) | `.hidden` / `settings.weft.goldRim.hidden` | 关闭织岛外缘金线，回归纯粹 `#000000` 物理刘海融合态 |
| **抽丝展纬** | Unfurl Weft | `WeaveWeftHost.reveal` | 悬停织岛 `150 ms` 或按 `⇧⌘V` 时，金线自织岛双肩左右延展成形，玉笺依次垂落微摆 |
| **收线归岛** | Retract Weft | `WeaveWeftHost.dismiss` | 光标移出保活区或按 `Esc` 时，玉笺轻盈上收、金线归合于岛缘 |
| **悬垂玉链** | Catenary | `.catenary` / `settings.appearance.weftLayout.catenary` | 默认金纬排布：带自然抛物线悬链弧度（`sag`）的柔金丝索 |
| **平齐横列** | Flat Rail | `.flat` / `settings.appearance.weftLayout.flat` | 水平拉直的顶边金纬横索，适合极简对齐偏好 |
| **素青玉扣** | Celadon Jade Clasp | `JadeClaspView(pinned: false)` | 悬挂普通流转条目的温润青玉卡扣，传达「暂悬流转」 |
| **鎏金墨玉扣** | Gilded Obsidian Clasp | `JadeClaspView(pinned: true)` / `weft.action.pin` | 悬挂常驻固定条目的墨玉描金卡扣（界面动作称「**鎏金扣常驻 / Pin on Left**」），传达「永定常留」 |
| **同心织结** | Weave Knot | `WeaveKnotView` | 系于金纬索上的青玉鎏金双穗绳结，分隔「**结左为定（固定区）**」与「**结右为流（动态流转区）**」 |
| **金珠序牌** | Paste Stack Ordinal Bead | `ClipboardPasteQueue.circledBadge` | 顺序粘贴队列（`⌃⇧V`）激活时，待贴玉笺右上角悬挂的 `① ② ③` 暖金序号徽标 |
| **金纬玉笺** | Weft Card | `settings.weft.size` / `settings.appearance.weftCardStyle` | 悬挂于金纬金丝上的单枚素材承载件统称 |
| **器物分形 / 经典素笺** | Artifacts / Classic | `WeftCardStyle.artifact` / `.classic` | 「器物分形」按素材语义切换八雅传统造型；「经典素笺」为统一内凹青玉玻璃素卡 |

---

## 5. 金纬与预览面板「八雅」传统器物全谱（`WeftArtifactForm`）

代码真源：[WeaveWeftModels.swift](../../WeavePivot/WeaveKernel/StageHosts/WeaveWeftModels.swift) · [WeaveWeftArtifactViews.swift](../../WeavePivot/WeaveKernel/StageHosts/WeaveWeftArtifactViews.swift)。
当金纬启用 `WeftCardStyle == .artifact`（默认）以及在 **织台 / 剪贴板右侧预览面板与放大预览弹窗（`JadeInspectorArtifactPreviewCard`）** 中，素材按类型与内容语义自动分形为以下八雅器物：

| 序号 | 器物专名 | 英文设计名 | 代码枚举 / 自定义轮廓 | 适用素材范围 | 核心传统工艺特征（双主题适配） |
|---|---|---|---|---|---|
| 1 | **宋画立轴** | Song Hanging Scroll | `.scrollPainting(isScreenshot:)` | 图片、系统/织枢截图 | 上下细车**紫檀/墨玉轴杆**配阶梯**鎏金轴首**、宋画**绫裱**与金线内框；截屏右下角加盖光学齐头齐脚的**汉印满白文·缪篆「織」字朱砂印章**（`WeftAncientZhiSealView`） |
| 2 | **乌丝栏宣纸花笺 / 磁青笺** | Xuan-Paper Slip / Indigo-Gold Slip | `.xuanPaperNote(isRichText:)` / `WeftFoldedXuanShape` | 纯文本、RTF/HTML 富文本 | 右下柔弧**宣纸折角**（带投影）、单线内框与低对比横栏（浅色暖白宣纸配青墨**乌丝栏**，深色宫廷**磁青笺**配**金丝栏**）；富文本下栏饰以宋版**下黑鱼尾**配双翼细杠 |
| 3 | **立体青竹简牍** | Sculpted Bamboo Code Slip | `.bambooCodeSlip(languageTag:)` | 代码、JSON、SQL、Shell 等技术片段 | **五片立体圆弧青竹简**拼片、上下双道带编结的**青金韦编丝绳**、内凹轻透墨玻代码槽、左侧玉节竖条与右下阳刻**语言竹印**（`SWIFT` / `JSON` / `SQL` 等） |
| 4 | **宋瓷丹青颜料碟** | Song Celadon Pigment Saucer | `.pigmentColorDish(normalizedHex:rgba:)` | `HEX` / `RGB` / `HSL` / `OKLCH` 色值 | 多层立体**龙泉青瓷圆碟**（顶光釉缘 + 内凹瓷盆 + 液态矿质颜料池 + 弧形釉面反光 + 柔晕底光），下方配金边**丹青色签** |
| 5 | **温润云首青玉牌** | Cloud-Crown Jade Plaque | `.jadeLinkPlaque` / `WeftNotchedPlaqueShape` | 链接（`.link`）与纯 URL 文本 | 柔顺 S 形**云首弧肩**与委角圆底、玉扣下尖处露圆形**玉穿孔**、温润矿物**晴水蓝玉**釉光与包浆高光、居中域名路径与底部**如意云纹** |
| 6 | **流云弧耳·线装古籍函套** | Thread-Bound Antique Folio | `.threadBoundFolio(isDirectory:)` / `WeftTabbedFolioShape` | 本地文件与文件夹 | 左侧深青绫**古籍四眼双线书脊**（含折痕压线与暗金滚边）、右侧贴附**宋版双框题签**；文件夹顶部自带流云 S 弧**书匣索引耳**与青玉文件夹徽标 |
| 7 | **宋锦鎏金封缄玉匣** | Song Brocade Lacquer Casket | `.sealedArchiveCasket(extensionLabel:)` / `WeftCasketBevelShape` | `.zip` / `.tar` / `.gz` / `.7z` / `.dmg` / `.pkg` 等归档包 | 微圆角**委角八棱玉匣**、低对比**宋锦菱格暗纹**、香槟青绫/古铜漆底、窄金丝**十字锦带**、居中旋转 45° 鎏金**菱形玉封**压印格式徽标 |
| 8 | **云纱素屏** | Cloud-Silk Mist Veil | `cloudSilkMistInterior`（`isMasked == true`） | 雾隐护盾开启时的全部 7 类器物 | 100% 保留原器物圆雕外廓，内部覆以柔光青瓷/玄墨**云纱柔晕**、雾隐玉徽与定长占位符，彻底隔绝正文、缩略图、色值、文件名与朱砂印泄露 |

---

## 6. 隐私护盾、青玉贴屏、截图、织流自动化与敛星专名词表

### 6.1 隐私护盾、青玉贴屏与截图东方工艺

代码真源：[CaptureGalleryFrameEngine.swift](../../WeavePivot/Plugins/CapturePlugin/CaptureGalleryFrameEngine.swift) · [CaptureSmartRedactEngine.swift](../../WeavePivot/Plugins/CapturePlugin/CaptureSmartRedactEngine.swift) · [JadePinWindow.swift](../../WeavePivot/Plugins/CapturePlugin/JadePinWindow.swift)。

| 中文专名 | 英文规范译名 | 代码 / L10n 标识 | 产品语义与工艺定义 |
|---|---|---|---|
| **雾隐护盾** | Mist Shield | `designSystem.icon.mistVeil` / `shortcut.action.toggleMist` | 一键（`⇧⌘M`）全应用可逆隐私隐匿模式；界面窄位可简称「**雾隐**」（禁用「雾隐遮罩」「隐私遮罩」） |
| **拨雾窥字** | Hover Peek under Mist | `WEAVE_WEFT_INTERACTION_SPEC.md` | 雾隐开启时，仅光标悬停到的单张金纬玉笺临时消散云纱显现内容，移开即复隐 |
| **雾隐洗稿** | Sanitize Secrets & PII | `toolbox.tool.redact.badge` | 工具箱 100% 本地文本密钥、Token 与敏感个人信息清洗工具 |
| **隐私洗白 / EXIF 洗白** | EXIF Scrub / EXIF & GPS Scrubber | `designSystem.icon.exifScrub` / `toolbox.tool.exif.title` | 清除图片 EXIF 拍摄参数与 GPS 地理坐标元数据 |
| **离线识字** | Offline OCR / Extract Text (OCR) | `flow.step.visionOCR` / `clipboard.action.extractOCR` | 基于系统 Vision 框架的 100% 本地离线文字识别 |
| **青玉贴屏** | Pin to Screen / Jade Pinning | `weft.action.hold` / `designSystem.icon.pinOnScreen` | 将截图、文本或剪贴板素材置顶浮于桌面最前对照；拖至屏幕左右边缘可折为 `8–10 pt` **青玉微签** |
| **卷帘贴屏对比** | Diff Curtain Pin | `capture.diff.openPin` / `CaptureDiffCurtainEngine` | 双图同窗左右拉帘 / 半透明叠图对比模式，支持导出对比 GIF |
| **青玉雾隐 · 自动脱敏** | Smart Offline Redact | `capture.redact.sectionTitle` / `CaptureSmartRedactEngine` | 100% 本地离线扫描敏感凭据、PII 与人脸并提供 4 种不可逆遮蔽工艺，其中东方特色工艺含：**墨玉遮条（Obsidian Bar）**、**玉痕无痕擦（Seamless Erase）** |
| **宋瓷宣纸装裱阁** | Song-Porcelain Frame Studio | `capture.frame.sectionTitle` / `CaptureGalleryFrameEngine` | 非破坏性截图装裱画幅引擎，支持自动留白均衡、**青玉框（Jade Chrome）**、**右下角朱砂微印（Vermilion Micro-Seal，印文「织」）** 及 7 款东方底色（另含智能采色） |
| **装裱阁七大东方底色** | Gallery Frame Backdrops | `CaptureFrameBackdrop` | **宋瓷天青（Song Celadon）** · **宣纸墨晕（Xuan Ink）** · **翠竹晴影（Bamboo Shadow）** · **玄墨描金（Obsidian Gold）** · **帝王翡翠（Imperial Jade）** · **朱砂织锦（Cinnabar Silk）** · **晴水蓝玉（Blue Water Jade）** |
| **折叠裁剪接缝** | Fold-Cut Seam Styles | `capture.fold.seam.torn` / `.wave` | 删去截图中间多余行后的拼接缝样式：**宣纸撕边（Torn Edge）** 与 **青玉波纹（Jade Wave）** |
| **鼠标青玉波纹** | Click Ripples | `capture.record.clickRipples` | 轻量区域录屏（`⌃⇧⌘7`）录制时可选叠加的青玉涟漪点击反馈 |

### 6.2 织流自动化与安全审计专名

| 中文专名 | 英文规范译名 | 代码 / L10n 标识 | 产品语义与使用边界 |
|---|---|---|---|
| **灵犀规则** | Auto Rules | `flow.rules.title` / `flow.automation.short.rules` | 剪贴板/素材触发的本机自动建议与规则（窄位简称「灵犀」） |
| **目录守望** | Folder Watch | `flow.watch.title` / `flow.automation.short.watch` | 监听指定文件夹（称「**守望目录**」）新文件并自动触发织流（窄位简称「守望」） |
| **言出成流** | Prompt to Flow | `designSystem.icon.promptFlow` / `flow.prompt.title` | 用一句话自然语言生成结构化织流草稿的快捷入口 |
| **织方安审** | Recipe Review | `designSystem.icon.recipeAudit` | 织流配方导入/运行前的权限与副作用安全审查 |

### 6.3 敛星（Lianxing）菜单栏治理专名词族

代码真源：`WeavePivot/Plugins/MenuBarPlugin/` · `Plugins.xcstrings` 前缀 `plugin.menubar.*`。

| 中文专名 | 英文规范译名 | 代码 / L10n 标识 | 产品语义与使用边界 |
|---|---|---|---|
| **敛星 / 敛星舱室** | Lianxing Menu Bar / Lianxing Compartment | `plugin.menubar.title` / `plugin.menubar.menu.openCompartment` | 收纳并管理被刘海遮挡的第三方菜单栏图标插件及其独立织岛舱室 |
| **敛隐** | Menu Bar Hiding | `plugin.menubar.cmd.toggleHiding` | 隐藏菜单栏中已收纳图标的动作专名（窄态动作：**敛入 / Collect**、**重敛 / Re-hide**、**暂展 / Reveal**、**释出 / Restore**） |
| **星盘图标视图** | Star Grid View | `plugin.menubar.deck.switchToStarGrid` | 敛星舱室的网格图标视图（对称模式为「详情列表视图 / Detailed List View」） |
| **常驻星位 / 星标置顶 / 上下移星位** | Starred / Pin to Starred / Move Up & Down | `plugin.menubar.section.favorites` / `.action.pin` / `.moveUp` | 敛星舱室内置顶常用菜单栏图标及其手动排位 |
| **三态分层** | Visibility Tier | `plugin.menubar.section.tier` | 菜单栏图标三档可见性：**常驻菜单栏（Pinned Visible）** · **常规敛入（Collected）** · **永隐深藏（Always Hidden）** |

---

## 7. 传统纹样、肌理与工艺美学词汇（设计资产域）

资产真源：[design/README.md](../../design/README.md) · [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md) §6.2 · [ASSET_INVENTORY.md](ASSET_INVENTORY.md)。

| 中文专名 | 英文参考名 | 应用边界 |
|---|---|---|
| **龙泉粉青 / 梅子青** | Longquan Celadon / Plum Celadon | 织枢主青玉色板的宋瓷釉色美学来源，严禁偏色至高饱和荧光绿 |
| **平织 / 斜织** | Plain Weave / Twill Weave | 极低对比度底层织造底纹，仅用于空态或欢迎横幅 |
| **如意云 / 卷云边** | Ruyi Cloud / Scroll Cloud Trim | 织枢图标、削肩玉牌顶部冠饰与空态边界点缀 |
| **平水纹 / 回水环** | Calm Water / Eddy Ring | 水波涟漪反馈与云纱素屏低对比度波纹线条 |
| **玉线角** | Jade Hairline Corner | 装饰性折角描边与装裱内框细节 |
| **宣纸纤维 / 玉石细纹** | Xuan Fiber / Jade Grain | `256×256 pt` 原尺寸双向无缝平铺肌理，严禁拉伸，单容器最多叠加一层微噪声 |

---

## 8. 命名纪律、禁用/弃用词对照与维护规程

### 8.1 四条命名铁律
1. **中文求雅而不晦，英文求地道而不生译**：
   - 中文面向用户的操作按钮与设置项须一眼看懂（如「从金纬取下」「鎏金扣常驻」「器物分形」），避免堆砌生僻文言词；
   - 英文遵循 macOS 原生 HIG 习惯，优先短词与清晰功能词（如 `Artifacts`、`Classic`、`Mist Shield`、`Pin on Left`、`Fluid`），**绝不机械使用汉语拼音音译**（如禁止写成 `Jinwei`、`Wuyin`、`Baya`；仅五大东方插件品牌专名 `Yueling / Qingyin / Yujian / Lianxing / Zhiwei` 与 `Wukong` 保留音译专名）。
2. **区分「界面展示名」与「设计/工艺内部名」**：
   - 如「乌丝栏宣纸花笺」「下黑鱼尾」「古籍四眼线装书脊」「八棱封缄锦匣」主要作为设计规格、代码注释、图鉴说明与交接文档的精确器物术语，不在拥挤的挂卡正文里额外贴冗余说明标签（遵循全局规则「让布局自己说话」）。
3. **中英双语同步入库与门禁护航**：
   - 任何面向界面的新专名必须同步写入 `WeavePivot/Resources/*.xcstrings`（`zh-Hans` 与 `en` 缺一不可），并受 `scripts/check-engineering-standards.py`（`L10N-01..04`）自动校验。
4. **语义不越界**：
   - 「朱砂 / 朱砂印」仅用于品牌落款、截屏微印与文档类型点缀，**不可用于破坏性删除按钮或报错提示**；
   - 「青玉 / 液态玻璃」不可违背 `ADR-015` 涂染物理刘海静默区（`#000000` 纯光学黑）。

### 8.2 已弃用 / 严禁混用词汇对照表

> 下表中的全部禁用漂移词已同步写入 [TERMINOLOGY_STANDARD.md](TERMINOLOGY_STANDARD.md) §6 的 `L10N-04` 自动化机检规则真源。

| 弃用 / 禁用词 | 规范替代词 | 原因说明 |
|---|---|---|
| 晾衣绳 / Clothesline / Tendedero | **金纬（Golden Weft）** | 违背织枢「织造器物」世界观，且避免与开源灵感项目商标/名称混淆（`WEAVE_WEFT_INTERACTION_SPEC.md`） |
| 结绳 / 玉弦（作为正式功能名） | **金纬（Golden Weft）** | 历史备选命名，2026-11-27 已由 `ADR-021` 正式拍板定名为「金纬」 |
| 工作流 / 编排工坊 / 织流编排工坊 / Workflow Studio | **织流（Weave Flow） / 织流工坊（Flow Studio）** | 统一全仓「织」字族命名，不再与泛称「工作流」混用 |
| 荧光绿 / `#27E684` | **帝王绿翡翠 / 冰种青玉** | 早期废弃概念图旧参数，违反 `DESIGN_SYSTEM.md`「温润青玉，拒绝荧光」原则 |
| 纯黑主题 / 暗黑模式 / 暗色模式 | **玄墨·深色（Obsidian Dark）** | 统一双主题品牌命名（浅色为「青玉·浅色」，深色为「玄墨·深色」，跟随为「跟随系统」） |
| 雾隐隐私遮罩 / 雾隐遮罩 / 隐私遮罩 / 迷雾护盾 / 隐私马赛克模式 | **雾隐护盾（Mist Shield）** | 统一全局可逆隐匿名（窄位简称「雾隐」），与截图不可逆「安全马赛克」清晰区隔 |
| 悬浮贴屏 / 青玉贴屏置顶 / 置顶贴屏 / 屏幕贴图 | **青玉贴屏（Pin to Screen）** | 统一桌面置顶浮窗工艺名，不再混用多种近义表达 |
| 涂黑遮盖 / Solid Redact | **墨玉遮条（Obsidian Bar）** | 统一截图脱敏实心遮挡工艺中英专名 |
| 玉痕无痕擦除 | **玉痕无痕擦（Seamless Erase）** | 统一无痕擦除工艺短名为 5 字，不加尾部「除」字 |
| 端侧灵智 | **端侧智能（On-Device Intelligence）** | 遵循「说人话」原则，避免过度玄化本机大模型能力名称 |
| 正在播放微件 / 日历微件（以及一切「微件」） | **清音小组件 / 月令日历小组件（小组件 / Widget）** | 遵循 macOS 中文系统术语，统一使用「小组件」 |

### 8.3 新增与修订维护清单（Checklist）
每当产品新增中国传统器物造型、玉色材质、东方主题背景、悟空心境或工艺功能时，按以下顺序同步维护：
1. **先查两表**：先核对本辞典与 [TERMINOLOGY_STANDARD.md](TERMINOLOGY_STANDARD.md)，确认是否已有现成「织」字族或器物专名可复用，避免同物异名；
2. **定双语与缩写**：同时敲定中文正式名、中文短名（用于窄分段控件/角标）与简洁地道英文名；
3. **落真源并更新本表**：先合入对应 `WeavePivot/Resources/*.xcstrings` / Swift 枚举与规格文档，再同步补充本文件对应章节并更新文首「最后更新」日期；若废弃旧词，同步追加到 [TERMINOLOGY_STANDARD.md](TERMINOLOGY_STANDARD.md) §6 的 `L10N-04` 规则块；
4. **跑全栈门禁**：执行 `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py`，确保双语词条零缺失、零悬空、零术语漂移。
