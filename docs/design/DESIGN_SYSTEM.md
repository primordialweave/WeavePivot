# 织枢 WeavePivot — 设计系统与液态青玉视觉规范 V2.0 正式定稿

> **文档版本**：V2.1 正式定稿（同步 Brand V3 与 122 枚动态玉器图标） · **最后更新**：2026-11-29 · **目标系统**：macOS 26.0+（Tahoe 及以上）
> **核心语言**：温润青玉 × 原生液态玻璃（Liquid Celadon Glass）
> **权威声明**：本文件定义全应用统一的色彩令牌、macOS 26+ Liquid Glass 材质分层铁律、字体排版、同心圆角栅格、组件契约与动效参数；彻底覆盖早期概念海报（已归档至 Git 历史）中的非标准色值与冲突参数。具体 SwiftUI 编码落地、60+ `Jade*` 自定义组件强制替换表、五层 `.jadeSurface` 合法嵌套矩阵、控件限宽细则与自动化机检门禁见配套标准 [JADE_UI_STANDARD.md](JADE_UI_STANDARD.md)。

---

## 1. 核心设计原则（Design Principles）

1. **原生一等公民（Mac-Native First）**：遵循 macOS 26 人机界面指南（HIG），用原生光学折射、动态字体与标准交互手势打造浑然天成的系统级质感，绝不做跨平台套壳风格。
2. **温润青玉，拒绝荧光（Warm Celadon, Never Neon）**：取意宋代龙泉粉青与梅子青釉色，柔和内敛；**彻底废弃早期概念图中的刺眼高饱和荧光绿（`#27E684`）**，不在界面大面积铺设发光绿雾。
3. **液态玻璃克制分层（Layered Liquid Glass）**：严守 Apple Liquid Glass 铁律——液态玻璃仅服务于**悬浮导航栏、工具胶囊与瞬态浮层**；密集内容画布保持温润清晰实底，物理刘海静默区严守纯粹光学黑。
4. **雅致留白，装饰退后（Clarity Over Ornament）**：山水、竹影、织纹与宣纸肌理仅用于空状态、欢迎横幅与极低对比度边界修饰，绝不侵入高频阅读列表降低正文对比度。
5. **全场景无障碍与可逆动效（Accessible & Interruptible）**：一切动效可随时打断，全面适配深浅色、「降低透明度」、「减少动态效果」、「增加对比度」、全键盘与 VoiceOver。

---

## 2. 色彩体系与双外观语义令牌（Semantic Color Tokens）

业务视图（`Features/*`）严禁硬编码十六进制色值，必须统一通过 `DesignSystem` 语义令牌调用，并自动响应浅色（Light）与深色（Dark）系统外观。

### 2.1 品牌青玉与语义色板（消除原型图色值冲突）

> **冲突修复说明**：早期概念图 `原型 1.png` / `原型 2.png` 将第三品牌色标为荧光绿 `#27E684`，且中性色边框/次要文字存在 `#CBD1D6` vs `#C8D1D6`、`#6B7B78` vs `#607B78` 混写。现正式定稿如下表：

