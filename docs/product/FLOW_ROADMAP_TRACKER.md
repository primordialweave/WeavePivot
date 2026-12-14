# 织枢 WeavePivot — 织流架构重构与演进追踪台账（Flow Roadmap Tracker）

> **文档状态**：活文档（Living Tracker） · **创建时间**：2026-12-02 · **最后更新**：2026-12-13
> **维护约定**：织流（`builtin.flow` / `WeaveKernel/FlowEngine`）架构重构与多阶段能力演进以本文档作为唯一进度清单。**每完成一项需求，必须同步更新对应行的状态、落地代码路径、测试/实测结果及底部变更日志。**
> **关联基准**：[PRODUCT_VISION.md](PRODUCT_VISION.md) · [FEATURE_MATRIX.md](FEATURE_MATRIX.md) · [DECISIONS.md](../decisions/DECISIONS.md)（`ADR-016` / `ADR-022` / `ADR-023`）· [TOOLBOX_ROADMAP_TRACKER.md](TOOLBOX_ROADMAP_TRACKER.md) · [CAPTURE_ROADMAP_TRACKER.md](CAPTURE_ROADMAP_TRACKER.md) · [JADE_UI_STANDARD.md](../design/JADE_UI_STANDARD.md) · [SWIFT_BACKEND_STANDARD.md](../engineering/SWIFT_BACKEND_STANDARD.md) · [MOTION_STANDARD.md](../design/MOTION_STANDARD.md)

---

## 一、已拍板产品与架构决策（2026-12-02 维护者确认 · `ADR-023`）

1. **终结双引擎与模式分裂（单引擎 + 织方模板）**：
   - 下线旧版 `FlowPresetRunner` 独立 UI 模式与重复执行逻辑（保留薄兼容门面以保障既有 API/单测零破坏），将原 V0.2 预设与高频组合统一升级为 **「织方模板（Flow Recipes）」**，与用户自定义工作流共享单一 `WorkflowOrchestrator` 引擎与持久化模型。
   - **清晰分工**：工具箱（Toolbox）聚焦「单点精雕」的交互式工坊；织流（Weave Flow）聚焦「经纬成脉 · 一次编排、全场景一键复用」的确定性素材流转管道。
2. **主窗口页面形态锁定为「优化后的三栏织流工坊」**：
   - **左栏（织流库）**：我的织流（收藏/织岛落槽标记/快捷运行/右键管理）+ 可折叠「织方模板」库 + 新建与 `.weaveflow` 导入导出；移除旧版「编排室 / 预设」双模式切换。
   - **中栏（可视化流水线画布）**：**显式输入源卡片**（支持拖入文件 / 载入剪贴板 / 从织台选取 / 真实微缩胶片预览，彻底告别空选择暗扫全库 500 条）→ **可拖拽重排与原位插入的算子链**（连接线显示流动介质与体积变化，分类+兼容优先+拼音检索选板）→ **固定交付出口卡片**。
   - **右栏（双页签自适应检视器）**：**步骤参数**（含滑块、多选、目录选择、变量模板与快捷热键入口）与 **产物与轨迹**（运行完原地预览文本/缩略图/体积前后对比，支持一键复制、青玉贴屏与原生 `NSItemProvider` 拖出，以及分步耗时与断点重试）。
3. **微内核真·统一算子契约与流式载荷（`ADR-016` / `BKD-03`）**：
   - 所有插件算子统一走 `FlowStepExecuting` + `UTType` 端口静态校验，将工具箱 20 工坊高频能力（AI 抠图、目标体积压图、EXIF/GPS 洗白、PDF 合并/渲染、结构化格式互转、文本隐私脱敏、正则替换、视频转 GIF 等）与剪贴板/截图算子全面接入织流。
   - 升级 `PluginFlowItem` 支持文件句柄流式传递（大载荷落 `0o700` 受管临时区防爆内存，结束自动清理，绝不触碰外部原件）与结构化元数据；支持限流并发与单项容错策略。
4. **全场景零摩擦触发闭环（80% 无需打开主窗口）**：
   - 织台/剪贴板/金纬右键与批量栏新增「交付织流 ▸」按 `UTType` 智能筛选匹配工作流一键后台直跑；
   - 织岛顶边拖拽（`SIG-05`）支持最多 3 个用户置顶的 **Drop-to-Flow 织流落槽**；
   - 截图 Quick Access 浮卡与精修台支持一键接续匹配织流；
   - 依托 `ADR-022` 动态热键契约为每条自定义织流注册独立全局快捷键，升级 `AppIntents` 动态暴露用户织流实体。

