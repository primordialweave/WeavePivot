# 织枢 WeavePivot — 织岛（Weave Island）工程与交互规格说明书 V2.0 正式定稿

> **文档版本**：V2.0 正式定稿（全状态刘海一体化融合修订） · **最后更新**：2026-11-18 · **适用范围**：织岛舞台（`WeaveKernel/StageHosts/` 与 `DesignSystem/Components/`）（对应需求 `ISL-01`、`ISL-02`、`ISL-03`）
> **核心准则**：在受支持的有刘海 MacBook 显示屏上，**织岛在全部六种状态下均紧贴屏幕最顶边（`panel.frame.maxY == screen.frame.maxY`），从物理刘海内部自然向外生长与收拢，严禁脱离刘海在下方悬挂分离式面板**；仅在无刘海外接显示器上切换为顶部独立液态玻璃胶囊。

---

## 1. 核心目标与系统边界（ADR-001 / ADR-004 / ADR-015）

1. **全状态刘海无缝生长（True Notch Fusion）**：
   - 物理刘海在浅色与深色系统外观下均为纯黑硬件；织岛无论是静默隐身（`dormant`）、悬停唤醒（`awake`）、轻量展开（`compact`）、完成微反馈（`result`）还是完整展开/异常提示（`expanded` / `error`），**窗口上沿始终与屏幕顶边零间距贴合**，采用顶部带内凹反向圆角（Concave Top-Shoulder Ears，半径 `10–12 pt`）的连续轮廓 `NotchIslandShape` 包裹物理刘海向外延展。
   - **彻底禁止「刘海 + 下方分离胶囊/卡片」的双体割裂结构**。
2. **仅用公开 API 实现**：通过自定义无边框非激活 `NSPanel`（`.borderless` + `.nonactivatingPanel`、`level = .statusBar`、重写公开方法 `constrainFrameRect(_:to:)` 放行顶边锚定）与 `NSScreen` 公开安全区/辅助顶区属性实现，零私有 API、不声称修改物理硬件。
3. **摄像头避让安全区（`cameraExclusionRect`）与菜单栏友好**：
   - 在织岛内部布局坐标系顶部中央，严格预留与物理缺口等大的避让矩形（如 14 英寸 MacBook Pro 实测 `185 × 32 pt`），任何文字、图标或可点击按钮严禁落入物理摄像头遮挡区内，自动分列于**刘海左翼（Left Wing）**、**刘海右翼（Right Wing）**及 **`safeAreaTop` 下方的一体延伸机身**。
   - 常态（`dormant`）0% 遮挡系统菜单；展开类状态属于瞬态交互，允许盖住刘海两侧菜单栏（ADR-004 2026-11-23 裁决，实测展开态每侧 `177.5 pt`），按 `Esc` 或移开点击即在 `180ms` 内缩回刘海。微唤醒（`awake`）按本规格尺寸实测每侧盖 `36 pt`，维护者 2026-11-23 裁决接受；指针离开即收回。
4. **无刘海屏幕一等公民降级（`detachedCapsule`）**：在外接无刘海显示器或无法校验双侧顶部辅助区的屏幕上，自动降级为菜单栏下方 `8pt` 居中的液态青玉胶囊。

---

## 2. 屏幕几何推导、`NotchIslandShape` 与曜黑青玉材质

### 2.1 摄像头缺口（Camera Gap）精确判定
对每个 `NSScreen` 动态读取 `frame`、`visibleFrame`、`safeAreaInsets.top`、`auxiliaryTopLeftArea` 与 `auxiliaryTopRightArea`：
- 当 `safeAreaTop > 0` 且左右辅助顶区合法覆盖顶边两侧（容差 `≤ 0.5 pt`）时，中央物理缺口为 `gap = CGRect(x: left.maxX, y: frame.maxY - safeAreaTop, width: right.minX - left.maxX, height: safeAreaTop)`，启用 **`notchFused`（刘海一体融合模式）**；否则启用 **`detachedCapsule`（无刘海独立胶囊模式）**。
- **半点坐标防凸出**：当 `gap.minX` 为半点（如 `663.5 pt`）时，`NSPanel` 外框使用 `floor/ceil` 整数点边界避免 WindowServer 取整产生 `0.5pt` 单侧凸出，内部 `NotchIslandShape` 按精确浮点中心绘制。

