# 01 · 现有生产系统架构说明（Current Architecture · Post-Stage 3）

> **代码真值基线**：`259` 份生产 Swift 文件（6 个 SwiftPM 库模块 `132` 份 + Xcode 主应用自有源码 `125` 份 + `WeaveJSCWorker` `2` 份）+ `36` 份单元测试套件（`587` 项测试），全仓合计 **`295` 份 Swift 文件**（`40` 条静态工程门禁 + `--self-test` 0 违规）。详见 [ARCHITECTURE.md](../engineering/ARCHITECTURE.md)。

## 1. 构建目标（Targets）与产物拓扑（`TD-06` 已接入 Xcode）

1. **SwiftPM 编译期 DAG 清单（[Package.swift](../../Package.swift)，`WeavePivotCore` 6 个零第三方依赖本地 Library Product，合计 `132` 份 Swift 源码）**：
   - `WeavePluginKit`（`12` files）→ 无内部依赖
   - `WeaveKernelCore`（`33` files）→ `WeavePluginKit`
   - `WeaveServices`（`20` files）→ `WeavePluginKit`, `WeaveKernelCore`
   - `WeaveFlowEngine`（`9` files）→ `WeavePluginKit`, `WeaveKernelCore`, `WeaveServices`
   - `WeaveDesignSystem`（`40` files）→ `WeavePluginKit`
   - `WeaveMediaUI`（`18` files）→ `WeavePluginKit`, `WeaveKernelCore`, `WeaveServices`, `WeaveDesignSystem`
2. **Xcode 生产工程（`WeavePivot.xcodeproj`）**：
   - `WeavePivot`（`com.willxue.pw.weavepivot`，`LSUIElement = true`）：通过 `XCLocalSwiftPackageReference`（`.`）在 `PBXFrameworksBuildPhase` 直接链接上述全部 6 个本地 SwiftPM Product，自身编译 Xcode 专属的 `125` 份 Swift 源码（`App/` `47` + `StageHosts/` `27` + `Plugins/` `51`），并内嵌 `Contents/MacOS/WeaveJSCWorker`、`Assets.car` 与 `Localizable.xcstrings`；
   - `WeaveJSCWorker`（`com.willxue.pw.weavepivot.jscworker`，`2` files）：开启 `com.apple.security.app-sandbox`、**0 SwiftPM Package 依赖**、零网络/文件直连权限的进程外 JavaScriptCore 执行器；
   - `WeavePivotTests`（`com.willxue.pw.weavepivot.tests`，`TEST_HOST = ""`，Debug 启用 `ENABLE_TESTABILITY = YES` / Release 保持 `NO`）：链接全部 6 个本地 SwiftPM Product（零重复直编 132 份 SwiftPM 源码，移除 264 条重复构建条目），直接编译 `124` 份非 `@main` 应用源码与 `36` 份测试文件（合计 `160` 份源码文件），独立执行确定性单测。

## 2. 运行时分层与职责

- **组合根与状态域（`WeavePivot/App/` 含 `App/Settings/` `12` 份，合计 `47` files）**：`ApplicationController` 负责服务装配、内置/外部插件注册、跨插件无耦合动作协调（`PluginServiceBrokers`）、8 分区设置宿主、`AppIntents` 与 `ShellSmokeHarness`；可观察状态按职责切片为 `ShellAppearanceState`、`PluginEcosystemState`、`ShellRuntimeState` 三个零 `Plugins/*` 依赖状态域，`UserDefaults` 遗留键全部收敛入 `SettingsStore` / `PluginSettingsStore`；仅 8 份显式组合根/宿主白名单文件允许直接引用 `Plugins/*`（`BKD-08`）。
- **契约底座（`WeavePluginKit/`，`12` files，SwiftPM）**：纯 `Foundation` + `UniformTypeIdentifiers`，定义 `WeaveAsset`、`TaskRecord`、`UserSettings`、`IslandPreferences`、`PluginManifest` V2、16 大贡献点协议与声明式 `JadeDeclarativeNode`。
- **微内核（`WeaveKernel/`，合计 `69` files）**：
  - `WeaveKernelCore`（`33` files，SwiftPM，零 UI 导入 `BKD-02`）：`Registry`（`8` files：`PluginRegistry`、`JSCSandboxedPlugin`、`ExtensionKitHostPlugin`、Ed25519 `PluginCatalogVerifier` 等）、`Storage`（`12` files：`SQLiteAssetRepository` `v7` schema 含 6 份分片文件 + `ManagedBlobStore` + `SettingsStore`）、`Network`（`1` file：`PluginNetworkBroker`）、`Security`（`5` files：`CapabilityGate`、`PluginSecretStore`、`LogRedactor`、`WeaveBoundaryDiagnostics` 等）、`Shortcuts`（`2` files）、`Utilities`（`5` files：含零 UI 织岛模型与 `SourceSyntaxHighlighter` 状态机）；
  - `WeaveFlowEngine`（`9` files，SwiftPM）：`TaskEngine` actor、`WorkflowOrchestrator`（拆分为 5 份分片文件 ≤ `817` LOC）、`WorkflowValidator`、`FlowPresetRunner` 等；
  - `StageHosts/`（`27` files，Xcode 目标内承载）：`IslandStageHost`、`IslandCompartmentViews`（3 份分片文件 ≤ `789` LOC）、`WeaveWeftHost`（金纬八雅器物）、`ClipboardQuickMenuHost`（光标轻浮窗）、`FloatingPouchHost`（游离织囊）与 `ReturnFlightOverlay`（归岛飞线）。
- **平台能力代理（`WeaveServices/`，`20` files，SwiftPM）**：单一粘贴板观察器、多屏区域/滚动/视频采集、离线 Vision OCR、限流缩略图池、纯 `zlib` 安全解压、`ImageIO` 转换、`AES-256-GCM` `.weaveclip` 备份与端侧离线语义解析。
- **青玉设计系统（`DesignSystem/`，`40` files，SwiftPM）**：Release 唯一色彩/字阶/表面真源 `Jade/*`（`15` files，含 **`213` 枚**代码驱动动态玉器图标）；`18` 份开发图鉴/样板（含 `App/` 下 12 份画廊文件）与遗留 `Weave*` 桥接严格受 `#if DEBUG || WEAVE_DEV_UI` 门控。
- **共享富媒体预览与矢量标注 UI（`WeaveMediaUI/`，`18` files，SwiftPM）**：承载独立图片窗口视口（`AssetImageViewport`）、矢量标注模型/画布、宋画立轴与金纬器物视图，隔离 `App/` / `Plugins/*` / `StageHosts` 对具体插件的反向依赖。
- **内置插件群（`Plugins/`，`51` files，Xcode 目标内承载）**：`Desk`、`Clipboard`（含 `ClipboardHubView` 4 分片）、`Capture`（含 `CaptureHubView` 4 分片）、`Flow`（含 `FlowHubView` 3 分片）、`ArchiveConvert`、`QuickNote`、`Calendar`、`MediaControl` 八大物理隔离插件（`BKD-03 = 0`、`Plugins/* -> StageHosts = 0`）。
