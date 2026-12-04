# 织枢 WeavePivot — 织流架构重构与演进追踪台账（Flow Roadmap Tracker）

> **文档状态**：活文档（Living Tracker） · **创建时间**：2026-12-02 · **最后更新**：2026-12-02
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
| **Phase 2：轻流控（条件/多路）+ 安全目录守望 + 场景织席联动** | 5 | 0 | 0 | 5 | 📋 已规划 |
| **Phase 3：端侧 `FoundationModels` 智能织流 + `.weaveflow` 社区生态** | 4 | 0 | 0 | 4 | 📋 已规划 |
| **合计** | **20** | **11** | **0** | **9** | **11 / 20** |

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

### Phase 2：轻流控与主动安全触发（已规划）

| ID | 状态 | 模块层级 | 规划能力 | 核心设计边界 |
| :--- | :---: | :--- | :--- | :--- |
| `FLOW-P2-01` | `[ ]` | 内核引擎 | **条件滤网（If / Route）** | 按文件类型、体积阈值、像素宽高、文件名正则、OCR 关键词分流，保持清爽线性嵌套不做复杂蛛网图 |
| `FLOW-P2-02` | `[ ]` | 内核引擎 | **多路分发（Tee / Split）** | 同一输入同步走双支线（如截图同时「OCR 进剪贴板」+「装裱存档到目录」） |
| `FLOW-P2-03` | `[ ]` | 内核引擎 | **跨步骤变量与上下文表达式** | 支持 `{step1.text}`、`{sourceApp}`、`{clipboard}`、`{date:yyyy-MM}` 在全算子参数中动态求值 |
| `FLOW-P2-04` | `[ ]` | 安全触发 | **目录守望（Folder Watch · `FSEvents` 零轮询）与自定义灵犀规则** | 仅监听用户显式授权目录，默认先微提示确认、可选全自动，严守非破坏性原件保护与空闲 0% 轮询 |
| `FLOW-P2-05` | `[ ]` | 场景联动 | **场景织席（Workspace Profiles）联动** | 切换编码研发席 / 视觉采集席 / 专注演示席时，自动切换织岛 Drop-to-Flow 置顶槽与菜单栏快捷织流 |

### Phase 3：macOS 26+ 端侧智能织流与社区织方生态（已规划）

| ID | 状态 | 模块层级 | 规划能力 | 核心设计边界 |
| :--- | :---: | :--- | :--- | :--- |
| `FLOW-P3-01` | `[ ]` | 端侧 AI (`FoundationModels`) | **100% 离线端侧智能算子** | 基于 macOS 26+ 原生 `FoundationModels` + `@Generable` 提供语义命名/打标、票据/日志结构化提取 JSON/CSV、自然语言语义脱敏与摘要，零联网零密钥 |
| `FLOW-P3-02` | `[ ]` | 端侧 AI (`FoundationModels`) | **自然语言生成确定性织流（Prompt-to-Flow）** | 一句话中文/英文自动组合已注册 `FlowStepDescriptor` 生成可审计、可微调的确定性原生管道，日常重复跑流 0 模型开销 |
| `FLOW-P3-03` | `[ ]` | 生态分享 | **`.weaveflow` 织方集安全审查与社区分享** | 导出含依赖插件与能力声明的声明式配方；导入时展示权限差异审查卡，缺失插件引导启用/安装 |
| `FLOW-P3-04` | `[ ]` | 外部扩展 | **受控 CLI / Shell / MCP 官方可选扩展算子** | 作为默认关闭、显式审批的独立外部扩展轨道交付，不污染核心应用零网络与高安全基线 |

---

## 四、变更更新日志

| 日期 | 项 ID | 变更摘要 | 验证结果 |
| :--- | :--- | :--- | :--- |
| 2026-12-02 | `FLOW-P1-00` | 维护者确认四项重构决策（单引擎+织方模板、优化三栏工坊、Phase 1–3 边界、活文档+ADR-023），正式建档并启动 Phase 1 | 文档落盘 |
| 2026-12-02 | `FLOW-P1-01`..`10` | 完成 Phase 1 全部 11 项：单引擎收口、6 套织方模板、`.weaveflow` 脱敏导入导出、UTType 校验、流式溢出与限流并发、工具箱 12 算子 + 剪贴板 2 算子 + 截图 4 算子统一接入、优化三栏 `FlowHubView`、织台/剪贴板/金纬/截图一键直跑、织岛 Drop-to-Flow 最多 3 槽、单流动态全局热键与 `RunWeaveFlowIntent` | 32 条门禁 0 违规；Debug 单测 `335/335` 通过（0 警告）；`--smoke` `62/62` 通过（空转 CPU `0.027%`）；离屏亮/暗/降低透明度视觉验收通过；Universal Release（`x86_64 + arm64`，`0` 警告，`codesign --strict` 有效，SHA-256 `d654bd8cc210fa3d74db5aadf87d204fcb0190e54d30ba293699d0d94c0617e7`）构建落盘；真机桌面手工触控/Shortcuts/VoiceOver 标注为未执行（Not Run） |
