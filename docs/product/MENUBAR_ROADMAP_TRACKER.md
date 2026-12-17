# 织枢 WeavePivot — 敛星（`builtin.menubar`）竞品对标与演进规格台账

> **文档状态**：活文档（Living Spec & Roadmap Tracker） · **创建时间**：2026-12-13 · **最后更新**：2026-12-13
> **维护约定**：敛星（中文名「敛星」，英文名「Lianxing」，插件 ID `builtin.menubar`）后续各阶段功能演进以本文档作为唯一规格与进度追踪清单。**每完成一项需求，必须同步更新对应行的状态、落地代码路径、单测/实测结果及底部更新日志。**
> **权威关联**：[DECISIONS.md（ADR-033 / ADR-030 / ADR-015）](../decisions/DECISIONS.md) · [FEATURE_MATRIX.md](FEATURE_MATRIX.md) · [PRD.md](PRD.md) · [JADE_UI_STANDARD.md](../design/JADE_UI_STANDARD.md) · [MOTION_STANDARD.md](../design/MOTION_STANDARD.md) · [SWIFT_BACKEND_STANDARD.md](../engineering/SWIFT_BACKEND_STANDARD.md) · [TESTING_AND_L10N_STANDARD.md](../engineering/TESTING_AND_L10N_STANDARD.md)

---

## 一、第一性原理与不可逾越边界

### 1.1 真实目标与成功标准
配备物理刘海的 MacBook 在单屏或外接多屏切换时，右侧菜单栏可用空间受限，高频第三方托盘图标极易被刘海截断或堆叠成视觉噪点。敛星解决的真实问题只有三个：
1. **顶部清净**：按应用级规则精准敛入冗余菜单栏图标，避免刘海遮挡与视觉干扰。
2. **1 秒直达**：需要触达任意已敛入应用时，通过键盘热键、织岛独立舱室或菜单栏独立黑金浮窗，一步完成检索、单应用临时放行与 `AXPress` / 窗口唤起，用完自动无感归位。
3. **零隐私与性能代价**：坚持**零屏幕录制（Screen Recording）权限**、零空闲轮询（`0%` 空闲 CPU）、100% 本地离线，且完美兼容 macOS 26/27 原生 Liquid Glass 与多屏几何。

### 1.2 明确不做的边界（Anti-Goals）
为避免走入传统菜单栏工具的隐私争议与系统脆弱性陷阱，以下能力**明确排除（Out of Scope）**：
- **严禁引入 Screen Recording 权限抓拍实时状态栏动态小图**（如实时网速数字 / CPU 文本位图）：避免 macOS 每周录屏授权提示、系统紫点隐私灯与持续抓帧耗电；动态系统监控由织枢原生织岛微件承接。
- **严禁强行魔改系统菜单栏外观外壳**（假圆角、描边、分割胶囊、自定义底色叠加）：与 macOS 26/27 Liquid Glass 渲染及织岛物理刘海光学黑贴合美学冲突，且随系统小版本高维护成本。
- **严禁使用 `CGEvent` 模拟鼠标拖拽硬重排系统顶部原生图标**：在 macOS 27 `MenuBarAgent` 统一托管架构下极易劫持用户光标或破坏系统图标状态。
- **严禁引入空闲定时轮询（`MOT-02`）**：所有屏幕、情景、电源、雾隐联动必须采用系统公开通知与事件驱动。
- **严禁打破插件物理隔离（`BKD-03` / `BKD-08`）**：`WeaveMenuBarPlugin` 不得直接 `import` 其它内置插件，跨模块协作（如情景模式、雾隐盾）一律通过 `WeavePluginKit` 契约与 `App/` 组合根桥接。

---

## 二、进度总览

| 阶段 | 总项数 | 已完成 | 进行中 | 待开发 | 当前状态 |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Phase 0：双引擎底座与织岛/菜单栏双入口基线（已落地）** | 6 | 6 | 0 | 0 | ✅ 已完成 |
| **Phase 1：高频操控与全键盘直达（P0 · Must）** | 5 | 5 | 0 | 0 | ✅ 已完成 |
| **Phase 2：多屏自适应与织枢生态联动（P1 · Should）** | 3 | 3 | 0 | 0 | ✅ 已完成 |
| **Phase 3：紧凑「星盘」双视图与低摩擦触发（P2 · Should/Could）** | 3 | 3 | 0 | 0 | ✅ 已完成 |
| **Phase 4：配置迁移、系统项协同与可选实验项（P3 · Could/Conditional）** | 3 | 2 | 0 | 0（1 项 PoC 结案不合入） | ✅ 已完成 |
| **合计** | **20** | **19** | **0** | **0（1 项 PoC 结案暂缓）** | **19 / 20 落地 + 1 项 PoC 结案（Phase 0–4 全收官）** |

---

## 三、主流竞品横向对标与取舍矩阵

> 对标范围：Bartender 5/6（商业旗舰）、Hidden Bar（开源极简）、Ice（开源标杆）、CapyBar（macOS 26/27 Assessment Mode 先行者）。

