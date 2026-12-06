# 03 · 技术债务登记清单（Technical Debt Register）

> **更新日期**：2026-12-07（阶段 1–3 全量清零收官）
> **治理原则**：禁止隐藏临时补丁；每一项剩余技术债必须明确成因、影响边界、缓解措施与目标偿还阶段。

## 1. 已清偿技术债务汇总（Phase 0 ～ 阶段 3）

| 编号 | 类别 | 原债务描述 | 偿还状态 |
|---|---|---|---|
| `TD-01` | 模块边界 | 核心层无 SwiftPM 编译期边界，`Plugins/*` 保留 `BKD-03` 耦合豁免与横向反向依赖 | **已清偿**（[Package.swift](../../Package.swift) 6 模块 DAG 含 `WeaveMediaUI` + `BKD-03 = 0` + `Plugins/* -> StageHosts = 0` + `BKD-08` `App/` 8 文件组合根白名单） |
| `TD-02` | 代码规模与状态域 | 遗留 9 份及后续演进 Top-6 核心巨型单体超过 `2,100–5,753 LOC`；`ApplicationController` 承载 37 个跨域 `@Observable` 属性且分散直读 `UserDefaults.standard` | **已清偿**（Top-6 `15,476 LOC` 拆解为 25 个内聚文件，Commit 1 `8636cb0` 全 ≤ `886 LOC`、当前 `HEAD` `15,798 LOC` 最大 `892 LOC`；`ApplicationController` 切片为 `ShellAppearanceState` / `PluginEcosystemState` / `ShellRuntimeState`；`UserDefaults.standard` 全量收敛入 `SettingsStore` / `PluginSettingsStore`，目标文件 0 命中） |
| `TD-03` | 测试盲区 | `WeavePivotTests` 曾排除核心源码 | **已清偿**（`124` 份非 `@main` Xcode 应用源码 + 6 个链接 SwiftPM Product + `36` 份测试套件，**`587 / 587` 通过**，`0` Swift 编译警告，`0` `FocusState` 运行时警告） |
| `TD-04` | 设计系统 | `Jade*` 与 `Weave*` 双轨令牌并存，开发图鉴打入 Release | **已清偿**（单一 `Jade*` 真源 + **`213` 枚**动态青玉图标（`sync_jade_catalog.py --check` 一致）+ `#if DEBUG || WEAVE_DEV_UI` 隔离瘦身 `11.22 MiB`） |
| `TD-05` | 并发弹性与存储冷启动 | 观察者异步竞态、离池 `VACUUM` 重入、活翼代次抢占、`SQLiteAssetRepository` 同步冷启动及冷启动期间条件清空与全清混同（`P2-New-3`） | **已清偿**（`openAsync` 主线程外异步建库与原子 `v4→v7` 迁移、actor 写排空 `drainInFlightWrites()`、两阶段无损早期事件合并、区分 `.unpinned`/过滤清空与全清并保留冷启动钉选条目） |
| `TD-06` | 构建架构双编 | `WeavePivot.xcodeproj` 与 `Package.swift` 割裂导致核心层源码在应用与非宿主测试中重复直编（264 条重复构建条目） | **已清偿（Commit 4 `d076600`）**：将 6 个本地 SwiftPM Library Product 通过 `XCLocalSwiftPackageReference` 直接链入 `WeavePivot` 与 `WeavePivotTests`，移除 264 条重复源码构建条目；`WeavePivotTests` `SwiftCompile` 从 `581` 降至 `524`（`builtin-SwiftPerFileCompile` 420），`WeaveJSCWorker` 保持 0 SwiftPM 依赖 App Sandbox（`251K` Universal），`PRJ-01` 门禁强制守护，纯 Universal Release 与 `+WEAVE_DEV_UI` 双态 `0` 警告通过 |
| `TD-10` | 可观测性与静默异常 | 核心 XPC / JSC / SQLite / 设置 / 工作流 / 外部插件 / 缩略图边界存在 `209` 处静默 `try?` | **已清偿（Commit 3 `ab2a2ea`）**：落地 `WeaveBoundaryDiagnostics` + 强化 `LogRedactor.redactBoundarySummary`，8 大核心边界 17 份文件 `209 → 0`（取消与受控缺省 `suppressNotFound: true` 零噪声静默，真实故障脱敏结构化上浮 `os.Logger`） |
| `TD-11` | 工程防腐门禁 | 静态扫描曾停留在 32/35 条并存在作用域/同行顺序盲区 | **已清偿**：升级至 **40 条全栈门禁**（Python + Swift 内联双同步），阶段 3 收紧 `BKD-11` 同作用域标量视图匹配（`P2-New-1`）与 `TST-02` 同行词法序 `.close()`/`isReleasedWhenClosed` 检查（`P2-New-2`），`--self-test` 与 repo 扫描全绿 |