---

## 二、进度总览

| 阶段 | 总项数 | 已完成 | 进行中 | 待开发 | 当前状态 |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Phase 1：单引擎重构 + 统一算子 + 三栏工坊 + 全场景直跑** | 11 | 11 | 0 | 0 | ✅ 已完成 |
| **Phase 2：轻流控（条件/多路）+ 安全目录守望 + 场景织席联动** | 5 | 5 | 0 | 0 | ✅ 已完成 |
| **Phase 3：端侧 `FoundationModels` 智能织流 + `.weaveflow` 社区生态** | 4 | 4 | 0 | 0 | ✅ 已完成 |
| **合计** | **20** | **20** | **0** | **0** | **20 / 20** |

---

## 三、全量功能追踪清单

状态约定：`[ ]` 待开发 · `[~]` 进行中 · `[x]` 已完成 · `[-]` 经裁决暂缓/取消。

### Phase 1：单引擎重构、统一算子注册表、优化三栏工坊与全场景触发闭环

| ID | 状态 | 模块层级 | 重构项名称 | 核心能力与原生实现 | 关联文件 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `FLOW-P1-00` | `[x]` | 治理与决策 | **活文档追踪台账与 `ADR-023` 架构定稿** | 建档 `FLOW_ROADMAP_TRACKER.md` 并于 `DECISIONS.md` 固化 `ADR-023` 四项核心决策 | `FLOW_ROADMAP_TRACKER.md`, `DECISIONS.md` |
| `FLOW-P1-01` | `[x]` | 契约层 (`WeavePluginKit`) | **流式 `PluginFlowItem`、富参数控件与算子分类元数据** | 扩展 `PluginSettingValue`（`double`/`stringList`）、`PluginSettingControl`（`slider`/`multiSelect`/`folderPicker`/`templateText`）、`FlowStepDescriptor`（分类/并发/检索词）与 `PluginFlowItem`（`fileURL` 流式载荷 + `metadata`），100% 向后兼容 | `WeavePlugin.swift`, `PluginContributions.swift`, `PluginSettingsHostView.swift`, `JSCPluginRuntime.swift` |
| `FLOW-P1-02` | `[x]` | 内核引擎 (`FlowEngine`) | **单引擎收口、织方模板库、`.weaveflow` 编解码与真实 `UTType` 校验** | 下线双模式割裂，新增 6 大精选织方模板、`.weaveflow` 安全导入导出（清外路径）、`core.filterItems` 筛选步、基于 `FlowStepDescriptor` 的真实 `UTType` 端口链路校验、单项容错策略与撤销/重做栈；`FlowPresetRunner` 收口为统一引擎门面 | `WorkflowModels.swift`, `FlowPresetRunner.swift`, `FlowRuleSuggestor.swift` |
| `FLOW-P1-03` | `[x]` | 内核引擎 (`FlowEngine`) | **限流并发、临时流式溢出、分步快照与 live 产物模型** | `WorkflowOrchestrator` 支持多源显式输入（文件/剪贴板/织台，禁空选暗扫 500 条）、`>4MB` 临时文件流式暂存、受控 `TaskGroup` 批次并发、单项错误跳过、每步输入→输出体积/计数快照、`lastRunOutputs` 产物预览及 `flowDefaultStepTimeoutSeconds` 真实生效 | `WorkflowOrchestrator.swift`, `FlowPlugin.swift` |
| `FLOW-P1-04` | `[x]` | 插件算子生态 (`Plugins`) | **工具箱 12 算子 + 剪贴板 2 算子 + 截图 4 算子统一接入** | `ArchiveConvertPlugin` 开放 12 枚高频离线算子（AI 抠图、目标体积压图、EXIF 洗白、PDF 合并/渲染图、结构化互转、文本脱敏、正则替换、编解码、校验和、视频转 GIF 等）；`ClipboardPlugin` 开放文本变换与合并算子；`CapturePlugin` 补齐 4 算子完整参数与元数据，全系遵循 `JUI-15` 唯一专属图标 | `ArchiveConvertPlugin.swift`, `ClipboardPlugin.swift`, `CapturePlugin.swift`, `ApplicationController+PluginEcosystem.swift` |
| `FLOW-P1-05` | `[x]` | 表现层 (`FlowPlugin`) | **优化三栏织流工坊：左库 + 中栏显式输入/可拖拽算子链/交付卡** | 移除「编排/预设」双模式；左栏「我的织流 + 可折叠织方模板 + 导入导出」；中栏显式输入卡（支持拖文件/拉剪贴板/选织台/微缩胶片条）、可拖拽重排与原位 `+` 插入的算子链、流动介质胶囊与固定交付出口卡；带分类/兼容置顶/拼音搜索的 `JadePopover` 算子选板 | `FlowHubView.swift`, `ShellViews.swift` |
| `FLOW-P1-06` | `[x]` | 表现层 (`FlowPlugin`) | **右栏双签检视器：富参数编辑 + 原位产物预览与直拖出** | 步骤参数区全面支持新参数控件与变量 Token 快捷插入；产物与轨迹区原地呈现输出卡片（文本一键复制、图片体积对比/青玉贴屏、文件 `NSItemProvider` 原生拖出）及分步耗时/断点重试 | `FlowHubView.swift` |
| `FLOW-P1-07` | `[x]` | 全场景触发 (`Desk`/`Clip`/`Weft`) | **织台、剪贴板与金纬右键/批量栏「交付织流 ▸」一键后台直跑** | 按所选素材 `UTType` 自动筛选匹配工作流，点击即后台静默运行（进度上织岛双翼，零切页、零抢焦），保留「在织流工坊中打开…」入口 | `DeskHubView.swift`, `ClipboardHubView.swift`, `WeaveWeftHost.swift`, `ApplicationController.swift` |
| `FLOW-P1-08` | `[x]` | 全场景触发 (`Island`) | **织岛顶边 Drop-to-Flow 置顶织流落槽（`SIG-05` 进阶）** | 扩展 `IslandDropZone` 支持 `.flow(UUID)`，有置顶落槽时在织岛拖拽坞底部并列呈现最多 3 枚常用织流槽，文件松手直接入流处理并触发玉振水波与完成回馈；无置顶槽时 100% 保持原双区几何不变 | `IslandGeometry.swift`, `IslandStageHost.swift`, `IslandStageView.swift`, `ApplicationController.swift` |
| `FLOW-P1-09` | `[x]` | 全场景触发 (`Capture`) | **截图 Quick Access 浮卡 & 截图工坊一键直跑图像织流** | 在截图 Quick Access 浮卡与截图工坊接入图像兼容织流快捷入口，实现「截图 → 自动脱敏/装裱/压图/OCR」一键连招 | `CaptureQuickAccessPanel.swift`, `CaptureHubView.swift`, `CapturePlugin.swift`, `ApplicationController.swift` |
| `FLOW-P1-10` | `[x]` | 全场景触发 (`Shortcuts`/`Intents`) | **单流独立全局热键 + 动态 `AppIntents` 工作流实体** | `FlowPlugin` 接入 `ShortcutContributing`/`ShortcutExecuting` 动态注册每条工作流热键并在设置页管理（含删流自动注销）；`WeaveAppIntents` 暴露 `WeaveFlowEntity` + `RunWeaveFlowIntent` 支持文本/文件入参直跑 | `FlowPlugin.swift`, `GlobalShortcutManager.swift`, `WeaveAppIntents.swift`, `ApplicationController.swift` |

