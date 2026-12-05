# 02 · 系统架构审查报告与闭环对照（Architecture Audit & Closure）

> **审查日期**：2026-12-05 · **基线范围**：Phase 1 全仓只读审查发现的 P0–P3 架构、安全、并发、模块化与 UI 问题及 Phase 0–6 闭环状态。

## 1. 架构健康度演进评分

| 维度 | 重构前（Phase 1 审查） | 重构后（Phase 6 验收） | 关键改进依据 |
|---|---|---|---|
| **模块边界与内聚度** | 6.5 / 10（单 Xcode Target，6 处跨插件豁免，9 个 >1,800 LOC 巨石文件） | **9.4 / 10** | `Package.swift` 5 模块编译期 DAG，`BKD-03 = 0` 跨插件零耦合，单文件收束至 `≤ 827 LOC` |
| **并发与生命周期安全** | 6.8 / 10（`TaskGroup` 超时伪取消、`AsyncStream` 观察者竞态、SQLite `VACUUM` 占池与重入风险） | **9.5 / 10** | `SingleShotGate` 超时隔离、同步观察者盒、离池 `VACUUM` + `openHandle()` 重入门控、活翼代次互斥、补齐 `isolated deinit` |
| **安全与隐私纵深防御** | 7.6 / 10（DNS 重绑定 TOCTOU、XPC 回调缺会话令牌、CLI 私钥权限竞态、辅助进程签名继承） | **9.6 / 10** | 连接前 IP 钉扎拨号器、XPC 一次性会话令牌、FIFO 撤权同步、`0o600` 原子预建私钥、`WeaveJSCWorker` 沙盒签名硬化 |
| **UI 一致性与 Release 精简** | 7.2 / 10（`Jade*`/`Weave*` 双轨并存，图鉴编入 Release，高对比度与焦点环缺口） | **9.5 / 10** | `JadePalette` 四象限 WCAG AAA、原生焦点环、`#if DEBUG || WEAVE_DEV_UI` 瘦身 `-11.22 MiB`（`-10.38%`） |
| **测试覆盖与自动化门禁** | 7.0 / 10（24 份核心壳层文件未入测试 Target，无 CI 配置，冒烟偶发活翼竞态失败） | **9.5 / 10** | 全部 `224` 份非 `@main` 源码纳入 `WeavePivotTests`（`469/469` 全绿）、`--smoke` `74/74` 全绿、落地 `.github/workflows/ci.yml` |

## 2. 核心已确认问题闭环清单

| 级别 | 问题编号与摘要 | 根因定位 | 闭环阶段与验证 |
|---|---|---|---|
| **P0** | Release 打包未强校验 `WeaveJSCWorker` 沙盒权限与双架构 `minos 26.0` | `verify-m0.py` 与 `package-release.sh` 仅校验主二进制，且 Worker Release 继承基础调试项风险 | **Phase 0/1**：双脚本补齐 Worker 架构/`minos`/Sandbox/无 `get-task-allow` 硬校验 ✅ |
| **P0** | `ExtensionKit` 反向宿主回调缺少会话绑定鉴权 | XPC 回调仅凭载荷内自报 `pluginID` 路由 | **Phase 1/2**：引入一次性 `sessionToken` 与宿主绑定 `pluginID` 硬校验 ✅ |
| **P1** | `PluginNetworkGateway` 存在 DNS 解析后 `URLSession` 二次解析重绑定窗口 | 预校验 IP 与实际建连未绑定同一解析地址 | **Phase 3**：落地 `PinnedEndpointDialer` / `LiveNWConnectionPinnedDialer` IP 钉扎 ✅ |
| **P1** | `PluginRegistry` 激活超时使用 `withThrowingTaskGroup` 无法隔离死循环插件 | Swift 结构化任务组必须等待不响应取消的子任务退出 | **Phase 4**：重构为锁保护 `SingleShotThrowingGate` 准时返回并记入熔断计数 ✅ |
| **P1** | `SQLiteAssetRepository` 离池 `VACUUM` 触发 `actor` 重入 `cannot VACUUM from within a transaction` | `withCheckedThrowingContinuation` 挂起期间其他 actor 方法重入共享 `sqlite3*` 连接 | **Phase 4/5**：`openHandle()` 与 `close()` 异步等待 `isCompacting == false` ✅ |
| **P1** | `IslandStageHost` 偏好更新后立即 `await refreshIslandLiveWingsNow()` 被排队异步任务抢占代次导致静默丢弃 | `applyIslandPreferences` 派发的未启动 `liveWingRefreshTask` 在 `await fetcher()` 期间唤醒并自增 `generation` | **Phase 6**：`refreshIslandLiveWingsNow()` 入口先行 `cancel()` 排队任务并在执行首行校验 `!Task.isCancelled` ✅ |
| **P2** | `Plugins/*` 存在 6 处跨插件静态耦合豁免，缺乏编译期单向依赖保护 | 历史迭代直接跨插件引用辅助类型，核心层仅靠脚本扫描 | **Phase 2/3**：清零 `BKD-03`（`0` 豁免）并落地 5 模块 `Package.swift` ✅ |
| **P2** | 9 份 `1,800–5,753 LOC` 巨石文件阻碍维护与增量编译 | 控制器、舞台与标注编辑器职责堆叠 | **Phase 4**：按职责拆分为 50 份高内聚文件（全部 `≤ 827 LOC`） ✅ |
| **P2** | `Weave*` 与 `Jade*` 双轨并存，18 份开发画廊膨胀 Release 包体积 | 开发图鉴未做编译条件隔离，部分控件屏蔽键盘焦点且缺高对比色阶 | **Phase 5/6**：`JadePalette` 四象限 WCAG AAA + `#if DEBUG || WEAVE_DEV_UI` 净减 `11.22 MiB` ✅ |
| **P3** | 外部插件设置页裸露 key、未缩放透明图转 JPEG 黑底、织囊复用旧坐标、CLI 私钥权限窗口 | 局部边界遗漏 | **Phase 5**：全部根因修复并由 `Phase5DesignSystemAndPolishTests` 固化 ✅ |
