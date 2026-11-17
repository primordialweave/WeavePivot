// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WeavePivotClipboardPoC",
    platforms: [.macOS(.v12)], // Experiment floor only, not an ADR-007 product choice.
    products: [.executable(name: "ClipboardPoC", targets: ["ClipboardPoC"])],
    targets: [
        .target(name: "ClipboardDomain"),
        .target(name: "ClipboardStorage", dependencies: ["ClipboardDomain"]),
        .target(name: "ClipboardPlatform", dependencies: ["ClipboardDomain"]),
        .executableTarget(name: "ClipboardPoC", dependencies: ["ClipboardDomain", "ClipboardPlatform", "ClipboardStorage"]),
        .testTarget(name: "ClipboardDomainTests", dependencies: ["ClipboardDomain"]),
        .testTarget(name: "ClipboardStorageTests", dependencies: ["ClipboardStorage", "ClipboardDomain"]),
        .testTarget(name: "ClipboardPlatformTests", dependencies: ["ClipboardPlatform", "ClipboardDomain"])
    ]
)
