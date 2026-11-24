// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WeavePivotDragMagnetPoC",
    // ADR-007 floor. Isolated experiment; nothing here is imported by the product.
    platforms: [.macOS(.v26)],
    products: [.executable(name: "DragMagnetPoC", targets: ["DragMagnetPoC"])],
    targets: [
        .target(name: "MagnetDomain"),
        .executableTarget(name: "DragMagnetPoC", dependencies: ["MagnetDomain"]),
        .testTarget(name: "MagnetDomainTests", dependencies: ["MagnetDomain"])
    ],
    swiftLanguageModes: [.v6]
)
