# 织枢 WeavePivot — 全局动效与交互统一规范（Motion & Interaction Standard V3.3）

> **文档状态**：正式强制标准（V3.3 · Single Master Deck Timeline, Analytical $C^1$ Retargeting & Honest Rendering Boundaries） · **最后更新**：2026-12-19 · **目标平台**：macOS 26.0+（120 Hz ProMotion）
> **上位权威**：[AGENTS.md](../../AGENTS.md) · [DECISIONS.md（ADR-012 / ADR-015 / ADR-019 / ADR-021 / ADR-024 / ADR-029 / ADR-030）](../decisions/DECISIONS.md) · [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md)
> **代码单一真源**：[JadeTokens.swift（`JadeMotion`）](../../WeavePivot/DesignSystem/Jade/JadeTokens.swift) · [WeaveMetricTokens.swift（`WeaveMotion`）](../../WeavePivot/DesignSystem/Tokens/WeaveMetricTokens.swift) · [WeaveMotionBridge.swift（`IslandMotion`）](../../WeavePivot/DesignSystem/Tokens/WeaveMotionBridge.swift) · [JadeCardChoreography.swift（`JadeCardChoreography` / `JadeStageChoreography` / `JadeGlidingSelectionRail` / `JadeThumbnailImageView`）](../../WeavePivot/DesignSystem/Jade/JadeCardChoreography.swift) · [JadeDragPhysics.swift](../../WeavePivot/DesignSystem/Jade/JadeDragPhysics.swift) · [JadeFloatingSurfaceCarrier.swift](../../WeavePivot/DesignSystem/Jade/JadeFloatingSurfaceCarrier.swift) · [JadeWarmTabDeck.swift](../../WeavePivot/DesignSystem/Jade/JadeWarmTabDeck.swift) · [JadeWindowPortal.swift](../../WeavePivot/DesignSystem/Jade/JadeWindowPortal.swift) · [JadeGridListMorph.swift](../../WeavePivot/DesignSystem/Jade/JadeGridListMorph.swift) · [JadeTransitions.swift](../../WeavePivot/DesignSystem/Jade/JadeTransitions.swift) · [MotionVelocityTracker.swift](../../WeavePivot/WeaveKernel/Utilities/MotionVelocityTracker.swift) · [WeftPendulumPhysics.swift](../../WeavePivot/WeaveKernel/StageHosts/WeftPendulumPhysics.swift) · [JadeAcousticService.swift](../../WeavePivot/WeaveServices/JadeAcousticService.swift)
> **自动化门禁**：[scripts/check-engineering-standards.py](../../scripts/check-engineering-standards.py)（`MOT-01..12`）与 `EngineeringStandardsComplianceTests`

---

## 1. 第一性原理总纲、五问门禁与四级「频次 × 空间」动效宪法

> **总纲：「工具区像 Linear / Raycast 一样快到无感，签名物理区像 Apple Dynamic Island / iOS 一样鲜活有生命，全站任何界面变化都能回答——从哪来、到哪去、能不能中途改主意。」**

基于 Apple HIG（Motion）、WWDC18（Designing Fluid Interfaces）、WWDC23（Animate with Springs）、WWDC25（Liquid Glass）以及桌面效率标杆（SOOTY / Linear / Raycast / Alcove / Bike Outliner / Family）的工程共识，**丝滑 = 120 Hz GPU 稳定不掉帧 × 空间连续性（零重排 FLIP / 共享元素） × 克制缓动 × $C^1$ 可打断**。任何新增或修改动效必须先通过 **五问决策门禁**：
1. **Q1 频次**：用户每天触发 > 100 次吗？是 → **Tier 0（`0 ms`）**，立即结束。
2. **Q2 空间因果**：它是否解释了「从哪来、到哪去、是什么物理状态」？否 → **不加动画，瞬切**。
3. **Q3 身份延续**：变化前后是同一批数据元素吗？是 → 走**零重排 GPU FLIP / 跨窗 Portal / 方向性切页**，严禁用整表淡出淡入冒充布局动画，且严禁 `if/else` 销毁重建常驻图标/视图身份。
4. **Q4 中途可打断**：动画进行至任意进度反向或改目标时，位置与速度是否 $C^1$ 连续重定向、绝不排队锁输入？否 → **先改实现，不许上线**。
5. **Q5 120 Hz 性能预算**：是否全程走 WindowServer GPU 合成（零 `Layout` 每帧插值、零 `.frame` 纵轨重排、零空白缩略图格、空转 `< 0.1%` CPU）？否 → **先修性能或降级，绝不带卡顿上线**。

### 四级动效宪法（Tier 0 ～ Tier 3）

| 层级 | 交互频次 / 定位 | 数学模型与时长上限 | 弹性 `bounce` | 适用场景（织枢全站） |
|---|---|---|---|---|
| **Tier 0：瞬时零阻尼（Instant）** | 100+ 次/天，键鼠高频操作 | **`0 ms`**（`nil`）；滚动期间由 `JadeScrollActivity` 全局锁定 0 动画 | **`0.0`** | 键盘方向键切换列表/网格选中、剪贴板/织台/设置页/图标库滚动期间卡片 hover、右键上下文菜单**出现**、工具栏热 Tooltip 相邻切换、搜索框实时过滤、热键即时触发命令 |
| **Tier 1：克制微反馈（Tactile Micro）** | 几十次/天，控件操作确认 | **`100–160 ms`**；仅驱动 GPU 属性（`opacity / transform / tint`） | **`0.0`**（仅开关拨片与常规按钮回弹允许 `≤ 0.08`） | 常规按钮按压缩放（`0.97`，**弹出层/菜单锚点按钮禁用缩放，仅微变亮度**）、`JadeToggle` / 复选框、分段控件 GPU `.offset` 滑块、非滚动期悬停微亮 |
| **Tier 2：结构与浮层过渡（Structural Surface）** | 偶发，空间切换与浮层进出 | 入场 **`170–220 ms`** · 退场 **`120–150 ms`**（退场恒快于入场） | **`0.0`**（严格临界阻尼，绝不过冲） | 主窗口侧栏 Tab 切换（`JadeWarmTabDeck` 零重建热槽）、顶部织岛**舱室切换**（6 槽预热常驻 + 轻量 GPU 视差微移，零 `NSHostingView` resize）、按钮触发的下拉菜单/Popover（从锚点方向展开）、Toast / Banner、右键菜单**淡出** |
| **Tier 3：签名物理层（Signature Hero Physics）** | 品牌核心仪式感 & 连续直觉手势 | **`240–380 ms`** 或按需自休眠 120 Hz 物理积分器；完整 $C^1$ 速度继承、随时可打断 | **`0.10–0.18`**（收起/回归一律归零 **`0.0`**） | **① 金纬挂条**（120 Hz 阻尼摆锤 + 自由落体取下 + 丝线展开/收起）<br>**② 类 iPhone 窗口开合 Portal**（`JadeWindowPortalCoordinator`：展开 `360 ms / 0.14`，回归 `250 ms / 0.0`）<br>**③ 顶部织岛刘海形变与悟空伴侣**（静默 ↔ 紧凑 ↔ 展开连续形变 + 悟空 120 Hz 物理眼神/姿态）<br>**④ 主题日夜切换圆环扩散**（`380 ms / 0.0`） |