### 2.2 `NotchIslandShape` 顶肩内凹曲线与曜黑渐融液态玻璃
- **几何轮廓**：上沿 `y = 0` 紧贴屏幕顶边，左右顶角各向外延伸 `earRadius = 10 pt` 的内凹平滑二次/三次贝塞尔圆弧（使织岛如同从屏幕顶框自然流淌而出），两侧竖直向下并在底部以 `14–22 pt` 同心圆角收口。
- **光学材质连续性**：有刘海屏上，织岛顶部领口带（`0 ... safeAreaTop`）固定采用 `#000000` 纯光学黑以 100% 消隐硬件刘海接缝；`safeAreaTop` 以下平滑渐融至**深曜青玉液态玻璃**（深邃墨玉基底 `rgba(11, 23, 20, 0.91)` + 背景动态折射模糊 + 底部/侧缘 `1pt` 温润青玉 `#67D0B1` 高光流线），在浅色与深色桌面壁纸上均浑然一体。

---

## 3. 六态正交模型与尺寸规范（`presentationState` × `activeTasks`）

织岛可视展示态与后台任务队列（`activeTasks`）彻底正交解耦。**本表是织岛尺寸的唯一基准**（2026-11-19 维护者裁决：以六态曜黑原型 `PROTO-ISL-01/02` 为准），其余文档只引用不复述；数值为设计目标，真机安全区与菜单栏遮挡尚未验证：

| 可视状态 | 有刘海屏一体融合形态与尺寸（均自屏幕最顶边 `top = 0` 算起） | 视觉与布局结构 |
|---|---|---|
| `dormant`（静默态） | 宽 `= gap.width`（有实时翼位宣称时舒展至 `max(gap.width + 104, 290) pt`），高 `= safeAreaTop`（`32 pt`） | 纯 `#000000` 完全隐入物理刘海；无后台动态时零存在感，有实时任务/队列/告警宣称时仅在刘海左右翼微显图标与短状态 |
| `awake`（悬停感知态 / 双区拖放舱） | 悬停态宽 `gap.width + 56 pt`、高 `safeAreaTop + 6 pt`；文件磁吸 `SIG-05` 双区拖放舱宽 `468 pt`、高 `safeAreaTop + 96 pt` | 悬停态顶肩微张；文件拖近时直接展开「左 60% 收入织台 · 右 40% 挂上金纬」双区拖放舱（`±6 pt` 交界迟滞防抖） |
| `compact`（轻量速览态） | 宽 `488 pt`，高 `safeAreaTop + 46 pt`（`78 pt`） | 顶带左翼切换舱位/品牌徽记、右翼雾隐与任务态；下沿一体承载**持久单实例搜索框** + 剪贴板/截图/织台快捷图标 |
| `result`（完成反馈态） | 宽 `468 pt`，高 `safeAreaTop + 46 pt`（`78 pt`） | 左翼勾选 +「已收入织台 / 已挂上金纬」，下沿呈现缩略图 +「复制 / 置顶 / 查看」三按钮直达条，驻留 `600ms` |
| `expanded`（完整展开态） | 宽 `520 pt`，总高 `safeAreaTop + 248 pt`（`280 pt`，底圆角 `24 pt`） | 顶带左翼三舱位分段胶囊（枢台 / 货架 / 动态，支持双指横滑切换），右翼雾隐与关闭；机身三舱按需展示：① `Hub`（持久搜索栏 + 3 枚大动作磁贴 + 最近货架/拖放）；② `Shelf`（最多 8 条横向富预览卡，支持向外部应用 `.copy` 拖出与右键 `JadeContextMenu`）；③ `Activity`（粘贴队列微控 + 后台任务实时进度与取消） |
| `error`（异常提示态） | 宽 `480 pt`，总高 `safeAreaTop + 132 pt`（`164 pt`） | 顶部双翼显示告警徽标与关闭键，下方一体呈现未授权/失败说明及「打开系统设置 / 重试」按钮 |