| 语义令牌名（Token） | 浅色模式（Light） | 深色模式（Dark） | 降低透明度/高对比兜底 | 核心用途与无障碍约束 |
|---|---|---|---|---|
| `color.jade.primary` | `#67D0B1` | `#5AC4A5` | `#2F7E6A` / `#7CE0C2` | 品牌主强调色、主按钮底色、激活指示点 |
| `color.jade.hover` | `#4FB08E` | `#74DAC0` | `#256B59` / `#8EEAD0` | 悬停高亮态、可交互青玉控件过渡色 |
| `color.jade.deep` | `#29705E` | `#A8EBD8` | `#173F35` / `#C6F5E7` | 浅底深色图标/强调文字（2026-11-25 裁决由 `#2F7E6A` 微调至 `#29705E`，全浅色表面 ≥ 5.12:1；深色模式下转为清透浅玉字色，保证 ≥4.5:1 对比度） |
| `color.jade.glassTint` | `#67D0B1` (α 10%) | `#4FB08E` (α 14%) | `color.surface.panelSubtle` + `1pt color.border.soft` | 赋予 Liquid Glass 悬浮面板极克制的温润青玉光泽；降低透明度/高对比下以实色面板与边框替代 |
| `color.surface.canvas` | `#F7FAF8` | `#111716` | `#FFFFFF` / `#0D1211` | 主窗口底层内容画布背景（非玻璃实底，保证阅读清晰） |
| `color.surface.card` | `#FFFFFF` | `#1A2321` | `#FFFFFF` / `#1E2826` | 织台素材卡片、剪贴板列表项承载底色 |
| `color.surface.panelSubtle` | `#E6F2EE` | `#1F2D2A` | `#DCECE7` / `#263733` | 内嵌分组面板、筛选背景槽、详情侧栏底色 |
| `color.surface.notchPure` | `#000000` | `#000000` | `#000000` | **织岛贴合刘海静默态专用纯光学黑（严禁半透明或染色）** |
| `color.border.soft` | `#C8D1D6` | `#2D3D39` | `#8A9995` / `#526863` | 卡片描边、区域弱分隔线（1pt 物理发丝线） |
| `color.border.jadeFocus` | `#4FB08E` | `#67D0B1` | 系统键盘焦点环色 | 键盘聚焦外环（2pt 描边 + 外扩偏移）、拖拽有效命中高亮 |
| `color.text.primary` | `#1F2D2A` | `#EDF6F0` | `#000000` / `#FFFFFF` | 一级标题与核心正文（与留白背景安全区色值完全对齐） |
| `color.text.inkAccent` | `#173F35` | `#D4EFE6` | `#0E2922` / `#FFFFFF` | 欢迎页/空状态雅致墨玉标题字色 |
| `color.text.secondary` | `#4F6966` | `#94ACA8` | `#3D524F` / `#C2D6D2` | 次要说明、时间戳、字节/字数统计信息（2026-11-25 裁决由 `#607B78` 微调至 `#4F6966`，全浅色表面 ≥ 5.16:1） |
| `color.state.success` | `#34C759` | `#30D158` | 配合 `checkmark.circle` | 任务完成、复制成功提示 |
| `color.state.warning` | `#FFB400` | `#FFD60A` | 配合 `exclamationmark.triangle` | 权限未授、快捷键冲突、源文件移动提示 |
| `color.state.error` | `#FF5F56` | `#FF6961` | 配合错误图标与文案 | 任务失败、非法格式拒绝、破坏性操作警示 |
| `color.state.info` | `#6BA7FF` | `#70B0FF` | 配合信息徽标 | 提示标签、链接类型角标 |
| `color.accent.seal` | `#C83E37` | `#D9534C` | 仅装饰印章使用 | 品牌朱砂印点缀色（仅限关于页与品牌横幅，禁用于错误按钮） |

> **铁律**：绝不允许仅靠颜色表达业务状态——所有选中、暂停、告警、成功、失败状态必须同时携带明确的 **SF Symbols 图标变化、形状边框或文字标签**。

---

## 3. macOS 26+ 液态玻璃（Liquid Glass）分层材质规范（ADR-015）

织枢充分利用 macOS 26 原生 `glassEffect(_:in:)`、`GlassEffectContainer`（SwiftUI）与 `NSGlassEffectView`、`NSGlassEffectContainerView`（AppKit），并严格划分为四个光学层级：

```mermaid
flowchart TB
    L0["第 0 层：物理刘海静默层 — 纯光学黑 #000000（严禁折射玻璃）"]
    L1["第 1 层：悬浮导航与瞬态控制层 — 原生 Liquid Glass + 青玉微染"]
    L2["第 2 层：高密度内容承载层 — 温润实心/微透语义画布（严禁玻璃叠玻璃）"]
    L3["第 3 层：东方意境肌理层 — 宣纸/玉纹/山水留白（仅限空状态与欢迎区）"]
    L0 --> L1 --> L2 --> L3
```

