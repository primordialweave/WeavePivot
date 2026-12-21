# 织枢 WeavePivot — 青玉界面开发强制标准（Jade UI Engineering Standard）

> **文档状态**：正式强制标准（V1.0） · **最后更新**：2026-11-29 · **目标平台**：macOS 26.0+ · Swift 6 · SwiftUI + AppKit
> **上位权威**：[AGENTS.md](../../AGENTS.md) · [DECISIONS.md（ADR-015 / ADR-022）](../decisions/DECISIONS.md) · [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md)
> **自动化门禁**：[scripts/check-jade-ui-standard.py](../../scripts/check-jade-ui-standard.py) 与 `JadeDesignSystemAndIconsTests.testProductionViewsComplyWithJadeUIStandard`
>
> **编写目的**：将 `DESIGN_SYSTEM.md` 的美学原则落地为**可执行、可机检的 SwiftUI 编码标准**，彻底消除开发或 AI 协作中混用系统原生控件、错误嵌套表面层级、下拉/分段控件无限拉宽、误用普通细线分隔线、滚动内容溢出圆角壳层等高频缺陷。

---

## 1. 适用范围与不可逾越的五条总纲

本标准适用于仓库内全部业务与壳层视图（`WeavePivot/App/`、`WeavePivot/Plugins/` 与面向用户的 `WeavePivot/WeaveKernel/StageHosts/`）；`WeavePivot/DesignSystem/` 内部底层原语实现不在此限制（其职责正是封装系统原语）。

1. **禁止手写原生控件**：凡 `WeavePivot/DesignSystem/` 已提供 Jade 自定义组件的交互元素，业务视图严禁回退使用未封装的 SwiftUI 系统原语（见第 4 节强制映射表）。
2. **严守五层表面层级**：按场景精确选用 `L0 物理刘海` / `L1 .floatingGlass` / `L2 .shell` / `L3 .card` / `L4 .inset`，严禁玻璃叠玻璃、严禁卡片套卡片（见第 2 节）。
3. **控件必须限宽与对齐**：宽容器内的下拉选与分段 Tabs 严禁无上限拉伸，设置表单行一律右对齐齐边（见第 5 节）。
4. **让布局自己说话**：避免堆砌冗余副标题、重复提示语和解释性小字；同一界面元素不重复表达两次。
5. **机检优先，白名单显式审计**：所有红线规则由 `scripts/check-jade-ui-standard.py` 与单元测试自动拦截；确需例外（如依赖外置 `@FocusState` 焦点转移或浮窗命中区上报）必须在脚本白名单登记文件、行/符号与技术原因。

---

## 2. 五层表面层级与合法嵌套规范（Surface Hierarchy · ADR-015）

所有主窗、设置窗、浮窗与插件页面必须在以下五个光学层级中按职责选型，不得跨层混用或循环嵌套：

```mermaid
flowchart TB
    L0["L0 物理刘海纯黑层 · #000000（NotchIslandShape + DormantGoldRimPalette）"]
    L1["L1 液态玻璃浮层 · .floatingGlass / JadeFloatingBar / JadeIconGroup / JadeMenu / JadePopover"]
    L2["L2 玉壳主栏层 · .jadeSurface(.shell, radius: 21)"]
    L3["L3 羊脂内容卡层 · .jadeSurface(.card, radius: 15–18)"]
    L4["L4 内凹玉槽层 · .jadeSurface(.inset, radius: 9–15)"]
    L0 -. 仅顶边硬件融合 .- L1
    L1 --> L2
    L2 --> L3
    L3 --> L4
    L2 --> L4
```

### 2.1 各层级职责与推荐参数