---

## 4. 确定性状态流转与事件防抖铁律

- **动效令牌（ADR-012 / MOTION_STANDARD V2.0）**：`hoverWake = 150ms (bounce 0.08)`、`compactExpand = 240ms (bounce 0.18)`、`fullExpand = 300ms (bounce 0.16)`、`collapse = 200ms (bounce 0.0 临界阻尼)`、`completionHold = 600ms`（全链路响应 `MotionRhythm` 与 $C^1$ 速度注入；开启「减少动态效果」时退化为无弹跳快速切换）。
- **核心保护规则**：
  1. `pointerEntered` 仅触发视觉微唤醒，**绝不将面板设为 Key Window 抢夺打字焦点**；
  2. 按下 `Esc` 或点击岛外空白处将面板平滑缩回物理刘海（`dormant`），**正在运行的后台任务继续执行绝不取消**；
  3. 拖拽有效文件进入顶边感应区时自动从刘海展开 `expanded` 拖放槽并挂起一切超时收起定时器；
  4. 织岛处于 `dormant` 时若后台任务完成，绝不强行撑开面板干扰正在编码或全屏演示的用户。

---

## 5. 确定性状态转换表（2026-11-25 已并入 `SIG-02/03/05` 全部裁决）

> 本表与 ADR-012、ADR-017、ADR-018、ADR-019 保持一致；`poc/notch-window` 19 项单测与后续正式 `IslandStateMachine` 均以此为准。

| 当前态 | 事件 | 下一态 | 规则 |
|---|---|---|---|
| `dormant` | 指针进入 | `awake` | 经 `hoverWake` 防抖（自适应 `PointerSampler` 读指针）；绝不取 Key |
| `awake` | 指针离开 | `dormant` | 存在拖拽目标或显式面板时除外 |
| `dormant` / `awake` | 快捷键或单击 | `compact` | 仅显式操作触发；允许取 Key 以在零权限下支持 `Esc` 收起（前台应用与菜单栏归属不变） |
| `compact` | 点击展开 | `expanded` | 恢复逻辑焦点 |
| `compact` | 首个可见字符输入 | `expanded` | `SIG-03` 键盘优先检索展开结果列表（2026-11-25 裁决并入） |
| `compact` / `expanded` | `Esc` | `dormant` | 检索态先清空输入再收起；仅收面板，**不取消任务** |
| `dormant` / `awake` | 文件拖近织岛顶边 `60pt` 内 | `awake`（磁吸迎接） | `SIG-05` 仅限织岛附近水平区、仅认 `public.file-url`；非前台时临时禁止激活、不取 Key、挂起自动收起 |
| `awake`（磁吸迎接） | 文件拖离或松手/取消 | `dormant` | 碰过面板时 `draggingEnded` 即时收回；未碰过面板按 `Esc` 于松开鼠标后收回；恢复激活策略 |
| `awake`（磁吸迎接） / `expanded` | 收到有效投放 | `result` | 触发 `SIG-04` 玉振水波与触觉、恢复激活策略（若仍被激活则立即交还前台） |
| `expanded` | 有效拖拽进入 | `expanded` | 启用拖放槽，抑制超时 |
| `expanded` | 拖拽离开 | `expanded` | 清除高亮，超时恢复计时 |
| `dormant` / `awake` | 用户主动收入（截图/入台） | `result` | 主动操作配合 `SIG-02` 归岛飞线进入结果态，不抢焦（2026-11-25 裁决并入） |
| 任意 | 任务开始 | 不变 | 只更新徽标，不自动展开 |
| `compact` / `expanded` | 任务完成 | `result` | 仅在面板可见时展示瞬态结果并触发 `SIG-04` |
| `dormant` / `awake` | 任务完成 | 不变 | 被动徽标，不抢焦 |
| `result` | `completionHold` 到期 | `dormant` | 指针、焦点或拖拽仍在时除外 |
| 任意 | 任务失败 | 仅可见时进入 `error` | 错误持久保存在任务历史 |
| 任意 | 屏幕配置变化 | 保持逻辑态 | 重算位置，不安全时降级胶囊 |