| 能力域 | 关键能力 | Bartender | Hidden Bar | Ice | CapyBar | **敛星（Lianxing）目标** |
| :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| **隐藏机制** | 零录屏权限精准按 App 隐藏 | ❌（依赖录屏） | ⚠️（垫片受限） | ❌（依赖录屏） | ✅（27 专属） | **✅ 双引擎（27+ Assessment + 公开垫片）** |
| | 触发后单应用临时放行 + 自动重敛 | ✅ | 仅整栏 | 仅整栏 | ⚠️ | **✅ 单应用精细放行（其余保持隐藏）** |
| **分区模型** | 常驻可见 / 敛入 / 永隐三态分层 | ✅ | 双区 | ✅（核心口碑） | 双区 | **✅ 三态标签化（零脆弱拖拽）** |
| | 星标置顶与面板内自定义排序 | ✅ | ❌ | ✅ | ❌ | **✅ Phase 1（启用 `pinnedBundleIDs`）** |
| | 多状态项应用（`×N`）子项展开触发 | ✅ | ❌ | ✅ | ⚠️ | **✅ Phase 1** |
| **极速触达** | 全局热键全键盘检索（含拼音首字母） | ✅（Quick Search） | ❌ | ✅ | 轻量 | **✅ Phase 1（零录屏、瞬开）** |
| | 次级图标展开栏（紧凑一屏直达） | ✅（Bartender Bar） | ❌ | ✅（Ice Bar） | ❌ | **✅ Phase 3（黑金紧凑「星盘」视图）** |
| | 悬停 / 顶栏滚轮轻触发 | ✅ | ❌ | ✅ | ❌ | **✅ Phase 3（接入织岛防误触联防）** |
| **场景自动化** | 刘海屏 vs 外接宽屏自动切方案 | ✅（Triggers） | ❌ | ❌ | ❌ | **✅ Phase 2（纯屏幕通知 0 轮询）** |
| | **情景模式 + 雾隐盾一键联动** | ❌ | ❌ | ❌ | ❌ | **✅ Phase 2（织枢独有护城河）** |
| | 电源 / 溢出自动触发 | ✅ | ❌ | ❌ | ❌ | **✅ Phase 2（精选零耗电触发器）** |
| **外观魔改** | 菜单栏染底色 / 假圆角 / 描边壳 | ✅ | ❌ | ✅ | ❌ | **❌ 明确不做（守护原生 Liquid Glass）** |
| **迁移扩展** | 本地 JSON 配置导入导出 | ✅ | ❌ | ⚠️ | ❌ | **✅ Phase 4（100% 本地离线）** |

---

## 四、数据模型与架构演进设计（Phase 1–4 共享骨架）

### 4.1 持久化模型幂等升级（`menubar-state-v1.json` 兼容演进）
保持文件名与向后兼容解码（所有新增字段均在自定义 `init(from:)` 中提供默认值，老配置零损失无缝读取）：

```swift
/// 应用在敛星中的三态可见层级（Phase 1）
public enum MenuBarAppTier: String, Codable, Sendable, Equatable {
    /// 常驻顶部系统菜单栏（豁免自动敛入与一键全敛）
    case pinnedVisible
    /// 常规敛入（平时隐藏；触发「临时显形」时回显顶部）
    case collected
    /// 永隐（即使「临时显形」也不放回顶部，仅通过敛星面板或搜索按需单点唤起）
    case alwaysHidden
}

/// 单击唤起后的自动重敛策略（Phase 1）
public enum MenuBarAutoRehidePolicy: String, Codable, Sendable, Equatable, CaseIterable {
    case immediate      // 触发后立即重敛（~0.8s 留出菜单弹出窗口）
    case after3Seconds
    case after5Seconds
    case after10Seconds
    case onAppSwitch    // 前台切换回其他应用时重敛（默认保底 15s）
    case manual         // 仅在手动关闭/再次点击时重敛
}

/// 敛星面板视图模式（Phase 3）
public enum MenuBarDeckDisplayMode: String, Codable, Sendable, Equatable {
    case detailedList    // 2 列带应用名瓦片（当前默认）
    case compactStarGrid // 每行 6–8 枚原生图标紧凑「星盘」
}
```

- **向后兼容迁移规则**：
  - 既有 `hiddenBundleIDs` 自动映射为 `.collected`；新增 `alwaysHiddenBundleIDs: Set<String>` 与 `pinnedVisibleBundleIDs: Set<String>`（三集合在写入口强制互斥），确保老版单调白名单计算公式 `allowed = (known ∪ running) − effectiveHidden` 平滑扩展为：
    - 常规隐藏态：`effectiveHidden = collected ∪ alwaysHidden − temporarilyAllowed`
    - 临时显形态（`isTemporarilyRevealed == true`）：`effectiveHidden = alwaysHidden − temporarilyAllowed`
    - 常驻锁定项（`pinnedVisible`）：始终从 `effectiveHidden` 中剔除，且自动敛入规则跳过该集合。
  - 新增 `pinnedOrder: [String]` 与 `pinnedBundleIDs` 同步维护星标置顶区排序。