| 层级 | 代码 API | 标准圆角（pt） | 合法使用场景 | 严禁使用场景 |
|---|---|---|---|---|
| **L0 物理刘海层** | `NotchIslandShape` + `#000000` 实底 + `DormantGoldRimPalette` | 顶平底 `8` | 有刘海 MacBook 的织岛静默态/展开领口 | 严禁半透明折射玻璃、严禁浅色底块 |
| **L1 悬浮液态玻璃层** | `.jadeSurface(.floatingGlass, radius: 23)`、`JadeFloatingBar`、`JadeIconGroup`、`JadeMenuSurface`、`JadePopoverSurface` | 侧栏 `23`；浮条 `17–24`；胶囊全圆角 | 主窗左侧全高导航条（`skipTopLeftCornerFiligree: true`）、顶部悬浮工具图标组、底部多选批量操作浮岛、右键/命令菜单、锚定 Popover、织岛展开态 | **严禁放进 `.card` 或滚动列表中**；严禁玻璃叠玻璃（`.floatingGlass` 内再放 `.floatingGlass`） |
| **L2 玉壳主栏层** | `.jadeSurface(.shell, radius: 21)` | **`20–22`**（新页面统一推荐 **`21`**） | 悬浮在 `JadeWallpaper` 上的各工作区大栏（设置导航栏、设置主内容栏、外观预览栏、织台/剪贴板/截图/织流分栏壳层、设计系统主壳层） | 严禁在 `.shell` 内再嵌套 `.shell` |
| **L3 羊脂内容卡层** | `.jadeSurface(.card, radius: 15–18)` | 设置组卡 **`16`**；大展卡 **`18`**；素材/列表卡 `15–17` | 设置分组卡片、剪贴板历史条目卡、织台素材卡、织流节点/预设卡、工具箱任务卡、独立浮窗卡（金纬检索胶囊） | **严禁 `.card` 内嵌套 `.card`**（例如把折叠组或子表单再套一层 `.card`） |
| **L4 内凹玉槽层** | `.jadeSurface(.inset, radius: 9–15)` | 紧凑行/输入 `9–12`；大画布/预览槽 `14–18` | `.card` 内部的子容器与分组槽：勾选网格、权限/隐私状态条、排除应用/正则子行、`JadeFoundationDisclosure` 槽、`JadeTextField`/`JadeTextArea`、检验报告卡、截图/素材预览画布 | 不可替代外层 `.shell` 直接浮于壁纸上作为独立大栏 |

### 2.2 合法嵌套矩阵

| 外层 \ 内层 | `.floatingGlass` | `.shell` | `.card` | `.inset` |
|---|:---:|:---:|:---:|:---:|
| **`JadeWallpaper`（窗口底）** | 合法（侧栏/浮岛） | 合法（主分栏） | 仅独立轻量浮层 | 禁止 |
| **`.floatingGlass`** | **禁止（玻璃叠玻璃）** | 禁止 | 禁止 | 仅内部选态胶囊/搜索槽 |
| **`.shell`** | 仅悬浮在滚动区外的浮条 | **禁止** | 合法（内容组卡/列表项） | 合法（画布/预览/摘要条） |
| **`.card`** | **禁止** | **禁止** | **禁止（卡片套卡片）** | 合法（子分组/输入框/折叠项） |
| **`.inset`** | **禁止** | **禁止** | **禁止** | 仅极少数嵌套输入（优先扁平化） |

### 2.3 同心圆角与滚动裁剪铁律

1. **同心圆角**：满足 $R_{\text{outer}} \approx R_{\text{inner}} + \text{Padding}$。例如 `.shell(21)` 内边距 `18 pt` 放 `.card(16)`；`.card(16)` 内边距 `14 pt` 放 `.inset(10–12)`。
2. **`.shell` 内部滚动严禁上溢顶栏**：
   - `JadeSurfaceModifier` 已在 `.shell` 分支对内容施加 `.clipShape(shape)`（在 `.background`/`.overlay` 之前，确保截断溢出内容同时保留外阴影与玉丝描边）。
   - 凡带顶栏标题的 `.shell` 页面（如 `SettingsPanelShell`、`PluginSettingsHostView`、`DesignSystemSettingsPage`），**必须**将标题栏固定在 `ScrollView` 外部，下方紧接玉雕分隔线 `JadeDivider(opacity: 0.22)`，且 `ScrollView` 显式声明 `.scrollClipDisabled(false)` + `.clipped()`。

---

## 3. 令牌、材质与字体规范（Tokens & Materials）

业务视图（`App/`、`Plugins/`）**严禁硬编码十六进制色值、原生 `Color.blue / .red / .green / .gray` 或随意字体大小**（纯装饰微缩示意图除外），一律调用以下单一真源：