- **事件优先级**：权限/安全中断 > 进行中的拖拽 > 用户显式操作 > 任务结果 > 被动悬停 > 超时（与 `INTERACTION_SPEC.md` 第 6 节一致）。
- **定时器**：每次转换递增代次，过期回调一律丢弃；`Esc` 先关子浮层再收面板；外部点击收起绝不删除或取消素材。

---

## 6. V0.1 标志性体验规格（ADR-019，仅有注入级 PoC 证据，真机手工未执行）

> 2026-11-21：`poc/island-fusion` 按本节数值实现并通过注入式自检，数值仍是起点而非定论；实测问题与待补规格见 [POC-FUSION 报告](../testing/reports/2026-11-21/POC-FUSION.md) 第 4、8 节。 2026-11-22 的真实掉帧数据见 [掉帧实测报告](../testing/reports/2026-11-22/POC-FUSION-HITCHES.md)。

### 6.1 墨晕生长（`SIG-01`）
- **做法**：把 `NotchIslandShape` 的遮罩先模糊再做阈值收敛，模糊半径在过渡前 `120 ms` 内由约 `10 pt` 降到 `0`，轮廓因此呈现由洇开到清晰的过程。织岛内容不参与模糊，只在轮廓稳定后淡入。
- **范围**：只作用于 `safeAreaTop` 以下的机身；领口与中央摄像头避让区保持纯黑实边。无刘海胶囊同样适用。
- **收起**：不反向晕开，按 `motion.collapse` 直接收回。
- **降级**：减少动态效果时为 `100 ms` 不透明度淡入；降低透明度时使用实色遮罩。
- **风险**：阈值收敛在浅色壁纸上可能出现灰边；120 Hz 下的开销未测。

### 6.2 归岛飞线（`SIG-02`）
- **触发**：仅限区域截图完成与用户点击「收入织台」。
- **路径**：自起点到织岛底缘中点的一条二次曲线，线宽 `1.5 pt`，颜色 `color.jade.primary`；最长 `32 pt` 的缩略图沿线移动并缩小，抵达时织岛进入 `result` 态。总时长 `320 ms`。
- **窗口**：单个忽略鼠标事件的透明覆盖窗，只覆盖起点所在屏幕，动画结束即销毁。
- **跨屏**：起点与织岛不在同一块屏幕时不画飞线，直接进入 `result` 态。
- **降级**：减少动态效果时不画飞线。

### 6.3 键盘优先检索（`SIG-03`）
- **进入**：`⌥Space` 使织岛进入 `compact` 并成为 Key 窗口，输入焦点落在隐形输入域；首个可见字符出现时扩展为 `expanded` 并显示结果列表。悬停唤起的织岛不取 Key，不进入检索。
- **结果**：分为剪贴板、织台、命令三组，每组最多 5 条；`150 ms` 输入防抖；匹配范围为文本正文、文件名、链接标题与命令名。
- **按键**：`↑/↓` 移动，`Return` 执行默认动作（素材为复制，命令为执行），`⌘Return` 收入织台，`Esc` 先清空输入、再收起。
- **隐私**：暂停记录期间仍可检索已有历史；雾隐开启时结果只显示类型与时间，不显示正文。
- **状态机影响**：第 5 节转换表已于 2026-11-25 裁决正式并入「`compact` + 首个可见字符输入 → `expanded`」与「`dormant` / `awake` + 用户主动收入 → `result`」两行。

---

## 7. 2026-11-28 织岛重构落地补充契约（三舱架构 × 原生液态玻璃 × 双向拖放）

