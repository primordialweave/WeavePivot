# 织枢 WeavePivot — 全局动效与交互统一规范（Motion & Interaction Standard V3.0）

> **文档状态**：正式强制标准（V3.0 · Frequency × Spatial Tiered Motion） · **最后更新**：2026-12-12 · **目标平台**：macOS 26.0+（120 Hz ProMotion）
> **上位权威**：[AGENTS.md](../../AGENTS.md) · [DECISIONS.md（ADR-012 / ADR-015 / ADR-019 / ADR-021 / ADR-024 / ADR-029 / ADR-030）](../decisions/DECISIONS.md) · [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md)
> **代码单一真源**：[JadeTokens.swift（`JadeMotion`）](../../WeavePivot/DesignSystem/Jade/JadeTokens.swift) · [WeaveMetricTokens.swift（`WeaveMotion`）](../../WeavePivot/DesignSystem/Tokens/WeaveMetricTokens.swift) · [WeaveMotionBridge.swift（`IslandMotion`）](../../WeavePivot/DesignSystem/Tokens/WeaveMotionBridge.swift) · [JadeFloatingSurfaceCarrier.swift](../../WeavePivot/DesignSystem/Jade/JadeFloatingSurfaceCarrier.swift) · [JadeWarmTabDeck.swift](../../WeavePivot/DesignSystem/Jade/JadeWarmTabDeck.swift) · [MotionVelocityTracker.swift](../../WeavePivot/WeaveKernel/Utilities/MotionVelocityTracker.swift) · [WeftPendulumPhysics.swift](../../WeavePivot/WeaveKernel/StageHosts/WeftPendulumPhysics.swift)
> **自动化门禁**：[scripts/check-engineering-standards.py](../../scripts/check-engineering-standards.py)（`MOT-01..12`）与 `EngineeringStandardsComplianceTests`

---

## 1. 第一性原理总纲与四级「频次 × 空间」动效宪法

> **总纲：「工具区像 Linear / Raycast 一样快到无感，签名物理区像 Apple Dynamic Island / iOS 一样鲜活有生命。」**

基于 Apple HIG（Motion）、WWDC18（Designing Fluid Interfaces）、WWDC23（Animate with Springs）、WWDC25（Liquid Glass）以及桌面效率软件（Linear / Raycast / Arc / macOS 原生）的工程共识，织枢废除 V2.0「全链路到处轻弹」的教条，确立**任何新增动效必须同时回答的两个前置问题**：
1. **交互频次**：用户每天会触发多少次？（百次以上高频键鼠动作严禁加动画；几十次常规交互必须极短无过冲。）
2. **空间因果**：它解释了「从哪来、到哪去、是什么物理状态」吗？若仅为了装饰，一律删除动画改为瞬态切换。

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
| `JadeMotion.selection` | — | Tier 1 | `160 ms` · `bounce: 0.0` | 分段控件 GPU `.offset` 滑块、侧栏选中态（严禁过冲） | `nil` |
| `JadeMotion.deckSwitch` | `JadeMotion.page` | Tier 2 | `170 ms` · `bounce: 0.0` | `JadeWarmTabDeck` 主窗切页与织岛舱室热槽切换 | `nil` |
| `JadeMotion.surfaceEnter` | `JadeMotion.enter` / `JadeMotion.sheet` | Tier 2 | `200 ms` · `bounce: 0.0` | 按钮触发 Popover、下拉菜单、Toast、Banner、浮条入场 | `.identity` |
| `JadeMotion.surfaceExit` | `JadeMotion.exit` | Tier 2 | `135 ms` · `bounce: 0.0` | 非对称快速退场（比入场快 ~33%，右键菜单淡出、浮层收起） | `nil` |
| `JadeMotion.spatial` | — | Tier 2–3 | `240 ms` · `bounce: 0.0` | 抽屉/卫星形态/列表结构位移（无多余过冲） | `nil` |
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

---

## 3. 全应用 8 大区域统一交互映射清单（按表施工，禁止自由发挥）

