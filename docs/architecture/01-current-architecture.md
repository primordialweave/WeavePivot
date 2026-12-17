# 01 · 现有生产系统架构说明（Current Architecture · `0.2.0`）

> **代码真值基线（2026-12-16）**：`395` 份生产 Swift 文件（16 个 SwiftPM 库模块 `297` 份 + Xcode 主应用自有源码 `96` 份 + `WeaveJSCWorker` `2` 份，另含 `4` 份隔离 ObjC Helper `.m`）+ `90` 份测试 Swift 文件（`Tests/Core` `16` 份 / `140` 项 + `Tests/Unit` `74` 份 / `45` 套件 / `837` 项，合计 `61` 套件 / `977` 项测试），全仓合计 **`485` 份 Swift 文件**（`49` 条静态工程门禁 + `--self-test` 0 违规）。详见 [ARCHITECTURE.md](../engineering/ARCHITECTURE.md)。

## 1. 构建目标（Targets）与产物拓扑（`TD-06` 已接入 Xcode）

1. **SwiftPM 编译期 DAG 清单（[Package.swift](../../Package.swift)，`16` 个零第三方依赖本地 Library Product 合计 `297` 份 Swift 源码 + `3` 个 ObjC Helper Target + `WeaveCoreTests`）**：
   - **6 个核心层模块（`188` files）**：
     - `WeavePluginKit`（`14` files）→ 无内部依赖
     - `WeaveKernelCore`（`38` files）→ `WeavePluginKit`
     - `WeaveServices`（`29` files）→ `WeavePluginKit`, `WeaveKernelCore`
     - `WeaveFlowEngine`（`14` files）→ `WeavePluginKit`, `WeaveKernelCore`, `WeaveServices`
     - `WeaveDesignSystem`（`72` files）→ `WeavePluginKit`
     - `WeaveMediaUI`（`21` files）→ `WeavePluginKit`, `WeaveKernelCore`, `WeaveServices`, `WeaveDesignSystem`
   - **10 个物理隔离内置插件模块（`109` files）**：`WeaveArchiveConvertPlugin`（`12`）、`WeaveCalendarPlugin`（`2`）、`WeaveCapturePlugin`（`28`）、`WeaveClipboardPlugin`（`10`）、`WeaveDeskPlugin`（`13`）、`WeaveFlowPlugin`（`6`）、`WeaveMediaControlPlugin`（`8`）、`WeaveMenuBarPlugin`（`13`）、`WeaveQuickNotePlugin`（`1`）、`WeaveZhiweiPlugin`（`16`）→ 仅依赖核心层与各自专属 ObjC Helper，兄弟插件间 `0` 交叉依赖。
   - **3 个独立 ObjC Helper Target**：`WeaveMenuBarAssessmentBridge`、`WeaveDisplayBrightnessBridge`、`WeaveBluetoothHeadsetBridge`（另于 Xcode 独立编译阶段构建 `WeaveMediaRemoteBridge` dylib）。
2. **Xcode 生产工程（`WeavePivot.xcodeproj`，`objectVersion = 77` 同步目录）**：
   - `WeavePivot`（`com.willxue.pw.weavepivot`，`LSUIElement = true`，版本 `0.2.0` / Build `103`）：通过 `XCLocalSwiftPackageReference`（`.`）在 `PBXFrameworksBuildPhase` 直接链接上述全部 16 个本地 SwiftPM Product，自身通过同步目录编译 Xcode 专属的 `96` 份 Swift 源码（`App/` `57` + `StageHosts/` `39`），并内嵌 `Contents/MacOS/WeaveJSCWorker`、`Assets.car` 与 `10` 份分域 `.xcstrings`（`2,996` 中英文词条）；
   - `WeaveJSCWorker`（`com.willxue.pw.weavepivot.jscworker`，`2` files）：开启 `com.apple.security.app-sandbox`、**0 SwiftPM Package 依赖**、零网络/文件直连权限的进程外 JavaScriptCore 执行器；
   - `WeavePivotTests`（`com.willxue.pw.weavepivot.tests`，`TEST_HOST = ""`，Debug 启用 `ENABLE_TESTABILITY = YES` / Release 保持 `NO`）：链接全部 16 个本地 SwiftPM Product（零重复直编 SwiftPM 源码），同步编译 `95` 份非 `@main` 应用源码与 `90` 份测试文件（`Tests/Core` + `Tests/Unit`），独立执行确定性单测。