---

## 2. 统一四级语义令牌矩阵（单一真源）

### 2.1 `JadeMotion` 唯一权威令牌（`JadeTokens.swift`）

全仓生产代码统一经由 `JadeMotion` 派发，以 `Spring(duration:bounce:)` 为唯一数学语言（彻底禁止 `.easeIn` 与旧式 `.spring(response:dampingFraction:)`）。

| 语义令牌（V3.0） | 兼容别名 | 层级 | 感知参数（`Spring(duration:bounce:)`） | 适用场景 | `Reduce Motion` 替代 |
|---|---|---|---|---|---|
| `JadeMotion.instant` | — | Tier 0 | `nil`（`0 ms`） | 右键菜单出现、热 Tooltip 切换、方向键列表选中、滚动期 hover | `nil` |
| `JadeMotion.micro` | `JadeMotion.hover` | Tier 1 | `110 ms` · `bounce: 0.0` | 非滚动期按钮/卡片/图标微亮、列表行悬停、工具栏态变 | `nil` |
| `JadeMotion.tactile` | `JadeMotion.interactive` | Tier 1 | `150 ms` · `bounce: 0.08` | 开关拨动、复选框、按钮按压回弹、轻触确认 | `nil` |
| `JadeMotion.selection` / `JadeMotion.selectionFrame` | — | Tier 1 | `160 ms` · `bounce: 0.0` | 分段控件 GPU `.offset` 滑块、全站 `JadeGlidingSelectionRail` 单框跟随（严禁过冲与纵轨 `.frame` 重排） | `nil` |
| `JadeMotion.thumbnailReveal` | — | Tier 1 | `110 ms` · `bounce: 0.0` | `JadeThumbnailImageView` 静止态异步缩略图交叉显影（快速滚动/缓存命中强制 `0 ms`，永不出现空白格） | `nil` |
| `JadeMotion.deckSwitch` / `deckEnterSpring` | `JadeMotion.page` | Tier 2 | `170 ms` · `bounce: 0.0`（退场 `deckExitSpring = 105 ms`，入场错峰 `deckEnterDelay = 16 ms`） | `JadeWarmTabDeck` 主窗与设置页唯一主切页配方（`.layeredDepthDissolve()`）；旧 `pageEnterSpring/pageExitSpring` 仅保留作 `.verticalSharedAxis` 兼容别名 | `nil` |
| `JadeMotion.surfaceEnter` | `JadeMotion.enter` / `JadeMotion.sheet` | Tier 2 | `200 ms` · `bounce: 0.0` | 按钮触发 Popover、下拉菜单、Toast、Banner、浮条入场 | `.identity` |
| `JadeMotion.surfaceExit` | `JadeMotion.exit` | Tier 2 | `135 ms` · `bounce: 0.0` | 非对称快速退场（比入场快 ~33%，右键菜单淡出、浮层收起） | `nil` |
| `JadeMotion.spatial` | — | Tier 2–3 | `240 ms` · `bounce: 0.0` | 侧栏展开/收起（持久化图标身份 + 文字先淡出防截断闪烁）、抽屉、多选浮岛 | `nil` |
| `JadeMotion.layoutFlight(distance:)` | — | Tier 2 | `clamp(190 + d·0.28, 200, 310) ms` · `bounce: 0.0` | `JadeCardChoreographyCoordinator` 零重排 GPU FLIP（筛选/排序/标签/离散宽度跳变），保留闭式 $C^1$ 中途打断 | `nil` |
| `JadeMotion.heroPage` | — | Tier 2 | `240 ms` · `bounce: 0.0` | `AssetBundlePreview` 方向性前后翻页（`directionalPageTransition`，AppKit/ScrollView 宿主锁 `animatesScale: false`） | `.opacity` |
| `JadeMotion.dragLift` / `dragReorder` / `dragSettle` / `dragReturn` | — | Tier 1–2 | `140 / 170 / 220(0.10) / 260 ms` | 全站双模拖拽全生命周期（`JadeDragPhysics.swift`） | `nil` |
| `JadeMotion.Hero.weftReveal` | `JadeMotion.weftReveal` | Tier 3 | `340 ms` · `bounce: 0.16` | 金纬悬带丝线展开下落（品牌签名物理，完整保留） | `nil` |
| `JadeMotion.Hero.weftDismiss` | `JadeMotion.weftDismiss` | Tier 3 | `170 ms` · `bounce: 0.0` | 金纬悬带干脆收回 | `nil` |
| `JadeMotion.Hero.portalOpen` | `JadeMotion.portalOpen` | Tier 3 | `360 ms` · `bounce: 0.14` | 类 iPhone 窗口展开 Portal（品牌签名物理，完整保留） | `nil` |
| `JadeMotion.Hero.portalClose` | `JadeMotion.portalClose` | Tier 3 | `250 ms` · `bounce: 0.0` | 类 iPhone 窗口回归锚点 Portal（临界阻尼零抖动） | `nil` |
| `JadeMotion.Hero.themeReveal` | `JadeMotion.themeReveal` | Tier 3 | `380 ms` · `bounce: 0.0` | 源锚点日夜主题圆环扩散 | `nil` |

### 2.2 用户偏好单层收口规则（严禁双倍率叠加）

- **全局动效节律 `MotionRhythm`（`.spring` / `.snappy` / `.reduced`）** 是全局唯一节奏缩放倍率源；
- **织岛动效性格 `IslandMotionStyle`（`.fluidSpring` / `.snappy` / `.inkCalm` / `.followSystem`）** 仅决定顶部织岛 Tier 3 形变的独立物理性格，**不再与 `MotionRhythm.snappy` 的时长倍率二次相乘**（仅当全局为 `.reduced` 或系统开启 `accessibilityReduceMotion` 时全局静音降级）。由此彻底消除「改一处不知道最终跑几毫秒」的倍率叠加问题。

### 2.3 `WeaveMotion` 与 `IslandMotion` 收口映射

| 领域令牌 | V3.0 参数 | 层级与职责 | `Reduce Motion` 替代 |
|---|---|---|---|
| `WeaveMotion.hoverWake` | `110 ms` · `bounce: 0.0` | Tier 1 织岛悬停唤醒 | `0 ms`（`nil`） |
| `WeaveMotion.compactExpand` | `240 ms` · `bounce: 0.14` | Tier 3 织岛紧凑展开（支持 $C^1$ 速度注入） | `100 ms` 线性透明 |
| `WeaveMotion.fullExpand` | `300 ms` · `bounce: 0.14` | Tier 3 织岛完整展开（支持 $C^1$ 速度注入） | `120 ms` 线性透明 |
| `WeaveMotion.collapse` | `190 ms` · `bounce: 0.0` | Tier 3 织岛临界阻尼收合（支持 $C^1$ 速度注入） | `80 ms` 线性淡出 |
| `WeaveMotion.completionHold` | `600 ms` 静态驻留 | 完成后短暂回执再接 `collapse` | 保持 `600 ms` 驻留后淡出 |
| `IslandMotion.compartmentSwitch` | `190 ms` · `bounce: 0.0` | Tier 2 织岛舱室切换（严格无过冲，支持手势 $C^1$ 速度注入） | `90 ms` 线性透明 |
| `IslandMotion.interactiveFollow` | `120 ms` · `bounce: 0.0` | 拖拽橡皮筋与横向 Scrubbing 紧致跟手 | `nil` |

