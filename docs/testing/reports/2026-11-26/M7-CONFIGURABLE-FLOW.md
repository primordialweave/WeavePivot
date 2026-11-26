# M7（V0.3 可配置串行织流编排器、轻量规则建议与织岛动态指令）实测报告

> **报告日期**：2026-11-26 · **关联需求**：`FLOW-02`（V0.3 Must）、`AUTO-01`（V0.3 Could）、`SIG-03`（V0.3 Improve）、`PROTO-FLOW-02`  
> **前置本地提交**：M6 分批提交 `e0c16d6` → `d999776` → `2ab9ed1`（分支 `codex/poc-notch-window`，未推送）；**M7 增量当前保持未提交（Uncommitted）**  
> **硬件与系统基线**：MacBook Pro（`Mac16,8`，Apple M4 Pro，24 GB 内存），macOS `27.2.1`（`26B131`），Xcode `27.2`（`27B52`），Swift `6.4.2`，签名仍为本地 Ad-hoc 开发签名（未签 Developer ID / 未公证）。

---

## 1. 阶段交付摘要

1. **`FLOW-02` 可配置串行工作流编排器（`WeaveKernel/FlowEngine/` + `Plugins/FlowPlugin/`）**：
   - 新增 [WorkflowModels.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/FlowEngine/WorkflowModels.swift)：支持 6 类串行步骤节点（`ocrExtract`、`cleanText`、`convertImage`、`renamePattern`、`bundleZip`、`deliverOutput`）、步骤增删上下排序启用停用、3 条可编辑初始工作流、与 `AssetKind` 串联校验的 `WorkflowValidator`、防路径穿越检查及 `WorkflowFilenameFormatter`。
   - 扩展 [OCRTextCleaner.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/FlowEngine/OCRTextCleaner.swift)：新增 `clean(_:mergeLineWraps:trimWhitespace:collapseBlankLines:)` 开关化规则。
   - 新增 [WorkflowOrchestrator.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/FlowEngine/WorkflowOrchestrator.swift)：基于 `TaskEngine` 驱动串行调度、`withThrowingTaskGroup` 单步超时控制（`1–300s`）、`Task.isCancelled` 协作式取消、双失败策略（`stopAndKeepCompleted` / `abortAndDiscardIntermediate`）、**单步断点续跑重试（跳过上游已完成步骤不重跑 OCR 等耗时操作）**、外部目录导出重名防覆盖（`name.ext` → `name-2.ext`）配 `PathSafetyGuard(..., rejectSymlinks: true)`，以及 `WorkflowPersistenceStore`（`0o700`/`0o600` 本地 JSON 持久化，错误摘要经 `LogRedactor.redact` 脱敏，`automated` / 单测默认 `.ephemeral`）。
   - 升级 [FlowPlugin.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/FlowPlugin/FlowPlugin.swift)（`version = "0.3.0"`）与 [FlowHubView.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/FlowPlugin/FlowHubView.swift)（`PROTO-FLOW-02` 编排工坊与快捷预设双模式、双栏工作流步骤图编辑 + 右侧参数检查器 + 历史记录与失败步骤重试按钮；严格遵守 `ADR-015` 无玻璃叠玻璃）。
2. **`AUTO-01` 织台轻量规则建议（Could）**：
   - 扩展 [AssetAndFlowModels.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeavePluginKit/AssetAndFlowModels.swift)（`UserSettings.deskAutoRuleSuggestionsEnabled`，向后兼容缺省为 `true`）、新增 [FlowRuleSuggestor.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/FlowEngine/FlowRuleSuggestor.swift)，并接入 [DeskStore.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/DeskPlugin/DeskStore.swift)、[DeskHubView.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/Plugins/DeskPlugin/DeskHubView.swift)（非抢焦内联建议横幅 + 一键「不再提示」按钮）及 [ShellViews.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ShellViews.swift) 设置开关。
3. **`SIG-03` 织岛动态工作流检索指令（Improve）**：
   - [IslandStageHost.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/StageHosts/IslandStageHost.swift) 新增 `registerPluginCommands(_:)`；[ApplicationController.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/App/ApplicationController.swift) 按 `FlowPlugin` 启停状态与工作流增删改动态刷新织岛检索指令，支持 `⌥Space` 键入自定义工作流名直接触发执行。

