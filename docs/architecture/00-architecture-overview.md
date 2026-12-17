# 00 · 系统架构总览（Architecture Overview）

> **更新日期**：2026-12-16 · **状态**：`0.2.0`（Build `103`）全栈架构定稿 · **权威决策**：[DECISIONS.md](../decisions/DECISIONS.md)（`ADR-001～038`）

## 1. 系统定位与核心技术栈

**织枢（WeavePivot）** 是面向 **macOS 26.0+（Tahoe 及以上）** 的原生桌面效率与素材流转中枢，围绕 **「织岛 Island → 金纬 Weft → 织台 Desk → 织流 Flow」** 一体化模型构建：

- **语言与并发**：100% 原生 **Swift 6（Strict Concurrency）**，零第三方 SwiftPM 依赖，零 Electron / Tauri / WebView 核心界面（`ADR-001` / `ADR-007`）。
- **16 模块 DAG 与 Xcode 统一链接（`TD-06` 已解决）**：根目录 [Package.swift](../../Package.swift) 定义 **6 个核心层**（`WeavePluginKit → WeaveKernelCore → WeaveServices → WeaveFlowEngine`、`WeaveDesignSystem → WeavePluginKit` 与 `WeaveMediaUI → {WeavePluginKit, WeaveKernelCore, WeaveServices, WeaveDesignSystem}`）与 **10 个物理隔离内置插件**共 16 个本地 SwiftPM Library Product（另含 3 个独立 ObjC Helper Target），并通过 `XCLocalSwiftPackageReference` 直接链接入 `WeavePivot` 与 `WeavePivotTests`（零重复编译核心与插件源码）；组合根 `ApplicationController` 拆分为 `ShellAppearanceState`、`PluginEcosystemState`、`ShellRuntimeState` 三个零插件依赖的可观察状态域。
- **视图与窗口**：`SwiftUI` + `AppKit`（`NSPanel` 固定包络非激活顶边舞台 + `NSGlassEffectView` / `GlassEffectContainer` 液态青玉光学体系 + `242` 枚动态玉器图标 + `10` 份分域 `.xcstrings` / `2,996` 中英文词条）。
- **持久化、诊断与缓存**：系统内置 `libsqlite3`（WAL + FTS5 全文索引，`v8` schema 含 `assets_fts.rowid` 对齐与主线程外 `openAsync` 冷启动、两阶段写排空与条件清空/全清分离）+ POSIX 目录 FD `O_NOFOLLOW` `ManagedBlobStore`（`ADR-009` / `ADR-020`）+ `WeaveBoundaryDiagnostics`（核心边界 `try?` 收口 + 严格隐私脱敏 `LogRedactor`）。
- **扩展隔离**：10 大同进程物理隔离内置插件（SwiftPM 编译期 + `BKD-03 = 0` 双重跨插件零耦合、`BKD-08` `App/` 8 文件显式组合根白名单）+ 进程外 0 SwiftPM 依赖 App Sandbox `WeaveJSCWorker` + `ExtensionKit` 双向 JSON-Data `NSXPCConnection`（`ADR-016` / `ADR-026` / `ADR-027`）。

## 2. 架构文档地图（避免重复建设）

本目录沉淀首席软件架构师 Phase 0–6 及后续演进阶段的审查、重构、性能/安全复审与长期防腐治理档案，与项目既有权威工程规范互为索引、绝不重复抄写：

| 文档编号 | 主题 | 关联既有权威规范 |
|---|---|---|
| [01-current-architecture.md](01-current-architecture.md) | 现有生产架构还原（485 份 Swift 源码拓扑、16 模块 DAG 与数据流） | [ARCHITECTURE.md](../engineering/ARCHITECTURE.md) |
| [02-architecture-audit.md](02-architecture-audit.md) | Phase 1 架构审查基线与问题分级闭环对照 | [HANDOFF.MD](../../HANDOFF.MD) |
| [03-technical-debt-register.md](03-technical-debt-register.md) | 技术债务登记台账（`TD-01～06/10/11` 已清偿项与受控跟踪项） | — |
| [04-target-architecture.md](04-target-architecture.md) | 多模块 DAG 目标架构与长期演进蓝图 | [PLUGIN_ARCHITECTURE.md](../engineering/PLUGIN_ARCHITECTURE.md) |
| [05-module-boundaries.md](05-module-boundaries.md) | 16 模块职责、`Package.swift` / Xcode 链接边界、8 文件组合根与 49 条门禁 | [REPOSITORY_STRUCTURE.md](../engineering/REPOSITORY_STRUCTURE.md) |
| [06-refactoring-roadmap.md](06-refactoring-roadmap.md) | Phase 0 ～ 阶段 3 渐进式重构路线与后续 V1.x 计划 | — |
| [07-development-standards.md](07-development-standards.md) | 编码、UI、并发与多语言强制标准索引 | [SWIFT_BACKEND_STANDARD.md](../engineering/SWIFT_BACKEND_STANDARD.md) · [JADE_UI_STANDARD.md](../design/JADE_UI_STANDARD.md) |
| [08-testing-strategy.md](08-testing-strategy.md) | 分层测试策略（单测 / TSan / 冒烟 / 迁移 / 49 条合规门禁） | [TESTING_AND_L10N_STANDARD.md](../engineering/TESTING_AND_L10N_STANDARD.md) |
| [09-performance-baseline.md](09-performance-baseline.md) | 二进制体积、空闲功耗与 1,200+ 条大库性能基线 | [MOTION_STANDARD.md](../design/MOTION_STANDARD.md) |
| [10-security-review.md](10-security-review.md) | 隐私、存储、网络代理、签名与沙盒安全复审 | [DECISIONS.md](../decisions/DECISIONS.md)（`ADR-006/009/013/026/027`） |
| [11-migration-and-rollback.md](11-migration-and-rollback.md) | SQLite `v1→v8` 迁移、配置前向兼容与分级回滚手册 | [RELEASE_DISTRIBUTION.md](../engineering/RELEASE_DISTRIBUTION.md) |
| [12-acceptance-criteria.md](12-acceptance-criteria.md) | 最终验收矩阵与诚实 `Not Run` 清单 | [EXECUTION_CHECKLIST.md](../engineering/EXECUTION_CHECKLIST.md) |
| [13-refactoring-progress.md](13-refactoring-progress.md) | 阶段执行与提交台账 | [HANDOFF.MD](../../HANDOFF.MD) |
| [14-architecture-governance.md](14-architecture-governance.md) | 架构防腐治理、CI 49 门禁与变更评审机制 | [AGENTS.md](../../AGENTS.md) |
| [adr/README.md](adr/README.md) | 架构决策记录（ADR-001～038）唯一权威索引 | [DECISIONS.md](../decisions/DECISIONS.md) |
