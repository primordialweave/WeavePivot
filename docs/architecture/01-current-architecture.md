# 01 · 现有生产系统架构说明（Current Architecture · Post-Phase 6）

> **代码真值基线**：`227` 份生产 Swift 文件（`WeavePivot` 主应用 `225` 份 + `WeaveJSCWorker` `2` 份）+ `32` 份单元测试套件（`469` 项测试）。详见 [ARCHITECTURE.md](../engineering/ARCHITECTURE.md)。

## 1. 构建目标（Targets）与产物拓扑

1. **Xcode 生产工程（`WeavePivot.xcodeproj`）**：
   - `WeavePivot`（`com.willxue.pw.weavepivot`，`LSUIElement = true`）：主应用包，内嵌 `Contents/MacOS/WeaveJSCWorker` 沙盒辅助进程。
   - `WeaveJSCWorker`（`com.willxue.pw.weavepivot.jscworker`）：开启 `com.apple.security.app-sandbox`、零网络/文件直连权限的进程外 JavaScriptCore 执行器。
   - `WeavePivotTests`（`com.willxue.pw.weavepivot.tests`，`TEST_HOST = ""`）：覆盖全部 `224` 份非 `@main` 应用源码 + `32` 份测试文件，零盲区执行确定性单测。
2. **SwiftPM 编译期边界清单（`Package.swift`）**：
   - 将核心层拆分为 5 个零第三方依赖的本地库模块：`WeavePluginKit` → `WeaveKernelCore` → `WeaveServices` → `WeaveFlowEngine`，以及 `WeaveDesignSystem` → `WeavePluginKit`。

## 2. 运行时分层与职责

- **组合根（`WeavePivot/App/` + `App/Settings/`，`40` files）**：`ApplicationController` 负责服务装配、内置/外部插件注册、跨插件无耦合动作协调（`PluginServiceBrokers`）、8 分区设置宿主、`AppIntents` 与 `ShellSmokeHarness`。
- **契约底座（`WeavePluginKit/`，`12` files）**：纯 `Foundation` + `UniformTypeIdentifiers`，定义 `WeaveAsset`、`TaskRecord`、`UserSettings`、`IslandPreferences`、`PluginManifest` V2、16 大贡献点协议与声明式 `JadeDeclarativeNode`。
- **微内核（`WeaveKernel/`，`57` files）**：
  - 纯内核（`22` files）：`Registry`（`PluginRegistry`、`JSCSandboxedPlugin`、`ExtensionKitHostPlugin`、Ed25519 `PluginCatalogVerifier`）、`Storage`（`SQLiteAssetRepository` v5 + `ManagedBlobStore` + `SettingsStore`）、`Network`（`PluginNetworkGateway`）、`Security`（`CapabilityGate`、`PluginSecretStore`、`LogRedactor`）、`Shortcuts`、`Utilities`。
  - 织流引擎（`FlowEngine/`，`5` files）：`TaskEngine` actor、`WorkflowOrchestrator` 与 `WorkflowValidator`。
  - 空间舞台（`StageHosts/`，`30` files）：`IslandStageHost`（织岛 3.0）、`WeaveWeftHost`（金纬八雅器物）、`ClipboardQuickMenuHost`（光标轻浮窗）、`FloatingPouchHost`（游离织囊）与 `ReturnFlightOverlay`（归岛飞线）。
- **平台能力代理（`WeaveServices/`，`20` files）**：单一粘贴板观察器、多屏区域/滚动/视频采集、离线 Vision OCR、限流缩略图池、纯 `zlib` 安全解压、`ImageIO` 转换、`AES-256-GCM` `.weaveclip` 备份与端侧离线语义解析。
- **青玉设计系统（`DesignSystem/`，`40` files）**：Release 唯一色彩/字阶/表面真源 `Jade/*`（`15` files，含 `212` 枚动态图标）；`18` 份开发样板与遗留 `Weave*` 桥接严格受 `#if DEBUG || WEAVE_DEV_UI` 门控。
- **内置插件群（`Plugins/`，`54` files）**：`Desk`、`Clipboard`、`Capture`、`Flow`、`ArchiveConvert`、`QuickNote`、`Calendar`、`MediaControl` 八大物理隔离插件。
