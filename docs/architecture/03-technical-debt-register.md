# 03 · 技术债务登记清单（Technical Debt Register）

> **治理原则**：禁止隐藏临时补丁；每一项剩余技术债必须明确成因、影响边界、缓解措施与目标偿还阶段。

## 1. 已清偿技术债务汇总（Phase 0 ～ Phase 6）

| 编号 | 类别 | 原债务描述 | 偿还状态 |
|---|---|---|---|
| `TD-01` | 模块边界 | 核心层无 SwiftPM 编译期边界，`Plugins/*` 保留 6 项 `BKD-03` 耦合豁免 | **已清偿**（`Package.swift` 5 模块 DAG + `BKD-03 = 0`） |
| `TD-02` | 代码规模 | 9 份源码文件超过 `1,800 LOC`（最高 `5,753 LOC`） | **已清偿**（拆解为 50 份文件，单文件 `≤ 827 LOC`） |
| `TD-03` | 测试盲区 | `WeavePivotTests` 排除 24 份 `App/` 与 `StageHosts/` 核心源码 | **已清偿**（全量 `224` 份非 `@main` 源码编入测试 Target，`469/469` 通过） |
| `TD-04` | 设计系统 | `Jade*` 与 `Weave*` 双轨令牌并存，18 份开发图鉴打入 Release | **已清偿**（单一 `Jade*` 真源 + `#if DEBUG || WEAVE_DEV_UI` 瘦身 `11.22 MiB`） |
| `TD-05` | 并发弹性 | `AsyncStream` 观察者异步注册竞态、不协作插件阻塞激活、离池 `VACUUM` 重入冲突、活翼刷新代次抢占 | **已清偿**（同步观察者盒、`SingleShotGate`、`openHandle()` 压缩门控、取消排队任务） |

## 2. 受控保留与远期演进技术债（Tracked Open Items）

| 编号 | 优先级 | 模块 | 现状与保留原因 | 当前缓解护栏 | 计划演进里程碑 |
|---|---|---|---|---|---|
| `TD-06` | **P2（构建速度）** | `WeavePivot.xcodeproj` vs `Package.swift` | Xcode 应用工程仍采用源码直编模式，`WeavePivotTests`（`TEST_HOST = ""`）对应用源码存在二次编译开销；未直接将 `.xcodeproj` 切换为纯 SwiftPM 链接以避免改动 Metal 着色器与 `.xcassets` 资源束加载语义 | `Package.swift` 已在 CI 与本地 `swift build` 中独立强制验证 5 模块编译期边界；单测全量耗时约 `72s` 可接受 | **V1.1**：评估将 `WeavePluginKit` 与 `WeaveKernelCore` 作为本地 SwiftPM Package Product 直接链入 `WeavePivot.xcodeproj`，消除核心层双编 |
| `TD-07` | **P3（API 冻结桥）** | `DesignSystem/Icons/WeaveIcons.swift` & `@Environment(\.jadeTypography)` 静态桥 | `WeaveIcons.systemNSImage` 仍为 AppKit `NSMenu` 提供 30 枚 SF Symbols 模板图；`JadeTypography` 保留静态属性供非视图上下文读取 | SwiftUI 侧 `WeaveIcons.system(...)` 与 `WeaveSystemIcon.jadeIcon` 已通过 `#if DEBUG || WEAVE_DEV_UI` 从 Release 剥离，`JUI-07` 静态门禁阻断任何新调用 | **V1.1**：待 `ShellMenuController` 全量切换为 `JadeIcon` 离屏光栅化模板图后归档 `WeaveIcons.swift` |
| `TD-08` | **P3（平台条件项）** | 窗口预览辅助（`DOCK-01`）与天气微件 | `DOCK-01` 需独立公开 API 性能与不侵入 Dock 验证；内置天气需独立外部联网隐私 ADR | 保持未接入生产主干；外部示范插件 `examples/weave-weather.weaveplugin` 以离线示例包形式隔离存放 | **V1.x**：按 `ADR-005` / `ADR-025` 先完成独立 PoC 与隐私评审再决定是否合入 |
| `TD-09` | **P2（实机矩阵）** | Developer ID 公证与跨代硬件实机矩阵 | 当前构建机未配置 Apple Developer ID 私钥与公证 Profile，且仅具备 Apple Silicon（`Mac16,8` macOS `27.2.1`）单机环境 | `scripts/package-release.sh` 已完备支持内层到外层签名、`notarytool`、`stapler` 与 `spctl` 全自动流水线 | **V1.0 正式外发前**：在维护者发布机注入钥匙串凭据执行公证，并补齐 `macOS 26.0` 与 Intel `x86_64` 真机冒烟 |