### 2.4 主窗与设置页切页单一主时间轴（V3.3 强制口径）

为消除「感知时长 vs 透明时长 vs CA 静止时长 vs 槽位回收时钟」混用导致的设计/代码/验收漂移，主窗（`ShellHubView`）与设置页（`ShellSettingsView`）统一采用单一配方 **`JadeWarmTabTransitionStyle.layeredDepthDissolve()`**（缩放 `0.992 ↔ 1.0`，零整页平移），四类时钟明确拆分如下：

| 时钟维度 | 入场（Incoming） | 退场（Outgoing） | 代码真源 / 说明 |
|---|---:|---:|---|
| **感知弹簧时长（Perceptual `Spring.duration`）** | **`170 ms`**（`+ 16 ms` 起步错峰） | **`105 ms`**（`0 ms` 延迟） | `JadeMotion.deckEnterSpring` / `JadeMotion.deckExitSpring` / `JadeMotion.deckEnterDelay`（`bounce: 0.0`） |
| **透明度完成时长（Opacity `easeOut`）** | **`122 ms`**（`72%`） | **`89 ms`**（`85%`） | `JadeWarmTabDeck` `CABasicAnimation("opacity")`，确保旧页快速退清、零重影 |
| **Core Animation 估计静止时长（`settlingDuration`）** | **`~292 ms`** | **`~200 ms`** | `CASpringAnimation` 临界阻尼尾段收敛至 `< 0.1%` 误差的物理时钟 |
| **隐藏停泊回收时钟（Slot Park Clock）** | 立即解泊（`z = 2.0`） | **`121 ms`**（`105 + 16 ms`） | 仅在旧页透明至不可见后移至 `parkedHiddenOrigin`；`A→B→C` 连切时对仍在退场中的 `A` 降层至 `z = 0.0` 并加速淡出（`45–65 ms`）后再停泊，**严禁 1 帧硬切隐藏** |

#### 页面内部节奏与冷/热/输入来源规则
1. **三类激活生命周期（`JadeWarmTabActivationKind`）**：
   - **`initialMount`（窗口首次冷挂载）**：由外层窗口 Portal 承担入场，页内 `stageWave` 保持静止（不二次叠跑）。
   - **`coldSwitch`（首次切入该页或缓存淘汰后重建）**：主窗工作台与设置页标题/右侧预览可运行与主时间轴对齐的轻量入场。
   - **`warmReturn`（返回已缓存热槽）**：
     - **设置页**：严格克制，**仅运行外层 `.layeredDepthDissolve()`，不重播页内级联**（保持文字锐利与即切即用）；
     - **主窗口工作台（织台 / 剪贴板 / 百宝箱 / 织流 / 截图）**：保留 3 层轻涌现层次感，但 `JadeStageChoreography` 统一收紧至 **`185 ms / bounce 0.0`**、分层错峰 **`0 / 10 / 20 ms`**（总跨度 `~205 ms`，严格对齐主时间轴，不再拖尾至 `322 ms`）。
2. **输入来源分流（`JadeWarmTabNavigationCause`）**：
   - **鼠标点击 / 程序深链（`.pointerClick` / `.deepLink`）**：走标准 `.layeredDepthDissolve()` 切页与侧栏选中轨滑动；
   - **实时搜索定位 / 键盘连续方向键（`.search` / `.keyboard`）**：遵循 Tier 0 实时响应宪法，**禁用完整切页动画，采用 `0 ms` 瞬切**（侧栏选中轨亦同步关闭滑动动画）。

---

## 3. 全应用 8 大区域统一交互映射清单（按表施工，禁止自由发挥）

| 区域 | 统一规范行为 | 明确禁止事项 |
|---|---|---|
| **1. 顶部织岛（Weave Island）** | 外壳形变走 Tier 3 连续可打断弹簧；内部舱室切换走 Tier 2（`JadeWarmTabDeck` 6 槽预热常驻 + 轻量 GPU 视差微移，`bounce: 0`）；静默态恒守 `#000000` 纯光学黑（ADR-015）；悟空伴侣独立自休眠 `CADisplayLink`。 | 禁止 `GlassEffectContainer` 挂 `: Animatable`；禁止高频面板用 `ViewThatFits` 双重实例化；禁止热槽切 `NSView.isHidden`；禁止非编辑态回传 `GeometryReader` 坐标。 |
| **2. 金纬挂条（Golden Weft）** | **完整保留 Tier 3**：120 Hz 自休眠 2D 阻尼摆锤、拖拽/轻拂速度继承、取下自由落体刚体物理曲线（`WeftFreeFallSolver`）、丝线展开与收起。 | 静止超收敛阈值后必须立即 `invalidate()` `CADisplayLink`；卡片内禁 `.shadow(.inner)` 与滚动期 hover 动画。 |
| **3. 跨窗口开合（Window Portal）** | **完整保留 Tier 3**：独立窗口沿源锚点执行类 iPhone 展开 Portal（`360 ms / bounce 0.14`），关闭时临界阻尼精确回归源坐标（`250 ms / bounce 0.0`）。 | 禁止阻塞窗口交互；静止常规窗口必须保持 `isOpaque = true`。 |
| **4. 主壳层 & 侧栏导航** | 侧栏/分段/剪贴板 4 组筛选轨/设置/织流/百宝盒/截图轨/菜单/织岛搜索统一走纯 GPU `JadeGlidingSelectionRail`（Tier 1 `160 ms / bounce 0`，支持 `placement: .background / .overlay` 与键盘 `animatesChange: false` Tier 0 瞬切）；侧栏展开↔收起走 `JadeMotion.spatial` + 持久化 `JadeIcon` 单身份 + 文字防截断渐隐 + `JadeTransitionActivity` 预热避让；主窗切页走 `JadeWarmTabDeck` `.layeredDepthDissolve`。 | **全仓严禁 `matchedGeometryEffect`**（`MOT-10`）；禁止纵轨动画化 `.frame(width:height:)`；禁止 `if compact` 销毁重建侧栏图标；禁止切页重建重子树。 |
| **5. 高频列表与网格画布（织台 / 剪贴板 / 截图 / 设计系统图标页 / 设置页）** | 滚轮/触控板滚动期间由 `JadeScrollActivity.shared.applyHover(...)` 锁定 **Tier 0**；键盘上下键选中 **0 ms** 瞬切；筛选/排序/标签/离散扩列统一走 `JadeCardChoreographyCoordinator` 距离缩放零重排 GPU FLIP（`200–310 ms / bounce 0`，视口 `≤ 24` 项，闭式 $C^1$ 打断）；异步缩略图统一经 `JadeThumbnailImageView` 承载（青玉凹槽底永不空白，静止 `110 ms` 显影，滚动/缓存 `0 ms` 瞬换）；静态图标走 `JadeRestingIconCache`。 | **严禁自定义 `Layout` 每帧插值 `frame` 做 FLIP**（macOS 26 导致 46% 掉帧）；禁止卡片双层外阴影、`.shadow(.inner)`（`MOT-08`）、滚动逐项入场动画、空白/棋盘格缩略图占位。 |
| **6. 浮层（右键菜单 / 下拉 / Popover / Tooltip / Toast）** | **右键菜单**：**0 ms 瞬现（Tier 0）**，关闭时 `135 ms` 临界阻尼淡出（Tier 2）；<br>**按钮下拉 / Popover**：从锚点方向 `200 ms / bounce 0` 展开，`135 ms` 收起；<br>**Tooltip**：冷启动延迟 `340 ms` 淡入，同组热切换 **`0 ms` 瞬现无动画**；<br>**Toast**：`200 ms` 进入、`135 ms` 退出。 | **弹出层/菜单的锚点触发按钮禁用按压缩放（`scale: 1.0`）**，仅用微变亮度响应按压以保证浮层锚点零抖动；严禁玻璃叠玻璃（ADR-015）。 |
| **7. 工具箱与表单控件** | 统一 Tier 1（`110–160 ms`），除 `JadeToggle` 与常规按钮回弹允许 `bounce ≤ 0.08` 外全部 `bounce: 0.0`；数字变化必须带 `monospacedDigit` / `tabular-nums`。 | 禁止 `.easeIn`（启动发黏，违背速度感知）；禁止业务层硬编码裸 `.animation(.spring(duration: ...))`。 |
| **8. 无障碍与系统降级** | `accessibilityReduceMotion == true` 或 `MotionRhythm.reduced` 时：Tier 0/1 全部 `nil`（0 ms），Tier 2/3 全部降级为 `≤ 120 ms` 纯透明度交叉淡化（零位移、零缩放、零视差、零物理摇摆）；`accessibilityReduceTransparency` 自动退回青玉实底材质。 | 禁止仅靠动效传达关键状态。 |