1. **三舱架构与手势防冲突**：`expanded` 态内置 `Hub`（枢台）、`Shelf`（货架）、`Activity`（动态）三舱，顶带左翼以分段胶囊一键切换，支持双指横向滑扫切换（`IslandSwipeCompartmentRecognizer` 强制忽略触控板惯性 `momentumPhase`、纵向主手势以及 `Shelf` 横向滚动区）。
2. **持久单实例搜索框与 IME 兼容**：`compact` 与 `expanded` 共用同一无边框 `NSTextField`（`IslandSearchTextField`），消除首次展开重建 field editor 的卡顿，并检测 `textView.hasMarkedText()` 防止截获中文/日文/韩文输入法组字期间的 `Return` / 方向键 / `Esc`。
3. **刘海纯黑领口 + 机身原生无染色液态玻璃**：`IslandObsidianSurface` 在 `0 ... safeAreaTop` 强制叠加实色 `Color.black` 领口，在 `safeAreaTop` 以下且非静默/非墨晕态时挂载无染色 `.glassEffect(.regular, in: shape)`（规避 macOS 27.2.1 `Glass.regular.tint` 离屏缓存空白缺陷），并叠加动态跟随 `JadeMaterial` 的曜黑青玉底衬与底缘高光；`IslandPanel` 显式锁定 `NSAppearance(named: .darkAqua)`。
4. **织岛 ↔ 金纬严格互斥**：同为 `.statusBar + 1` 浮层，任一方显式展开或进入拖放态时立即收起另一方，悬停且 `weftHoverEnabled` 开启时直接移交金纬展开，杜绝双浮层在刘海下方堆叠。
5. **双向拖放安全隔离**：`Shelf` 卡片通过 AppKit `NSDraggingSource` 仅以 `.copy` 向外部应用拖出（`withinApplication` 返回 `[]`），并在拖出期间通过 `isOutboundDragActive` 屏蔽自身磁吸误唤与 `resignKey()` 自动收起；`SIG-05` 拖入双区舱将外部文件按 `60% / 40%` 分别路由至织台与金纬。

---

## 8. 2026-12-02 织岛 2.0 升级契约（`ADR-024` Phase 1 & Phase 2）

1. **视觉与尺寸**：轮廓全面采用 $G^2$ 三次贝塞尔超椭圆（`NotchIslandShape`）与 `14 pt` 羽化纯黑领口（`0...safeAreaTop` 严格 `#000000`）；提供 `.obsidianGlass` / `.pureObsidian` / `.celadonLustre` 三套气质预设与 `.compact` / `.standard` / `.spacious`（`0.90× / 1.00× / 1.12×`）三档宽度；`expanded` 态按 `Hub` / `Shelf` / `Activity` / `Search` 实际内容动态贴合高度，彻底消除固定空黑盒。
2. **120 Hz 流体物理、分层 Liquid Glass 形变与零重排渲染**：`context` 与 `layout` 在同一 `withAnimation` 事务中原子更新，内容层按终态宽度锚定并由动态外壳 `clipShape` 揭示；动效由 `IslandMotion` 统一派发（支持 `.fluidSpring` / `.snappy` / `.inkCalm` / `.followSystem` 四种风格，收起恒为临界阻尼 `bounce: 0.0`，支持 `MotionVelocityTracker` 驱动的横向跟手 Scrubbing、松手速度投射与 $C^1$ `interpolatingSpring` 速度注入）；贴合刘海的静默态恒守 `#000000` 纯黑（`ADR-015`），无刘海悬浮胶囊与展开后的领口下方岛体经由 `GlassEffectContainer` + `glassEffectID` 参与 macOS 26 原生 Liquid Glass 连续形变；`weaveJadeRipple` 由原生 SwiftUI `Animatable` + 多玉种 RGB Metal 着色器 120 Hz 驱动，零 60 Hz 轮询 `Timer`。
3. **四向触控板手势与金纬无缝让位**：`IslandVerticalPullRecognizer` 接管零 TCC 纵向双指橡皮筋拉出（`≥ 34 pt` 进 `compact`、`≥ 86 pt` 直进 `expanded`）与上滑推回（`≥ 36 pt` 回 `dormant`）；当悬停刘海已展开金纬时，直接双指向下拉出即刻取消悬停定时、收起金纬并置前织岛（同时保留金纬卡片区独立滚扫）。
4. **全面个性化与顶边真岛实时预览**：`UserSettings.island: IslandPreferences`（`WeavePluginKit/IslandPreferences.swift`，无损迁移旧字段）完整控制气质、尺寸、金纬/玉石双色韵 GPU 边光、动效风格、悬停行为（展开金纬 / 微醒织岛 / 仅漾边光）与灵敏度（`100 / 160 / 280 ms`）、单击直达 `compact`/`expanded`、微探头三形态（`slimTag` / `inlineWings` / `off`）、3–5 枚自选可重排枢台快捷磁贴、多屏跟随策略、无刘海屏三形态（悬空胶囊 / 顶边 `4 pt` 玉丝 / 贴顶拟态刘海）与居左/居中/居右、全屏应用策略以及 `NSWindow.sharingType = .none` 录屏自动隐身；设置侧栏独立一级页签「织岛」（专属 `.weaveIsland` 图标）内置不抢焦顶边真岛实时预览锁与水波/飞线/任务流光实机试播，织岛非卡片区支持右键 `JadeContextMenu` 原地微调。
5. **Phase 3 前沿光效与场景织席联动（`IslandOpticalEffects.swift`）**：后台任务运行或试播时，采用纯 GPU CoreAnimation 驱动的「游龙玉丝（`IslandJadeBorderBeamLayerView`）」沿 `NotchIslandShape.openRimPath()` 曲率轮廓流转（零 `Timer`、零 `.repeatForever`，任务归零立即停播归零空转 CPU）；右侧搭配 macOS 26 原生无染色 `GlassEffectContainer` + `glassEffectID` 液态玻璃卫星玉珠（`IslandLiquidSatelliteOverlay`，`28 × 28 pt` 展示实时任务/粘贴队列/雾隐徽标，点击直达对应舱室，展开时自动融合隐去且严格防裁切）；内置 `WorkspaceProfile`（如「专注演示」自动启用纯墨防误触 + 录屏隐身）与自定义 `CustomWorkspaceProfile` 支持可选织岛情景联动，并在切回「全能织枢」时通过 `islandPreferencesBeforeProfileOverride` 无损恢复用户原有个性化配置。

