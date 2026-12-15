import Foundation
import XCTest
import WeaveKernelCore
import WeavePluginKit
import WeaveServices

final class BlobStoreAndPluginQuotaSecurityTests: XCTestCase {

    // MARK: - P1-03: ManagedBlobStore pending temp file recognition

    func testManagedBlobStoreReconcilesAndClearsCrashOrphanedAtomicTempFiles() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-p1-blob-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let store = try ManagedBlobStore(mode: .persistent(rootURL: root))
        let blobID = UUID()
        let nonceID = UUID()
        let orphanTempName = ".pending.\(blobID.uuidString).png.\(nonceID.uuidString).tmp"
        let orphanURL = root.appendingPathComponent(orphanTempName, isDirectory: false)
        try Data("partial-bytes".utf8).write(to: orphanURL)

        let removed = try await store.reconcileOrphanedBlobs(keeping: [])
        XCTAssertEqual(removed, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanURL.path))

        // Re-create a crash-orphaned temp file and verify clearAll() succeeds instead of throwing .notOwned.
        try Data("partial-bytes-2".utf8).write(to: orphanURL)
        try await store.clearAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanURL.path))
    }

    // MARK: - P1-04: ToolboxBatchRenameService cyclic rollback safety

    func testBatchRenameCyclicRollbackRestoresAllOriginalFilesWithoutStrandingTemps() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-p1-rename-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let fileA = root.appendingPathComponent("A.txt")
        let fileB = root.appendingPathComponent("B.txt")
        let fileC = root.appendingPathComponent("C.txt")
        try Data("alpha".utf8).write(to: fileA)
        try Data("beta".utf8).write(to: fileB)
        try Data("gamma".utf8).write(to: fileC)

        // Phase 1 succeeds for all 3 files (moving A, C, B to `.weave-rename-*` in `root`).
        // Phase 2 succeeds for A -> B and C -> A, then fails on B -> missing-subdir/C.txt (ENOENT),
        // exercising the exact two-phase cyclic rollback path.
        let items: [ToolboxBatchRenameItem] = [
            ToolboxBatchRenameItem(sourceURL: fileA, originalName: "A.txt", proposedName: "B.txt", changed: true, conflictReason: nil),
            ToolboxBatchRenameItem(sourceURL: fileC, originalName: "C.txt", proposedName: "A.txt", changed: true, conflictReason: nil),
            ToolboxBatchRenameItem(sourceURL: fileB, originalName: "B.txt", proposedName: "missing-subdir/C.txt", changed: true, conflictReason: nil),
        ]

        XCTAssertThrowsError(try ToolboxBatchRenameService.applyInPlaceRename(items: items))

        // All original files must be intact with their original contents and no hidden .weave-rename-* files left behind.
        XCTAssertEqual(try Data(contentsOf: fileA), Data("alpha".utf8))
        XCTAssertEqual(try Data(contentsOf: fileB), Data("beta".utf8))
        XCTAssertEqual(try Data(contentsOf: fileC), Data("gamma".utf8))
        let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertFalse(entries.contains(where: { $0.hasPrefix(".weave-rename-") }))
    }

    // MARK: - P1-05: Plugin ID canonical lowercase & collision-free sanitizedDirectoryName

    func testPluginManifestRejectsWhitespaceAndSanitizedNameAvoidsCaseAndLossyCollisions() {
        let paddedManifest = PluginManifest(
            id: " com.acme.tool ",
            displayNameKey: "plugin.test.name",
            version: "1.0.0",
            minKernelVersion: "1.0.0",
            minMacOSVersion: "26.0.0",
            tier: .jscScript,
            requiredCapabilities: [],
            canDisable: true
        )
        XCTAssertTrue(paddedManifest.validate().contains(.invalidPluginIDFormat(" com.acme.tool ")))

        // Canonical lowercase IDs preserve backward-compatible directory names verbatim.
        let dirLower = PluginDataStore.sanitizedDirectoryName(for: "com.acme.tool")
        XCTAssertEqual(dirLower, "com.acme.tool")

        // Mixed-case or lossily sanitized IDs get a deterministic hash suffix so APFS cannot collide.
        let dirUpper = PluginDataStore.sanitizedDirectoryName(for: "com.acme.Tool")
        XCTAssertNotEqual(dirUpper.lowercased(), dirLower.lowercased())

        let dirColon = PluginDataStore.sanitizedDirectoryName(for: "com.acme.a:b")
        let dirUnderscore = PluginDataStore.sanitizedDirectoryName(for: "com.acme.a_b")
        XCTAssertNotEqual(dirColon.lowercased(), dirUnderscore.lowercased())
    }

    // MARK: - P2-03: PluginDataStore per-plugin file count quota

    func testPluginDataStoreEnforcesMaxFilesPerPluginQuota() async throws {
        let store = PluginDataStore(mode: .ephemeral)
        let pluginID = "com.acme.quota"
        for i in 0..<PluginDataStore.maxFilesPerPlugin {
            try await store.writeFile(Data("x".utf8), pluginID: pluginID, relativePath: "file-\(i).txt")
        }
        // Overwriting an existing file within quota must still succeed.
        try await store.writeFile(Data("updated".utf8), pluginID: pluginID, relativePath: "file-0.txt")

        // Creating one more distinct file must be rejected.
        do {
            try await store.writeFile(Data("overflow".utf8), pluginID: pluginID, relativePath: "overflow.txt")
            XCTFail("Expected fileTooLarge quota rejection")
        } catch PluginDataStoreError.fileTooLarge {
            // expected
        }
    }

    // MARK: - P2-05: ExtensionKit install review requires valid signature & matching extension point

    func testExtensionKitInstallReviewRequiresValidSignatureAndExtensionPoint() {
        let manifest = PluginManifest(
            id: "com.acme.ext",
            displayNameKey: "plugin.test.name",
            version: "1.0.0",
            minKernelVersion: "1.0.0",
            minMacOSVersion: "26.0.0",
            tier: .extensionKit,
            requiredCapabilities: [],
            canDisable: true
        )
        let validReport = PluginPackageValidationReport(
            bundleURL: URL(fileURLWithPath: "/tmp/test.weaveplugin"),
            manifest: manifest,
            issues: []
        )

        let unsignedInspection = ExtensionKitBundleInspection(
            appexName: "Test.appex",
            bundleIdentifier: "com.acme.ext.appex",
            version: "1.0.0",
            extensionPointIdentifier: ExtensionKitHostConfig.extensionPointIdentifier,
            hasCodeSignatureDirectory: false,
            hasValidCodeSignature: false
        )
        let unsignedReview = ExternalPluginInstallReview(
            validationReport: validReport,
            capabilityDiff: nil,
            appexInspection: unsignedInspection,
            isUpgrade: false
        )
        XCTAssertFalse(unsignedReview.canInstall)

        let signedInspection = ExtensionKitBundleInspection(
            appexName: "Test.appex",
            bundleIdentifier: "com.acme.ext.appex",
            version: "1.0.0",
            extensionPointIdentifier: ExtensionKitHostConfig.extensionPointIdentifier,
            hasCodeSignatureDirectory: true,
            hasValidCodeSignature: true
        )
        let signedReview = ExternalPluginInstallReview(
            validationReport: validReport,
            capabilityDiff: nil,
            appexInspection: signedInspection,
            isUpgrade: false
        )
        XCTAssertTrue(signedReview.canInstall)
    }

    // MARK: - P2-06: PluginCatalogStore trims key.id so revocation works reliably

    func testPluginCatalogStoreTrimsTrustedKeyIDOnAddAndRemove() async throws {
        let store = PluginCatalogStore(mode: .ephemeral)
        let dummyPubKey = Data(repeating: 7, count: 32).base64EncodedString()
        try await store.addTrustedKey(
            PluginCatalogTrustedKey(id: "  key-2026  ", label: "Test", publicKeyBase64: dummyPubKey)
        )
        let added = await store.trustedKeys()
        XCTAssertEqual(added.map(\.id), ["key-2026"])

        try await store.removeTrustedKey(id: "key-2026")
        let afterRemove = await store.trustedKeys()
        XCTAssertTrue(afterRemove.isEmpty)
    }
}
