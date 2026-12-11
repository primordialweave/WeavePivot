# 织枢 WeavePivot — 动效与渲染性能强制标准（Motion & Rendering Standard V2.0）

> **文档状态**：正式强制标准（V2.0 · Fluid Interface Continuity） · **最后更新**：2026-12-08 · **目标平台**：macOS 26.0+（120 Hz ProMotion）
> **上位权威**：[AGENTS.md](../../AGENTS.md) · [DECISIONS.md（ADR-012 / ADR-015 / ADR-019 / ADR-021 / ADR-024）](../decisions/DECISIONS.md) · [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md)
> **代码单一真源**：[JadeTokens.swift（`JadeMotion`）](../../WeavePivot/DesignSystem/Jade/JadeTokens.swift) · [WeaveMetricTokens.swift（`WeaveMotion`）](../../WeavePivot/DesignSystem/Tokens/WeaveMetricTokens.swift) · [WeaveMotionBridge.swift（`IslandMotion`）](../../WeavePivot/DesignSystem/Tokens/WeaveMotionBridge.swift) · [JadeFloatingSurfaceCarrier.swift](../../WeavePivot/DesignSystem/Jade/JadeFloatingSurfaceCarrier.swift) · [MotionVelocityTracker.swift](../../WeavePivot/WeaveKernel/Utilities/MotionVelocityTracker.swift) · [WeftPendulumPhysics.swift](../../WeavePivot/WeaveKernel/StageHosts/WeftPendulumPhysics.swift)
> **自动化门禁**：[scripts/check-engineering-standards.py](../../scripts/check-engineering-standards.py)（`MOT-01..07`）与 `EngineeringStandardsComplianceTests`

---

## 1. 流体交互连续性六大原则（Fluid Interface Continuity）

1. **全链路感知弹簧（Perceptual Spring Only）**：所有交互状态切换、入场、切页、选态与展开收起均基于 `Spring(duration:bounce:)` 单一真源（`JadeMotion` / `WeaveMotion` / `IslandMotion`），采用「**灵动轻弹**」品格：主动交互与入场带克制轻弹（`bounce 0.15–0.18`），悬停微弹（`0.06–0.08`），切页与退场严格临界阻尼（`bounce 0.0`），彻底废除传统时间型 `.easeIn` / `.easeOut` 与裸 `.spring(response:dampingFraction:)`。
2. **一阶速度连续与可打断性（$C^1$ Velocity Continuity & Retargetability）**：任何连续手势（织岛纵向双指拉展/上推、横向双指切舱、金纬滚扫）在拖拽中实时跟手（Interactive Scrubbing），松手瞬间由 `MotionVelocityTracker` 过滤抬指抖动并按 Apple 减速投射公式判定意图（Gesture Projection），并将松手速度注入 `interpolatingSpring(..., initialVelocity:)`，消除过阈值突跳与松手刹停感。
3. **Render Server 离进程合成（A2 浮窗架构）**：所有 AppKit 无边框浮窗（`JadePopover`、`JadeMenu`、`JadeToast`、`JadeTooltip`、`WeaveWeftZoomPanel`）保持**静态阴影留白 `NSPanel` 尺寸与恒定 `alphaValue = 1`**，进退场的锚点缩放、方向位移与透明度全部在 SwiftUI `JadeFloatingSurfaceContainer` 内由 Render Server 以 120 Hz 合成，并配合单调递增 `generation` 令牌与 `completionCriteria: .logicallyComplete` 安全调用 `orderOut(nil)`（严禁使用 `NSAnimationContext.runAnimationGroup` 或 `NSAnimationContext.animate` 主线程循环，经 `poc/fluid-motion-lab` 实测证明 A2 主线程开销远低于 A1 且彻底杜绝快速打断下的悬空 `orderOut` 竞态）。
4. **按需自休眠物理与零空转红线（Zero Idle Cost）**：静止页面、静默织岛与停用插件维持 `0` 空闲定时器、`< 0.1%` `--smoke` 第 3 样本主进程 CPU。金纬（`WeaveWeft`）悬垂卡片采用按需唤醒、能量收敛即自动 `invalidate()` 的共享 120 Hz `CADisplayLink` 2D 阻尼钟摆（`WeftPendulumSolver` + `WeftPendulumPhysics`），静止后立即归零 CPU。
5. **分层 Liquid Glass 形变与零离屏重绘（ADR-015 + Zero Hitch）**：织岛贴合物理刘海的静默态恒守 `#000000` 纯光学黑（绝不透亮）；无刘海悬浮胶囊、展开后的领口下方岛体与卫星玉珠采用原生 `GlassEffectContainer` + `glassEffectID` 连续形变。主窗切页（`ShellHubView`）对所有已访问内置 Tab 实行懒挂载暖保留（`ZStack` 仅切换 `.opacity` / `.allowsHitTesting` / `.accessibilityHidden`），消除切页子树销毁重建导致的百毫秒级 Commit Hitch。
6. **100% 适配 `MotionRhythm` 与「减少动态效果（Reduce Motion）」**：所有 SwiftUI、AppKit 与钟摆物理均统一经由 `JadeMotion.resolve(..., reduceMotion:rhythm:)` 派发，响应全局动效节律（`spring` / `snappy` / `reduced`）与系统 `accessibilityReduceMotion`。