---

## 4. 手势连续性、浮窗承载与自休眠物理契约

1. **`MotionVelocityTracker`（55 ms 滑窗速度估计与投射）**：
   - 保留最近 `55 ms` 触控板样本线性时间加权估计瞬时速度；
   - 抬指前停顿 `> 35 ms` 速度归零；`≤ 20 ms` 抬指微弱反向噪点忽略；
   - 投射公式 `projected = distance + (velocity / 1000) * r / (1 - r)`（`r = 0.992`），归一化速度夹紧 `[-14, 14]`。
2. **`JadeFloatingSurfaceCarrier`（A2 Render Server 浮窗承载）**：
   - 适用于 `JadePopover`、`JadeMenu`、`JadeToastPresenter`、`JadeTooltip`、`WeaveWeftZoomPanel`；
   - `NSPanel` 保持静态阴影留白与恒定 `alphaValue = 1`；进退场在解耦 `JadeFloatingStageView.animContainer.layer` 上通过 WindowServer GPU `CASpringAnimation`（支持 `animatedEntry: false` 的 0 ms 瞬现路径）完成，配合单调递增 `generation` 安全 `orderOut(nil)`。
3. **`JadeWarmTabDeck`（零重建 GPU 热槽切页与解析 $C^1$ 重定向）**：
   - 适用于主窗多 Tab、设置页与顶部织岛 6 舱室；热槽常驻 `CALayer.opacity` / `zPosition` 切换并支持空闲错峰预热（`prewarmKeys`），绝不通过 `NSView.isHidden` 切换导致图层重建；
   - **姿态连续（$C^0$）与速度连续（$C^1$）严格分离**：中途反向（如 `30% / 60%` `A→B→A`）不仅从 `layer.presentation()` 承接实时变换与透明度（$C^0$），还基于当前槽位记录的临界阻尼弹簧参数通过闭式导数公式计算瞬时缩放速度并归一化注入 `CASpringAnimation.initialVelocity`（$C^1$，夹紧 `[-12, 12]`）；手势跟手舱室则直接注入 `MotionVelocityTracker` 松手速度；
   - **快速连切（`A→B→C`）无硬切退场**：仍在退场中的更早旧槽 `A` 不会被 `settleImmediately` 瞬间抹黑，而是降层至 `zPosition = 0.0` 并沿当前可见透明度加速淡出至 `0.0` 后再移至离屏停泊区。
4. **`WeftPendulumSolver` + `WeftFreeFallSolver` + `WeftPendulumPhysics`（金纬自休眠物理）**：
   - 纯数学积分器驻留 `WeaveKernelCore`；共享 120 Hz `CADisplayLink` 按需唤醒、收敛即 `invalidate()` 归零 CPU；每卡独立 `@Observable` 通道与叶子 `.rotationEffect` 隔离，绝不触发正文 `body` 重算。

---

## 5. macOS 26 Render Server 强制渲染禁区（血泪踩坑固化）

1. **严禁 `Canvas(rendersAsynchronously: true)`（`MOT-01`）**：macOS 26/27 下导致 `DisplayList.append` 堆损坏。
2. **严禁空闲 `TimelineView` 与 `Timer.scheduledTimer` / `Timer.publish`（`MOT-02` / `MOT-03`）**。
3. **严禁业务层 `.repeatForever(`（`MOT-04`）** 与 **脱离 `JadeMotion.resolve` / `reduceMotion` 守卫的裸动画（`MOT-05`）**。
4. **严禁旧式 `.spring(response:dampingFraction:)`（`MOT-06`）**。
5. **严禁浮窗层 `NSAnimationContext` 动画循环与白名单外 `CADisplayLink`（`MOT-07`）**。
6. **严禁生产 UI 使用 `.shadow(.inner)`（`MOT-08`）**：macOS 26 上内阴影触发重型离屏高斯模糊，一律使用纯 GPU 多段渐变描边模拟雕刻凹槽。
7. **严禁在 `GlassEffectContainer` / 液态玻璃外壳结构体上声明 `: Animatable`（`MOT-09`）**：会导致每一帧重建玻璃子树与 `NSHostingView` 布局。
8. **严禁全仓生产代码使用 `.matchedGeometryEffect(`（`MOT-10`）**：macOS 26 上会触发 `133–172 ms` `CABackingStoreSynchronize` 卡顿，选中滑块改用纯 GPU `.offset`。
9. **严禁业务 UI 使用 `.easeIn(` 缓动（`MOT-11`）**：启动慢导致操作发黏，统一使用 `JadeMotion` 临界阻尼或 Tier 3 感知弹簧。
10. **严禁在高频热区面板（`WeaveKernel/StageHosts/`）使用 `ViewThatFits`（`MOT-12`）**：`ViewThatFits` 会双倍实例化重型子视图，改用确定性宽度算术判断。
11. **高频列表/网格卡片 hover 必须经 `JadeScrollActivity.shared.applyHover(...)` 门控**，且禁止对 `.shadow(radius:)` 做动画插值。

---

## 6. 实测基线与卡顿根因诊断（2026-12-17 LaunchServices 基准）

以下数据由 `open -n -W .build/AppDerivedData/Build/Products/Debug/WeavePivot.app --args --motion-bench`（含 `13a/13b` Grid ↔ List 弧线切换专项基准）与 `--motion-bench-scroll-only` 实机采集（120 Hz 单帧预算 `8.33 ms`，60 Hz `16.67 ms`），作为 V3.1 丝滑度优化的**唯一客观对照基线**：