### 4.2 声明式视图与模块边界约束
- **零 UI 导入守卫（`BKD-01`）**：`WeavePluginKit` 中的 `JadeMenuBarDeckModel` / `JadeMenuBarDeckAppItem` 仅扩展纯值字段（如 `tier: String`、`isPinned: Bool`、`subItems: [JadeMenuBarSubItem]`、`displayMode: String`、`filterMode: String`），禁止在 `WeavePluginKit` 引入 `SwiftUI` / `AppKit`。
- **零跨插件耦合（`BKD-03`）**：情景模式切换、雾隐盾开关与显示屏幕变化通过 `MenuBarPluginHostActions` / `PluginContextServices` 回调注入 `WeaveMenuBarPlugin`，不在插件内直接引用 `IslandStageHost` 或其他插件模块。
- **缺图必生门禁（`JUI-15`）**：若 Phase 1–3 需要新增语义图标（如「永隐深藏」「紧凑星盘视图」「屏幕预设」）且 `JadeIconName`（现有 213 枚）无准确语义匹配，实施前必须通过 `.agents/skills/jade-icons` 生成专属液态青玉动态图标并通过 `python3 scripts/wp.py icons` 校验，禁止随手借用无关图标。
- **防冲突快捷键约定（`ADR-022`）**：`⇧⌘M` 已被雾隐护盾（`SIG-06`）占用，敛星新增「快速检索菜单栏应用」快捷指令（`ActionID.quickSearch`）默认保持 `defaultCombination: nil`（由用户在「设置 → 快捷键」按需绑定，界面提示建议 `⌥⇧⌘B`），零默认热键冲突。

---

## 五、全量功能追踪与验收清单

状态约定：`[ ]` 待开发 · `[~]` 进行中 · `[x]` 已完成 · `[-]` 经裁决暂缓/取消。

### Phase 0：双引擎底座与双入口基线（已落地，作为后续回归基准）

| ID | 状态 | 任务项 | 已落地能力与约束 | 落地文件 / 验收集 |
| :--- | :---: | :--- | :--- | :--- |
| `MB-P0-01` | `[x]` | **双引擎菜单栏隐藏架构（`ADR-033`）** | 隔离 ObjC `WeaveMenuBarAssessmentBridge`（macOS 27+ ABI 签名校验 + `/Applications` 安装锁 + 3s 超时 fail-open + 时钟区防阻塞挂起）与公开 `NSStatusItem` 占位回退；`com.apple.*` 与自身永久豁免 | `MenuBarHidingEngine.swift`, `WeaveMenuBarAssessmentBridge.m`, `MenuBarPluginTests` |
| `MB-P0-02` | `[x]` | **公开 AX 扫描与多路径唤起** | `AXExtrasMenuBar` + macOS 27 `MenuBarAgent` 槽位树双路发现（0.25s 超时、限并发、0 录屏权限）；触发时实时解析存活 PID，`AXPress` 无响应自动回退 `NSRunningApplication.activate()` | `MenuBarScannerService.swift`, `MenuBarPluginTests` |
| `MB-P0-03` | `[x]` | **织岛独立黑金舱室 + 菜单栏独立图标双入口** | 织岛专属 `.dedicatedCompartment` 舱室与菜单栏固定图标左键黑金下拉浮窗（全链路 `.obsidianGold` 锁定，不串入全局青玉绿）；外部浮窗弹出隔离织岛悬停防误唤金纬 | `JadeObsidianMenuBarDeckView.swift`, `ShellMenuController.swift`, `JadePopover.swift`, `IslandStageView.swift` |
| `MB-P0-04` | `[x]` | **单应用临时放行与运行中已敛入项可点击** | 点击已敛入运行中应用时缓存 `cachedItemsByBundleID` / `"bundle:"` 合成项 + 仅单应用临时放行 + 120ms 稳定后重探活体 AX 项 + 自动重敛，其余隐藏图标不回弹 | `MenuBarPlugin.swift`, `testHiddenRunningAppRemovedFromAXScanRemainsClickableAndReprobesOnTrigger` |
| `MB-P0-05` | `[x]` | **权限引导中心（拖拽式授权体验）** | 独立黑金权限中心窗，被动检测辅助功能信任（启动绝不弹窗），点击引导跳转系统设置并监听授权翻转自动重扫刷新 | `PermissionCenterWindowController.swift`, `MenuBarPlugin.swift` |
| `MB-P0-06` | `[x]` | **雾隐脱敏与持久化防脏数据** | 雾隐开启自动遮蔽第三方应用名；启动与扫描全链路清洗历史遗留 `com.apple.*` 与自身 Bundle ID；专属动态图标 `.menuBarStars` | `MenuBarPlugin.swift`, `JadeIconGlyphs` |

---

### Phase 1：高频操控与全键盘直达（P0 · Must）

