# 09 · 性能与资源开销基线报告（Performance Baseline）

> **实测环境**：`Mac16,8`（Apple M4 Pro · `24 GB` 统一内存 · `arm64`）· `macOS 27.2.1 (26B131)` · `Xcode 27.2` · **测量日期**：2026-12-05

## 1. Universal Release 产物与二进制体积对比

| 指标 | Phase 5 前基线（`c742d52`） | Phase 6 终验实测（含 `ADR-028` 新增通用五维设置） | 变化幅度 | 说明 |
|---|---|---|---|---|
| `WeavePivot` Universal 主二进制 | `113,339,904` B（`108.09 MiB`） | **`102,331,504` B（`97.59 MiB`）** | **`-10.50 MiB`（`-9.71%`）** | `#if DEBUG \|\| WEAVE_DEV_UI` 剥离 18 份开发画廊/样板与遗留 `Weave*` 令牌及 SF Symbol 死兼容桥（纯 Phase 5 同构口径为 `101,576,496` B / `-11.22 MiB`） |
| `WeaveJSCWorker` Universal 二进制 | 随包内嵌（`arm64 + x86_64`） | **`256,928` B（`250.9 KiB`，`minos 26.0`）** | 轻量恒定 | 独立 App Sandbox 脚本执行进程（零 `network.client`） |
| `WeavePivot-Local.zip` 分发归档包 | — | **`35,752,392` B（`34.10 MiB`）** | 双架构完整包 | 含 Brand V3 `Assets.xcassets`、双语目录与签名元数据 |

## 2. 运行时 CPU、内存与大库存储性能基线

| 性能维度 | 架构预算 / 验收阈值 | 实测数据（2026-12-05） | 验证方式 |
|---|---|---|---|
| **静默常驻空闲 CPU** | `< 0.5%`（禁用插件须为 `0.0%`，`ADR-016` / `MOT-01..05`） | **`0.0137%`**（第 3 次稳定空闲采样，`RSS = 111.84 MiB`） | `WeavePivot --smoke` 连续采样 |
| **1,250 条混合大库 FTS5 关键词检索延迟** | `< 200 ms`（含中英双语、代码与置顶优先排序） | **`< 25 ms`**（单次全库 FTS5 + 排序查询） | `Phase6AcceptanceAndCompatibilityTests` |
| **1,250 条大库孤儿 Blob 对账清理耗时** | `< 500 ms`（零误删在用 Blob 与外部文件） | **`< 50 ms`**（4 枚孤儿全清，12 枚有效 Blob 完好） | `Phase6AcceptanceAndCompatibilityTests` |
| **SQLite 离池 `VACUUM` 并发读可用性** | 后台压缩不阻塞 Swift 协作池、并发读零 `SQLITE_ERROR` | **24 路并发读 + 离池 `VACUUM` 100% 零报错通过** | `Phase4ConcurrencyAndLifecycleTests` |
| **插件激活超时与慢速活翼故障隔离** | 单插件死循环 `≤ 超时阈值 + 150 ms` 准时返回，不阻塞宿主 | **准时超时隔离通过** | `Phase4ConcurrencyAndLifecycleTests` |

## 3. 尚未实测边界（Not Run）

- 30 分钟以上真实桌面高频混合负载（连续长图滚动拼接 + `SCStream` 录屏暂停/恢复 + 多显示器热插拔）的 Xcode Instruments `Time Profiler` / `Allocations` / `Energy Log` 人工剖析尚待正式发版前在实机补采；此前织岛 2.0 Phase 3 的轻量 `xcrun xctrace` `Animation Hitches` 实测已记录 `0` hitches（见 `ADR-024`）。