---

## 2. 统一感知弹簧令牌矩阵（单一真源）

### 2.1 `JadeMotion` 主窗与组件标准令牌（`JadeTokens.swift` · 品格：灵动轻弹）

| 令牌 | 感知参数（`Spring(duration:bounce:)`） | 适用场景 | `Reduce Motion` 替代 |
|---|---|---|---|
| `JadeMotion.hover` | `140 ms` · `bounce: 0.06` | 按钮/卡片/图标悬停态与微浮起 | `nil`（瞬时切换） |
| `JadeMotion.interactive` | `180 ms` · `bounce: 0.18` | 开关拨动、勾选、按压回弹、浮动囊泡命中反馈 | `nil`（瞬时切换） |
| `JadeMotion.selection` | `240 ms` · `bounce: 0.16` | 侧栏 `matchedGeometryEffect` 选态滑块、分段指示滑块 | `nil`（瞬时切换） |
| `JadeMotion.page` | `210 ms` · `bounce: 0.0` | 主窗暖保留 Tab 切页、侧栏紧凑切换（临界阻尼零过冲） | `nil`（瞬时切换） |
| `JadeMotion.enter` | `240 ms` · `bounce: 0.16` | 悬浮工具条、横幅、Toast、悬停放大预览入场 | `.identity` |
| `JadeMotion.sheet` | `250 ms` · `bounce: 0.15` | `JadePopover`、`JadeMenu` 及二级子菜单锚点展开 | `.identity` |
| `JadeMotion.exit` | `160 ms` · `bounce: 0.0` | 非对称退场（比入场快 ~35%，临界阻尼干脆收束） | `nil`（立即隐藏） |
| `JadeMotion.spatial` | `300 ms` · `bounce: 0.18` | 织岛/金纬列表增删重排、空间形态迁移 | `nil` |
| `JadeMotion.weftReveal` | `340 ms` · `bounce: 0.16` | 金纬悬带丝线整体展开下落 | `nil` |
| `JadeMotion.weftDismiss` | `220 ms` · `bounce: 0.0` | 金纬悬带干脆收起（`.logicallyComplete` 后 `orderOut`） | `nil` |

**强制调用范式**：
```swift
// ✅ 常规状态与选态
.animation(
    JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion, rhythm: motionRhythm),
    value: isHovered
)

// ✅ 带速度注入的 C¹ 手势结算弹簧
let settle = JadeMotion.resolveSpring(
    JadeMotion.spatial,
    reduceMotion: reduceMotion,
    initialVelocity: normalizedVelocity,
    rhythm: motionRhythm
)
```

### 2.2 `WeaveMotion` 与 `IslandMotion` 专项物理时长（`WeaveMetricTokens.swift` / `WeaveMotionBridge.swift`）