- **色彩令牌（[JadeTokens.swift](../../WeavePivot/DesignSystem/Jade/JadeTokens.swift)）**：
  - 文字三级：`JadePalette.ink`（正文与表单项标签）、`JadePalette.secondaryInk`（说明与次级文字）、`JadePalette.muted`（时间戳、版本号、计数、弱元数据）；跨青玉与黑金共用的组件一律通过 `JadePalette.ink(for: surfacePalette)` / `secondaryInk(for:)` / `muted(for:)` 解析。
  - **鎏金墨玉双肤唯一真源（`JadeObsidianPalette` & `JadeObsidianSculptedSurface`）**：织岛 / 金纬 / 黑金微件（`jadeSurfacePalette == .obsidianGold`）严禁在各视图文件私自拷贝 `Color(red:...)` 定义香槟金与暖灰，必须统一读取 `JadeObsidianPalette.*`、嵌套凹槽调用 `.jadeObsidianWell(...)`，交互控件优先直接复用核心 `JadeButton(size: .compact/.micro)`、`JadePill`、`JadeSegmentedControl`、`JadeCircleButton`、`JadeIconButton`、`JadeSlider`、`JadeBadge`、`JadeTagPill`、`JadeStatusPill`、`JadeDropdown`（上述控件均已原生响应 `@Environment(\.jadeSurfacePalette)` 并以「精雕轻玉感」渲染）。
  - 强调与状态色优先通过 `JadeMaterial` 语义映射，彻底禁止使用历史废弃荧光绿 `#27E684`。
- **九大玉石材质语义（[JadeMaterials.swift](../../WeavePivot/DesignSystem/Jade/JadeMaterials.swift)）**：
  - `.muttonFatWhite`（羊脂白玉）：默认卡片、按钮底、下拉触发器、开关圆珠。
  - `.celadonJade`（冰种青玉）：柔和选中态、常驻能力标签、中性徽标。
  - `.imperialEmerald`（帝王绿翡翠）：默认主强调色、已授权/成功状态、开启态开关与勾选框。
  - `.blueWater`（晴水蓝玉）：链接、可选权限/能力标签、信息提示。
  - `.amberHoney`（黄沁蜜玉）：告警横幅、未授权/缺失/降级提醒、压缩包、收藏星标。
  - `.cinnabarRed`（朱砂红玉）：错误/失败图标、PDF 徽章、破坏性确认、关于页品牌印章。
  - `.roseHibiscus` / `.lavenderViolet` / `.obsidianInk`：主题玉色选项与深色徽标。
- **字体阶梯（`JadeTypography`）**：
  - 页面大标题 `.panelTitle`（21 Semibold）、分区标题 `.sectionHeader`（17 Semibold）、表单行/列表项标签 `.label`（15.5 Regular）、按钮 `.control` / `.controlCompact`、说明 `.caption` / `.captionMedium`、微标 `.micro`、代码与 Bundle ID `.code`；所有数字/计数/体积/时长必须加 `.monospacedDigit()`。
- **动效（`JadeMotion`）与布局常量（`JadeLayout`）**：
  - 动效必须经 `JadeMotion.resolve(..., reduceMotion: reduceMotion)` 解析，严禁在业务视图手写无 `Reduce Motion` 降级的 `.spring` 或空闲无限循环动画。

---

## 4. SwiftUI 原生组件 → Jade 自定义组件强制映射表

在 `WeavePivot/App/` 与 `WeavePivot/Plugins/` 中编写任何界面时，**必须按此表选用自定义组件**：

