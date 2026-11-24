// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WeavePivotIslandFusionPoC",
    // ADR-007 floor. Isolated experiment; nothing here is imported by the product.
    platforms: [.macOS(.v26)],
    products: [.executable(name: "IslandFusionPoC", targets: ["IslandFusionPoC"])],
    targets: [
        .target(name: "FusionDomain"),
        .executableTarget(name: "IslandFusionPoC", dependencies: ["FusionDomain"]),
        .testTarget(name: "FusionDomainTests", dependencies: ["FusionDomain"])
    ],
    swiftLanguageModes: [.v6]
)