| ID | 状态 | 门禁 | 任务项 | 核心设计与行为规格 | 验收标准（`TC-*`） | 落地文件 / 验收集 |
| :--- | :---: | :---: | :--- | :--- | :--- | :--- |
| `MB-P1-01` | `[x]` | **Must** | **三态分层管理（常驻 / 敛入 / 永隐）** | 在 `MenuBarPersistedState` 扩展 `alwaysHiddenBundleIDs` 与 `pinnedVisibleBundleIDs`（与 `hiddenBundleIDs` 互斥）；「临时显形」仅释放 `.collected`，`.alwaysHidden` 继续隐藏；自动敛入跳过 `.pinnedVisible`；UI 提供简洁三态切换（主钮切换敛入/放出，右键二级动作切换「常驻可见 / 敛入 / 永隐」） | `TC-MB-101`：已通过 `testPhase1ThreeTierExclusivityRevealAndLegacyDecode`（三集合互斥、临时显形保持 `.alwaysHidden` 隐藏、`autoHideNewApps` 跳过 `.pinnedVisible`、老版 v1 JSON 零丢失兼容解码） | `MenuBarModels.swift`, `MenuBarAllowlist.swift`, `MenuBarPlugin.swift`, `PluginDeclarativeUI.swift`, `JadeObsidianMenuBarDeckView.swift`, `Plugins.xcstrings`, `MenuBarPluginTests.swift` |
| `MB-P1-02` | `[x]` | **Must** | **全键盘流快速检索（Quick Search）** | 新增 `ActionID.quickSearch` 全局快捷指令（`defaultCombination: nil`，避开 `⇧⌘M` 雾隐盾）直接打开敛星独立黑金浮窗（未钉菜单栏时回退织岛敛星舱室）并自动聚焦 `JadeResponderSearchField`；本地离线 `CFStringTransform` 拼音全拼/首字母 + 英文/驼峰首字母匹配；支持 `↑/↓` 移动黑金选框、`↵` 立即唤起选中项、`⌘↵` 切换敛入/放出、`Esc` 清空/失焦/收起浮窗 | `TC-MB-102`：已通过 `testPhase1OfflinePinyinSearchAndQuickSearchShortcut`（`wyy`/`wangyi`/`dd`/`wp` 离线命中、无默认热键冲突、`autoFocusSearchToken` 递增与 `openQuickSearch` 联动） | `MenuBarSearchMatcher.swift`, `MenuBarPlugin.swift`, `JadeResponderSearchField.swift`, `JadeObsidianMenuBarDeckView.swift`, `ShellMenuController.swift`, `PluginServiceBrokers.swift`, `MenuBarPluginTests.swift` |
| `MB-P1-03` | `[x]` | **Must** | **星标置顶（Pinned Favorites）与排序** | 激活 `MenuBarPersistedState.pinnedBundleIDs` + `pinnedOrder`，置顶应用固定展示在敛星面板最上方「常驻星位」分组；支持右键星标置顶/取消置顶及上移/下移排序并持久化保存 | `TC-MB-103`：已通过 `testPhase1FavoritePinningAndOrderPersistence`（置顶、上移排序、跨重启持久化还原与取消置顶即时归位） | `MenuBarModels.swift`, `MenuBarPlugin.swift`, `PluginDeclarativeUI.swift`, `JadeObsidianMenuBarDeckView.swift`, `MenuBarPluginTests.swift` |
| `MB-P1-04` | `[x]` | **Should** | **多状态项应用子项展开（`×N` 精细触发）** | 在 `JadeMenuBarDeckAppItem` 中附带 `subItems`（包含每个状态项的 `id`、`itemTitle`、`itemIndex`、`isOverflowed`）；即使应用已敛入仍保留完整缓存子项；点击 `×N` 徽章或右键子菜单弹出黑金菜单精准触发指定 `itemIndex` 的 `AXPress` | `TC-MB-104`：已通过 `testPhase1MultiStatusItemSubItemsPreservedAndTriggeredPrecisely`（3 枚状态项在敛入态完整保留并精准触发 `itemIndex == 1` 无串点） | `PluginDeclarativeUI.swift`, `MenuBarModels.swift`, `MenuBarPlugin.swift`, `JadeObsidianMenuBarDeckView.swift`, `MenuBarScannerService.swift`, `MenuBarPluginTests.swift` |
| `MB-P1-05` | `[x]` | **Must** | **可配自动重敛策略（Auto-Rehide Policy）** | 在「设置 → 敛星」新增重敛策略下拉项（`immediate` / `3s` / `5s` / `10s` / `onAppSwitch` / `manual`）；`onAppSwitch` 仅在存在 `temporarilyAllowedBundleIDs` 时按需挂载 `NSWorkspace.didActivateApplicationNotification` 监听并在切走/清空/失活/`deinit` 立即卸载（0 空闲监听，`BKD-12` 合规） | `TC-MB-105`：已通过 `testPhase1AutoRehidePoliciesOnAppSwitchAndManual`（`onAppSwitch` 同应用不误收、切换其它应用立即重敛；`manual` 永不自动收回；`immediate` 0.8s 自动重敛） | `MenuBarModels.swift`, `MenuBarPlugin.swift`, `Plugins.xcstrings`, `MenuBarPluginTests.swift` |

---

### Phase 2：多屏自适应与织枢生态联动（P1 · Should）