1. **第 0 层 · 物理刘海融合层（Notch Obsidian-Celadon Fusion Layer）**
   - 在有刘海 MacBook 上，物理刘海在浅色与深色系统外观下均为纯黑硬件；因此织岛**全部六个状态均直接锚定屏幕最顶边（零间隙融合）**：顶部摄像头领口区固定为 `#000000` 纯光学黑（配顶部内凹肩部圆角 `NotchIslandShape`），展开面板主体由顶部 `#000000` 平滑渐融至深曜青玉液态玻璃（`rgba(11, 23, 20, 0.91)` + 动态背景折射与青玉高光描边），严禁把有刘海屏织岛做成刘海下方断开的白色悬浮块。仅在无刘海外接屏降级胶囊（`detachedCapsule`）上随系统切换浅/深色玻璃。
2. **第 1 层 · 悬浮导航与瞬态控制层（Liquid Glass Layer）**
   - **适用范围**：① 主窗口左侧悬浮导航栏（`NavigationSplitView`）；② 织台/剪贴板顶部悬浮筛选与搜索胶囊条；③ 织台底部多选批量操作浮岛；④ 织岛展开态（`compact` / `expanded` / `result` / `error`）面板与内部快捷磁贴；⑤ 区域截图完成后的悬浮预览工具条。
   - **工程实现准则**：
     - 同一工具条内相邻的多个玻璃胶囊/按钮必须包裹在同一个 `GlassEffectContainer(spacing: 12)`（或 `NSGlassEffectContainerView`）中，实现原生流体融合形变并减少渲染通道开销；
     - 织岛状态切换采用 `glassEffectID(_:in:)` 驱动连贯的几何过渡；
     - 若直接使用 AppKit `NSGlassEffectView`，注意 `.style = .regular` 为 macOS 26.0+ 可用，而 `.effectIsInteractive` 须包裹在 `if #available(macOS 27.0, *)` 条件内。
3. **第 2 层 · 高密度内容承载层（Content Canvas Layer）**
   - 织台网格卡片（`AssetTile`）、剪贴板多行列表、代码预览框、设置表单项一律使用 `color.surface.card` / `color.surface.canvas` 清晰表面，**禁止在每个列表行或素材卡片上叠加 `glassEffect`**，确保连续阅读一小时眼睛不疲劳、滚动帧率稳定满帧。
4. **第 3 层 · 东方意境肌理层（Eastern Texture Layer）**
   - 宣纸、玉纹与山水留白仅用于空状态与欢迎区，使用纪律见第 6.2 节。
5. **横切全部层级 · 降低透明度无障碍自动降级（Accessibility Fallback）**
   - 监听 `@Environment(\.accessibilityReduceTransparency)` 与 `NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency`；仅开启「降低透明度」（未开「增加对比度」）时，**仅玻璃层退化为高对比度实心背景（`color.surface.panelSubtle` + `1pt color.border.soft`）**，常规实底文字与卡片保持标准对比度（2026-11-25 裁决）。高对比色值列仅在「增加对比度」开启时启用。

---

## 4. 字体与排版规范（Typography · 修复原型字阶分歧）

> **冲突修复说明**：`原型 1.png` 采用 `28 / 20 / 16 / 14 / 12` 五级字阶，而 `原型 2.png` 曾出现 `28 / 22 / 18 / 16 / 14 / 12` 六级分歧。现统一以更符合 macOS 桌面信息密度的 **六级标准语义字阶** 为准。

- **字体族**：中文调用系统原生 **苹方-简（PingFang SC）**，西文与数字调用系统原生 **SF Pro**，代码片段调用 **SF Mono**；所有计数器、文件大小、百分比进度与时间戳强制启用**等宽数字（`.monospacedDigit()`）**，防止数值跳动引起布局抖动。
- **严禁内嵌字体文件**：应用包内不打包任何第三方 `.ttf`/`.otf`/`.ttc`；品牌横幅与关于页中的书法/衬线字标（Noto Serif CJK SC + EB Garamond）仅以已转曲 SVG 矢量图形加载。

