// swift-tools-version: 6.0
import PackageDescription

/// Local SwiftPM architectural boundary manifest for WeavePivot (`ADR-016`, Phase 3).
/// Enforces unidirectional compile-time module DAG across the 6 core layers:
///
///   Layer 0:  WeavePluginKit     (Foundation-only contracts & shared primitives; zero UI)
///   Layer 1:  WeaveKernelCore    (Storage, Security, Network, Shortcuts, Registry, Utilities -> WeavePluginKit; zero UI)
///   Layer 2a: WeaveServices      (OCR, Pasteboard, Capture, Zip, Thumbnails, Toolbox -> WeavePluginKit, WeaveKernelCore)
///   Layer 2b: WeaveDesignSystem  (Liquid Celadon Glass & Jade UI -> WeavePluginKit ONLY)
///   Layer 3a: WeaveFlowEngine    (Flow orchestration & TaskEngine -> WeavePluginKit, WeaveKernelCore, WeaveServices)
///   Layer 3b: WeaveMediaUI       (Shared Rich Preview & Vector Annotation UI -> WeavePluginKit, WeaveKernelCore, WeaveServices, WeaveDesignSystem)
///
/// `swift build` verifies zero reverse dependencies and zero Swift 6 strict-concurrency warnings
/// across all 6 core modules in CI alongside `WeavePivot.xcodeproj`.
let package = Package(
    name: "WeavePivotCore",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .library(name: "WeavePluginKit", targets: ["WeavePluginKit"]),
        .library(name: "WeaveKernelCore", targets: ["WeaveKernelCore"]),
        .library(name: "WeaveServices", targets: ["WeaveServices"]),
        .library(name: "WeaveFlowEngine", targets: ["WeaveFlowEngine"]),
        .library(name: "WeaveDesignSystem", targets: ["WeaveDesignSystem"]),
        .library(name: "WeaveMediaUI", targets: ["WeaveMediaUI"]),
    ],
    targets: [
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
    ]
)