| 基准场景 | `>8.3ms` 次数 | `>16.7ms` 次数 | P50 (ms) | P95 (ms) | P99 (ms) | Max (ms) | 超预算累计 (ms) | 实测诊断结论 |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| **`07-window-portal`**（类 iPhone 窗口开合返回） | 27 | 21 | 0.02 | 30.45 | **144.47** | **165.25** | **1463.5** | **P0 最重卡顿**：热调用仅 `0.9–1.9 ms`，开/关同帧切换 `isOpaque`/`hasShadow` + `orderFront` 触发 WindowServer 重建 BackingStore |
| **`13b-grid-list-morph-desk`**（织台列表↔卡片弧线） | **177** | **45** | **7.15** | **22.00** | **36.27** | **46.49** | **1313.1** | **P0 持续掉帧**：**46% 帧超 8.33 ms**，中位帧耗时已逼近满预算；原因见 §7.4（`Layout` 逐帧重排 + 逐卡 `@Observable` 写字典 + 全卡每帧重估 `Animatable`） |
| **`13a-grid-list-morph-clipboard`**（剪贴板列表↔卡片弧线） | **182** | **43** | **7.56** | **19.02** | **24.91** | **43.55** | **1136.2** | **P0 持续掉帧**：**45% 帧超 8.33 ms**，与织台同根因，且叠加富文本/缩略图子树每帧被 `Animatable` 触发重排 |
| **`06-theme-switch`**（全窗深浅主题日冕波前） | 20 | 15 | 0.09 | 4.34 | **32.69** | **133.77** | **825.8** | **P0 首帧卡顿**：日食波前重构后热调用已降至 `0.8–1.4 ms`，但 `NSApp.appearance` 翻转同帧仍造成 `133.77 ms` 单帧重绘阻塞 |
| **`01-island-lifecycle`**（织岛休眠↔紧凑↔展开↔收合） | 57 | 21 | 0.02 | 5.43 | 12.30 | **67.58** | **538.4** | **P0 织岛展开卡顿**：`if state != .dormant` 展开第 0 帧条件挂载整棵 `islandContent`，吃掉弹簧加速前几帧 |
| **`02-island-compartment-swipe`**（织岛 3 舱室切换） | 56 | 8 | 0.01 | 7.29 | 13.52 | **46.18** | **255.4** | **P0 织岛切舱卡顿**：`IslandWarmCompartmentDeckContainer` 使用 `.id(activeKey)`，每次切舱销毁并重建 `JadeScrollViewport` 与卡片子树 |
| `04b-shell-tab-warm` / `09b-settings-tab-warm` | 21 / 28 | 8 / 15 | 0.02 / 0.03 | 9.30 / 4.38 | 21.27 / 13.31 | 137.56 / 38.54 | 271.7 / 283.6 | 温热切页仍有尾部超预算尖峰，需隔离次级观察者与延迟非首屏更新 |
| `10-weft-wheel`（金纬滚轮滚动） | 6 | 0 | — | 4.69 | **7.28** | 15.24 | 19.2 | **已达标**（0 次超 60 Hz，P99 < 8.33 ms） |
| `11-clipboard-mixed-return`（剪贴板滚动） | 2 | 1 | — | 2.72 | **6.12** | 17.70 | 10.3 | **已达标**（P99 = 6.12 ms） |
| `12-design-system-components-return`（组件页滚动） | 3 | 1 | — | 4.67 | **6.06** | 21.97 | 16.7 | **热态达标**；冷首帧 Max `342.73 ms` 需错峰预热 |

> 注：以上 `13a/13b` 含 24 条图文混合素材、6 次连续切换（含第 4 次在 140 ms ~35% 进度处中途反向打断），单独运行 `--motion-bench --motion-bench-grid-list-only` 复测结果完全一致（Clipboard `189/436` 超预算 `945.2 ms`，Desk `179/368` 超预算 `1203.8 ms`）。

---

## 7. 四大核心保留动效的 120 Hz 丝滑度精准优化方案（保留效果，消除卡顿）

> **原则**：列表↔卡片弧线切换、主题日冕波前切换、类 iPhone 窗口开合返回、顶部织岛形变均为织枢核心品牌体验，**一律完整保留视觉表现力，只通过渲染管线与时序编排消除主线程尖峰**。

### 7.1 顶部织岛（Weave Island）：液态光学形变 + 零重建切舱 — **已落地核心管线重构（2026-12-18）**
1. **舱室零重建与槽位定宽（大幅压降 `02-island-compartment-swipe` 尖峰）**：
   - `IslandWarmCompartmentDeckContainer` 移除 `.id(activeKey)`，改用**纯 SwiftUI `ZStack` 懒预热常驻 3 个高频内置槽位（Hub / Shelf / Activity）**（不嵌套 `NSHostingView`，避免 macOS 26+ `AttributeGraph` 重入），通过 `IslandNonAnimatingWidthBox` 冻结非活跃舱室宽度（`.hub 636 pt ↔ .shelf 560 pt ↔ .activity 476 pt` 切换零横向重排），并为每槽注入零失效 `JadeWarmTabSlotActivity` 同步隔离桥接 `NSView` 无障碍树。
2. **纯 GPU 外壳底釉 + 零布局裁剪 + 热保留顶栏/搜索框（大幅压降 `01-island-lifecycle` 尖峰）**：
   - **纯 GPU 外壳**：`IslandObsidianSurface`（`useGPUAmbientGoldRim == true`）采用固定满画布 `IslandGPUBodyGlazeAnimatableView` + `IslandGPUElevationShadowAnimatableView` + `IslandNotchCollarAnimatableView` 直接驱动 `CALayer` / `CAGradientLayer`，金丝框 `DormantGoldRimNSView` 延迟非活跃流光/脉冲遮罩 `CGPath` 更新，彻底消除 120 Hz `NSWindow._layoutViewTree` 与 CPU 轴向渐变光栅化（`ripc_DrawShading`）；
   - **零布局裁剪与热层保活**：`IslandStageView` 以恒定 `panelFrame` 画布宽度（`panelCanvasBodyWidth`）与预热基准高度配合 3 层 `IslandNonAnimatingCanvasBox`（`content`、`warmSearchBar`、`warmExpandedBody`）+ 渲染期 `IslandAnimatedRoundedClipShape` 裁剪，结合 `IslandMotion.contentChoreography` 实现开合反向分层淡入淡出；`JadeResponderSearchField` 热保留并将 `makeFirstResponder` 错峰至下一 RunLoop 帧，避免阻塞首帧弹簧提交。
3. **固定画布（Fixed-Canvas）与 `-O` LaunchServices 实测复测结果**：
   - `01-island-lifecycle`：`>16.7ms` `20 → 9`（**-55%**）、`P99` `14.03 → 11.62 ms`、超预算累计 `548.58 → 303.39 ms`（**-44.7%**）；
   - `02-island-compartment-swipe`：`>16.7ms` `8 → 2`（**-75%**）、`P99` `13.02 → 10.71 ms`、超预算累计 `285.08 → 106.01 ms`（**-62.8%**，稳态复测 `78.94 ms` / **-72.3%**）。