| ID | 状态 | 门禁 | 任务项 | 核心设计与行为规格 | 验收标准（`TC-*`） | 落地文件 / 验收集 |
| :--- | :---: | :---: | :--- | :--- | :--- | :--- |
| `MB-P2-01` | `[x]` | **Should** | **屏幕自适应预设（Display-Aware Profiles）** | 监听公开 `NSApplication.didChangeScreenParametersNotification`（0 轮询），按当前主屏是否具备物理刘海（`auxiliaryTopLeftArea` 与 `auxiliaryTopRightArea` 均非空）或宽度 `< 1600 pt` 划分为 `.notchCompact` 与 `.externalWide`；外接宽屏支持 `followDefault` / `onlyAlwaysHidden` / `customProfile`（`wideDisplayHiddenBundleIDs`），拔掉外接屏即时切回刘海方案且去重防抖 | `TC-MB-201`：已通过 `testDisplayAwareProfileSwitchesOnTopologyAndDeduplicates`（刘海屏 ↔ 宽屏自动切生效隐藏集、重复相同拓扑不重复刷新、切回刘海精确复原） | `MenuBarProfileEngine.swift`, `MenuBarTriggerMonitor.swift`, `MenuBarModels.swift`, `MenuBarPlugin.swift`, `Plugins.xcstrings`, `MenuBarPluginTests.swift` |
| `MB-P2-02` | `[x]` | **Should** | **织枢情景模式（`WorkspaceProfile`）与雾隐盾联动** | 经 `context.services?.eventBus`（`PluginKernelEvent.workspaceProfileChanged` / `.mistShieldChanged`）与 `MenuBarPluginHostActions.currentWorkspaceProfileID` 零跨插件耦合接入（`BKD-03`）；支持情景绑定（`inherit` / `onlyAlwaysHidden` / `hideAllThirdParty` / `customSet`，默认 `focusPresentation` 自动敛入全部第三方）与雾隐盾联动策略（`off` / `hideAdditionalApps` / `hideAllThirdParty`），退出即原子还原前序布局，不改写原持久化三态集合 | `TC-MB-202`：已通过 `testWorkspaceProfileAndMistShieldEventBusLinkageRestoresCleanly` 与 `testPhase2PersistedStateDecodesLegacyJSONAndRoundTrips`（事件总线驱动、雾隐严格隐藏不被临时显形放行、退出雾隐/切回情景原子复原且原 `hiddenBundleIDs` 零改动） | `MenuBarProfileEngine.swift`, `MenuBarModels.swift`, `MenuBarPlugin.swift`, `PluginServiceBrokers.swift`, `Plugins.xcstrings`, `MenuBarPluginTests.swift` |
| `MB-P2-03` | `[x]` | **Could** | **精选零耗电智能触发器（Smart Triggers）** | 纯事件驱动零轮询 3 类触发器：① **刘海溢出自敛**（`MenuBarAutoHidePolicy`: `off` / `always` / `onNotchOverflow`，向后兼容旧 `autoHideNewApps`）；② **电源态放行**（公开 `IOKit.ps` `IOPSNotificationCreateRunLoopSource` + `NSProcessInfoPowerStateDidChange`，电池/低电量态放行 `batteryVisibleBundleIDs` 或默认电量工具且受雾隐严格隐藏压制，插电自动重敛，`stop()` + `isolated deinit` 100% 注销满足 `BKD-12`）；③ **焦点/演示免打扰**（由 `focusPresentation` 情景与雾隐严格叠加驱动） | `TC-MB-203`：已通过 `testNotchOverflowAutoHideTriggerRespectsDisplayAndOverflow` 与 `testBatteryRevealTriggerReleasesPowerAppsAndMistOverrides`（仅刘海+溢出触发自敛、电池态临时放行不改写持久化集、雾隐优先压制、插电重敛、停用彻底注销监听源） | `MenuBarTriggerMonitor.swift`, `MenuBarProfileEngine.swift`, `MenuBarPlugin.swift`, `Plugins.xcstrings`, `MenuBarPluginTests.swift` |

---

### Phase 3：紧凑「星盘」双视图与低摩擦触发（P2 · Should / Could）