### 附：`TD-02` Top-6 单体拆解前后实测对照表（`wc -l`）

| 序号 | 拆解前单体（`@ a4607dc` LOC） | 拆解后文件列表（`@ HEAD` 实测 `wc -l`） | 分组小计（`8636cb0` → `HEAD`） | 当前最大单文件 |
|---:|---|---|---:|---:|
| 1 | `SQLiteAssetRepository.swift`（`3,481`） | `SQLiteAssetRepository.swift`（`655`）、`+SchemaAndMigrations`（`375`）、`+Queries`（`642`）、`+MutationsAndMerge`（`698`）、`+UpdatesAndProjects`（`682`）、`+MaintenanceAndBlobs`（`516`） | `3,516` → `3,568`（6 files） | `698` |
| 2 | `ClipboardHubView.swift`（`2,742`） | `ClipboardHubView.swift`（`565`）、`+SidebarAndFilters`（`697`）、`+ListAndGrid`（`703`）、`+InspectorAndSheets`（`809`） | `2,754` → `2,774`（4 files） | `809` |
| 3 | `CaptureHubView.swift`（`2,295`） | `CaptureHubView.swift`（`348`）、`+SidebarAndToolbar`（`547`）、`+StageAndPreview`（`591`）、`+ExportAndPanels`（`834`） | `2,299` → `2,320`（4 files） | `834` |
| 4 | `WorkflowOrchestrator.swift`（`2,560`） | `WorkflowOrchestrator.swift`（`396`）、`WorkflowOrchestratorModels.swift`（`451`）、`+Persistence`（`338`）、`+Execution`（`817`）、`+StepRunners`（`693`） | `2,608` → `2,695`（5 files） | `817` |
| 5 | `FlowHubView.swift`（`2,256`） | `FlowHubView.swift`（`718`）、`+CanvasAndSteps`（`672`）、`+InspectorAndPresets`（`892`） | `2,265` → `2,282`（3 files） | `892` |
| 6 | `IslandCompartmentViews.swift`（`2,142`） | `IslandCompartmentViews.swift`（`707`）、`+WidgetsAndDeclarative`（`663`）、`+ShelfAndResults`（`789`） | `2,146` → `2,159`（3 files） | `789` |
| **合计** | **6 files · `15,476 LOC`** | **25 files（全部 ≤ `892 LOC`，远低于 `1,000 LOC` 门限）** | **`15,588` → `15,798`** | **`892`** |

## 2. 受控保留与远期演进技术债（Tracked Open Items）

| 编号 | 优先级 | 模块 | 现状与保留原因 | 当前缓解护栏 | 计划演进里程碑 |
|---|---|---|---|---|---|
| `TD-07` | **P3（API 冻结桥）** | `DesignSystem/Icons/WeaveIcons.swift` & `@Environment(\.jadeTypography)` 静态桥 | `WeaveIcons.systemNSImage` 仍为 AppKit `NSMenu` 提供 30 枚 SF Symbols 模板图；`JadeTypography` 保留静态属性供非视图上下文读取 | SwiftUI 侧 `WeaveIcons.system(...)` 与 `WeaveSystemIcon.jadeIcon` 已通过 `#if DEBUG || WEAVE_DEV_UI` 从 Release 剥离，`JUI-07` 静态门禁阻断任何新调用 | **V1.1**：待 `ShellMenuController` 全量切换为 `JadeIcon` 离屏光栅化模板图后归档 `WeaveIcons.swift` |
| `TD-08` | **P3（平台条件项）** | 窗口预览辅助（`DOCK-01`）与天气微件 | `DOCK-01` 需独立公开 API 性能与不侵入 Dock 验证；内置天气需独立外部联网隐私 ADR | 保持未接入生产主干；外部示范插件 `examples/weave-weather.weaveplugin` 以离线示例包形式隔离存放 | **V1.x**：按 `ADR-005` / `ADR-025` 先完成独立 PoC 与隐私评审再决定是否合入 |
| `TD-09` | **P2（实机矩阵）** | Developer ID 公证与跨代硬件实机矩阵 | 当前构建机未配置 Apple Developer ID 私钥与公证 Profile，且仅具备 Apple Silicon（`Mac16,8` macOS `27.2.1`）单机环境 | `scripts/package-release.sh` 已完备支持内层到外层签名、`notarytool`、`stapler` 与 `spctl` 全自动流水线 | **V1.0 正式外发前**：在维护者发布机注入钥匙串凭据执行公证，并补齐 `macOS 26.0` 与 Intel `x86_64` 真机冒烟 |