### 7.2 类 iPhone 窗口开合返回（`JadeWindowPortalCoordinator`）— **已达成 V3.1 目标（2026-12-18）**
- **实测根因（`-O` 逐阶段尖峰归因 + 主线程 `sample` 火焰图）**：
  1. 关闭落点 `completeFlight(.closing)` 在 `orderOut` 后同步对隐藏复用窗（Hub / Settings，300+ 子层）还原 `isOpaque = true` + `windowBackgroundColor` + `layer.opacity = 1.0`，引发每轮关闭 `45–68 ms` 的 BGRX BackingStore 重建及下次开窗 `30–98 ms` 的 BGRA 重建乒乓；
  2. 独立设置窗首次冷打开同步建树与壁纸解码（`~117 ms`），以及 `JadeWarmTabDeck` 离屏兄弟槽预热在连续开合的短暂间隙（`< 100 ms`）抢占主线程（`74–104 ms`）。
- **落地架构（停泊态零 BackingStore 乒乓 + 错峰预停泊 + 静默冷却预热）**：
  1. **完整保留视觉与物理**：100% 保留从任意源锚点飞出（`360 ms / bounce 0.14`）、关闭动态重查锚点精确回归（`250 ms / bounce 0.0`）及中途反向 `Spring Retargeting`（从 `layer.presentation()` 实时姿态无缝折返）；
  2. **关闭停泊态（Parked Flight Surface）**：复用窗口动画关闭落点调用 `parkClosedWindowAndLayer` 保持 `isOpaque = false` / `.clear` / `layer.opacity = 0.0` 停泊态（消除隐藏态 BGRX ↔ BGRA 双重重建），而在打开落地（`completeFlight(.opening)`）同步恢复 `isOpaque = true` 与窗口阴影，保障静止期 120 Hz 不透明滚动快路径；`Reduce Motion`、`cancelAllImmediately()` 与 `forget(window:)` 100% 同步还原原始 `SavedWindowStyle`；
  3. **空闲预热预停泊 + 0.65 s 静默冷却守卫**：启动空闲期错峰完成 `prewarmHubIfNeeded()` 与 `prewarmSettingsIfNeeded()` 并调用 `preparkHiddenWindow(_:)`；`JadeTransitionActivity.hasBeenQuiet(for: 0.65)` 确保 `JadeWarmTabDeck` 离屏兄弟预热绝不插入连续窗口开合间隙，设置页缩略图预解码亦礼让活动转场。
- **实机 `-O` LaunchServices 复测结果（`--motion-bench --motion-bench-portal-only`）**：
  - `07-window-portal`：`>16.7ms` **`18 → 0`（-100%）**、`>8.3ms` `27 → 4`（**-85.2%**）、`P95` `14.05 → 1.96 ms`、`P99` `64.13 → 6.43 ms`（红线 `≤ 16 ms`）、`Max` `117.65 → 14.87 ms`（红线 `≤ 30 ms`）、超预算累计 `930.84 → 14.01 ms`（**-98.5%**，红线 `≤ 250 ms`）；
  - `07b-window-portal-retarget`（中途开/关双向打断折返）：`>8.3ms = 0`、`P99 = 1.06 ms`、`Max = 1.70 ms`、`OverBudgetTotal = 0.00 ms`，**全部指标大幅优于 V3.1 红线**。

### 7.3 全局深浅主题日冕波前切换（`JadeThemeTransitionCoordinator` + `JadeEclipseThemeToggle`）— **已落地 120 Hz 管线重构（2026-12-18）**
- **实测根因（`-O` 逐阶段尖峰归因 + 主线程 `sample` 采样）**：
  1. `JadeEclipseThemeToggle` 在 `780 ms` 弹簧（~1,030 ms 收敛）期间以 SwiftUI `Canvas`（`RBLayer`）逐帧绘制多层渐变与阴影，耗尽 `RBLayer` 三缓冲并在 `RB::SharedSurfaceGroup::wait_for_allocations` 每帧同步等待 VSync `10–14 ms`（造成 166 次 `>8.33 ms` 持续掉帧）；
  2. `JadeWallpaper` 全窗 21 MB 背景图走 CPU `rgba64_image_mark` 重绘、隐藏预热窗口（`windows.settings`）随 `@Observable` 同步重绘、外层 `EnvironmentValues` 穿透 `JadeWarmTabDeck` 停泊槽，以及剪贴板/织台外层 `.animation` 在 `rootView` 更新时触发 `AnimatableFrameAttribute` 全树重排。
- **落地架构（纯 `CALayer` 日食圆钮 + GPU 壁纸 + 热备对偶主题槽 + 错峰同步）**：
  1. **完整保留视觉**：100% 保留 5 层 3D 蛋面青玉/玄墨圆钮日全食形变（`780 ms / bounce 0.03`）与源锚点 3 层金青日冕波前扩散（`380 ms / bounce 0.0`）及快速反向可打断性；
  2. **消除 `RBLayer` 每帧等待与 `AnimatableFrame` 泄漏**：生产宿主切换至 `JadeIsolatedEclipseThemeToggle`（直写 `CALayer.contents` 并缓存两端静止位图），主窗/设置窗启用 `JadeWallpaper(useGPULayer: true)`（GPU `CALayer.contents` / `CAGradientLayer`），收窄剪贴板/织台横幅 `.animation` 作用域并在 `JadeWarmTabDeck` 中以无动画 `Transaction` 隔离 `rootView` 更新；
  3. **热备对偶主题槽 + 隐藏窗冻结 + 次级宿主错峰**：`JadeWarmTabDeck` 将 `EnvironmentValues` 下沉至槽内并维护当前活跃页的对偶主题热槽（1.4 s 深度空闲预热，连续切主题 O(1) 瞬切零重建）；`ShellWindow.visibilityState` 冻结隐藏预热窗重绘，并将 `NSApp?.appearance`、`window.appearance` 与非前景浮层同步推迟至 380 ms 波前落地之后，同时用 `JadeIconPrewarmer.prewarmBatches` 预烘焙浅/深双套精确尺码图标。
- **实机 `-O` LaunchServices 复测结果（`--motion-bench --motion-bench-theme-only` & 全量 `--motion-bench`）**：
  - `06-theme-switch`：`>8.3ms` **`166 → 14`（-91.6%）**、`P95` `15.64 → 2.30 ms`（**-85.3%**）、`P99` **`79.51 → 3.22 ms`（-96.0%，红线 `≤ 20 ms`）**、超预算累计 `1,773.39 → 296.41 ms`（**-83.3%**，热态低至 `174.68 ms` / `Max 35.72 ms`）；
  - `06b-theme-switch-interrupt`（140 ms 中途反向打断）：`P99` `107.61 → 8.80 ms`（**-91.8%**）、`Max` `148.10 → 27.74 ms`、超预算累计 `436.82 → 53.92 ms`（**-87.7%**）。