| ID | 状态 | 门禁 | 任务项 | 核心设计与行为规格 | 验收标准（`TC-*`） | 落地文件 / 验收集 |
| :--- | :---: | :---: | :--- | :--- | :--- | :--- |
| `MB-P3-01` | `[x]` | **Should** | **双视图切换（详情列表 ↔ 紧凑图标「星盘」）** | 敛星顶栏新增视图切换按钮（`.grid` / `.list`，遵循 `JUI-15` 图标唯一性校验），在「2 列详版瓦片（`.detailedList`）」与「紧凑黑金星盘（`.compactStarGrid`，`42×42 pt` 单元格 + `6 pt` 间距，浮窗首屏 40 枚、织岛舱室首屏 30 枚原生高分 App 图标）」间无缝切换；星盘下每枚图标叠加鎏金/琥珀/深藏状态环、右上星标与黑金 `JadeTooltip`（应用名 + 分层），单击唤起、右键切三态/星标/子项；直接复用 `MenuBarDeckIconCache` 零录屏，完整适配 `accessibilityReduceTransparency` 与 `accessibilityReduceMotion` | `TC-MB-301`：`testPhase3DualViewStarGridFits24PlusAppsAndPersistsMode`（浮窗 40 / 织岛 30 均 `≥ 24` 首屏免滚、26 应用离屏渲染验证、`deckDisplayMode` 跨重启持久化） | `PluginDeclarativeUI.swift`, `MenuBarModels.swift`, `MenuBarPlugin.swift`, `JadeObsidianMenuBarDeckView.swift`, `Plugins.xcstrings`, `MenuBarPluginTests.swift` |
| `MB-P3-02` | `[x]` | **Could** | **悬停 / 顶栏滚轮轻触发（Hover & Scroll Reveal）** | 两个可选开关（均默认关闭，关闭时零追踪视图与零全局滚轮监听）：① `hoverRevealPopoverEnabled`：光标悬停在敛星独立菜单栏按钮上 `220 ms` 自动展开黑金浮窗（`MenuBarHoverTrackingOverlayView`，显式 `clipsToBounds = true` 防 macOS 26 `visibleRect` 膨胀、`hitTest -> nil` 透传点击）；② `menuBarScrollRevealEnabled`：光标在顶部系统菜单栏空白区轻滚切换「临时显形」（`MenuBarGestureRevealController`，排除 `islandExclusionRect` 及左右 `24 pt` 安全带、惯性滚轮、雾隐与活跃浮层）；触发前均调用 `islandHost.cancelPendingHoverWake()` 并收起已展开金纬，主类声明 `isolated deinit` 满足 `BKD-12` | `TC-MB-302`：`testPhase3HoverAndScrollRevealRespectsAntiAccidentalTriggerAndZeroIdleMonitors`（默认关闭零监听、刘海排除带/雾隐/惯性/冷却拦截、悬停与顶栏滚轮触发期间 `IslandStageHost` 保持 `.dormant` 且金纬不被唤醒、关闭开关立即彻底卸载） | `MenuBarGestureRevealController.swift`, `ShellMenuController.swift`, `PluginServiceBrokers.swift`, `MenuBarModels.swift`, `MenuBarPlugin.swift`, `Plugins.xcstrings`, `MenuBarPluginTests.swift` |
| `MB-P3-03` | `[x]` | **Should** | **状态筛选胶囊与已卸载/未运行历史净化** | 面板新增轻量本地状态筛选胶囊「全部 / 运行中 / 已敛入」（`JadeMenuBarDeckFilterMode`，纯呈现过滤绝不改写隐藏引擎）；未运行的持久化历史项默认折叠于底部「未运行（N）」可展开区（搜索仅命中未运行项时自动展开）；提供一键「清理已卸载」（`.broom`），经 `isAppInstalledProvider`（默认 `NSWorkspace.shared.urlForApplication(withBundleIdentifier:) != nil`）仅清除本地已卸载且未运行的 Bundle ID（全量清理所有持久化集合/映射），已安装但未运行项完整保留 | `TC-MB-303`：`testPhase3StatusFilterNonMutatingAndCleanupUninstalledPreservesInstalledHistory`（三态筛选不改写 `currentEffectiveResolution()` 与持久化状态；清理仅移除已卸载应用并完整保留已安装未运行项） | `PluginDeclarativeUI.swift`, `MenuBarModels.swift`, `MenuBarPlugin.swift`, `JadeObsidianMenuBarDeckView.swift`, `Plugins.xcstrings`, `MenuBarPluginTests.swift` |

---

### Phase 4：配置迁移、系统项协同与可选实验项（P3 · Could / Conditional）

