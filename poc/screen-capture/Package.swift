// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WeavePivotCapturePoC", defaultLocalization: "en",
    platforms: [.macOS("14.4")], // Self-process screenshot API experiment, not product ADR-007.
    products: [.executable(name: "ScreenCapturePoC", targets: ["ScreenCapturePoC"])],
    targets: [
        .target(name: "CaptureDomain"),
        .executableTarget(name: "ScreenCapturePoC", dependencies: ["CaptureDomain"], resources: [.process("Resources")]),
        .testTarget(name: "CaptureDomainTests", dependencies: ["CaptureDomain"])
    ]
)