---

## 9. 2026-12-03 织岛 3.0 模块化插件、横向 `4 × 2` Bento 与紧凑弹性画布契约（`ADR-025`）

1. **职责收敛（Hub / Shelf / Weft）**：枢台（`Hub`）彻底移除底部近期素材条，仅承载紧凑搜索栏（`26 pt`）、紧凑快捷磁贴（`46 pt`）与可选插件横向 `4 × 2` Bento 微件网格（0 微件开启时自动收束为 `436 × 102 pt` 紧凑体量）；货架（`Shelf`）收敛为**纯织台文件工作舱**（`468 pt` 宽，仅同步 `DeskStore` 织台常驻条目，最多 `16` 项），内置曜黑青玉类型筛选胶囊（全部 / 图片 / 文档 / 链接）与匹配计数；金纬（`Weft`）继续专职悬停态剪贴板与近期素材速取。
2. **参考 iPhone 比例的横向 `4 × 2` 2D Bento 与紧凑弹性画布**：`IslandBentoGridSolver` 以严格 **`≤ 4 列 × ≤ 2 行`（上限 `8` 格，最多并排展示 `4` 枚 `2×1` 插件，绝不膨胀成纵向滚动高塔）** 二维矩阵横向优先紧凑装箱；单格基准 `132 × 84 pt`（间距 `8 pt`，`2×1 = 272 × 84 pt`，`2×2 = 272 × 176 pt`，卡片圆角 `15 pt`）；宿主由真二维 `IslandBento2DGridLayout` 按 `(col, row, colSpan, rowSpan)` 零空洞排布（如左侧 `2×2` 与右侧双行 `2×1` 齐平）。主体宽按 `1–2 列 = 436 pt`、`3 列 = 476 pt`、`4 列 = 576 pt` 收缩且 `≤ min(604 pt, 屏幕宽 × 48%)`；主体高 1 行 `194 pt`、2 行满格 `286 pt` 且 `≤ min(300 pt, 可见屏高 × 36%)`；外底圆角柔和为 `26 pt`；死守 `0...safeAreaTop` 纯黑领口（`ADR-015`）。
3. **双形态插件上岛与顶翼统一导航**：纯 Foundation 协议 `IslandWidgetContributing` 支持同一插件微件以「枢台 Bento 微件（`1×1 / 2×1 / 1×2 / 2×2`）」或「顶翼独立舱室（最多 `4` 枚，紧凑尺寸 `468 × 204–214 pt`，位于 `·` 分隔符之后）」单选/并存上岛；顶翼切换器胶囊统一采用 `Capsule(style: .circular)` + 渐变 `strokeBorder`（规避 macOS 27 窄胶囊纯色描边伪影），支持点击与触控板双指横扫统一遍历内建舱与插件舱；设置 → 织岛提供「岛上插件与微件」可视化配置，实时显示 `N / 8 格` 已占容量与超出 `4×2` 上限时的琥珀「`4×2 已满`」提示，内置 `FlowPlugin`（`builtin.flow.quickRuns`）、`QuickNotePlugin`（`builtin.quicknote.scratchpad`）与 `CalendarPlugin`（`builtin.calendar.agenda`）默认关闭按需开启。
4. **Step 2 本地便签与本地日程微件（`ADR-025` Step 2）**：配套专属液态青玉动态图标 `.quickNote` 与 `.calendar`（目录扩至 `211` 枚）；`QuickNotePlugin` 100% 本地离线经 `PluginDataStore`（`O_NOFOLLOW`/`0o600`）持久化，支持 `IslandObsidianDeclarativeView` 修订同步清空输入框、回车直接提交（`submit:draft`）、清单勾选、复制、存入织台（触发归岛飞线）与雾隐脱敏；`CalendarPlugin` 通过可选能力 `PluginCapability.calendarRead` → `OSPermissionKind.calendars` 接入「隐私与权限」审计中心，被动读取 `EKEventStore.authorizationStatus(for: .event)` 绝不静默弹窗，主动授权后按定时会议优先于全天横幅的顺序展示倒计时与一键复制 `https://` 会议链接，零后台轮询定时器且完整适配雾隐脱敏。
5. **Step 3 静默双翼微件实况、外部 `.weaveplugin` 上岛与音乐播控（`ADR-025` Step 3）**：
   - **静默双翼与卫星玉珠实况**：`IslandWidgetContributing.islandLiveWingSnapshot(widgetID:)` 经 `PluginRegistry` 按优先级汇入 `IslandStageHost.activeWidgetLiveWing` 与 `IslandSatelliteBadgeModel.widget`，刘海态左翼渲染图标、右翼渲染紧致数值（如 `14m` / `♪`），外侧浮现可点击直达对应舱室的液态玻璃卫星玉珠；无刘海屏同步渲染至 `detachedDormantLiveBar`；全程由单一真源 `liveDormantWingsActive(for:)` 驱动、纯事件刷新、零后台定时器、雾隐自动隐藏；
   - **第三方 `.weaveplugin` 双形态上岛**：`contributions.json` 支持 `islandWidgets`，JSC（`WeaveJSCWorker` 沙盒进程）与 ExtensionKit（XPC 强类型命令）均支持枢台 Bento + 顶翼独立舱 + 静默双翼，并强制阻断 `builtin.` 伪造 ID、重盖 `pluginID`、钳制双翼 `priority ≤ 19` 且优先走插件隔离词表（`PluginLocalizer`）；
   - **音乐播控微件（`MediaControlPlugin`）**：新增专属图标 `.skipPrevious`（目录扩至 `212` 枚），严守零私有 `MediaRemote` 与零联网，以公开 `DistributedNotificationCenter` 被动接收 Apple Music / Spotify 播放状态、公开 `NSAppleScript` 按需执行播控且永不自动拉起未运行播放器；`OSPermissionKind.automation` / `PluginCapability.mediaAutomation` 与 `NSAppleEventsUsageDescription` 透明接入权限审计中心；天气微件暂缓以保持 100% 本地离线。
