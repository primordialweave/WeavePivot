# 12 · 最终验收标准与核验矩阵（Acceptance Criteria & Matrix）

> **验收日期**：2026-12-05 · **诚实汇报原则（`AGENTS.md §3/§6`）**：仅在本机真实执行并拿到输出的项目标记为「✅ 已通过」，受限于缺少外部硬件/证书/人工感官走查的项目如实标记为「⏸ 未执行（Not Run）」。

## 1. 系统重构十三项最终验收核对表

| # | 验收准则 | 状态 | 实测证据与说明 |
|---|---|---|---|
| 1 | 现有核心业务功能无非预期回归 | ✅ 已通过 | `xcodebuild test` `32` 套件 **`470 / 470`** 通过（`76.48s`）；Debug `WeavePivot --smoke` **`74 / 74`** 全部通过（含修复后的活翼仲裁与媒体微件链路） |
| 2 | 用户数据完整且外部原文件零破坏 | ✅ 已通过 | 删除、留存淘汰、一键清空与 `v1→v5` 迁移回归测试全部确认外部用户原文件字节级完好保留 |
| 3 | 数据迁移及旧配置版本兼容性通过验证 | ✅ 已通过 | `Phase6AcceptanceAndCompatibilityTests` 实测真实磁盘 `v1` SQLite 库无损升级至 `v5`，旧版最小 `UserSettings` JSON 无损解码 |
| 4 | 系统构建、运行及本地打包正常 | ✅ 已通过 | `swift build`（Debug/Release）、Xcode Debug 构建与 `scripts/package-release.sh` Universal Release 打包验签全部零错误通过 |
| 5 | 不存在未解决的 P0、P1 级问题 | ✅ 已通过 | 审查发现的全部 P0/P1 安全、生命周期与并发竞态缺陷均已根因清零并固化单测（见 [02-architecture-audit.md](02-architecture-audit.md)） |
| 6 | 架构分层及模块依赖符合目标设计 | ✅ 已通过 | `Package.swift` 五模块单向无环图编译通过；`check-engineering-standards.py` 32 条规则 `0` 违规（`BKD-03 = 0`） |
| 7 | 已确认的主要技术债务得到治理 | ✅ 已通过 | 9 大巨石文件拆解为 50 份高内聚文件，测试 Target 补齐全部非 `@main` 源码，双轨设计系统完成单一 `Jade*` 收口 |
| 8 | 核心业务具备有效的自动化测试 | ✅ 已通过 | `470` 项离线隔离单测 + `8` 项 TSan 并发验证 + `74` 项真实 Bundle 冒烟检查 + `.github/workflows/ci.yml` |
| 9 | 性能不低于既定基线且开销可测改善 | ✅ 已通过 | Universal Release 主二进制实测 `102,331,504` B（`97.59 MiB`，较 `c742d52` 净减 **`-10.50 MiB` / `-9.71%`**）；稳定空闲 CPU **`0.0137%`**；`1,250` 条 FTS5 检索 `< 25 ms` |
| 10 | 安全风险得到评估与纵深处理 | ✅ 已通过 | DNS IP 钉扎、XPC 会话令牌、`WeaveJSCWorker` App Sandbox、Ed25519 目录验签、`0o600` 私钥与雾隐联动全部就绪 |
| 11 | 系统并发与长时间运行稳定性得到自动化验证 | ✅ 已通过 | 离池 `VACUUM` 并发读、不协作插件超时隔离、观察者同步注销与取消任务护卫全部通过单测与 TSan 验证 |
| 12 | 文档与实际代码保持严格一致 | ✅ 已通过 | 同步更新 `DECISIONS.md`（`ADR-027` / `ADR-028`）、`ARCHITECTURE.md`、`REPOSITORY_STRUCTURE.md`、`README.md`、`M0_NATIVE_BASELINE.md`、`HANDOFF.MD` 与 `docs/architecture/00..14` |
| 13 | 遗留问题与未跑项均有明确记录及后续计划 | ✅ 已通过 | 见下节 `Not Run` 边界与 [03-technical-debt-register.md](03-technical-debt-register.md) / [06-refactoring-roadmap.md](06-refactoring-roadmap.md) |

## 2. 诚实未执行项清单（Not Run · 待正式外发前人工/凭据闭环）

1. **Apple Developer ID 正式签名、Notarization 公证与 Gatekeeper `spctl` 在线核验**：**未执行（Not Run）** —— 当前环境不含发布者私钥与 `NOTARY_KEYCHAIN_PROFILE`（本地 Ad-hoc + Hardened Runtime 打包与归档解压校验已完整通过）。
2. **系统级无障碍真机人工走查**：**未执行（Not Run）** —— 虽已通过四象限 WCAG AAA 数学对比度单测与焦点环状态单测，但在真实显示器上手动开启系统「增加对比度 / 降低透明度 / 减少动态效果 / VoiceOver 逐控件朗读」的人工感官走查仍待执行。
3. **跨物理设备与最低系统基线真机矩阵**：**未执行（Not Run）** —— 本轮全部在 `Mac16,8`（Apple M4 Pro，`macOS 27.2.1`）实测；`macOS 26.0` 最低部署系统真机、Intel `x86_64` 物理真机以及双显示器热插拔拖拽织囊手工测试尚未运行。
4. **启用 Apple Intelligence 资格机型的 `SystemLanguageModel.default` 实机推理采样**：**未执行（Not Run）** —— 本机返回 `.unavailable(.deviceNotEligible)`，已实测本地 `NaturalLanguage` 确定性降级引擎与 Mock LLM 结构化链路。
