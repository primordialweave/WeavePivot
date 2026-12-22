# 织枢器物美学与精密组件统一规范（Horology & Song Celadon Instrument Standard）

> **核心理念**：**「器物即控件，形变即状态（Object is Control, Deformation is State）」**——同一个瑞士制表厂 × 同一个龙泉官窑烧制的不同器物。
> **适用范围**：织枢（WeavePivot）全部内置与未来新增插件的 **织岛四尺寸 Bento（`1×1 · 2×1 · 1×2 · 2×2`）**、**刘海独立舱室（`State 01 ↔ State 02`）**、**菜单栏控制中心（`ADR-039`）** 以及 **菜单栏独立下拉浮窗**。

---

## 1. 唯一真理源架构（`WeavePivot/DesignSystem/Horology/`）

**严禁**任何新插件或新控件私自复制 `*InstrumentStyle`、`*ObsidianChassis`、`*CeladonSurface`、`*CornerScrew` 或 `*JewelBearing`。所有共性材质、外壳与精密标准件必须统一引用 `WeaveDesignSystem` 下的 `Horology/` 唯一真理源：

| 层级 | 文件 | 唯一职责 |
| :--- | :--- | :--- |
| **L1 · 唯一色标（SSOT）** | `Horology/JadeInstrumentPalette.swift` | 锁死 **鎏金玄曜（Obsidian Gold，适配 3 档 `IslandSurfaceStyle`）** 与 **宋瓷青玉（Song Celadon Light 龙泉冰青 / Dark 玄墨青玉）**，提供唯一 5 阶香槟金（`goldCream`～`goldBronzeShadow`）与 3 色宝石（翡翠 / 琥珀 / 朱砂） |
| **L2 · 4 枚统一容器壳** | `Horology/JadeInstrumentShells.swift` | `JadeInstrumentObsidianShell`（Bento `20 pt` / 45° CNC 倒角 / 独立舱双金跑道）、`JadeInstrumentCeladonShell`（控制中心 & 菜单栏下拉厚边双倒角宋瓷壳，支持任意 `InsettableShape`）、`JadeInstrumentRecessedWell`（铣槽凹腔）、`JadeInstrumentMistShutter`（百叶 / 光圈 / 双开装甲 3 套迷雾闭闸） |
| **L3 · 7 枚精密标准件** | `Horology/JadeInstrumentAtoms.swift` | `JadeInstrumentScrew`（沉头一字栓）、`JadeInstrumentJewel`（次表面散射宝石轴承）、`JadeInstrumentKnurledWheel`（三纹滚花表冠/滚轮 + 车削表颈）、`JadeInstrumentBrassLatch`（实体黄铜滑闩）、`JadeInstrumentVernierSwitch`（多档游标卡槽 + 毫米尺）、`JadeInstrumentBezelRing`（48/60 刻双阶表圈）、`JadeInstrumentCounterweightSlider`（全控制中心统一滚花配重滑轨） |
| **L4 · 系统微件与通用瓷砖** | `Components/JadeControlCenterPrimitives.swift`、`Components/JadeControlCenterBespokeTiles.swift` | 统一全控制中心 `JadeControlTileButton`、`JadeControlSliderTile`、`JadeControlCardContainer` 与系统高频微件 `JadeSystemControlInstrumentTile`（`mistShield` 机械光圈锁印、`themeToggle` 日月翻印仪） |

---

## 2. 不可逾越的视觉与几何契约

1. **控制中心 `1×1` 瓷砖铁律（全站绝对统一）**：
   - 所有控制中心 `1×1`（`ControlCenterTileSize.small1x1`）控件——无论是系统按钮、插件动作、开关、知微、敛星还是未来任何新插件——**一律采用 `64 × 64 pt` 纯正圆形（`Circle()`）厚边宋瓷青玉壳，内部严禁放置任何文字说明标签**。
   - 完整名称与实时状态通过 `.jadeTooltip(...)`、`.accessibilityLabel(...)` 与 `.accessibilityValue(...)` 呈现；开关激活态由香槟金外环、器物形变或 6 点钟方向翡翠/琥珀/朱砂微珠直观表达。
2. **双表面材质映射**：
   - **织岛 Bento 与刘海独立舱**：统一使用 `JadeInstrumentPalette.obsidianGold(islandSurfaceStyle:reduceTransparency:)` 与 `JadeInstrumentObsidianShell`（Bento 外圆角 `20 pt`，满出血自绘机身；独立舱外框必须挂载于 `.background { ... }`，严禁与内容 `VStack` 并列置于 `ZStack` 导致动态高度被撑死）。
   - **菜单栏控制中心与独立菜单栏下拉**：统一使用 `JadeInstrumentPalette.celadon(colorScheme:reduceTransparency:)` 与 `JadeInstrumentCeladonShell`（浅色「龙泉冰青」/ 深色「玄墨青玉」自适应；严禁在控制中心新建旧版 `.muttonFatWhite` 羊脂白按钮或卡片）。
