// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "JadeWorkspace",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "JadeWorkspace", resources: [.process("Resources")]),
        .testTarget(name: "JadeWorkspaceTests", dependencies: ["JadeWorkspace"])
    ]
)
