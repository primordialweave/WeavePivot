# 04 · 目标架构设计与演进蓝图（Target Architecture）

> **关联决策**：`ADR-016`、`ADR-022`、`ADR-025`、`ADR-026`、`ADR-027`（见 [DECISIONS.md](../decisions/DECISIONS.md)）。

## 1. 已达成的生产目标架构（As-Built To-Be · V1.0 基线）

经过 Phase 0–6 渐进式演进，织枢已确立 **「编译期五模块单向微内核 + 零耦合一等公民内置插件 + 进程外双轨安全扩展」** 架构：

1. **零反转编译期边界**：
   - `L0 WeavePluginKit`（纯契约与值模型）← `L1 WeaveKernelCore`（存储/注册表/网络代理/安全/热键）← `L2a WeaveServices`（系统 I/O 与端侧算法）← `L3 WeaveFlowEngine`（异步任务与单引擎工作流编排）；
   - `L2b WeaveDesignSystem` 仅依赖 `L0 WeavePluginKit`，彻底杜绝组件库反向耦合内核状态或业务服务。
2. **组合根唯一装配（Composition Root Pattern）**：
   - 仅 `WeavePivot/App/ApplicationController`（及其按领域拆分的 `+PluginWiring` / `+FlowAndStageSync` / `+PluginEcosystem` / `+SettingsAndPermissions`）持有各内置插件与内核宿主实例，通过纯值闭包或 `KernelEventBus` 桥接跨模块协作，确保 `Plugins/*` 横向零依赖（`BKD-03 = 0`）。
3. **三层安全隔离执行模型**：
   - **Tier 1 · 内置核心插件（`.builtInCore`）**：同进程高性能运行，受 Swift 6 并发隔离、`CapabilityGate` 审计与停用即 `0.0% CPU` 约束；
   - **Tier 2 · 免编译脚本扩展（`.jscScript`）**：运行于独立 App Sandbox 子进程 `WeaveJSCWorker`，零直连网络/文件系统，UI 经纯数据 `JadeDeclarativeNode` 渲染；
   - **Tier 3 · 原生进程隔离扩展（`.extensionKit`）**：基于 Apple `ExtensionKit` `.appex` 与双向纯 `Data` JSON 信封 `NSXPCConnection`，支持崩溃隔离、一次性会话令牌回调鉴权与宿主代发网络/密钥注入。

## 2. 下一阶段长期架构演进方向（V1.1 ～ V2.0）

1. **V1.1 · Xcode 与 SwiftPM 单一构建图合一**：
   - 将 `Package.swift` 中的 `WeavePluginKit`、`WeaveKernelCore`、`WeaveServices`、`WeaveFlowEngine` 作为本地 Package 直接挂载进 `WeavePivot.xcodeproj`，消除 `WeavePivotTests` 对底层模块的重复编译，将全量单测构建耗时进一步压缩 35%+。
2. **V1.2 · 织流 Phase 2/3 轻流控与零轮询目录守望（`ADR-023`）**：
   - 在不破坏 `WeaveFlowEngine` 纯净边界的前提下，基于 `DispatchSource` / `FSEvents` 接入零轮询受管目录触发器（仅限用户通过 `NSOpenPanel` 显式授权的书签目录）与有界条件分支算子。
3. **V1.x · 离线签名插件生态工具链成熟化（`EXT-01` / `ADR-026`）**：
   - 围绕 `scripts/weave-plugin.py`、`PluginCatalogVerifier`（Ed25519）与 `PluginBundleDigest`（SHA-256），发布官方插件模板库与自动化沙盒兼容性测试套件，维持「默认零后台联网、用户手动逐域名授权、宿主 Keychain 代注密钥」的不妥协安全模型。