3. **光学与性能红线（零妥协）**：
   - **亮色/彩色径向光晕严禁向 `Color.clear` 渐变**：`Color.clear` 底层为 `rgba(0,0,0,0)`，在宋瓷青玉表面会产生灰暗色带；终点必须采用**同色相 `0.0` 透明度**（如 `Color.white.opacity(0.0)`、`palette.emeraldMid.opacity(0.0)`）。
   - **严禁 `.shadow(.inner)`、`.repeatForever`、`TimelineView`、空闲 `Timer`**：所有器物静息态严格 `0%` CPU；凹槽阴影视深通过顶沿梯度悬挑影与双描边矢量实现。
   - **迷雾护盾即物理闭闸**：敏感控制中心卡片与下拉浮窗在 `isMistRedacted == true` 时必须展示机械闭闸形变（复用 `JadeInstrumentMistShutter` 或专属光圈/百叶/装甲闸），同时模型侧 100% 清空隐私数据。

---

## 3. 新插件接入速查清单（Onboarding Checklist）

1. **尺寸**：织岛优先完整支持 `[.small1x1, .wide2x1, .tall1x2, .canvas2x2]`，控制中心 `1×1` 严格圆形无字、`2×1` 胶囊、`4×1` 配重滑轨、`2×2`/`4×2` 宋瓷青玉卡。
2. **外壳**：织岛 Bento/独立舱直接调用 `JadeInstrumentObsidianShell`，控制中心卡片与菜单栏下拉直接调用 `JadeInstrumentCeladonShell`。
3. **机构**：聚焦该插件独有的核心器物隐喻与双态形变（如唱臂、刻笔、月相、司辰、星门），螺丝/宝石/滚花/滑轨/游标直接拼装 `Horology/` 标准件。
4. **验收**：提交 2× Retina 视觉校对样张（含浅/深双色宋瓷与玄曜黑金），并通过 53 条工程规范（含 `HOR-01..04`）、中英双语 `*.xcstrings` 校验与 `swift build && swift test`。

---

## 4. 自动化静态门禁（`HOR-01..04`）与双轨体系红线

全仓库已彻底删除 `#if DEBUG || WEAVE_DEV_UI` 旧版 `Weave*` 兼容层，仅保留两套正统 UI 体系：**`Jade*`（主应用/Hub/设置）** 与 **`Horology/` `JadeInstrument*`（织岛/独立舱/控制中心/菜单栏下拉）**。由 `scripts/check-engineering-standards.py`（共 `53` 条规则）自动强制阻断任何违规：

| 规则 | 检测目标 | 零妥协约束 |
| :--- | :--- | :--- |
| **`HOR-01`** | 禁止在 `Horology/` 外私造器物底壳/螺栓 | 禁止声明 `*ObsidianChassis`、`*CeladonGlassSurface`、`*CeladonSurface`、`*CornerScrew`；仅白名单放行阶段 2 已审计的 6 份轻量薄委托外观文件，且同步锁死其不得重新引入本地 `Canvas` / `LinearGradient` / `RadialGradient` |
| **`HOR-02`** | 禁止在器物渐变中使用 `.clear` / `Color.clear` | `Horology/` 及全部器物面板、控制中心微件与织岛 Bento 的 `RadialGradient` / `LinearGradient` / `AngularGradient` 中 **0 白名单** 严禁出现 `.clear`，统一采用同色相 `.opacity(0.0)` |
| **`HOR-03`** | 禁止控制中心与器物视图回退旧羊脂白 | `JadeControlCenter*`、`ShellControlCenter*`、`Horology/` 及全部器物视图严禁引用 `.muttonFatWhite` |
| **`HOR-04`** | 禁止回潮已删除的旧 `Weave*` 兼容层符号 | 全仓源码与 `Tests/` 严禁引用已删除的 `WeaveGlassSurface*`、`WeaveColorToken`、`WeaveSpacing`、`WeaveRadius`、`WeaveTypography`、`WeaveKeycapBadge`、`WeaveSearchField`、`AssetTile`、`ClipRow`、`EmptyStateView`、`IslandActionTile`、`FilterChipBar`、`BatchActionBar`、`WeaveIcons.system(` 等历史兼容层符号 |