### 7.4 列表 ↔ 卡片连续弧线飞行与「筛选/搜索重组」FLIP（`JadeGridListMorph` + `JadeCardChoreography`）— **V3.3 渲染边界与历史排障说明**
- **历史排障教训（实测推翻过时认知，详见 `HANDOFF.MD`）**：
  - 早期 V3.1 曾假设自定义 SwiftUI `GeometryEffect` / `ProjectionTransform` 会自动下沉到 WindowServer 渲染线程；经 macOS 26/27 实机 `sample` 火焰图验证，**自定义 `GeometryEffect` 仍由主线程每帧回调 `effectValue(size:)`**，并不会下沉至 WindowServer GPU！
  - 因此：**全站高频导航、切页、选中轨、浮层与常规入场**必须 100% 采用原生合成属性（`CALayer` / `.offset` / `.scaleEffect` / `.opacity`），**严禁把自定义 `GeometryEffect` 当作零主线程成本的纯 GPU 路径复用**。
- **当前生效的双层设计（显式权衡视觉连续性与性能）**：
  1. **列表 ↔ 卡片连续弧线飞行（签名视觉保留）**：应用户实机体验要求，完整保留连续外框变身（`JadeGridListMorphLayout` 连续插值 `220×186 ↔ 680×76`）+ 卡片内 5 路元素分层 `.jadeMorphArcFlight(...)` 纯仿射正弦弧线 + `55 ms` 波浪错峰；同时固化全部零视觉代价优化——两层 `Slot + .equatable()` 叶（`.layoutValue` 严格位于 `.equatable()` 外侧防 2× 行距与右侧裁切）、`settledIsList` 隔离懒加载尾部、非 `Animatable` 字体切换、`ContentLayout.Cache` 高度缓存与 `explicitAlignment -> nil`。
  2. **筛选/搜索结果重组弧线 FLIP**：在织台、剪贴板、百宝箱与截图记录中，由布局 `.animation(JadeCardChoreography.filterFlightAnimation, value: orderedIDs)` 在第 0 帧原生驱动留存卡片连续飞向目标槽位，并同步由持久化每 ID `ItemSlot` 翻转单调 `flipArcParity` 叠加正弦弧线浮升（彻底根治旧版孤儿 `settledSlot` 与同帧 `0→dx→0` 合并失效）。
  3. **性能边界诚实记录**：上述连续外框插值在 Debug（`-Onone`）基准下会消耗较高主线程布局帧时（`13a/13b` Debug 实测 `P95 ≈ 19–21 ms`、`Over ≈ 1.15–1.30 s`），Release（`-O`）显著回落；后续切页/浮层等高频基础交互不得效仿此逐帧 `Layout` 插值路径。

---

## 8. 全域交互连续性扩展契约（V3.1 新增能力）

所有新增能力严格遵守第 1 节「交互频次 × 空间因果」宪法，零纯装饰动画：

### 8.1 拖拽全生命周期物理契约（织台 / 剪贴板 / 织岛统一）
将织岛 Bento 已有的 `WukongBentoDragPhysics`（速度倾斜）与 `MotionVelocityTracker` 沉淀为全站统一的拖拽物理令牌：

| 阶段 | 视觉与物理行为 | 推荐参数 | 语义令牌 |
|---|---|---|---|
| **拿起（Lift）** | 卡片轻抬放大 + 预渲染两档阴影交叉淡化 + 原位半透明槽位占位 | `scale 1.03` · `140 ms` · `bounce: 0.0` | `JadeMotion.dragLift` |
| **拖动中（Follow）** | 随水平速度微倾（`≤ 3°`），停顿自动回正 | 复用 `MotionVelocityTracker` + `WukongBentoDragPhysics` | — |
| **悬停让位（Reorder）** | 目标槽位磁吸预亮 + 相邻卡片纯 GPU transform 滑动让位 | `170 ms` · `bounce: 0.0`（同 `deckSwitch`） | `JadeMotion.dragReorder` |
| **落位（Settle）** | 落点克制回稳 | `220 ms` · `bounce: 0.10` | `JadeMotion.dragSettle` |
| **无效松手（Return）** | 继承松手速度（$C^1$ 连续）平滑飞回原位 | `260 ms` · `bounce: 0.0` | `JadeMotion.dragReturn` |
| **跨应用拖出** | 织岛/织台外壳微缩让路，明确素材已离开 | `190 ms` · `bounce: 0.0` | 复用 `IslandMotion.collapse` |

- **约束**：严禁动画插值 `.shadow(radius:)`；`Reduce Motion` 下全部降级为 `0 ms`，保留占位与目标预亮语义。

### 8.2 截图 / 录屏完成飞入织岛（签名空间因果）
- `⇧⌘6` 区域截图及录屏/GIF 产出新素材后，**直接复用现有 `ReturnFlightController` 与织岛 `Liquid Swallow`（`swallowHeightDelta` / `swallowWidthDelta`）**：
  - 缩略图沿二次贝塞尔弧线（控制点在连线上方 1/3）从选区飞向织岛，时长按屏幕距离映射 `260–340 ms`（`bounce: 0.0`），落点触发织岛体积守恒「吞入回弹」（`bounce: 0.08`）；
  - 中途点击可立即取消淡出（不阻塞交互）；OCR / 纯标注无新素材生成时不飞；
  - `Reduce Motion` 下不飞，仅织岛计数徽标更新并轻微高亮。

### 8.3 织流纬线进度与知微事件防打扰
- **织流纬线（V0.2/V0.3）**：串行步骤完成时，连接线以纯 `Animatable` 描边 `trim`（`240 ms / bounce 0.0`）向下一节点生长，失败节点单次轻震（`±2 pt`、2 周期、`180 ms`）后静止；严禁违反 `MOT-04` 使用业务层 `.repeatForever`。
- **知微 HUD 数值与事件合并**：音量/亮度条保持 Tier 0 零延迟跟手，数字停稳 `160 ms`；同类瞬态事件（如连续下载完成）`10 s` 内合并为单次紧凑扩张，避免织岛频繁弹出打扰。

### 8.4 触觉—声效—动效三感合一（Haptic + Audio + Motion Sync）
- **Force Touch 微震（`NSHapticFeedbackManager`）**：在织岛悬停唤醒临界点、下拉过阈值展开、拖拽吸附落点触发 `.alignment` / `.generic` 轻触觉，与视觉形变同帧对齐。
- **青玉定制微音效**：逐步替换生硬的系统默认 `"Tink"`，为 4 个签名瞬间（织岛展开、截图飞入落点、素材落台 settle 峰值、织流完成）提供 `≤ 120 ms` 温润极轻合成音；严格遵循系统静音、应用音效总开关与 `Reduce Motion` 联动关闭。