| 业务需求 | 严禁直接使用的原生写法 | 必须使用的 Jade 自定义组件 | 备注与适用场景 |
|---|---|---|---|
| **水平/垂直分隔线** | `Divider()`、`Rectangle().frame(height: 1)`、业务页中的 `JadeDivider(style: .hairline)` | **`JadeDivider()`**（默认 `.filigree` 玉雕「盘长织结印」，常用 `opacity: 0.22`） | `.hairline` 仅允许用于 `< 40 pt` 极窄工具条竖隔线（如 `18 pt`）或组件图鉴演示项 |
| **开关（即时生效）** | `Toggle(...)` 无样式 或 `.toggleStyle(.switch)` | `Toggle(...)` + **`.toggleStyle(.jadeSwitch)`**（设置页行复用 `SettingsToggleCardRow`） | 开关单独右对齐时必须带 `.labelsHidden()` 且保留可朗读标题 |
| **复选框 / 多选** | `Toggle(...)` 默认样式 | `Toggle(...)` + **`.toggleStyle(.jadeCheckbox)`** / `JadeScopeCheckbox` / `JadeCheckBadge` | 三态全选使用 `JadeScopeCheckbox` |
| **主/次/轻/危险按钮** | 裸 `Button(...)` / `.buttonStyle(.borderedProminent)` | **`JadePill`** / **`JadeButton`** / **`JadeBusyAction`** | 常规操作胶囊用 `JadePill`（`emphasis: .soft / .prominent / .regular`）；异步耗时防重提交用 `JadeBusyAction` |
| **图标按钮与按钮组** | 裸 `Button { Image(...) }` | **`JadeIconButton`**（支持 `.small` 24pt / `.regular` 29pt / `.large` 38pt）、**`JadeCircleButton`**、**`JadeIconGroup`** | 相邻工具栏图标按钮必须包在 `JadeIconGroup` 中 |
| **内联文字动作** | 裸 `Button("...")` / `Link` | **`JadeInlineAction`** | 如「前往隐私设置」「在 Finder 中显示」 |
| **列表/侧栏/弹层可选行** | 手写 `Button` + `JadeSelectionLozenge` | **`JadeSelectableRow`** | 侧栏导航、场景织席弹层、排除应用选择器列表一律复用 |
| **下拉单选** | `Picker(...).pickerStyle(.menu)`、`Menu` | **`JadeDropdown`**（短选项，必设 `fixedWidth` 或 `maxWidth`）；**`JadeChoicePicker`**（长列表/可搜索/按 ID 绑定） | 设置页一律复用 `SettingsDropdownRow` |
| **命令下拉菜单** | 原生 `Menu` | **`JadeCommandMenu`** + `JadeMenuEntry` | 如「暂停记录 ▾」「清空历史 ▾」「添加步骤 ▾」 |
| **分段选择 / Tabs 导航** | `Picker(...).pickerStyle(.segmented)` | **`JadeSegmentedControl`**（宽容器必设 `maxWidth`） / `JadeStableSegments` | 设置页选项复用 `SettingsSegmentedRow`；页面 Tabs 放 `SettingsPanelShell` 的 `headerTrailing` |
| **单行 / 多行文本输入** | 裸 `TextField` / `TextEditor` | **`JadeTextField`** / **`JadeTextArea`** / `JadeFoundationEditor` | 支持内置清空按钮、等宽字体、焦点环与玉槽外观 |
| **搜索框** | 裸 `TextField` / `.searchable` | **`WeaveSearchField`** / **`ShellWorkspaceSearchField`** | 主窗顶栏用 `ShellWorkspaceSearchField`，局部搜索用 `WeaveSearchField` 或 `JadeTextField(icon: .search)` |
| **滑块 / 精准数值** | 裸 `Slider` / `Stepper` | **`JadeSlider`** / **`JadePreciseNumber`** | 如压缩质量 20%–100% |
| **折叠高级设置组** | `DisclosureGroup` | **`JadeFoundationDisclosure`** | 严禁在折叠组内再套一层 `.card` |
| **分区标题** | 裸 `Text` + 手绘竖条/横线 | **`JadeSectionHeader(title, showsRule: true)`** | 卡片内紧凑副标题用 `showsRule: false` |
| **加载指示 / 骨架屏** | `ProgressView()` | **`JadeSpinner`** / **`JadeLoadingPlaceholder`** / **`JadeSkeleton`** / **`TaskProgressRow`** | 不确定加载用 `JadeSpinner`；列表/预览预占位用 `JadeSkeleton` |
| **图标** | `Image(systemName:)`、借用无关 `JadeIconName` 凑数或同工具组重复图标 | **`JadeIcon(name:style:)`** / **`JadeGlyph`** / `JadeFolderGlyph` / `JadeFileBadge` / `JadeArchiveBadge` | **缺图必生（`JUI-15`）**：若 `JadeIconName` 无语义准确匹配的图标，必须用 `.agents/skills/jade-icons` 生成专属动态青玉图标并跑过 `python3 scripts/wp.py icons`（`verify_jade_icons.py`）；严禁拿无关图标替代或在同工具栏/枚举内重复复用。仅 `NSMenu` / `NSStatusItem` AppKit 桥接层允许通过 `WeaveIcons.system` 调用 SF Symbols |
| **悬停提示 Tooltip** | `.help("...")` | **`.jadeTooltip("...")`** / **`JadeHelpPopover`** | 禁用系统默认迟缓黄/灰 `.help()` 气泡 |
| **状态/提示横幅与轻提示** | 手写 `RoundedRectangle` 告警条 | **`JadeActionBanner`**（支持带按钮或纯提示无按钮）、**`JadeToastPresenter.shared.show(...)`**、**`JadeTransientNotice`** | 数据库降级、权限提醒等持久条一律用 `JadeActionBanner` |
| **标签 / 计数 / 状态徽标** | 手写 `Capsule()` + `Text` | **`JadeTagPill`** / **`JadeBadge`** / **`JadeStatusPill`** / **`StatusBadge`** / **`WeaveKeycapBadge`** | 状态必须「图标 + 文字」双编码，不可仅靠颜色 |
| **小圆点 / 状态灯 / 指示珠** | 裸 `Circle().fill(...).frame(width: ..., height: ...)` | **`JadeBead`**（`WeavePivot/DesignSystem/Jade/JadeBead.swift`） | 支持 `JadeMaterial` / 环境主题色 / 任意语义 `Color`、`4–28+ pt` 尺寸与 `.static` / `.breathing`（GPU 隔离呼吸动效，自动适配 `Reduce Motion` 与 `Reduce Transparency`）；`JadeColorSwatch` 与 `JadeStatusPill` 均基于 `JadeBead` 构建 |
| **弹窗 / 确认框 / 浮层** | `.alert(...)` / `.confirmationDialog(...)` / 原生 `.popover(...)` | **`JadeAlertDialog`**（非破坏性提示）、**`ConfirmSheet`**（破坏性确认）、**`JadeSheetContainer`** / **`JadeEditSheet`** / **`JadeQuickPreviewSheet`**、**`.jadePopover(...)`** | 破坏性清理必须使用 `ConfirmSheet` 并默认安全聚焦「取消」且明示保护外部原件 |
| **空状态 / 权限引导 / 键值详情** | 手写占位 `VStack` | **`EmptyStateView`** / **`PermissionExplainer`** / **`JadeDetailRow`** | 空状态仅可在此层按规范叠加低对比度东方留白纹理 |