| ID | 状态 | 门禁 | 任务项 | 核心设计与行为规格 | 验收标准（`TC-*`） | 落地文件 / 验收集 |
| :--- | :---: | :---: | :--- | :--- | :--- | :--- |
| `MB-P4-01` | `[x]` | **Could** | **本地 JSON 配置导入 / 导出** | 在「设置 → 敛星」经 `ApplicationController` 组合根桥接（严守 `BKD-08`，`PluginSettingsHostView` 零 `import WeaveMenuBarPlugin`）提供标准 `JadeFileDialog.save` / `JadeFileDialog.open` 导出与导入带 `schemaVersion: 1` 的纯 JSON 快照（覆盖三态分区、星标置顶与顺序、宽屏预设、情景绑定、雾隐策略、电池放行、自动敛入/重敛策略与星盘视图模式）；`MenuBarConfigTransfer` 严格校验字节上限（`512 KiB`）、`schemaVersion` 范围、Bundle ID 字符/格式规范，自动剔除 `com.apple.*` 与自身 Bundle ID，原子拒绝畸形 JSON / 非法版本 / 非法 ID 不破坏既有状态，且绝不自动越权开启 `systemBarHidingEnabled` / `enginePreference` / `hoverRevealPopoverEnabled` / `menuBarScrollRevealEnabled` | `TC-MB-401`：`testPhase4JSONConfigExportImportValidationAndZeroEscalation`（导出→清空→导入完整还原全量三态分组与预设；`com.apple.*` 与自身 Bundle ID 全量剔除；畸形 JSON / 未知 `schemaVersion` / 非法 ID / 超大载荷原子拒绝且既有配置纹丝不动；零权限与敏感开关越权） | `MenuBarConfigTransfer.swift`, `MenuBarPlugin.swift`, `ApplicationController+PluginEcosystem.swift`, `PluginSettingsHostView.swift`, `Plugins.xcstrings`, `MenuBarPluginTests.swift` |
| `MB-P4-02` | `[x]` | **Could** | **系统控制中心项只读协同** | 在「设置 → 敛星」新增默认关闭的开关「查看系统项占用说明」（`showSystemIndicatorsGuide`）：开启后只读枚举当前占用顶部菜单栏宽度的 `com.apple.*` 系统指示器（`LiveAXMenuBarScanner.scanSystemIndicatorsReadOnly()` 仅只读 `AXExtrasMenuBar` 元数据、零 `AXPress`/零修改）并展示计数与宽度说明，附带公开 `x-apple.systempreferences:com.apple.ControlCenter-Settings.extension` 一键直达「系统设置 → 控制中心」手动调整；严格只读，绝不将任何 `com.apple.*` 写入 `hiddenBundleIDs`、`alwaysHiddenBundleIDs`、`pinnedVisibleBundleIDs`、`knownBundleIDs`、`discoveredItems` 或 Assessment Mode 白名单 | `TC-MB-402`：`testPhase4ReadOnlySystemIndicatorsGuideAndControlCenterURL`（默认关闭返回空集；开启后只读呈现全部 `com.apple.*` 指示器且零污染 `hiddenBundleIDs`/`alwaysHiddenBundleIDs`/`knownBundleIDs`/`discoveredItems` 与 Assessment Mode 白名单；校验公开控制中心深链；关闭即清空只读缓存） | `MenuBarModels.swift`, `MenuBarScannerService.swift`, `MenuBarPlugin.swift`, `ApplicationController+PluginEcosystem.swift`, `PluginSettingsHostView.swift`, `Plugins.xcstrings`, `MenuBarPluginTests.swift` |
| `MB-P4-03` | `[-]` | **Conditional** | **菜单栏图标紧凑间距（实验室项 · PoC 结案暂缓合入）** | 在独立隔离目录 `poc/menubar-spacing/` 完成自动化实测（`probe.swift` + `run_poc.sh` + `README.md`，零改动生产代码）：于 Apple Silicon `macOS 27.2.1 (26B131)` 验证：① 扫描公开 `AppKit.framework/Headers/` 确认 `NSStatusItemSpacing` 与 `NSStatusItemSelectionPadding` **未列入公开 SDK 头文件**（属未文档化 `NSGlobalDomain` 私有偏好键）；② 写入 `NSStatusItemSpacing=6`、`NSStatusItemSelectionPadding=4` 后新建 `NSStatusItem` 实测宽度完全不变（`37 pt` / `39 pt`），无法热生效且需强制重启 `ControlCenter` 或注销重登；③ `defaults delete -g` 可无损一键还原回未设置态。依据 `AGENTS.md §3 & §7` 公开 API 红线与热生效体验门槛，**PoC 报告建议不合入生产**，保留隔离验证记录供维护者 ADR 裁决 | PoC 实测报告与自动化无损还原脚本已完成并留档于 `poc/menubar-spacing/README.md`；结论：**暂缓 / 不合入生产** | `poc/menubar-spacing/probe.swift`, `poc/menubar-spacing/run_poc.sh`, `poc/menubar-spacing/README.md`（隔离目录，未合入生产） |

---

## 六、质量、安全与无障碍强制验收门禁

每一项需求合入前，必须满足以下全部硬指标：
1. **工程规范门禁**：`python3 scripts/check-engineering-standards.py --self-test && python3 scripts/check-engineering-standards.py` **0 违规**（覆盖 `BKD-01/03/05/08/10/11/12`、`MOT-01~05`、`JUI-01~15`、`L10N-01~03`、`TST-01/02`、`PRJ-01/02`、`SEC-01`）。
2. **双语齐备**：所有新增界面文案必须同步补齐 `zh-Hans` 与 `en`（`Plugins.xcstrings` / `Localizable.xcstrings`），无硬编码中文/英文与悬空键。
3. **无障碍与降级**：
   - 全键盘可达（`Tab` / `↑↓` / `↵` / `Esc`），VoiceOver 朗读包含应用名与三态状态（不靠颜色孤立传意）；
   - `accessibilityReduceMotion` 下关闭弹性位移动画；
   - `accessibilityReduceTransparency` 下保持实底高对比墨玉底色。
4. **隐私与 Fail-Open**：
   - 严禁新增联网、严禁触碰屏幕录制权限、日志经 `LogRedactor` 脱敏且严禁打印用户已安装应用全集；
   - 任何异常、停用、崩溃必须保证 Assessment Mode 立即释权并恢复全部顶部图标。
5. **构建与测试**：
   - `swift build && swift test`（14 模块 0 警告 + `WeaveCoreTests` 全绿）；
   - `xcodebuild test ... -only-testing:WeavePivotTests/MenuBarPluginTests` 全绿，且涉及 `NSWindow`/`NSPanel` 的单测严格遵守 `TST-02`（`isReleasedWhenClosed = false` + `orderOut(nil)`）。

---

## 七、更新日志