---

## 2. 全量验证命令与实测输出

所有检验均在最后一次源码/测试改动之后完整执行：

1. **全量构建、单元测试、签名/权限检查与 3 轮无头原生冒烟（`verify-m0.py`）**：
   ```bash
   python3 verify-m0.py --evidence-dir docs/testing/reports/2026-11-26/m7-configurable-flow/after
   ```
   - `build.log: exit=0`、`tests.log: exit=0`、`signature.log: exit=0`、`entitlements.log: exit=0`
   - **单元测试（`WeavePivotTests.xctest`）**：**`Executed 84 tests, with 0 failures (0 unexpected) in 1.786 (1.810) seconds`**（`All tests` `1.811`s），包含新增 [M7ConfigurableFlowTests.swift](file:///Users/willxue/will/primordialweave/WeavePivot/Tests/Unit/M7ConfigurableFlowTests.swift) 全部 4 组测试与更新后的 M6 兼容用例。
   - **原生冒烟（`native-run-{1,2,3}.jsonl`）**：3 次独立启动均 **`{"failed": 0, "passed": 48, "skipped": 0, "total": 48}`**（新增 `v03-workflow-store-ephemeral-and-seeded`、`v03-island-workflow-commands-registered`），负向对照 `exit=1` 符合预期。
   - **资源抽样（3 轮 9 样本，`resource-summary.json`）**：进程 CPU 占用率 min `0.0147%` / median **`0.0781%`** / max `1.2991%`；常驻内存 RSS `169.4 MB – 193.5 MB`（`169426944` – `193544192` bytes，中位 `185450496` bytes）。
2. **双架构 Release 编译与签名校验**：
   ```bash
   ./scripts/package-release.sh
   ```
   - 退出码 `PKG_EXIT=0`，`** BUILD SUCCEEDED **`。
   - `Architectures in the fat file: ... x86_64 arm64`，双架构均 `minos 26.0`，`codesign --verify` 通过（`valid on disk`、`satisfies its Designated Requirement`）。
3. **零警告、TCC 权限与隐私扫描审计**：
   - Debug / Unit Tests / Release 全路径 Swift 编译警告统计：**`ALL_SWIFT_WARNINGS=0`**。
   - `/usr/bin/log show --last 2m` TCC 查询结果：**0** 条授权弹窗/结果记录。
   - `pgrep -fl WeavePivot`：仅见用户手动运行实例 PID `20178`，**0** `--smoke` 残留进程。
   - `grep -rn "/Users/" WeavePivot Tests`：仅命中 [SecurityGuards.swift](file:///Users/willxue/will/primordialweave/WeavePivot/WeavePivot/WeaveKernel/Security/SecurityGuards.swift#L63) 脱敏正则。

---

## 3. 未执行（Not Run）边界与回滚方案

- **未执行（Not Run）**：
  - `FlowHubView` 编排工坊、`DeskHubView` 规则建议横幅与 `⌥Space` 织岛动态工作流检索的真机 GUI 交互、多屏拖拽导入导出与深浅色/降低透明度视觉走查；
  - `DOCK-01`（窗口预览辅助）因仓库无 `poc/dock-preview/` 验证目录，按 `FEATURE_MATRIX.md` Conditional 门禁保持 **未执行 / 未接入**；
  - `Instruments`（Time Profiler / Allocations / Energy）、VoiceOver 读屏实机走查、Developer ID 签名与 Apple 官方公证提交。
- **回滚命令（保留 M6 本地提交 `2ab9ed1`，仅撤销未提交的 M7 改动）**：
  ```bash
  git restore --staged . && git checkout -- WeavePivot Tests WeavePivot.xcodeproj HANDOFF.MD docs/engineering/EXECUTION_CHECKLIST.md docs/engineering/M0_NATIVE_BASELINE.md
  git clean -fd WeavePivot/WeaveKernel/FlowEngine Tests/Unit/M7ConfigurableFlowTests.swift docs/testing/reports/2026-11-26/M7-CONFIGURABLE-FLOW.md docs/testing/reports/2026-11-26/m7-configurable-flow
  ```