| 排版令牌（Token） | 字号 / 行高（pt） | 字重（Weight） | 典型应用场景 |
|---|---|---|---|
| `typography.pageTitle` | `28 / 36` | Semibold | 主窗口模块大标题（如「织台 Weave Desk」欢迎态） |
| `typography.sectionTitle` | `20 / 28` | Semibold | 分区主标题、设置分组标题、空状态主标题 |
| `typography.cardTitle` | `16 / 24` | Medium | 素材卡片主标题、流程步骤名称、弹窗标题 |
| `typography.body` | `14 / 22` | Regular | 剪贴板正文摘要、织台文本卡片内容、常规表单说明 |
| `typography.caption` | `12 / 18` | Regular | 时间戳、文件体积、分辨率、辅助提示文案 |
| `typography.compactLabel` | `11 / 16` | Medium | 织岛轻量栏标签、分类计数徽标、快捷键角标（如 `⇧⌘V`） |
| `typography.codeSnippet` | `12.5 / 19` | Regular (SF Mono) | 代码类剪贴板与文本素材卡片预览 |

---

## 5. 空间栅格、窗口尺寸与同心圆角系统（Layout & Concentric Geometry）

### 5.1 4pt 基准间距阶梯（Spacing Scale）
严禁在业务视图中编写 `13pt`、`19pt` 等随意魔法常数，统一使用以下阶梯：
- `spacing.xxs` = **4 pt**（图标与紧凑角标内距）
- `spacing.xs` = **8 pt**（织岛单行内边距、紧凑胶囊间距）
- `spacing.sm` = **12 pt**（卡片内部元素间距、工具条按钮间距）
- `spacing.md` = **16 pt**（网格卡片标准间距、常规面板内边距）
- `spacing.lg` = **24 pt**（主窗口内容区标准外边距、分组间距）
- `spacing.xl` = **32 pt**（空状态留白与大章节视觉呼吸区）

### 5.2 同心圆角规范（Concentric Corner Radii）
契合 macOS 26 Liquid Glass 圆润几何特征，外层容器与内层控件必须满足 **`R_outer = R_inner + Padding`** 的同心圆角关系，避免尖锐错位：
- `radius.xs` = **8 pt**（紧凑按钮、小标签、织岛静默底边圆角）
- `radius.sm` = **12 pt**（输入搜索框、二级操作磁贴、缩略图内框）
- `radius.md` = **16 pt**（织台标准素材卡片 `AssetTile`、剪贴板详情卡）
- `radius.lg` = **24 pt**（织岛展开态液态玻璃面板、底部悬浮批量操作岛、模态确认面板；2026-11-25 自 `22–24 pt` 裁决锁定 `24 pt`）
- `radius.pill` = **Capsule（全胶囊）**（顶部筛选胶囊、织岛无刘海降级胶囊、轻量状态条）

### 5.3 标准窗口与点击热区规格
- **织枢主窗口**：默认推荐 **1280 × 800 pt**，最小限制 **1024 × 640 pt**；左侧悬浮导航栏宽 **220–240 pt**。
- **织岛悬浮面板**：六态尺寸以 [WEAVE_ISLAND_SPEC.md](WEAVE_ISLAND_SPEC.md) 第 3 节为唯一基准（`compact` 约 `460 × 70 pt`，`expanded` 宽约 `520 pt`、高 `220–290 pt` 自适应并受屏幕安全区裁剪）。
- **指针点击热区**：紧凑工具栏按钮热区 **≥ 28 × 28 pt**，主操作磁贴热区 **≥ 36 × 36 pt**。

---

## 6. 图标与东方纹样/材质双轨使用规范

