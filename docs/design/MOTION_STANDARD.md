# 织枢 WeavePivot — 动效与渲染性能强制标准（Motion & Rendering Standard）

> **文档状态**：正式强制标准（V1.0） · **最后更新**：2026-11-29 · **目标平台**：macOS 26.0+（含 120 Hz ProMotion）
> **上位权威**：[AGENTS.md](../../AGENTS.md) · [DECISIONS.md（ADR-012 / ADR-015 / ADR-019 / ADR-021）](../decisions/DECISIONS.md) · [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md)
> **代码单一真源**：[JadeTokens.swift（`JadeMotion`）](../../WeavePivot/DesignSystem/Jade/JadeTokens.swift#L71-L123) · [NotchIslandShape.swift（`DormantGoldRimNSView`）](../../WeavePivot/DesignSystem/Components/NotchIslandShape.swift)
> **自动化门禁**：[scripts/check-engineering-standards.py](../../scripts/check-engineering-standards.py)（`MOT-01..05`）与 `EngineeringStandardsComplianceTests`

---

## 1. 动效设计五大原则

1. **一切动效必须可打断（Interruptible）**：优先使用临界阻尼或微弹物理弹簧，用户连续悬停、快速切页或按 `Esc` 随时可逆打断，绝不锁死交互。
2. **零空闲渲染与零空闲定时器（Zero Idle Cost）**：静止页面、静默织岛与停用插件不得维持常驻 CPU 定时器或无意义每帧重绘（`--smoke` 空转第 3 样本 CPU 须接近 `0%`）。
3. **单一真源令牌**：常规界面过渡一律调用 `JadeMotion`，避免各视图随意手写零散时长与曲线（以本标准同步的 `JadeMotion` 真实参数为准，取代 `DESIGN_SYSTEM.md §7` 中早期静态草表）。
4. **展示动效与业务状态解耦**：按 `Esc` 收起动画绝不取消后台任务；后台任务结束的微光/提示绝不抢占前台应用焦点。
5. **100% 适配「减少动态效果（Reduce Motion）」**：所有 SwiftUI 与 CoreAnimation 动效必须显式处理 `accessibilityReduceMotion`。

---

## 2. `JadeMotion` 标准曲线与使用矩阵

### 2.1 主窗与组件标准动效（`JadeTokens.swift` 唯一真源）

| 令牌 | 参数 | 适用场景 | `Reduce Motion` 替代 |
|---|---|---|---|
| `JadeMotion.hover` | `140 ms` · `timingCurve(0.23, 1.0, 0.32, 1.0)` | 按钮/卡片/图标悬停态、光泽浮起 | `nil`（瞬时切换） |
| `JadeMotion.interactive` | `180 ms` · `spring(duration: 0.18, bounce: 0.14)` | 开关拨动、勾选、下拉箭头旋转、缩放切换 | `nil`（瞬时切换） |
| `JadeMotion.page` | `210 ms` · `spring(duration: 0.21, bounce: 0.0)` | 主窗切页、外观预览栏显隐、工作模式切换（零过冲） | `nil`（瞬时切换） |
| `JadeMotion.enter` | `230 ms` · `spring(duration: 0.23, bounce: 0.08)` | 悬浮工具条、批量操作岛、搜索栏、横幅与 Toast 入场 | `.identity`（无位移缩放） |
| `JadeMotion.selection` | `240 ms` · `spring(duration: 0.24, bounce: 0.12)` | 侧栏 `matchedGeometryEffect` 选态滑块、分段指示滑块 | `nil`（瞬时切换） |

**强制调用范式**：
```swift
// ✅ 正确：始终通过 JadeMotion.resolve 注入 reduceMotion
.animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)

withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
    selectedDestination = destination
}

// ✅ 正确：过渡使用内置降级工厂
.transition(JadeMotion.revealTransition(reduceMotion: reduceMotion))
.transition(JadeMotion.scaleRevealTransition(reduceMotion: reduceMotion))
```

### 2.2 织岛与金纬专项物理时长（`WEAVE_ISLAND_SPEC` / `WEAVE_WEFT_INTERACTION_SPEC`）

| 专项过渡 | 基准时长与曲线 | `Reduce Motion` 替代 |
|---|---|---|
| 织岛悬停微醒（`hoverWake`） | `150 ms` · `easeOut` | `0 ms` 瞬时切换 |
| 织岛轻量展开（`compactExpand`） | `220 ms` · `spring(duration: 0.22, bounce: 0.15)` | `100 ms` 纯不透明度淡入 |
| 织岛完整展开（`fullExpand`） | `280 ms` · `spring(duration: 0.28, bounce: 0.12)` | `120 ms` 纯不透明度切换 |
| 织岛收起（`collapse`） | `180 ms` · `easeIn` | `80 ms` 线性淡出 |
| 完成驻留（`completionHold`） | `600 ms` 静态驻留后收起 | 保持 `600 ms` 驻留后直接淡出 |
| 归岛飞线（`ReturnFlightSpec`） | 仅主动收纳时触发（剪贴板自动采集禁触发） | 直接跳过飞线，改为轻量完成回执 |
| 金纬玉笺悬带入场/微风摆动 | 临界/柔和弹簧（`0.34–0.45 s`） | 直接静态落位，取消摆动 |

---

## 3. 渲染引擎分工铁律：SwiftUI vs CoreAnimation GPU 合成

| 场景 | 推荐引擎 | 原因与工程约束 |
|---|---|---|
| 常规控件状态、侧栏/分段滑块、面板展开、Toast/Sheet | **SwiftUI `JadeMotion`** | 自动可打断、语义清晰、与 SwiftUI 布局树同步 |
| 低频环境光/金丝流光（如织岛静默金纬 `DormantGoldRimNSView`） | **CoreAnimation（`CAShapeLayer` + `CAGradientLayer` + `CAAnimation`）** | 全程由 WindowServer GPU 合成，**0 CPU 定时器、0 SwiftUI body 重算**；须与 SwiftUI 兜底路径共享单一色板真源（如 `DormantGoldRimPalette`） |
| 复杂矢量图标微动效（`JadeIcon`） | **单次悬停/激活触发的 SwiftUI 属性插值** | 静止态 0 动画、严禁空闲常驻微动 |
| 模态不确定加载（`JadeSpinner` / `JadeSkeleton`） | **受控 `.repeatForever`（`Reduce Motion` 时关闭，`onDisappear` 必须置 `false` 停机）** | 仅允许在正在加载的瞬态视图存在，卸载即零开销 |

---

## 4. 渲染与稳定性五大禁区（血泪踩坑固化）

1. **严禁使用 `Canvas(rendersAsynchronously: true)`（`MOT-01`）**：
   - `HANDOFF.MD §6.1` 真机压测证实，在 macOS 26/27 下将异步 `Canvas` 用作遮罩或与降低透明度混用会触发 SwiftUI 内部 `DisplayList.append` 堆损坏崩溃（7 次崩 5 次）。任何 `Canvas` 必须在主线程同步绘制并控制复杂度。
2. **严禁常驻模糊画布或每帧重画遮罩**：
   - 带 `blur > 0` 的墨晕/光晕层仅可在过渡期间存在；过渡稳定后立即切换回普通 `Shape`，并用 `.transition(.identity)` 衔接，防止收起或列表刷新时单轮主线程卡顿超过 `100 ms`。
3. **严禁空闲 `TimelineView`、`Timer.scheduledTimer` 与未门控 `.repeatForever`（`MOT-02` / `MOT-03` / `MOT-04`）**：
   - 视图层禁止引入 `TimelineView` 或 `Timer.scheduledTimer` 驱动动画；
   - `.repeatForever` 仅允许存在于 `DesignSystem/Jade/` 底层加载原语（`JadeSpinner`、`JadeSkeleton`），且**必须同时满足**：① 受 `reduceMotion` 门控关闭；② 在 `.onDisappear` 中重置状态停止动画。业务视图严禁直接使用 `.repeatForever`。
4. **拖拽进行中严禁触发布局重排动画**：
   - 拖放悬停与磁吸命中期间禁止对容器尺寸/网格执行重排动画，避免命中区抖动导致丢放。
5. **严禁在业务视图直接手写无 `reduceMotion` 检查的裸动画（`MOT-05`）**：
   - `WeavePivot/App/` 与 `WeavePivot/Plugins/` 中调用 `withAnimation(...)` 或 `.animation(...)` 时，必须通过 `JadeMotion.resolve(...)` 或处于显式 `if reduceMotion` 守卫分支内。
   - **Swift 6 注意**：自定义 `Animatable` 视图的 `animatableData` 必须标注 `nonisolated`，避免跨主 actor 一致性报错。

---

## 5. 性能与掉帧验收红线（`TC-PERF-01`）

1. **空转 CPU 基线**：Debug 原生 `--smoke` 结束前采集的 3 组空转样本中，第 3 样本主进程 CPU 须稳定在 **`< 0.1%`**（当前基线实测 `0.003%–0.03%`）。
2. **禁止用显示链路回调间隔判断掉帧**：ProMotion 屏会自适应降刷，回调变长不等于掉帧；真实卡顿必须使用主线程 RunLoop 占用或 Instruments `Hitches` + `os_signpost` 测量。
3. **性能实测必须通过 `open`（LaunchServices）启动**：终端直启拿到性能核比例（约 21%）远高于用户双击启动（约 7%），直启结果偏乐观不可作为发布依据；录制 `xctrace` 时必须先录已知阻塞对照并设外层超时。

---

## 6. 自动化门禁清单

运行 `python3 scripts/check-engineering-standards.py` 与 `EngineeringStandardsComplianceTests` 自动拦截：

- `MOT-01`：全仓禁止 `Canvas(rendersAsynchronously: true)`；
- `MOT-02`：全仓禁止 `TimelineView(` 驱动动画；
- `MOT-03`：全仓禁止 `Timer.scheduledTimer` / `Timer.publish`；
- `MOT-04`：业务层（`App/`、`Plugins/`、`WeaveKernel/`）禁止直接使用 `.repeatForever(`（仅 `DesignSystem/` 受控加载原语白名单允许）；
- `MOT-05`：业务层禁止脱离 `JadeMotion.resolve` 与 `reduceMotion` 守卫的裸 `.animation(.spring/ease...)` / `withAnimation(.spring/ease...)`。