| 日期 | 变更摘要 | 关联提交 / 状态 |
| :--- | :--- | :--- |
| 2026-12-13 | 初版建档：盘点 Phase 0 已落地基线（6 项），完成对标 Bartender / Hidden Bar / Ice / CapyBar 的四阶段规格规划（`MB-P1-01` ～ `MB-P4-03`）、数据模型兼容演进方案与反模式边界 | 文档已落盘，待评审 / 排期启动 Phase 1 |
| 2026-12-13 | **Phase 1 全部交付（`MB-P1-01` ～ `MB-P1-05`）**：落地三态分层（常驻/敛入/永隐 + 临时显形保永隐）、全键盘流快速检索（离线 `CFStringTransform` 拼音/英文词首 + `↑/↓/↵/⌘↵/Esc` + `ActionID.quickSearch`）、星标置顶与上/下移持久化排序、多状态项 `×N` 黑金子项菜单精准触发及 6 档自动重敛策略（含按需挂载 `onAppSwitch` 监听）；全栈 47 条门禁 0 违规、`WeaveCoreTests` 109/109、`MenuBarPluginTests` 24/24、`JadeDesignSystemAndIconsTests` 65/65 全绿，Release 安装包已签发至 `/Applications/WeavePivot.app` | Phase 1 完成（总进度 11 / 20 · 55.0%） |
| 2026-12-13 | **Phase 2 全部交付（`MB-P2-01` ～ `MB-P2-03`）**：新增无副作用纯组合引擎 `MenuBarProfileEngine` 与零轮询事件监听器 `MenuBarTriggerMonitor`（`NSApplication.didChangeScreenParametersNotification` + `IOKit.ps` `IOPSNotificationCreateRunLoopSource` + `NSProcessInfoPowerStateDidChange`，`isolated deinit` 全清理），落地屏幕自适应预设（刘海紧凑 ↔ 外接宽屏）、经 `eventBus` 零耦合联动的织枢情景模式（含默认 `focusPresentation` 全敛）与雾隐盾严格覆盖策略、刘海溢出自敛（`off`/`always`/`onNotchOverflow`）与电池态电源工具放行；补齐 `menubar.automation` 设置分组与 15 组中英双语文案；47 条门禁 0 违规、`WeaveCoreTests` 110/110、`MenuBarPluginTests` 29/29、`JadeDesignSystemAndIconsTests` 65/65 全绿 | Phase 2 完成（总进度 14 / 20 · 70.0%） |
| 2026-12-13 | **Phase 3 全部交付（`MB-P3-01` ～ `MB-P3-03`）**：落地双视图切换（2 列详版 ↔ 紧凑黑金「星盘」`42×42 pt` 单元格 + `6 pt` 间距，浮窗首屏 40 / 织岛首屏 30 均 `≥ 24` 且持久化 `deckDisplayMode`）、悬停/顶栏滚轮零误触轻触发（新增 `MenuBarGestureRevealController` + `clipsToBounds = true` `MenuBarHoverTrackingOverlayView`，默认全关零监听、排除刘海安全带/雾隐/惯性/冷却，触发前取消织岛悬停唤醒并收起金纬，主类 `isolated deinit` 满足 `BKD-12`）与本地非修改态状态筛选胶囊（全部/运行中/已敛入）+ 底部折叠「未运行（N）」+ 一键「清理已卸载」（`.broom`，仅清已卸载项、保留已安装未运行项）；补齐 11 条中英双语文案与 4 项 Phase 3 专项单测；47 条门禁 0 违规、`WeaveCoreTests` 115/115、`MenuBarPluginTests` 33/33 全绿，Release 安装包已签发至 `/Applications/WeavePivot.app` | Phase 3 完成（总进度 17 / 20 · 85.0%） |
| 2026-12-13 | **Phase 4 全面收官（`MB-P4-01` ～ `MB-P4-03`）**：落地本地 JSON 配置导入/导出（新增 `MenuBarConfigTransfer.swift`：`schemaVersion: 1`、`512 KiB` 上限、宽松字段兼容、Bundle ID 严格格式校验、`com.apple.*` & 自身 Bundle ID 全量剔除、异常原子拒绝不污染既有状态且绝不自动越权开启权限/引擎/悬停/滚轮开关；经 `ApplicationController+PluginEcosystem.swift` 组合根桥接并在 `PluginSettingsHostView.swift` 接入 `JadeFileDialog.save`/`.open`，严守 `BKD-08` 零跨层导入）、系统控制中心项只读协同（`showSystemIndicatorsGuide` 默认关闭，`LiveAXMenuBarScanner.scanSystemIndicatorsReadOnly()` 仅只读 `AXExtrasMenuBar` 元数据零修改、绝不写入隐藏/白名单集合，附公开 `x-apple.systempreferences:com.apple.ControlCenter-Settings.extension` 一键直达）以及 `MB-P4-03` 菜单栏紧凑间距独立 PoC 验证（`poc/menubar-spacing/` 于 `macOS 27.2.1 (26B131)` 实测确认 `NSStatusItemSpacing`/`NSStatusItemSelectionPadding` 非公开 AppKit 头文件且无法对新建状态项热生效、`defaults delete -g` 无损还原，依 `AGENTS.md §3 & §7` 建议不合入生产）；补齐 12 条中英双语文案与 2 项 Phase 4 专项单测；47 条门禁 0 违规、`WeaveCoreTests` 127/127、`MenuBarPluginTests` 35/35、`PluginContractsAndSettingsTests` 12/12 全绿，Release 安装包已签发至 `/Applications/WeavePivot.app` | Phase 4 完成（19 / 20 落地 + 1 项 PoC 结案暂缓，Phase 0–4 全收官） |