---

## 5. 控件宽度、对齐与分隔线细则（Layout & Sizing Standard）

### 5.1 下拉选与分段 Tabs 宽度规范

宽页面（如设置内容区约 `700–780 pt`、工具箱卡片约 `500 pt`）内，**严禁**让 `JadeDropdown` 或 `JadeSegmentedControl` 沿 `.infinity` 横向无限拉宽：

| 控件与使用位置 | 宽度约束规则 | 推荐值（pt） | 对齐方式 |
|---|---|---|---|
| **工具栏筛选下拉**（织台 / 剪贴板 / 截图 / 织流） | `JadeDropdown(..., fixedWidth:)` | `94–150` | 工具栏左起紧凑排列 |
| **设置页单选下拉**（`SettingsDropdownRow`） | `JadeDropdown(..., maxWidth:)` | 默认 **`210`**；含长英文项（如外观金线风格）**`224`** | `[左标签] [Spacer(minLength: 12)] [右对齐下拉]` |
| **设置页分段选项**（`SettingsSegmentedRow`） | `JadeSegmentedControl(..., maxWidth:)` | 2 项默认 **`276`**；3 短项（小/中/大）**`224`** | `[左标签] [Spacer(minLength: 12)] [右对齐分段]` |
| **页面顶栏 2–3 项 Tabs**（如设置 → 插件） | 置于 `SettingsPanelShell` 的 `headerTrailing`，设 `maxWidth` | **`236–260`** | 固定顶栏右侧对齐，与标题同行 |
| **页面顶栏 4 项带图标 Tabs**（如设计系统） | 置于顶栏右侧，设 `maxWidth` | **`440`** | 宽屏右对齐，窄屏左对齐且保持 `maxWidth: 440` |
| **窄侧栏 / 检查器顶部 2 项切换**（容器宽 `≤ 260 pt`） | 允许默认 `.fill`（`maxWidth: nil`） | 随栏宽自适应（约 `170–260`） | 充满窄栏 |
| **卡片内 3 项格式切换**（如工具箱 PNG/JPEG/WebP） | `JadeSegmentedControl(..., maxWidth:)` | **`260`** | 左对齐或行尾右对齐，禁止撑满 `500+ pt` |
| **设置页文本输入行**（声明式 `.text`） | `JadeTextField(...).frame(maxWidth:)` | **`260`** | `[左标签] [Spacer(minLength: 12)] [右对齐输入框]` |