## 2. 运行时分层与职责

- **组合根与状态域（`WeavePivot/App/` 含 `App/Settings/` `15` 份，合计 `57` files）**：`ApplicationController` 负责服务装配、内置/外部插件注册、跨插件无耦合动作协调（`PluginServiceBrokers`）、8 分区设置宿主、`AppIntents` 与 `ShellSmokeHarness`；可观察状态按职责切片为 `ShellAppearanceState`、`PluginEcosystemState`、`ShellRuntimeState` 三个零 `Plugins/*` 依赖状态域，`UserDefaults` 遗留键全部收敛入 `SettingsStore` / `PluginSettingsStore`；仅 8 份显式组合根/宿主白名单文件允许直接引用 `Plugins/*`（`BKD-08`）。
- **契约底座（`WeavePluginKit/`，`14` files，SwiftPM）**：纯 `Foundation` + `UniformTypeIdentifiers`，定义 `WeaveAsset`、`TaskRecord`、`UserSettings`、`IslandPreferences`、`PluginManifest` V2、16 大贡献点协议与声明式 `JadeDeclarativeNode`。
- **微内核（`WeaveKernel/`，合计 `91` files）**：
  - `WeaveKernelCore`（`38` files，SwiftPM，零 UI 导入 `BKD-02`）：`Registry`（`8` files：`PluginRegistry`、`JSCSandboxedPlugin`、`ExtensionKitHostPlugin`、Ed25519 `PluginCatalogVerifier` 等）、`Storage`（`14` files：`SQLiteAssetRepository` `v8` schema + `ManagedBlobStore` + `SettingsStore`）、`Network`（`1` file：`PluginNetworkBroker`）、`Security`（`5` files：`CapabilityGate`、`PluginSecretStore`、`LogRedactor`、`WeaveBoundaryDiagnostics` 等）、`Shortcuts`（`2` files）、`Utilities`（`8` files：含零 UI 织岛模型与 `SourceSyntaxHighlighter` 状态机）；
  - `WeaveFlowEngine`（`14` files，SwiftPM）：`TaskEngine` actor、`WorkflowOrchestrator`、`WorkflowValidator`、`FlowPresetRunner` 等；
  - `StageHosts/`（`39` files，Xcode 目标内承载）：`IslandStageHost`、`IslandCompartmentViews`、`WeaveWeftHost`（金纬八雅器物）、`ClipboardQuickMenuHost`（光标轻浮窗）、`FloatingPouchHost`（游离织囊）与 `ReturnFlightOverlay`（归岛飞线）。
- **平台能力代理（`WeaveServices/`，`29` files，SwiftPM）**：单一粘贴板观察器、多屏区域/滚动/视频采集、离线 Vision OCR、限流缩略图池、纯 `zlib` 安全解压、`ImageIO` 转换、`AES-256-GCM` `.weaveclip` 备份、端侧离线语义解析与 `AppUpdateService`。
- **青玉设计系统（`DesignSystem/`，`72` files，SwiftPM）**：Release 唯一色彩/字阶/表面真源 `Jade/*`（含 **`242` 枚**代码驱动动态玉器图标）；开发图鉴/样板与遗留 `Weave*` 桥接严格受 `#if DEBUG || WEAVE_DEV_UI` 门控。
- **共享富媒体预览与矢量标注 UI（`WeaveMediaUI/`，`21` files，SwiftPM）**：承载独立图片窗口视口（`AssetImageViewport`）、矢量标注模型/画布、宋画立轴与金纬器物视图，隔离 `App/` / `Plugins/*` / `StageHosts` 对具体插件的反向依赖。
- **内置插件群（`Plugins/`，`109` files，10 个独立 SwiftPM Library Product）**：`Desk`、`Clipboard`、`Capture`、`Flow`、`ArchiveConvert`、`QuickNote`、`Calendar`、`MediaControl`、`MenuBar`（敛星）与 `Zhiwei`（知微）十大物理隔离插件（编译期 + `BKD-03 = 0`、`Plugins/* -> StageHosts = 0`）。