### Phase 2：轻流控与主动安全触发（已完成）

| ID | 状态 | 模块层级 | 规划能力 | 核心设计边界与落地文件 |
| :--- | :---: | :--- | :--- | :--- |
| `FLOW-P2-01` | `[x]` | 内核引擎 / 表现层 | **条件滤网（If / Route）** | 8 类条件谓词（素材类型 / 体积上下限 KB / 图片宽与高零解码头读 / 文件名正则 / 文本关键词 / 批次数）、`elsePassthrough` 控制、1 层深度限嵌套与分支 UTType 静态校验、`.weaveflow` 递归脱敏导入导出、缩进双泳道画布与专属青玉图标 `.flowBranch`（`WorkflowModels.swift`, `WorkflowValidationAndExport.swift`, `WorkflowOrchestrator+StepRunners.swift`, `FlowHubView+AutomationAndBranches.swift`） |
| `FLOW-P2-02` | `[x]` | 内核引擎 / 表现层 | **多路分发（Tee / Split）** | 同一输入快照 `async let` 双支线并行分发（如截图同时「支线 A: OCR 进剪贴板」+「支线 B: 脱敏装裱入织台」）、跨分支防重复入台、`branchSummary` 轨迹徽标、2 套内置 Phase 2 配方及专属青玉图标 `.flowFork`（`WorkflowModels.swift`, `WorkflowOrchestrator+StepRunners.swift`, `WorkflowOrchestrator+Execution.swift`, `FlowHubView+AutomationAndBranches.swift`） |
| `FLOW-P2-03` | `[x]` | 内核引擎 / 表现层 | **跨步骤变量与上下文表达式** | 纯零 UI 求值器 `WorkflowExpressionEvaluator` 支持 `{stepN.text}`、`{stepN.count}`、`{stepN.name}`、`{sourceApp}`、`{date}`、`{date:yyyy-MM}`（安全白名单）、`{time}`、`{index}`、`{name}`、`{ext}` 及雾隐护盾隔离的 `{clipboard}`，贯穿重命名、ZIP/PDF 基名、筛选、条件谓词、插件字符串参数与断点重试快照（`WorkflowExpressionEvaluator.swift`, `WorkflowOrchestrator+Execution.swift`, `FlowHubView+InspectorAndPresets.swift`） |
| `FLOW-P2-04` | `[x]` | 安全触发 / 表现层 | **目录守望（Folder Watch · `FSEvents` 零轮询）与自定义灵犀规则** | 基于 CoreServices `FSEvents` 零轮询 `FlowFolderWatchService`（主类 `isolated deinit` + 非隔离 retain/release 回调 + 仅监听显式授权目录 + 15s 自导出路径防循环 + 忽略临时下载与软链 + 默认 `confirmToast` 可选 `autoRun` + 雾隐/安全模式/停用自动暂停）与 `CustomFlowRule` 自定义织台灵犀规则、专属青玉图标 `.folderWatch`（`FlowFolderWatchService.swift`, `FlowRuleSuggestor.swift`, `DeskStore.swift`, `ApplicationController+FlowAndStageSync.swift`, `FlowHubView+AutomationAndBranches.swift`） |
| `FLOW-P2-05` | `[x]` | 场景联动 / 表现层 | **场景织席（Workspace Profiles）联动** | 工作流 `workspaceProfileIDs` 标签与显式 `WorkspaceProfileFlowBinding`（向后兼容编码），订阅 `KernelEventBus.workspaceProfileChanged` 自动切换织岛 Drop-to-Flow 最多 3 槽与菜单栏快捷织流，切回 `.allRound` 无损恢复全局置顶（`WorkflowOrchestrator.swift`, `FlowPlugin.swift`, `ApplicationController+SettingsAndPermissions.swift`, `ApplicationController+PluginEcosystem.swift`, `FlowHubView+AutomationAndBranches.swift`） |