### 6.1 图标双轨体系（协调系统原生与品牌辨识度）
1. **标准操作一律采用系统 SF Symbols（30 项核心映射）**：复制、粘贴、搜索、固定、删除、框选、导出、在 Finder 显示等通用动作统一通过 `WeaveIcons.system(preferred, fallback:)` 加载，保持与系统字重一致的线条粗细。
2. **核心领域入口采用 8 枚织枢专属模板图标（`WeavePivotFeatureIcons.xcassets`）**：
   - `wp-icon-island-hub`（织岛）、`wp-icon-weave-desk`（织台）、`wp-icon-weave-flow`（织流 V0.2）、`wp-icon-quick-collect`（收入织台）、`wp-icon-capture-to-desk`（截图入台）、`wp-icon-clipboard-to-flow`（送入织流 V0.2）、`wp-icon-flow-presets`（织流预设 V0.2）、`wp-icon-flow-results`（织流结果 V0.2）。
   - 统一 `24×24 pt` 画布、`1.65` 描边、单色 Template 渲染模式，自动跟随系统语义前景色。
3. **菜单栏专属模板（Brand V3）**：固定采用 Brand V3 交付的 `icon-weavepivot-menu-bar-template.svg`（`20 × 18 pt`，纯闭合 `fill-rule="evenodd"` C4 四方云结无遮罩矢量），确保在 macOS 浅/深/透明菜单栏与小尺寸 Retina 屏下清晰锐利。
4. **代码驱动动态青玉图标体系（`JadeIconSystem`）**：`WeavePivot/DesignSystem/Jade/` 内置 122 枚可着色、可交互的矢量玉器图标（含 Brand V3 `.brand` 四方青玉云结与香槟金菱枢），可在「设置 → 设计系统 → 图标」实时检视。

### 6.2 东方纹样与无缝材质克制叠加规范
仓库 `design/assets/` 已交付的东方纹样（平织、斜织、如意云、卷云边、平水纹、回水环、玉线角、织结分隔）与无缝材质（玉石细纹、宣纸纤维、微噪声）及三套主题背景（山水留白、竹影、青瓷釉面）必须遵守以下纪律：
- **仅限空状态、引导欢迎页与面板分隔点缀**：严禁在盛满素材卡片的织台列表或剪贴板滚动区底部铺设山水大图；
- **按原尺寸平铺，严禁拉伸变形**：无缝材质以 `256×256 pt`（`@2x` 对应 `512×512 px`）双向平铺，同一容器最多叠加一层微噪声；
- **辅助功能联动**：所有装饰图层必须标记 `.accessibilityHidden(true)` 与 `.allowsHitTesting(false)`；开启「增加对比度」或「降低透明度」时自动隐藏背景装饰纹理。

---

## 7. 标准动效系统（Motion System · ADR-012 / MOTION_STANDARD V2.0）

> **强制编码细则**：`JadeMotion` 感知弹簧令牌（`hover / interactive / selection / page / enter / sheet / exit / spatial / weftReveal / weftDismiss`）、A2 浮窗承载（`JadeFloatingSurfaceCarrier`）、金纬自休眠 `CADisplayLink` 钟摆与全仓自动化机检门禁（`MOT-01..07`）详见正式标准 [MOTION_STANDARD.md](MOTION_STANDARD.md)。

所有界面过渡均采用平台原生可打断感知弹簧（`Spring(duration:bounce:)` · 品格「灵动轻弹」），**严禁任何空闲无限循环动画（Idle Looping）**，**拖拽进行中严禁触发布局重排动画**。

| 动效令牌（Token） | 基准时长 | 感知弹簧曲线（V2.0） | 减少动态效果（Reduce Motion）替代行为 |
|---|---|---|---|
| `motion.hoverWake` | **150 ms** | `spring(duration: 0.15, bounce: 0.08)` | 瞬时切换边框/微标可见性（0 ms） |
| `motion.compactExpand` | **240 ms** | `spring(duration: 0.24, bounce: 0.18)` | `100 ms` 纯不透明度淡入，无尺寸弹跳 |
| `motion.fullExpand` | **300 ms** | `spring(duration: 0.30, bounce: 0.16)` | `120 ms` 纯不透明度切换 |
| `motion.collapse` | **200 ms** | `spring(duration: 0.20, bounce: 0.0)`（临界阻尼） | `80 ms` 线性淡出 |
| `motion.completionHold` | **600 ms** | 静态驻留后接 `collapse` | 保持相同可读驻留时长后直接淡出 |