| 专项令牌 | 基准时长与弹簧参数 | 速度注入 / `Reduce Motion` 替代 |
|---|---|---|
| `WeaveMotion.hoverWake` | `150 ms` · `spring(duration: 0.15, bounce: 0.08)` | `0 ms` 瞬时切换 |
| `WeaveMotion.compactExpand` | `240 ms` · `spring(duration: 0.24, bounce: 0.18)` | 支持 $C^1$ `initialVelocity` · 降级 `100 ms` 纯不透明度 |
| `WeaveMotion.fullExpand` | `300 ms` · `spring(duration: 0.30, bounce: 0.16)` | 支持 $C^1$ `initialVelocity` · 降级 `120 ms` 纯不透明度 |
| `WeaveMotion.collapse` | `200 ms` · `spring(duration: 0.20, bounce: 0.0)` | 恒为临界阻尼 · 支持 $C^1$ `initialVelocity` · 降级 `80 ms` 线性淡出 |
| `WeaveMotion.completionHold` | `600 ms` 静态驻留后接 `collapse` | 保持 `600 ms` 驻留后直接淡出 |
| `IslandMotion.compartmentSwitch` | `260 ms` · `bounce: 0.16`（`.fluidSpring` 基准） | 接收 `IslandSwipeCompartmentRecognizer.lastReleaseVelocity` 归一化速度注入 |
| `IslandMotion.interactiveFollow` | `90 ms` · `bounce: 0.0`（紧致跟手） | 拖拽橡皮筋与横向 Scrubbing 期间实时跟随手指 |
| `ReturnFlightSpec` | 归岛飞线（`≤ 400 ms`，`.logicallyComplete` 收尾） | `Reduce Motion` 直接跳过飞线，改为轻量完成回执 |

---

## 3. 手势连续性、浮窗承载与自休眠物理契约

### 3.1 `MotionVelocityTracker`（55 ms 滑窗速度估计与投射）
- **采样窗口**：保留最近 `55 ms` 触控板事件样本，使用线性时间加权估计瞬时速度（`pt/s`）。
- **防误判过滤**：
  1. 若末帧与松手间隔 `> 35 ms`（用户犹豫停顿后抬指），速度直接衰减归零，避免错误甩飞；
  2. 若末帧间隔 `≤ 20 ms` 且出现抬指瞬间微弱反向/归零抖动，忽略该噪点帧，保真真实滑出动量。
- **投射与归一化注入**：
  - 投射公式：`projected = distance + (velocity / 1000) * r / (1 - r)`（`r = 0.992`）；
  - 弹簧速度归一化：`initialVelocity = clamp(velocity / max(remainingDistance, 24), -14, 14)`，确保短距离轻推不会爆发过冲。

### 3.2 `JadeFloatingSurfaceCarrier`（A2 浮窗承载协议）
- 适用于 `JadePopover`、`JadeMenu`（含子菜单）、`JadeToastPresenter`、`JadeTooltip`、`WeaveWeftZoomPanel`；
- `NSPanel` 预留阴影与缩放安全留白（如 `10–14 pt`），保持固定 `frame` 与 `alphaValue = 1`；
- 退场使用 `withAnimation(exitAnim, completionCriteria: .logicallyComplete)`，回调中严格校验 `self.generation == exitGen` 后再执行 `panel.orderOut(nil)`，严禁使用硬编码 `DispatchQueue.main.asyncAfter` / `Task.sleep` 盲等退场时长。

### 3.3 `WeftPendulumSolver` + `WeftPendulumPhysics`（金纬自休眠 2D 阻尼钟摆）
- 纯数学积分器 `WeftPendulumSolver` 驻留零 UI 模块 `WeaveKernelCore`（辛欧拉积分、`dt ≤ 1/30 s` 限幅与 `60/120 Hz` 子步一致收敛）；
- `WeftPendulumPhysics` 仅持有一枚全局共享 `CADisplayLink`（`preferredFrameRateRange = 60...120 Hz`），由滚扫动量、点击复制轻推或微风脉冲按需唤醒；当所有卡片角位移 `< 0.04°` 且角速度 `< 0.40°/s` 时立即 `invalidate()` 并释放 `displayLink`，确保静息 CPU 为 `0%`；
- 摆动变换通过每卡独立的 `@Observable` 通道 `WeftPendulumCardChannel` 与叶子容器 `WeftPendulumSwayContainer` 隔离，120 Hz 摆动期间绝不触发卡片内部正文或其它卡片的 SwiftUI `body` 重算；
- `isolated deinit` 与 `dismiss()` 无条件休眠停机，`reduceMotion == true` 时完全旁路。

---

## 4. 渲染引擎分工与 120 Hz 零 Hitch 禁区