### Phase 3：macOS 26+ 端侧智能织流与社区织方生态（已完成）

| ID | 状态 | 模块层级 | 规划能力 | 核心设计边界与落地文件 |
| :--- | :---: | :--- | :--- | :--- |
| `FLOW-P3-01` | `[x]` | 端侧 AI (`FoundationModels` / `WeaveServices`) | **100% 离线端侧智能算子** | 基于 macOS 26+ 原生 `FoundationModels`（`@Generable` + `2,400` 字符预算 + `SensitiveContentFilter` 入模前预脱敏）+ 确定性本地 `NaturalLanguage`/正则回退，支持语义命名打标 / 结构化 JSON & CSV 提取 / 语义隐私脱敏 / 摘要；雾隐护盾自动拦截；专属图标 `.aiSpark` 与新配方 `ocrExtractStructuredJSON`（`FlowOnDeviceAIService.swift`, `WorkflowModels.swift`, `WorkflowOrchestrator+StepRunners.swift`, `FlowPlugin.swift`, `FlowHubView+Phase3Studio.swift`） |
| `FLOW-P3-02` | `[x]` | 端侧 AI (`FlowEngine` / 表现层) | **自然语言生成确定性织流（Prompt-to-Flow）** | Tier 1 `@Generable` + Tier 2 双语规则编译器按严格白名单编译为可审计可编辑原生 `SerialWorkflowDefinition`（自动剔除未知算子与 `.externalTool`，自动补齐 `.deliverOutput` 锚点），日常重复跑流 zero LLM 开销；专属图标 `.promptFlow`（`FlowPromptToWorkflowCompiler.swift`, `WorkflowOrchestrator+Persistence.swift`, `FlowHubView+Phase3Studio.swift`） |
| `FLOW-P3-03` | `[x]` | 生态分享 (`FlowEngine` / 表现层) | **`.weaveflow` 织方集安全审查与社区分享** | 升级至 Schema v3（兼容 v1/v2）声明能力/表达式/端侧AI/外部扩展依赖；导入由 `WeaveFlowImportReview` 独立重扫 AST 并在液态青玉浮层审查卡展示风险等级、已剥离路径/宿主命令绑定、缺失与停用插件及一键跳转插件设置（绝不静默导入）；专属图标 `.recipeAudit`（`WorkflowValidationAndExport.swift`, `FlowHubView.swift`, `FlowHubView+Phase3Studio.swift`, `ShellViews.swift`） |
| `FLOW-P3-04` | `[x]` | 外部扩展 (`FlowEngine` / 表现层) | **受控 CLI / 本地 stdio MCP 官方可选扩展算子** | `FlowExternalExtensionPolicy.isEnabled` 严格默认关闭（永不随 `.weaveflow` 导出）；直连 `Foundation.Process`（零 `sh -c`、零联网、`PathSafetyGuard(rejectSymlinks: true)`、最小脱敏 env、`4 MB` 输出封顶、超时/取消强杀、雾隐与安全模式阻断）；支持 `.cliPipe` 与本地 stdio JSON-RPC 2.0 `.mcpStdio`；专属图标 `.terminalBridge`（`FlowExternalToolRunner.swift`, `WorkflowModels.swift`, `WorkflowValidationAndExport.swift`, `ApplicationController+PluginWiring.swift`, `FlowHubView+Phase3Studio.swift`） |

