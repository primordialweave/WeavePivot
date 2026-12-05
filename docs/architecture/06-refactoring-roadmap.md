# 06 · 重构优化路线图与长期演进计划（Refactoring Roadmap & Evolution Plan）

> **执行原则**：小步快跑、每阶段独立可测可回滚、零功能删减、零破坏用户数据。

## 1. Phase 0 ～ Phase 6 已完成路线回顾

| 阶段 | 核心目标 | 关键交付物 | 状态 |
|---|---|---|---|
| **Phase 0** | 基线止血、真相核验与 CI 门禁建立 | `WeaveJSCWorker` 沙盒真机核验、`verify-m0.py` 与 `package-release.sh` 双二进制强校验、`.github/workflows/ci.yml` | ✅ 已完成 |
| **Phase 1** | P0/P1 安全与生命周期止血 | `ExtensionKit` 会话令牌鉴权、`WeaveJSCWorker` Release 权限净化、测试 Target 全量覆盖补齐 | ✅ 已完成 |
| **Phase 2** | 跨插件解耦与组合根收敛 | 清零 6 项 `BKD-03` 跨插件耦合豁免，统一经 `PluginContext` 与 `ApplicationController` 桥接 | ✅ 已完成 |
| **Phase 3** | 五模块编译期 DAG 与网络/持久化加固 | 新增 `Package.swift`（5 模块单向 DAG）、`PluginNetworkGateway` DNS IP 钉扎防重绑定、插件持久化与测试隔离硬化 | ✅ 已完成 |
| **Phase 4** | 并发稳定性硬化与 9 大巨石文件拆解 | `KernelEventBus`/`TaskEngine` 同步观察者盒、`SingleShotGate` 超时隔离、SQLite 离池 `VACUUM`、FIFO 撤权同步、9 文件拆为 50 文件、TSan 8/8 通过 | ✅ 已完成 |
| **Phase 5** | 青玉单一真源、无障碍硬化与 Release 瘦身 | `JadePalette` 四象限 WCAG AAA、原生焦点环、`@Environment(\.jadeTypography)`、`#if DEBUG` 瘦身 `-11.22 MiB`、插件独立多语言与 P3 缺陷闭环、SQLite `openHandle()` 重入门控 | ✅ 已完成 |
| **Phase 6** | 最终验收、兼容/性能基线、死代码清理与架构治理定稿 | 修复 `IslandStageHost` 活翼刷新代次竞态（`--smoke` `74/74` 全绿）、剥离残余 SF Symbol 调试桥、`v1→v5` 迁移与 `1,250` 条 FTS5 性能单测、同步 `ADR-027` 与 `docs/architecture/00..14` | ✅ 已完成 |

## 2. 后续长期架构演进计划（Post-Phase 6 Roadmap）

### 阶段 E1（V1.0 正式签发前 · 实机与公证收尾 · 风险：低）
- **前置条件**：维护者提供 Apple Developer ID Application 证书、Apple 公证钥匙串 Profile，以及至少 1 台 `macOS 26.0` 基线设备 / Intel Mac（若保留 Universal 承诺）。
- **核心任务**：
  1. 执行 `DEVELOPER_ID_SIGNING_IDENTITY=... CREATE_ZIP=1 NOTARY_KEYCHAIN_PROFILE=... ./scripts/package-release.sh` 完成公证、装订与 `spctl` Gatekeeper 验收；
  2. 执行系统级「增加对比度 + 降低透明度 + 减少动态效果 + 全键盘导航 + VoiceOver」人工无障碍走查清单；
  3. 使用 Xcode Instruments（Time Profiler / Allocations / Animation Hitches）采集 30 分钟真实桌面混合负载基线报告归档至 `docs/testing/reports/`。

### 阶段 E2（V1.1 · 构建图统一与菜单图标纯玉化 · 风险：低-中）
- **核心任务**：
  1. 推进 `TD-06`：使 `WeavePivot.xcodeproj` 直接链接本地 `Package.swift` 核心库产物，消除 `WeavePivotTests` 底层双编；
  2. 推进 `TD-07`：将 `ShellMenuController` 的 `NSMenu` 图标切换为 `JadeIcon` 模板光栅化缓存，彻底退役冻结边界 `WeaveIcons.swift`。

### 阶段 E3（V1.2 ～ V1.x · 织流轻流控与离线签名插件生态 · 风险：中）
- **核心任务**：
  1. 按 `ADR-023` Phase 2/3 演进受控书签目录 `FSEvents` 零轮询触发与有界流控算子；
  2. 按 `ADR-026` 完善 `.weaveplugin` / `.appex` 开发者 SDK 文档与离线签名目录自动回归流水线，严守默认零联网与非破坏性数据红线。
