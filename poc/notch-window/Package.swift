// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WeavePivotNotchPoC",
    defaultLocalization: "en",
    // Experiment floor only; ADR-007 is still unresolved for the product.
    platforms: [.macOS(.v12)],
    products: [.executable(name: "NotchWindowPoC", targets: ["NotchWindowPoC"])],
    targets: [
        .target(name: "NotchDomain"),
        .executableTarget(name: "NotchWindowPoC", dependencies: ["NotchDomain"],
                          resources: [.process("Resources")]),
        .testTarget(name: "NotchDomainTests", dependencies: ["NotchDomain"])
    ]
)
