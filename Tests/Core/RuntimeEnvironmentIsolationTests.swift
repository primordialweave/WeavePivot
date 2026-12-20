import Foundation
import XCTest
@testable import WeavePluginKit

final class RuntimeEnvironmentIsolationTests: XCTestCase {
    func testVariantResolutionSeparatesProductionAndDevBundleIdentifiers() {
        XCTAssertEqual(
            WeaveRuntimeEnvironment.variant(forBundleIdentifier: WeaveRuntimeEnvironment.productionBundleIdentifier),
            .production
        )
        XCTAssertEqual(
            WeaveRuntimeEnvironment.variant(forBundleIdentifier: WeaveRuntimeEnvironment.devBundleIdentifier),
            .dev
        )
        XCTAssertEqual(
            WeaveRuntimeEnvironment.variant(forBundleIdentifier: "  COM.WILLXUE.PW.WEAVEPIVOT.DEV  "),
            .dev
        )
        XCTAssertEqual(
            WeaveRuntimeEnvironment.variant(forBundleIdentifier: nil),
            .production
        )
        XCTAssertEqual(
            WeaveRuntimeEnvironment.variant(forBundleIdentifier: ""),
            .production
        )
        XCTAssertEqual(
            WeaveRuntimeEnvironment.variant(forBundleIdentifier: "com.apple.dt.xctest.tool"),
            .production
        )
    }

    func testIsWeavePivotBundleIdentifierMatchesBothVariantsAndRejectsOthers() {
        XCTAssertTrue(WeaveRuntimeEnvironment.isWeavePivotBundleIdentifier("com.willxue.pw.weavepivot"))
        XCTAssertTrue(WeaveRuntimeEnvironment.isWeavePivotBundleIdentifier("com.willxue.pw.weavepivot.dev"))
        XCTAssertTrue(WeaveRuntimeEnvironment.isWeavePivotBundleIdentifier("COM.WILLXUE.PW.WEAVEPIVOT.DEV"))
        XCTAssertFalse(WeaveRuntimeEnvironment.isWeavePivotBundleIdentifier("com.willxue.pw.weavepivot.jscworker"))
        XCTAssertFalse(WeaveRuntimeEnvironment.isWeavePivotBundleIdentifier("com.apple.Safari"))
        XCTAssertFalse(WeaveRuntimeEnvironment.isWeavePivotBundleIdentifier(nil))
    }

    func testManagedDirectoriesAndNamespacesAreCompletelyDisjointBetweenVariants() {
        let baseSupport = URL(fileURLWithPath: "/tmp/test-app-support", isDirectory: true)
        let baseCaches = URL(fileURLWithPath: "/tmp/test-caches", isDirectory: true)

        let prodSupport = WeaveRuntimeEnvironment.applicationSupportDirectoryURL(
            variant: .production,
            environment: [:],
            baseDirectory: baseSupport
        )
        let devSupport = WeaveRuntimeEnvironment.applicationSupportDirectoryURL(
            variant: .dev,
            environment: [:],
            baseDirectory: baseSupport
        )
        XCTAssertEqual(prodSupport.lastPathComponent, "WeavePivot")
        XCTAssertEqual(devSupport.lastPathComponent, "WeavePivot Dev")
        XCTAssertNotEqual(prodSupport, devSupport)

        let prodCaches = WeaveRuntimeEnvironment.cachesDirectoryURL(
            variant: .production,
            baseDirectory: baseCaches
        )
        let devCaches = WeaveRuntimeEnvironment.cachesDirectoryURL(
            variant: .dev,
            baseDirectory: baseCaches
        )
        XCTAssertEqual(prodCaches.lastPathComponent, "WeavePivot")
        XCTAssertEqual(devCaches.lastPathComponent, "WeavePivot Dev")
        XCTAssertNotEqual(prodCaches, devCaches)

        let prodKeychain = WeaveRuntimeEnvironment.keychainServicePrefix(variant: .production)
        let devKeychain = WeaveRuntimeEnvironment.keychainServicePrefix(variant: .dev)
        XCTAssertNotEqual(prodKeychain, devKeychain)
        XCTAssertTrue(devKeychain.contains(".dev."))

        XCTAssertEqual(
            WeaveRuntimeEnvironment.temporarySubdirectoryName("FlowRuns", variant: .production),
            "WeavePivot-FlowRuns"
        )
        XCTAssertEqual(
            WeaveRuntimeEnvironment.temporarySubdirectoryName("FlowRuns", variant: .dev),
            "WeavePivotDev-FlowRuns"
        )

        XCTAssertEqual(
            WeaveRuntimeEnvironment.agentSocketFallbackDirectoryName(variant: .production),
            "wp-agent"
        )
        XCTAssertEqual(
            WeaveRuntimeEnvironment.agentSocketFallbackDirectoryName(variant: .dev),
            "wp-agent-dev"
        )
    }

    func testApplicationSupportHonorsAbsoluteEnvironmentOverrideOnly() {
        let baseSupport = URL(fileURLWithPath: "/tmp/test-app-support", isDirectory: true)

        let overridden = WeaveRuntimeEnvironment.applicationSupportDirectoryURL(
            variant: .dev,
            environment: [WeaveRuntimeEnvironment.dataDirectoryOverrideEnvironmentKey: "/tmp/custom-weave-data"],
            baseDirectory: baseSupport
        )
        XCTAssertEqual(overridden.path, "/tmp/custom-weave-data")

        let relativeIgnored = WeaveRuntimeEnvironment.applicationSupportDirectoryURL(
            variant: .dev,
            environment: [WeaveRuntimeEnvironment.dataDirectoryOverrideEnvironmentKey: "relative/path"],
            baseDirectory: baseSupport
        )
        XCTAssertEqual(relativeIgnored.path, "/tmp/test-app-support/WeavePivot Dev")

        let blankIgnored = WeaveRuntimeEnvironment.applicationSupportDirectoryURL(
            variant: .production,
            environment: [WeaveRuntimeEnvironment.dataDirectoryOverrideEnvironmentKey: "   "],
            baseDirectory: baseSupport
        )
        XCTAssertEqual(blankIgnored.path, "/tmp/test-app-support/WeavePivot")
    }
}