| 场景 | 推荐引擎 | 工程约束 |
|---|---|---|
| 控件、浮窗、织岛形态、主窗暖保留切页 | **SwiftUI Perceptual Spring (`JadeMotion`)** | 全链路 Render Server 合成，零布局重排，严格单调 `generation` 收尾 |
| 静默金纬流光与任务游龙玉丝（`DormantGoldRimNSView` / `IslandJadeBorderBeamLayerView`） | **CoreAnimation GPU (`CAShapeLayer` + `CAAnimation`)** | 0 CPU 定时器、0 SwiftUI body 重算 |
| 金纬悬垂卡片 2D 阻尼钟摆（`WeftPendulumPhysics`） | **自休眠 `CADisplayLink` + 叶子 `.rotationEffect`** | 仅白名单文件允许；能量收敛立即 `invalidate()`；`isolated deinit` 强回收 |
| 模态不确定加载（`JadeSpinner` / `JadeSkeleton`） | **受控 `.repeatForever`** | 仅限 `DesignSystem/Jade/`；`reduceMotion` 关闭且 `.onDisappear` 停机 |

### 强制渲染禁区（血泪踩坑固化）
1. **严禁 `Canvas(rendersAsynchronously: true)`（`MOT-01`）**：macOS 26/27 下会导致 `DisplayList.append` 堆损坏崩溃。
2. **严禁空闲 `TimelineView` 与 `Timer.scheduledTimer` / `Timer.publish`（`MOT-02` / `MOT-03`）**。
3. **严禁业务层 `.repeatForever(`（`MOT-04`）** 与 **脱离 `JadeMotion.resolve` / `reduceMotion` 守卫的裸动画（`MOT-05`）**。
4. **严禁新增旧式 `.spring(response:dampingFraction:)`（`MOT-06`）**：全仓统一收敛至 `Spring(duration:bounce:)` 感知弹簧令牌。
5. **严禁浮窗层使用 `NSAnimationContext.runAnimationGroup` / `NSAnimationContext.animate` 与白名单外 `CADisplayLink`（`MOT-07`）**。
6. **零离屏渲染与零动态阴影半径**：
   - 全宽装饰线条（如 `GoldenWeftCordView`）必须使用直接水平渐变描边，禁止叠加 `.blur(radius:)` + `.mask(LinearGradient)` 触发整行离屏缓冲；
   - 卡片悬停升起禁止动画化 `.shadow(radius:)`（每帧重栅格化高斯模糊阴影），必须使用静态双阴影纯 `.opacity` 交叉淡入淡出。
7. **拖拽进行中严禁触发布局重排动画**；主窗多 Tab 切换采用懒挂载暖保留 `ZStack`，禁止每切一次销毁重造整棵子视图树。

---

## 5. 性能与掉帧验收红线（`TC-PERF-01`）

1. **空转 CPU 基线**：Debug 原生 `--smoke` 第 3 样本主进程 CPU 须稳定在 **`< 0.1%`**。
2. **必须经 `open -n`（LaunchServices）启动实测**：终端直启的性能核调度比例偏高，严禁作为发布依据。
3. **120 Hz Hitch 基准**：使用内置 `--motion-bench` 场景探针与 `xctrace`（`Animation Hitches`，需先跑已知阻塞对照并设外层超时，警惕长录制 `ENOSPC`）对比重构前后主线程 RunLoop 阻塞峰值、P99 与超 `8.33 ms` 预算累计时长。

---

## 6. 自动化门禁清单（`MOT-01..07`）

运行 `python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py` 与 `EngineeringStandardsComplianceTests` 自动拦截：

- `MOT-01`：全仓禁止 `Canvas(rendersAsynchronously: true)`；
- `MOT-02`：全仓禁止 `TimelineView(` 驱动动画；
- `MOT-03`：全仓禁止 `Timer.scheduledTimer` / `Timer.publish`；
- `MOT-04`：业务层（`App/`、`Plugins/`、`WeaveKernel/`）禁止直接使用 `.repeatForever(`；
- `MOT-05`：业务层禁止脱离 `JadeMotion.resolve` 与 `reduceMotion` 守卫的裸 SwiftUI 动画；
- `MOT-06`：全仓生产代码禁止使用旧式 `.spring(response:`，强制采用 `Spring(duration:bounce:)` 感知弹簧单一真源；
- `MOT-07`：`DesignSystem/Jade/` 禁止 `NSAnimationContext.runAnimationGroup` / `NSAnimationContext.animate` 浮窗循环，且全仓 `CADisplayLink` 仅允许存在于自休眠物理白名单（`WeftPendulumPhysics.swift`、`IslandWukongStageOverlay.swift`）。