| 区域 | 统一规范行为 | 明确禁止事项 |
|---|---|---|
| **1. 顶部织岛（Weave Island）** | 外壳形变走 Tier 3 连续可打断弹簧；内部舱室切换走 Tier 2（`JadeWarmTabDeck` 6 槽预热常驻 + 轻量 GPU 视差微移，`bounce: 0`）；静默态恒守 `#000000` 纯光学黑（ADR-015）；悟空伴侣独立自休眠 `CADisplayLink`。 | 禁止 `GlassEffectContainer` 挂 `: Animatable`；禁止高频面板用 `ViewThatFits` 双重实例化；禁止热槽切 `NSView.isHidden`；禁止非编辑态回传 `GeometryReader` 坐标。 |
| **2. 金纬挂条（Golden Weft）** | **完整保留 Tier 3**：120 Hz 自休眠 2D 阻尼摆锤、拖拽/轻拂速度继承、取下自由落体刚体物理曲线（`WeftFreeFallSolver`）、丝线展开与收起。 | 静止超收敛阈值后必须立即 `invalidate()` `CADisplayLink`；卡片内禁 `.shadow(.inner)` 与滚动期 hover 动画。 |
| **3. 跨窗口开合（Window Portal）** | **完整保留 Tier 3**：独立窗口沿源锚点执行类 iPhone 展开 Portal（`360 ms / bounce 0.14`），关闭时临界阻尼精确回归源坐标（`250 ms / bounce 0.0`）。 | 禁止阻塞窗口交互；静止常规窗口必须保持 `isOpaque = true`。 |
| **4. 主壳层 & 侧栏导航** | 侧栏/分段选中条仅用 GPU `.offset` 滑动（Tier 1 `160 ms / bounce 0`）；主窗切页统一走 `JadeWarmTabDeck`（Tier 2 纯 `CALayer.opacity` + `zPosition` 热槽保活）。 | **全仓严禁 `matchedGeometryEffect`**（`MOT-10`）；禁止切页重建重子树。 |
| **5. 高频列表与网格画布（织台 / 剪贴板 / 截图 / 设计系统图标页 / 设置页）** | 滚轮/触控板滚动期间由 `JadeScrollActivity.shared.applyHover(...)` 锁定 **Tier 0**（屏蔽所有卡片 hover 动画）；键盘上下键选中 **0 ms** 瞬切；静态/静止激活图标均走 `JadeRestingIconCache` 位图缓存。 | 禁止卡片叠加双层外阴影、内阴影 `.shadow(.inner)`（`MOT-08`）、滚动逐项入场动画（scroll reveal）或每行独立定时状态机。 |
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
3. **`JadeWarmTabDeck`（零重建 GPU 热槽切页）**：
   - 适用于主窗多 Tab 与顶部织岛 6 舱室；热槽常驻 `CALayer.opacity` / `zPosition` 切换并支持空闲错峰预热（`prewarmKeys`），绝不通过 `NSView.isHidden` 切换导致图层重建。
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

## 6. 性能与掉帧验收红线（`TC-PERF-01`）

1. **空转 CPU 基线**：Debug 原生 `--smoke` 第 3 样本主进程 CPU 须稳定在 **`< 0.1%`**。
2. **必须经 `open -n`（LaunchServices）启动实测**：终端直启的性能核调度比例偏高，严禁作为发布依据。
3. **120 Hz Hitch 基准**：使用内置 `--motion-bench` 探针与 `xctrace`（`Animation Hitches`）验证主线程 RunLoop 阻塞峰值、P99 与超 `8.33 ms` 帧预算累计时长。

---

## 7. 自动化门禁清单（`MOT-01..12`）

运行 `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py` 与 `EngineeringStandardsComplianceTests` 自动拦截：

- `MOT-01`：全仓禁止 `Canvas(rendersAsynchronously: true)`；
- `MOT-02`：全仓禁止 `TimelineView(` 驱动动画；
- `MOT-03`：全仓禁止 `Timer.scheduledTimer` / `Timer.publish`；
- `MOT-04`：业务层（`App/`、`Plugins/`、`WeaveKernel/`）禁止 `.repeatForever(`；
- `MOT-05`：业务层禁止脱离 `JadeMotion.resolve` 与 `reduceMotion` 守卫的裸 SwiftUI 动画；
- `MOT-06`：全仓生产代码禁止旧式 `.spring(response:`；
- `MOT-07`：`DesignSystem/Jade/` 禁止 `NSAnimationContext` 浮窗循环，且全仓 `CADisplayLink` 仅允许存在于自休眠物理白名单（`WeftPendulumPhysics.swift`、`IslandWukongStageOverlay.swift`）；
- `MOT-08`：全仓生产 UI 禁止 `.shadow(.inner` 离屏内阴影；
- `MOT-09`：全仓生产 UI 禁止在 `GlassEffectContainer` 宿主/外壳结构体声明 `: Animatable`；
- `MOT-10`：全仓生产代码禁止 `.matchedGeometryEffect(`；
- `MOT-11`：全仓生产 SwiftUI 视图禁止使用 `.easeIn(` 缓动；
- `MOT-12`：顶部织岛与金纬高刷宿主层（`WeaveKernel/StageHosts/`）禁止使用 `ViewThatFits(` 双重实例化。
