# 05 · 模块职责与依赖边界契约（Module Boundaries）

> **双重强制机制**：编译期由根目录 [Package.swift](../../Package.swift) 拦截，静态扫描由 `scripts/check-engineering-standards.py`（`BKD-01..07`、`JUI-13`）拦截。物理目录见 [REPOSITORY_STRUCTURE.md](../engineering/REPOSITORY_STRUCTURE.md)。

## 1. 模块允许与禁止依赖矩阵

| 模块 / 目录 | 允许依赖的系统框架 | 允许依赖的内部模块 | 严禁导入或触碰（编译期 / CI 硬拦截） |
|---|---|---|---|
| **`WeavePluginKit`** (`L0`) | `Foundation`, `UniformTypeIdentifiers` | 无（最底层） | `SwiftUI`, `AppKit`, `WebKit`, `WeaveKernel*`, `WeaveServices`, `Plugins/*`（`BKD-01`） |
| **`WeaveKernelCore`** (`L1`: `Registry`, `Storage`, `Network`, `Security`, `Shortcuts`, `Utilities`) | `Foundation`, `SQLite3`, `Security`, `CryptoKit`, `Network`, `Carbon`（仅 `Shortcuts`）, `ExtensionFoundation` | `WeavePluginKit` | `SwiftUI`, `AppKit`, `WebKit`（`BKD-02`）；除 `PluginNetworkBroker.swift` 外严禁 `URLSession` / `NWConnection`（`BKD-04`）；`Utilities` 同时承载零 UI 纯织岛检索/仲裁/手势识别模型（`IslandSignatureModels`, `IslandWingArbitrator`, `IslandSwipeCompartmentRecognizer`） |
| **`WeaveServices`** (`L2a`) | `Foundation`, `AppKit`, `ScreenCaptureKit`, `Vision`, `ImageIO`, `PDFKit`, `AVFoundation`, `QuickLookThumbnailing`, `NaturalLanguage`, `FoundationModels`, `Compression`, `zlib` | `WeavePluginKit`, `WeaveKernelCore` | `WeaveDesignSystem`, `WeaveFlowEngine`, `WeaveMediaUI`, `Plugins/*`, 任何网络 API（`BKD-04`） |
| **`WeaveDesignSystem`** (`L2b`) | `SwiftUI`, `AppKit`, `MetalKit` | `WeavePluginKit` | `WeaveKernel*`, `WeaveServices`, `WeaveMediaUI`, `Plugins/*`；唯一允许封装原生 `.glassEffect` / `NSGlassEffectView` 的模块（`JUI-13`） |
| **`WeaveFlowEngine`** (`L3a`: `WeaveKernel/FlowEngine`) | `Foundation`, `UniformTypeIdentifiers` | `WeavePluginKit`, `WeaveKernelCore`, `WeaveServices` | `SwiftUI`, `AppKit`（`BKD-02`）, `WeaveMediaUI`, `Plugins/*` |
| **`WeaveMediaUI`** (`L3b`: `WeavePivot/WeaveMediaUI`) | `SwiftUI`, `AppKit`, `CoreImage`, `VisionKit`, `ImageIO`, `UniformTypeIdentifiers` | `WeavePluginKit`, `WeaveKernelCore`, `WeaveServices`, `WeaveDesignSystem` | `WeaveFlowEngine`, `StageHosts`, `Plugins/*`, `App/`（严禁回指上层或横向插件） |
| **`WeaveKernel/StageHosts`** | `SwiftUI`, `AppKit`, `QuartzCore` | `WeavePluginKit`, `WeaveKernelCore`, `WeaveDesignSystem`, `WeaveMediaUI` | 直接导入具体 `Plugins/*` 或直接调用 `URLSession` / 原生 `.glassEffect` |
| **`Plugins/*`**（8 大内置插件） | 各自领域公开系统框架（如 `EventKit`, `ApplicationServices`） | `WeavePluginKit`, `WeaveKernelCore`, `WeaveServices`, `WeaveFlowEngine`, `WeaveDesignSystem`, `WeaveMediaUI` | **严禁跨插件相互引用任何符号（`BKD-03 = 0`）**；**严禁直接引用 `WeaveKernel/StageHosts` 符号（`= 0`）**；严禁直接调用 `.glassEffect`（`JUI-13`）或网络栈（`BKD-04`） |
| **`WeaveJSCWorker`** | `Foundation`, `JavaScriptCore` | 独立进程协议定义 | `AppKit`, `SwiftUI`, `URLSession`, `Network`, 文件系统写入（OS `app-sandbox` 硬隔离） |
| **`App/` & `App/Settings/`** | `SwiftUI`, `AppKit`, `AppIntents` | 上述全部内部模块（仅显式组合根可连线 `Plugins/*`） | 非组合根文件（独立编辑器 `AssetImageEditorView` / `AssetWindowController`、`App/Settings/*`、`ShellMenuController`、`WeaveAppIntents` 等）严禁直接依赖 `Plugins/*`（统一走 `WeaveMediaUI` 与 `BuiltInPluginID`）；仅 8 处显式组合根/宿主（`ApplicationController.swift`, `ApplicationController+PluginEcosystem.swift`, `ApplicationController+PluginWiring.swift`, `ApplicationController+FlowAndStageSync.swift`, `ApplicationController+SettingsAndPermissions.swift`, `PluginServiceBrokers.swift`, `ShellViews.swift`, `ShellSmokeHarness.swift`）允许接线具体插件；严禁绕过 `SettingsStore` / `SQLiteAssetRepository` / `LogRedactor` |

## 2. 单文件规模与职责守则

- 新增或重构生产 Swift 文件建议控制在 **`≤ 800 LOC`** 以内；当单文件同时承载「状态存储 + 复杂算法 + 多套独立弹窗视图」且超过 `900 LOC` 时，必须按领域子职责拆分为 `TypeName+Domain.swift` 独立文件（注意 Swift 6 的 `isolated deinit` 必须保留在主类型声明文件内）。
- 开发图鉴、令牌浏览器与未接入生产路径的样板组件必须使用 `#if DEBUG || WEAVE_DEV_UI` 包裹，并在 `Package.swift` 保持 Debug/Release 双态 `swift build` 零警告通过。