### 5.2 分隔线选用铁律

- **默认一律使用 `JadeDivider()` / `JadeDivider(opacity: 0.22)`（`.filigree` 玉雕「盘长织结印」）**：适用于固定顶栏下方、侧栏分组间、设置卡片内各行/区块间。
- **`.hairline` 仅限两类极窄特例**：① 高度 `< 40 pt` 的工具栏竖向微隔线（如 `GalleryComponentLibrary` 中 `18 pt` 竖线，不足以绘制菱节结）；② 设计系统图鉴中专门展示 `.hairline` 变体的样例行。

### 5.3 设置页结构标准（ADR-022）

1. 所有非插件设置页统一使用 `SettingsPanelShell(icon:title:headerTrailing:content:)`；所有活跃插件设置页统一经 `PluginSettingsHostView` 承载（声明式 Schema 优先，复杂内置插件方可使用 `.builtInCustom` 逃生舱）。
2. 设置卡片内单行控件优先直接复用 `SettingsToggleCardRow`、`SettingsDropdownRow`、`SettingsSegmentedRow`，确保标签色（`JadePalette.ink`）、行距（`12 pt`）、内边距（`14 pt`）、圆角（`16 pt`）与右缘基准线全应用 100% 统一。
3. 同一卡片中，开关、下拉、分段、动作胶囊、命令菜单的**右侧边缘必须完全对齐**。

### 5.4 按钮语义层级铁律（`JadePill` / `JadeButton` 统一矩阵）

所有胶囊按钮与表单动作按钮必须严格按语义选用变体，严禁将「关闭/取消」标为主按钮，严禁给非切换按钮写 `selected: true`，也严禁手写 `emphasis: .prominent, material: .cinnabarRed` 替代破坏性变体：

| 语义角色 | `JadePill` 写法 | `JadeButton` 写法 | 使用场景 | 铁律 |
| :--- | :--- | :--- | :--- | :--- |
| **主操作（Primary CTA）** | `emphasis: .prominent` | `variant: .primary` | 保存、确认、导出、运行、开始录制、下载更新、同意安装 | 每个弹窗/面板/工具栏**最多 1 枚**；严禁用 `selected: true` 充当动作主按钮（`selected:` 仅限切换/筛选态） |
| **次操作（Secondary）** | `emphasis: .regular`（默认） | `variant: .secondary` | 取消、关闭、稍后、导入/导出辅助操作、次级并行动作 | 所有弹窗与内联确认条的「取消 / 关闭」统一使用 `.regular` 并绑定 `.keyboardShortcut(.cancelAction)` |
| **轻量工具（Quiet / Soft）** | `emphasis: .soft` | `variant: .quiet` | 复制、在访达显示、插入占位符、卡片/工具栏内高频轻操作 | 不用于破坏性操作，也不用于弹窗主确认或取消 |
| **破坏性入口（Destructive Entry）** | `emphasis: .destructiveSoft` | — | 清空、重置为默认、卸载、撤销授权、解散工作集（触发二次确认或清空草稿） | 淡朱砂材质，与普通 `.soft` 工具清晰区分但不喧宾夺主 |
| **破坏性终审（Destructive Confirm）** | `emphasis: .destructive` | `variant: .destructive` | 确认删除、确认卸载、确认撤销、确认重置、确认解散 | 实心朱砂红玉凸面，仅用于二段确认态或 `ConfirmSheet` 最终执行按钮；相邻取消键保持 `.regular` |

