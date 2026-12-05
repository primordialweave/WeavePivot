# 13 · 重构进度全程台账（Refactoring Progress Log）

> **分支**：`codex/poc-notch-window` · **详细工程交接与踩坑记录**：见根目录 [HANDOFF.MD](../../HANDOFF.MD)

## 1. 分阶段里程碑与代码变更摘要

| 日期 | 阶段 | Git / 工作树状态 | 核心里程碑成果 | 验证快照 |
|---|---|---|---|---|
| 2026-12-05 | **Phase 1 审查** | 只读审查 | 完成全仓 170+ 源码文件深度还原、12 节架构审查报告、五模块目标架构对比与 Phase 0–6 路线图，获维护者批准 | 基线单测核验完成 |
| 2026-12-05 | **Phase 0 + 1 + 2** | 已包含于 `88cd6bd` | 补齐 `verify-m0.py` / `package-release.sh` 对 `WeaveJSCWorker` 的强校验；落地 `.github/workflows/ci.yml`；`ExtensionKit` 会话鉴权；清零 6 处 `BKD-03` 跨插件耦合；补齐 `WeavePivotTests` 漏编的 24 份核心文件 | 32 条规范 0 违规，单测全绿 |
| 2026-12-05 | **Phase 3** | 已提交 `88cd6bd` | 新增 `Package.swift` 五模块编译期单向 DAG；落地 `PluginNetworkGateway` 连接前 DNS IP 钉扎拨号器防重绑定；加固插件持久化与钥匙串隔离 | `swift build` 5 模块 0 警告，`437/437` 单测通过 |
| 2026-12-05 | **Phase 4** | 已提交 `c742d52` | `KernelEventBus` / `TaskEngine` 同步观察者盒；`PluginRegistry` `SingleShotGate` 超时隔离；`SQLiteAssetRepository` 离池 `VACUUM`；网络撤权 FIFO 串行；9 大超长文件拆解为 50 份高内聚文件 | TSan `8/8` 零竞争，`453/453` 单测通过 |
| 2026-12-05 | **Phase 5** | 当前工作树（待维护者确认提交） | `JadePalette` 四象限 WCAG AAA 高对比与 `@Environment(\.jadeTypography)`；原生键盘焦点环；`#if DEBUG` Release 瘦身 `-11.22 MiB`；插件多语言 `localizedPluginText`；透明图转 JPEG 白底、织囊跨屏坐标、归巢取消护卫、CLI `0o600` 私钥；SQLite `openHandle()` 重入门控 | `464/464` 单测通过，Release 瘦身 `-10.38%` |
| 2026-12-05 | **Phase 6（收官）** | 当前工作树（待维护者确认提交） | 修复 `IslandStageHost` 活翼刷新代次抢占竞态使 `--smoke` 达 **`74/74`（100%）**；剥离残余 SF Symbol Release 死兼容代码；同步 `PluginContractsAndSettingsTests` 中 `ADR-028` `BKD-06` 白名单；新增 `Phase6AcceptanceAndCompatibilityTests`（含 `v1→v5` SQLite 迁移、旧版配置兼容与 `1,250` 条 FTS5 压测）；同步 `ADR-027`、权威工程文档与 `docs/architecture/00..14` | 32 条规范 0 违规，`470/470` 单测 + `74/74` `--smoke` + Universal Release 打包通过 |