### 8.5 身份稳定性、状态机可打断契约与 V3.2 扩展模式索引
1. **稳定身份（Identity Continuity）**：参与 FLIP、侧栏折叠、预览切页的元素全程保持稳定模型 ID，严禁数组下标作 ID 或 `if/else` 销毁重建常驻图标。
2. **动画值而非视图 + Generation 防竞态**：布局在 `withAnimation` 外一次性落位，只对 GPU 合成层（`offset / scale / rotation / opacity / clip`）施压；所有异步完成回调必须带单调递增 `generation` 令牌校验，过期回调直接丢弃。
3. **预览共享元素与方向性翻页（`PAT-HERO`）**：跨窗打开/关闭统一走零快照 `JadeWindowPortalCoordinator`（严禁同步 `NSView.cacheDisplay`，规避 `1.2–1.9 s` macOS 26 Liquid Glass 卡顿）；多文件包预览（`AssetBundlePreview`）支持函套总览↔单页景深切换与 `directionalPageTransition` 方向性翻页（AppKit `NSScrollView` 宿主锁 `animatesScale: false`）。
4. **全站非空白缩略图与等宽数值（`PAT-SCROLL` / `PAT-NUMERIC`）**：缩略图统一走 `JadeThumbnailImageView`（永不空白/棋盘格）；所有动态计数/徽标（`JadeBadge`）与时间元数据强制 `.monospacedDigit()` 防止控件横向微抖。

---

## 9. 性能、可打断性与感知延迟验收红线（`TC-PERF-01` V3.1）

1. **空转 CPU 基线**：Debug 原生 `--smoke` 第 3 样本主进程 CPU 须稳定在 **`< 0.1%`**。
2. **必须经 `open -n`（LaunchServices）启动实测**：终端直启的性能核调度比例偏高，严禁作为发布依据。
3. **120 Hz Hitch 量化验收目标（`--motion-bench`）**：
   - `01-island-lifecycle`：`P99 ≤ 10 ms`，`Max ≤ 25 ms`，`OverBudgetTotalMs ≤ 120 ms`（基线 `484.8 ms`）；
   - `02-island-compartment-swipe`：`P95 ≤ 5.5 ms`，`P99 ≤ 9.5 ms`，`Max ≤ 18 ms`，`OverBudgetTotalMs ≤ 60 ms`（基线 `306.5 ms`）；
   - `06-theme-switch`：`P99 ≤ 20 ms`，`Max ≤ 35 ms`，`OverBudgetTotalMs ≤ 120 ms`（基线 `825.8 ms`）；
   - `07-window-portal`：`P99 ≤ 16 ms`，`Max ≤ 30 ms`，`OverBudgetTotalMs ≤ 250 ms`（基线 `1463.5 ms`）；
   - `13a-grid-list-morph-clipboard` / `13b-grid-list-morph-desk`：`P50 ≤ 2.5 ms`，`P95 ≤ 8.33 ms`，`P99 ≤ 14 ms`，`OverBudgetTotalMs ≤ 180 ms`（基线 `1136.2 / 1313.1 ms`）；
   - `10/11/12` 滚动热态继续维持 `P99 < 8.33 ms`；后续新增 `14-drag-lifecycle` 拖拽场景。
4. **首帧感知延迟（Input-to-Frame Latency）**：热键、点击或手势触发到首帧视觉变化目标 **`≤ 8.33 ms`（1 帧 @120 Hz）**，Tier 0 操作严禁引入人为等待定时器。
5. **中途反向可打断性（Mid-Flight Reversal）**：在织岛展开、窗口 Portal、主窗/设置切页进行至 `30% / 60%` 时反向触发（`A→B→A`）及快速三连切（`A→B→C`），要求姿态 $C^0$ 无跳变、速度 $C^1$ 连续折返、旧页不硬切闪空、零状态死锁。
6. **双探针测量边界（RunLoop + DisplayLink + Instruments）**：`MainRunLoopTurnProbe` 仅负责定位主线程阻塞；`--motion-bench` 同步采集 `CADisplayLink` 实际呈现帧间隔（仅压测期运行、结束即 `invalidate`）并覆盖 `A→B→C`、`30%/60% A→B→A` 与设置搜索连跳；正式发版前须辅以 Xcode **Instruments Animation Hitches** 实机核验 60 Hz 与 120 Hz 屏幕呈现。

### 9.1 切页与交互验收矩阵（V3.3）

| 验收场景 | 必须确认的结果 |
|---|---|
| 主窗口冷切与热切 | 首帧无白屏，侧栏选中轨立即平滑跟手，内容层只交接一次；页内 3 层涌现与外层 `170 ms` 主时间轴同步收束 |
| 设置页首次进入、热返回、缓存淘汰后重建 | `initialMount` 零重复动画；`coldSwitch`（含淘汰重建）轻柔落位；`warmReturn` 仅运行外层 `.layeredDepthDissolve()`，正文零缩放、零重播级联 |
| `A→B→C` 快速连点 | 最新目标 `C` 立即从当前态接管，旧页 `A` 降层加速淡出至透明后再停泊，无硬切闪空 |
| `A→B→A` 在 `30%` 与 `60%` 中途反向 | 读取 `presentation` 实时姿态并注入解析 $C^1$ 速度，无位置跳变或速度拐点，热槽零 SwiftUI 重建 |
| 鼠标点击 / 键盘导航 / 搜索定位 / 程序深链 | 点击与深链跑标准切页动画；搜索实时输入与键盘连续导航走 Tier 0 瞬切，零动画阻塞 |
| 长设置页、外观三列预览、插件设置页 | 文字锐利清晰（`animatesScale: false`），滚动位置与焦点行为稳定 |
| 减少动态效果 / 降低透明度 / VoiceOver | 保留选中与状态反馈，移除位移与缩放，热槽隔离焦点与无障碍朗读树 |
| 60 Hz 与 120 Hz 显示器 | 结合 RunLoop 探针、`CADisplayLink` 呈现帧间隔与 Instruments Animation Hitches 确认无可见掉帧 |

---

## 10. 自动化门禁清单（`MOT-01..12`）

运行 `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py` 与 `EngineeringStandardsComplianceTests` 自动拦截：

- `MOT-01`：全仓禁止 `Canvas(rendersAsynchronously: true)`；
- `MOT-02`：全仓禁止 `TimelineView(` 驱动动画；
- `MOT-03`：全仓禁止 `Timer.scheduledTimer` / `Timer.publish`；
- `MOT-04`：业务层（`App/`、`Plugins/`、`WeaveKernel/`）禁止 `.repeatForever(`；
- `MOT-05`：业务层禁止脱离 `JadeMotion.resolve` 与 `reduceMotion` 守卫的裸 SwiftUI 动画；
- `MOT-06`：全仓生产代码禁止旧式 `.spring(response:`；
- `MOT-07`：`DesignSystem/Jade/` 禁止 `NSAnimationContext` 浮窗循环，且全仓 `CADisplayLink` 仅允许存在于自休眠物理与 `#if DEBUG` 压测白名单（`WeftPendulumPhysics.swift`、`IslandWukongStageOverlay.swift`、`MotionBenchmarkHarness.swift`）；
- `MOT-08`：全仓生产 UI 禁止 `.shadow(.inner` 离屏内阴影；
- `MOT-09`：全仓生产 UI 禁止在 `GlassEffectContainer` 宿主/外壳结构体声明 `: Animatable`；
- `MOT-10`：全仓生产代码禁止 `.matchedGeometryEffect(`；
- `MOT-11`：全仓生产 SwiftUI 视图禁止使用 `.easeIn(` 缓动；
- `MOT-12`：顶部织岛与金纬高刷宿主层（`WeaveKernel/StageHosts/`）禁止使用 `ViewThatFits(` 双重实例化。