---

## 四、变更更新日志

| 日期 | 项 ID | 变更摘要 | 验证结果 |
| :--- | :--- | :--- | :--- |
| 2026-12-02 | `FLOW-P1-00` | 维护者确认四项重构决策（单引擎+织方模板、优化三栏工坊、Phase 1–3 边界、活文档+ADR-023），正式建档并启动 Phase 1 | 文档落盘 |
| 2026-12-02 | `FLOW-P1-01`..`10` | 完成 Phase 1 全部 11 项：单引擎收口、6 套织方模板、`.weaveflow` 脱敏导入导出、UTType 校验、流式溢出与限流并发、工具箱 12 算子 + 剪贴板 2 算子 + 截图 4 算子统一接入、优化三栏 `FlowHubView`、织台/剪贴板/金纬/截图一键直跑、织岛 Drop-to-Flow 最多 3 槽、单流动态全局热键与 `RunWeaveFlowIntent` | 32 条门禁 0 违规；Debug 单测 `335/335` 通过（0 警告）；`--smoke` `62/62` 通过（空转 CPU `0.027%`）；离屏亮/暗/降低透明度视觉验收通过；Universal Release（`x86_64 + arm64`，`0` 警告，`codesign --strict` 有效，SHA-256 `d654bd8cc210fa3d74db5aadf87d204fcb0190e54d30ba293699d0d94c0617e7`）构建落盘；真机桌面手工触控/Shortcuts/VoiceOver 标注为未执行（Not Run） |
| 2026-12-13 | `FLOW-P2-01`..`05` | 完成 Phase 2 全部 5 项：新增 3 枚专属青玉动态图标（`flowBranch` / `flowFork` / `folderWatch`，总计 221 枚）、跨步骤表达式引擎 `WorkflowExpressionEvaluator`（含雾隐护盾隔离 `{clipboard}` 与安全 `{date:yyyy-MM}`）、条件滤网（8 类谓词 + 1 层嵌套 UTType 校验）与多路分发（`async let` 双支线并行 + 防重复入台）、2 套 Phase 2 配方、零轮询 `FSEvents` 目录守望 `FlowFolderWatchService`（含 15s 自导出防循环与 `isolated deinit`）及自定义灵犀规则、场景织席联动（织岛 Drop-to-Flow 槽 + 菜单栏快捷织流随切换自动更新）、Flow Studio 缩进泳道与 33 条双语词条；同步将 `WorkflowModels.swift` 拆分为 `WorkflowModels.swift` + `WorkflowValidationAndExport.swift` 以严守 1500 行预算 | 47 条工程标准门禁 0 违规（429 个 Swift 文件）；`sync_jade_catalog.py --check`（221 枚图标 100% 同步）；`wp.py icons` 像素/光学/动效审阅板全绿（0 警告）；`swift build && swift test` `127/127` 全绿；Xcode 定向套件（`M7ConfigurableFlowTests` / `M6FlowAndArchiveTests` / `DeskFlowResultsTests` / `JadeDesignSystemAndIconsTests` / `BuiltInPluginUpgradesTests`）`109/109` 全绿；离屏浅色/深色/降低透明度渲染人工目检通过；真机 Finder 实盘 FSEvents 手工拖拽/Shortcuts/VoiceOver 标注为未执行（Not Run） |
| 2026-12-13 | `FLOW-P3-01`..`04` | 完成 Phase 3 全部 4 项（织流全路线 `20 / 20` 达成）：新增 4 枚专属青玉动态图标（`aiSpark` / `promptFlow` / `recipeAudit` / `terminalBridge`，总计 225 枚）；交付 100% 离线 `FoundationModels` + 确定性本地回退服务 `FlowOnDeviceAIService`（含 `SensitiveContentFilter` 入模前预脱敏、雾隐拦截与 `ocrExtractStructuredJSON` 配方）、双语/端侧 Prompt-to-Flow 白名单编译器 `FlowPromptToWorkflowCompiler`、`.weaveflow` Schema v3 与 `WeaveFlowImportReview` 权限审查浮层（防篡改重扫 + 剥离外径/宿主命令）、默认关闭直连 `Process`（零 `sh -c`、非符号链接、4 MB 封顶、超时强杀）的 CLI & 本地 stdio MCP `FlowExternalToolRunner`，并补齐 Flow Studio Phase 3 交互与双语词条 | 47 条工程标准门禁 0 违规；`sync_jade_catalog.py --check`（225 枚图标 100% 同步）；`wp.py icons` 审阅板与光学/动效全绿；`swift build && swift test` `134/134` 全绿（含 `FlowPhase3Tests` 6 项，覆盖 `/usr/bin/tr` 与 `/usr/bin/python3` 真实 stdio MCP 往返）；Xcode 5 大定向套件 `110/110` 全绿；离屏浅色/深色/降低透明度渲染人工目检修正截断并复检通过；宿主机未开启 Apple Intelligence 实体 NPU 权重下的实机真机 `SystemLanguageModel.default` 在线生成标注为未执行（Not Run，已由 Mock 协议注入与本地引擎全覆盖） |
| 2026-12-13 | `.weaveflow` Finder 关联 | 在 `Info.plist` / `InfoPlist.xcstrings` 注册导出 UTType `com.willxue.pw.weavepivot.weaveflow` 与文档关联（`LSHandlerRank = Owner`）；将 `pendingImportReview` 提升至 `WorkflowOrchestrator` 并打通 `ShellAppDelegate.application(_:open:)` 冷/热启动队列与 `ApplicationController.handleIncomingWeaveFlowFileURL(_:)`（非符号链接校验 + 4 MB 上限 + 切至 `.flow` 并弹出权限安全审查卡，绝不静默导入） | `plutil -lint WeavePivot/Resources/Info.plist` 通过；47 条规范门禁 0 违规（434 个 Swift 文件）；`swift build && swift test` `135/135` 全绿（含 `FlowPhase3Tests` 新增 `.weaveflow` 文件 URL 校验与符号链接拒绝用例）；`ApplicationController+PluginEcosystem.swift` 与 `WeavePivotApp.swift` 编译 0 错误 0 警告；`xcodebuild test`（`M7ConfigurableFlowTests`）因工作区并发未提交改动（`ShellViews.swift:1181` 与 `PluginServiceBrokers.swift:590`）阻塞链接，标注为未执行（Blocked / Not Run）；真机 Finder 双击 LaunchServices 弹窗标注为未执行（Not Run） |