---

## 8. 十二大核心原生组件契约（DesignSystem Component Inventory）

`WeavePivot/DesignSystem/` 模块须逐步提供以下可复用、状态完备的原生 SwiftUI 组件：

| 组件名称 | 核心变体与状态契约 | Liquid Glass 层级归属 |
|---|---|---|
| `JadeButton` | `primary` / `secondary` / `quiet` / `destructive`；支持 `enabled`、`disabled`、`loading`、键盘焦点环；每个面板仅允许一个 `primary` 主按钮 | 位于工具栏时采用 `.glass` / `.glassProminent`，位于实底表单时采用标准青玉填充 |
| `FilterChipBar` | 胶囊筛选组（如「全部 24 · 图片 8 · 文本 6」），含选中勾选或底色填充 + 数字徽标 | 第 1 层：`GlassEffectContainer` 胶囊组 |
| `WeaveSearchField` | 支持 `empty` / `focused` / `hasQuery`（一键清空） / `noResults`；内置 `150ms` 查询防抖与 `⌘F` 焦点绑定 | 第 1 层：悬浮搜索胶囊 |
| `AssetTile` | 统一素材卡片（`image` / `text` / `file` / `link`），含 `default`、`hover`、`selected`（复选勾 + 边框）、`dragSource`、`missingSource`（源文件缺失告警） | 第 2 层：`color.surface.card` 清晰实底卡片 |
| `ClipRow` | 剪贴板列表项，展示类型图标、高可读内容摘要、相对时间、固定图钉（Pin）与快捷操作悬停条 | 第 2 层：高可读列表表面 |
| `BatchActionBar` | 织台底部多选悬浮操作岛（显示已选数量、复制、导出、固定、移除） | 第 1 层：底部悬浮 Liquid Glass 胶囊岛 |
| `IslandActionTile` | 织岛展开面板内的紧凑快捷磁贴（图标 + 简短中文标签 + 可选快捷键提示） | 第 1 层：织岛内部玻璃子磁贴 |
| `TaskProgressRow` | 支持确定进度（`0...1` 等宽百分比）与不确定进度、可取消按钮及失败重试入口 | 嵌入织岛或状态浮层 |
| `StatusBadge` | 语义状态胶囊（运行中 / 已暂停 / 已完成 / 需授权 / 源文件缺失），强制「图标 + 文字」双编码 | 轻量内联徽标 |
| `EmptyStateView` | 空状态组件（可选叠加低对比度东方纹样/竹影留白 + 简明引导文案 + 单一行动按钮） | 第 2/3 层：画布留白区 |
| `PermissionExplainer` | 权限引导卡片：清晰解释「为何需要权限 → 访问何种数据 → 请求授权 / 跳转系统设置 / 重试」 | 实底高可读说明卡 |
| `ConfirmSheet` | 破坏性操作确认面板（如「清空全部剪贴板历史」），明确说明清理范围且注明「不会删除外部原始文件」 | 原生 macOS Sheet |

---

## 9. 多语言文案与视觉验收门禁

1. **文案克制、表意精准**：按钮采用动宾短语（「收入织台」、「清空历史」、「重新定位文件…」），杜绝含糊的「确定/是/否」和生硬机翻。
2. **双语排版弹性**：所有水平胶囊与磁贴须同时在简体中文（紧凑）与英文（词长约长 30%–50%）下测试截断与换行，严禁写死窄宽度导致英文被裁成 `...`。
3. **真机截图对比验收**：任何 UI 组件合入前，必须在真实 macOS 26+ 设备上分别检查 **浅色 / 深色 / 降低透明度 / 增加对比度** 四种组合，绝不允许拿 AI 生成的概念海报代替运行态截图作为验收证据。