---

## 6. 弹窗、反馈、无障碍与性能验收清单

合入任何 UI 变更前，必须逐项核验：

1. **反馈分流**：成功即时回执用 `JadeToastPresenter`（不抢焦点）；持续告警/降级用 `JadeActionBanner`；非破坏性决策用 `JadeAlertDialog`；破坏性清理用 `ConfirmSheet`（安全焦点默认在「取消」并明示保护外部原文件）。
2. **双语零截断**：必须在简体中文与英文下同时核验所有受限宽度控件（`JadeDropdown`、`JadeSegmentedControl`、`JadePill`），禁止英文被裁成无意义省略号。
3. **无障碍四维检查**：
   - `accessibilityReduceTransparency` / `jadeForceOpaqueFallback`：玻璃层退化为高对比实底且描边清晰，装饰底纹自动隐藏；
   - `colorSchemeContrast == .increased`：焦点环与文字对比度达标；
   - `accessibilityReduceMotion`：全部动画通过 `JadeMotion.resolve` 降级，零持续循环动画；
   - 全键盘焦点与 VoiceOver：交互控件均具备准确 `accessibilityLabel` / `accessibilityValue` / `.isSelected`。
4. **零空闲开销**：静止界面不得存在常驻动画定时器或空闲渲染循环（`--smoke` 空转第 3 样本 CPU 须接近 `0%`）。
5. **非破坏性 & 零隐私泄露**：UI 层绝不触发静默 TCC 权限弹窗（仅在用户主动点击授权/开启按钮时触发），不打印用户剪贴板/截图正文至日志。

---

## 7. 自动化合规门禁与白名单机制

本标准不是纸面约定，已接入两层自动检查：

1. **本地 / CI 快速扫描脚本**：
   ```bash
   python3 scripts/check-jade-ui-standard.py
   ```
   全量扫描 `WeavePivot/App/`、`WeavePivot/Plugins/` 与 `WeavePivot/WeaveKernel/StageHosts/`，自动检测并拦截：
   - 禁用原生原语：`Divider()`、`ProgressView()`、`DisclosureGroup(`、`Picker(`、`Slider(`、`.alert(`、`.confirmationDialog(`、`.help(`、`Image(systemName:)`；
   - 未绑定 `.jadeSwitch` / `.jadeCheckbox` 样式的 `Toggle(`（或使用系统 `.toggleStyle(.switch)`）；
   - 业务页误用 `JadeDivider(style: .hairline)`；
   - 业务页使用原始 `TextField(` / `TextEditor(`（显式白名单外）；
   - 设置页（`WeavePivot/App/Settings/`）内未指定 `fixedWidth:` 或 `maxWidth:` 的 `JadeDropdown(` / `JadeSegmentedControl(`；
   - 废弃荧光绿 `#27E684` 与在 `.card` 旁直接叠加原生 `.glassEffect(`；
   - **`JUI-15`（缺图必生与图标唯一性门禁）**：同一功能枚举 `JadeIconName` 映射或工具栏图标阵列中出现重复图标、以及常见语义错借（如旋转用 `.refresh`、模糊用 `.mistVeil`、聚光灯用 `.lightbulbHint`、放大镜用 `.search`、直线用 `.minus`、像素标尺用 `.crop`、二维码用 `.grid`、抠图用 `.crop`/`.sketchGem`、压缩代码用 `.compressImage`）时直接阻断，强制提示使用 `.agents/skills/jade-icons` 生成专属图标。
2. **Xcode 单元测试自动门禁**：
   - `JadeDesignSystemAndIconsTests.testProductionViewsComplyWithJadeUIStandard` 在每次 `xcodebuild test` 时自动校验上述规则，确保任何 PR 或 AI 协作变更在不合规时**直接红灯失败**。
3. **白名单审批纪律**：
   - 仅当存在明确平台机制限制（如外置 `@FocusState` 焦点转移演示、悬浮面板自定义几何命中区、或 AppKit 系统菜单/状态栏图标桥接）时，方可登记豁免，并在代码注释与脚本白名单中写明原因。
