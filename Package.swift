// swift-tools-version: 6.0
import PackageDescription

/// Local SwiftPM architectural boundary manifest for WeavePivot (`ADR-016`, `ADR-027`).
/// Enforces unidirectional compile-time module DAG across 17 SwiftPM library modules
/// (6 core layers + 11 isolated built-in plugins, plus 3 isolated Objective-C helper targets):
///
///   Layer 0:  WeavePluginKit     (Foundation-only contracts & shared primitives; zero UI)
///   Layer 1:  WeaveKernelCore    (Storage, Security, Network, Shortcuts, Registry, Utilities -> WeavePluginKit; zero UI)
///   Layer 2a: WeaveServices      (OCR, Pasteboard, Capture, Zip, Thumbnails, Toolbox -> WeavePluginKit, WeaveKernelCore)
///   Layer 2b: WeaveDesignSystem  (Liquid Celadon Glass & Jade UI -> WeavePluginKit ONLY)
///   Layer 3a: WeaveFlowEngine    (Flow orchestration & TaskEngine -> WeavePluginKit, WeaveKernelCore, WeaveServices)
///   Layer 3b: WeaveMediaUI       (Shared Rich Preview & Vector Annotation UI -> WeavePluginKit, WeaveKernelCore, WeaveServices, WeaveDesignSystem)
///   Layer 4:  11 Built-In Plugins (WeaveArchiveConvertPlugin, WeaveCalendarPlugin, WeaveCapturePlugin,
///                                  WeaveClipboardPlugin, WeaveDeskPlugin, WeaveFlowPlugin,
///                                  WeaveMediaControlPlugin, WeaveMenuBarPlugin, WeaveQuickNotePlugin,
///                                  WeaveTranslatePlugin, WeaveZhiweiPlugin)
///                                 -> Core layers (+ isolated ObjC helper targets) ONLY;
///                                    ZERO cross-plugin dependencies enforced by the Swift 6 compiler.
///
/// `swift build` verifies zero reverse dependencies, zero cross-plugin coupling, and zero Swift 6 strict-concurrency
/// warnings across all 17 modules; `swift test` runs headless `WeaveCoreTests` without requiring Xcode.
let package = Package(
    name: "WeavePivotCore",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        // Core layers (0..3)
        .library(name: "WeavePluginKit", targets: ["WeavePluginKit"]),
        .library(name: "WeaveKernelCore", targets: ["WeaveKernelCore"]),
        .library(name: "WeaveServices", targets: ["WeaveServices"]),
        .library(name: "WeaveFlowEngine", targets: ["WeaveFlowEngine"]),
        .library(name: "WeaveDesignSystem", targets: ["WeaveDesignSystem"]),
        .library(name: "WeaveMediaUI", targets: ["WeaveMediaUI"]),
        // Isolated built-in plugins (Layer 4)
        .library(name: "WeaveArchiveConvertPlugin", targets: ["WeaveArchiveConvertPlugin"]),
        .library(name: "WeaveCalendarPlugin", targets: ["WeaveCalendarPlugin"]),
        .library(name: "WeaveCapturePlugin", targets: ["WeaveCapturePlugin"]),
        .library(name: "WeaveClipboardPlugin", targets: ["WeaveClipboardPlugin"]),
        .library(name: "WeaveDeskPlugin", targets: ["WeaveDeskPlugin"]),
        .library(name: "WeaveFlowPlugin", targets: ["WeaveFlowPlugin"]),
        .library(name: "WeaveMediaControlPlugin", targets: ["WeaveMediaControlPlugin"]),
        .library(name: "WeaveMenuBarPlugin", targets: ["WeaveMenuBarPlugin"]),
        .library(name: "WeaveQuickNotePlugin", targets: ["WeaveQuickNotePlugin"]),
        .library(name: "WeaveTranslatePlugin", targets: ["WeaveTranslatePlugin"]),
        .library(name: "WeaveZhiweiPlugin", targets: ["WeaveZhiweiPlugin"]),
    ],
    targets: [
        // MARK: - Core Layers
        .target(
            name: "WeavePluginKit",
            dependencies: [],
            path: "WeavePivot/WeavePluginKit"
        ),
        .target(
            name: "WeaveKernelCore",
            dependencies: ["WeavePluginKit"],
            path: "WeavePivot/WeaveKernel",
            exclude: [
                "FlowEngine",
                "StageHosts",
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .target(
            name: "WeaveServices",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
            ],
            path: "WeavePivot/WeaveServices"
        ),
        .target(
            name: "WeaveFlowEngine",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
            ],
            path: "WeavePivot/WeaveKernel/FlowEngine"
        ),
        .target(
            name: "WeaveDesignSystem",
            dependencies: ["WeavePluginKit"],
            path: "WeavePivot/DesignSystem",
            exclude: [
                "Shaders/WeaveIslandShaders.metal",
            ],
            swiftSettings: [
                .define("DEBUG", .when(configuration: .debug)),
            ]
        ),
        .target(
            name: "WeaveMediaUI",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
                "WeaveDesignSystem",
            ],
            path: "WeavePivot/WeaveMediaUI",
            swiftSettings: [
                .define("DEBUG", .when(configuration: .debug)),
            ]
        ),

        // MARK: - Isolated Built-In Plugins (Layer 4: zero cross-plugin dependencies)
        .target(
            name: "WeaveArchiveConvertPlugin",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
                "WeaveFlowEngine",
                "WeaveDesignSystem",
                "WeaveMediaUI",
            ],
            path: "WeavePivot/Plugins/ArchiveConvertPlugin"
        ),
        .target(
            name: "WeaveCalendarPlugin",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
                "WeaveMediaUI",
            ],
            path: "WeavePivot/Plugins/CalendarPlugin"
        ),
        .target(
            name: "WeaveCapturePlugin",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
                "WeaveFlowEngine",
                "WeaveDesignSystem",
                "WeaveMediaUI",
            ],
            path: "WeavePivot/Plugins/CapturePlugin"
        ),
        .target(
            name: "WeaveClipboardPlugin",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
                "WeaveFlowEngine",
                "WeaveDesignSystem",
                "WeaveMediaUI",
            ],
            path: "WeavePivot/Plugins/ClipboardPlugin"
        ),
        .target(
            name: "WeaveDeskPlugin",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
                "WeaveFlowEngine",
                "WeaveDesignSystem",
                "WeaveMediaUI",
            ],
            path: "WeavePivot/Plugins/DeskPlugin"
        ),
        .target(
            name: "WeaveFlowPlugin",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
                "WeaveFlowEngine",
                "WeaveDesignSystem",
                "WeaveMediaUI",
            ],
            path: "WeavePivot/Plugins/FlowPlugin"
        ),
        .target(
            name: "WeaveMediaControlPlugin",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
                "WeaveMediaUI",
            ],
            path: "WeavePivot/Plugins/MediaControlPlugin"
        ),
        .target(
            name: "WeaveMenuBarAssessmentBridge",
            path: "WeavePivot/Helpers/WeaveMenuBarAssessmentBridge",
            publicHeadersPath: "include"
        ),
        .target(
            name: "WeaveMenuBarPlugin",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveMenuBarAssessmentBridge",
            ],
            path: "WeavePivot/Plugins/MenuBarPlugin"
        ),
        .target(
            name: "WeaveQuickNotePlugin",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
                "WeaveFlowEngine",
                "WeaveMediaUI",
            ],
            path: "WeavePivot/Plugins/QuickNotePlugin"
        ),
        .target(
            name: "WeaveTranslatePlugin",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
            ],
            path: "WeavePivot/Plugins/TranslatePlugin"
        ),
        .target(
            name: "WeaveDisplayBrightnessBridge",
            path: "WeavePivot/Helpers/WeaveDisplayBrightnessBridge",
            publicHeadersPath: "include"
        ),
        .target(
            name: "WeaveBluetoothHeadsetBridge",
            path: "WeavePivot/Helpers/WeaveBluetoothHeadsetBridge",
            publicHeadersPath: "include"
        ),
        .target(
            name: "WeaveZhiweiPlugin",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveDisplayBrightnessBridge",
                "WeaveBluetoothHeadsetBridge",
            ],
            path: "WeavePivot/Plugins/ZhiweiPlugin"
        ),

        // MARK: - Headless SwiftPM Core Tests (`swift test`)
        .testTarget(
            name: "WeaveCoreTests",
            dependencies: [
                "WeavePluginKit",
                "WeaveKernelCore",
                "WeaveServices",
                "WeaveFlowEngine",
                "WeaveDesignSystem",
                "WeaveMediaUI",
            ],
            path: "Tests/Core"
        ),
    ]
)
