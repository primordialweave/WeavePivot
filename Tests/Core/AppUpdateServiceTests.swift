import CoreServices
import CryptoKit
import Darwin
import Foundation
import Security
import XCTest
@testable import WeaveServices

final class AppUpdateServiceTests: XCTestCase {
    private let releasePath = "https://github.com/primordialweave/WeavePivot/releases/download"

    func testChangeNotesKeepChangelogWhenPackagingAppendixMovesAcrossReleases() {
        let appendix = "## 安装包与校验（Downloads & Verification）\n\nSHA-256"
        let divider = "\n\n---\n\n"
        let changes = "## What's Changed\n\n* 支持后台下载" + divider + "## Contributors\n\n* Tester"
        let generated = "<!-- Release notes generated using configuration in .github/release.yml at v1.2.3 -->\n\n"
        for body in [appendix + divider + generated + changes, changes + divider + appendix, changes] {
            let release = AppUpdateReleaseMetadata(tagName: "v1.2.3",
                                                 body: body.replacingOccurrences(of: "\n", with: "\r\n"),
                                                 draft: false, prerelease: false, assets: [])
            XCTAssertEqual(release.changeNotes, changes)
        }
        for body in [nil, appendix] {
            let release = AppUpdateReleaseMetadata(tagName: "v1.2.3", body: body,
                                                   draft: false, prerelease: false, assets: [])
            XCTAssertEqual(release.changeNotes, "")
        }
    }

    func testVersionsUseNumericOrderingAndRejectPrereleases() throws {
        let current = try XCTUnwrap(AppUpdateVersion("1.2.9"))
        let later = try XCTUnwrap(AppUpdateVersion("1.10.0"))
        XCTAssertLessThan(current, later)
        XCTAssertEqual(later.string, "1.10.0")
        for invalid in ["1.2", "01.2.3", "1.0.1-rc.1", "1.2.3 ", "1.２.3", "18446744073709551616.0.0"] {
            XCTAssertNil(AppUpdateVersion(invalid), invalid)
        }
    }

    func testReleaseDecodingPrefersNativeImageAndFallsBackToUniversal() throws {
        let version = "v1.2.3"
        let arm = "WeavePivot-\(version)-arm64.dmg"
        let universal = "WeavePivot-\(version)-universal.dmg"
        let digest = "sha256:" + String(repeating: "a", count: 64)
        let json = """
            {"tag_name":"\(version)","body":"Release notes","draft":false,"prerelease":false,"assets":[
                {"name":"\(arm)","size":17,"digest":"\(digest)","browser_download_url":"\(releasePath)/\(version)/\(arm)"},
                {"name":"\(universal)","size":31,"digest":null,"browser_download_url":"\(releasePath)/\(version)/\(universal)"}
            ]}
            """
        let release = try AppUpdateReleaseMetadata.decode(Data(json.utf8))
        XCTAssertEqual(release.tagName, version)
        XCTAssertEqual(release.body, "Release notes")
        XCTAssertFalse(release.prerelease)
        XCTAssertFalse(release.draft)
        let armImage = try release.installer(architecture: .arm64)
        XCTAssertEqual(armImage.name, arm)
        XCTAssertEqual(armImage.digest, digest)
        XCTAssertEqual(armImage.size, 17)
        XCTAssertEqual(try release.installer(architecture: .x86_64).name, universal)
    }

    func testReleaseRejectsDuplicateAssetsAndAnUnrelatedRepository() throws {
        let tag = "v1.2.3"
        let name = "WeavePivot-\(tag)-arm64.dmg"
        let valid = AppUpdateReleaseMetadata.Asset(
            name: name, size: 1, digest: nil,
            browserDownloadUrl: try XCTUnwrap(URL(string: "\(releasePath)/\(tag)/\(name)"))
        )
        let duplicate = AppUpdateReleaseMetadata(tagName: tag, body: nil, draft: false, prerelease: false,
                                                 assets: [valid, valid])
        XCTAssertThrowsError(try duplicate.installer(architecture: .arm64))

        let substituted = AppUpdateReleaseMetadata.Asset(
            name: name, size: 1, digest: nil,
            browserDownloadUrl: try XCTUnwrap(URL(string: "https://github.com/another/WeavePivot/releases/download/\(tag)/\(name)"))
        )
        let release = AppUpdateReleaseMetadata(tagName: tag, body: nil, draft: false, prerelease: false,
                                               assets: [substituted])
        XCTAssertThrowsError(try release.installer(architecture: .arm64))
    }

    func testFixedAssetNamesKeepDownloadsPinnedToTheReleaseTag() throws {
        let tag = "v1.2.3"
        let release = try AppUpdateReleaseMetadata(
            tagName: tag,
            body: nil,
            draft: false,
            prerelease: false,
            assets: ["WeavePivot-arm64.dmg", "WeavePivot-universal.dmg"].map { name in
                AppUpdateReleaseMetadata.Asset(
                    name: name,
                    size: 26,
                    digest: nil,
                    browserDownloadUrl: try XCTUnwrap(URL(string: "\(releasePath)/\(tag)/\(name)"))
                )
            }
        )
        XCTAssertEqual(
            try release.installer(architecture: .arm64).url.absoluteString,
            "\(releasePath)/\(tag)/WeavePivot-arm64.dmg"
        )
        XCTAssertEqual(
            try release.installer(architecture: .x86_64).url.absoluteString,
            "\(releasePath)/\(tag)/WeavePivot-universal.dmg"
        )
    }

    func testOnlyGitHubAssetOriginsAndHTTPSRedirectsAreAccepted() throws {
        let route = "/github-production-release-asset-123/handle"
        for allowed in [
            "https://release-assets.githubusercontent.com\(route)?download=1",
            "https://objects.githubusercontent.com\(route)",
        ] {
            XCTAssertTrue(AppUpdateOrigin.isAssetRedirect(try XCTUnwrap(URL(string: allowed))))
        }
        for denied in [
            "http://release-assets.githubusercontent.com\(route)",
            "https://release-assets.githubusercontent.com.example.com\(route)",
            "https://user@release-assets.githubusercontent.com\(route)",
            "https://release-assets.githubusercontent.com:8443\(route)",
            "https://objects.githubusercontent.com/unrelated",
            "https://github.com/primordialweave/WeavePivot",
        ] {
            XCTAssertFalse(AppUpdateOrigin.isAssetRedirect(try XCTUnwrap(URL(string: denied))), denied)
        }
    }

    func testLatestManifestRedirectPolicyAllowsTagDownloadAndAssetCDNOnly() throws {
        let route = "/github-production-release-asset-123/latest.json"
        for allowed in [
            "https://github.com/primordialweave/WeavePivot/releases/download/v0.3.0/latest.json",
            "https://release-assets.githubusercontent.com\(route)?download=1",
            "https://objects.githubusercontent.com\(route)",
        ] {
            XCTAssertTrue(AppUpdateOrigin.isLatestManifestRedirect(try XCTUnwrap(URL(string: allowed))), allowed)
        }
        for denied in [
            "http://github.com/primordialweave/WeavePivot/releases/download/v0.3.0/latest.json",
            "https://github.com/another/WeavePivot/releases/download/v0.3.0/latest.json",
            "https://github.com/primordialweave/WeavePivot/releases/download/v0.3.0-rc.1/latest.json",
            "https://github.com/primordialweave/WeavePivot/releases/download/v0.3.0/other.json",
            "https://github.com/primordialweave/WeavePivot/releases/download/v0.3.0/latest.json?foo=bar",
            "https://github.com:8443/primordialweave/WeavePivot/releases/download/v0.3.0/latest.json",
        ] {
            XCTAssertFalse(AppUpdateOrigin.isLatestManifestRedirect(try XCTUnwrap(URL(string: denied))), denied)
        }
    }

    func testLatestManifestDecodesArtifactsNotesAndPinsOrigin() throws {
        let tag = "v0.3.0"
        let arm = "WeavePivot-\(tag)-arm64.dmg"
        let universal = "WeavePivot-\(tag)-universal.dmg"
        let armHash = String(repeating: "a", count: 64)
        let uniHash = String(repeating: "b", count: 64)
        let json = """
            {
              "schemaVersion": 1,
              "version": "0.3.0",
              "tag": "\(tag)",
              "notes": "### Added\\n\\n- **控制中心**：液态青玉控制中心",
              "artifacts": [
                {"name": "\(arm)", "kind": "dmg", "architecture": "arm64", "sizeBytes": 1024, "sha256": "\(armHash)", "downloadUrl": "\(releasePath)/\(tag)/\(arm)"},
                {"name": "\(universal)", "kind": "dmg", "architecture": "universal", "sizeBytes": 2048, "sha256": "\(uniHash)", "downloadUrl": "\(releasePath)/\(tag)/\(universal)"}
              ]
            }
            """
        let manifest = try AppUpdateLatestManifest.decode(Data(json.utf8))
        XCTAssertEqual(try manifest.validatedVersion().string, "0.3.0")
        XCTAssertEqual(manifest.changeNotes, "### Added\n\n- **控制中心**：液态青玉控制中心")
        let (armAsset, armSHA) = try manifest.installer(architecture: .arm64)
        XCTAssertEqual(armAsset.name, arm)
        XCTAssertEqual(armAsset.size, 1024)
        XCTAssertEqual(armAsset.digest, "sha256:\(armHash)")
        XCTAssertEqual(armSHA, armHash)
        XCTAssertEqual(try manifest.installer(architecture: .x86_64).asset.name, universal)

        let foreign = """
            {"schemaVersion":1,"version":"0.3.0","tag":"\(tag)","artifacts":[
                {"name":"\(arm)","kind":"dmg","architecture":"arm64","sizeBytes":1024,"sha256":"\(armHash)","downloadUrl":"https://github.com/other/WeavePivot/releases/download/\(tag)/\(arm)"}
            ]}
            """
        XCTAssertThrowsError(try AppUpdateLatestManifest.decode(Data(foreign.utf8)).installer(architecture: .arm64))

        let badDigest = """
            {"schemaVersion":1,"version":"0.3.0","tag":"\(tag)","artifacts":[
                {"name":"\(arm)","kind":"dmg","architecture":"arm64","sizeBytes":1024,"sha256":"not-a-sha256","downloadUrl":"\(releasePath)/\(tag)/\(arm)"}
            ]}
            """
        XCTAssertThrowsError(try AppUpdateLatestManifest.decode(Data(badDigest.utf8)).installer(architecture: .arm64))
    }

    func testCheckForUpdateUsesLatestManifestWhenGitHubAPIIsRateLimited() async throws {
        let tag = "v0.3.0"
        let arm = "WeavePivot-\(tag)-arm64.dmg"
        let universal = "WeavePivot-\(tag)-universal.dmg"
        let hash = String(repeating: "c", count: 64)
        let manifestWithNotes = """
            {"schemaVersion":1,"version":"0.3.0","tag":"\(tag)","notes":"### Fixed\\n\\n- **更新检查**：不限流更新源","artifacts":[
                {"name":"\(arm)","kind":"dmg","architecture":"arm64","sizeBytes":4096,"sha256":"\(hash)","downloadUrl":"\(releasePath)/\(tag)/\(arm)"},
                {"name":"\(universal)","kind":"dmg","architecture":"universal","sizeBytes":8192,"sha256":"\(hash)","downloadUrl":"\(releasePath)/\(tag)/\(universal)"}
            ]}
            """

        // 1. Embedded notes in latest.json: succeeds with zero api.github.com calls even if API returns 403.
        UpdateCheckProtocolFixture.configure(
            manifestStatus: 200,
            manifestBody: Data(manifestWithNotes.utf8),
            apiStatus: 403,
            apiBody: Data("{\"message\":\"API rate limit exceeded\"}".utf8)
        )
        defer { UpdateCheckProtocolFixture.reset() }
        let service = AppUpdateService {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [UpdateCheckProtocolFixture.self]
            return config
        }
        let fetchedWithNotes = try await service.checkForUpdate(currentVersion: "0.2.0")
        let releaseWithNotes = try XCTUnwrap(fetchedWithNotes)
        XCTAssertEqual(releaseWithNotes.version, "0.3.0")
        XCTAssertEqual(releaseWithNotes.notes, "### Fixed\n\n- **更新检查**：不限流更新源")
        XCTAssertEqual(releaseWithNotes.asset.digest, "sha256:\(hash)")
        XCTAssertFalse(UpdateCheckProtocolFixture.requestedURLs.contains { $0.contains("api.github.com") })

        // 2. Legacy latest.json without embedded notes: API 403 degrades gracefully to empty notes without failing update discovery.
        let manifestWithoutNotes = """
            {"schemaVersion":1,"version":"0.3.0","tag":"\(tag)","artifacts":[
                {"name":"\(arm)","kind":"dmg","architecture":"arm64","sizeBytes":4096,"sha256":"\(hash)","downloadUrl":"\(releasePath)/\(tag)/\(arm)"},
                {"name":"\(universal)","kind":"dmg","architecture":"universal","sizeBytes":8192,"sha256":"\(hash)","downloadUrl":"\(releasePath)/\(tag)/\(universal)"}
            ]}
            """
        UpdateCheckProtocolFixture.configure(
            manifestStatus: 200,
            manifestBody: Data(manifestWithoutNotes.utf8),
            apiStatus: 403,
            apiBody: Data("{\"message\":\"API rate limit exceeded\"}".utf8)
        )
        let fetchedNoNotes = try await service.checkForUpdate(currentVersion: "0.2.0")
        let releaseNoNotes = try XCTUnwrap(fetchedNoNotes)
        XCTAssertEqual(releaseNoNotes.version, "0.3.0")
        XCTAssertEqual(releaseNoNotes.notes, "")
        let upToDate = try await service.checkForUpdate(currentVersion: "0.3.0")
        XCTAssertNil(upToDate)
    }

    func testCheckForUpdateFallsBackToGitHubAPIWhenLatestManifestIsMissing() async throws {
        let tag = "v0.3.0"
        let arm = "WeavePivot-\(tag)-arm64.dmg"
        let universal = "WeavePivot-\(tag)-universal.dmg"
        let digest = "sha256:" + String(repeating: "d", count: 64)
        let apiPayload = """
            {"tag_name":"\(tag)","body":"### Added\\n\\n- Fallback release notes","draft":false,"prerelease":false,"assets":[
                {"name":"\(arm)","size":1024,"digest":"\(digest)","browser_download_url":"\(releasePath)/\(tag)/\(arm)"},
                {"name":"\(universal)","size":2048,"digest":"\(digest)","browser_download_url":"\(releasePath)/\(tag)/\(universal)"}
            ]}
            """
        UpdateCheckProtocolFixture.configure(
            manifestStatus: 404,
            manifestBody: Data(),
            apiStatus: 200,
            apiBody: Data(apiPayload.utf8)
        )
        defer { UpdateCheckProtocolFixture.reset() }
        let service = AppUpdateService {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [UpdateCheckProtocolFixture.self]
            return config
        }
        let fetchedFallback = try await service.checkForUpdate(currentVersion: "0.2.0")
        let release = try XCTUnwrap(fetchedFallback)
        XCTAssertEqual(release.version, "0.3.0")
        XCTAssertEqual(release.notes, "### Added\n\n- Fallback release notes")
        XCTAssertTrue(UpdateCheckProtocolFixture.requestedURLs.contains { $0.contains("api.github.com/repos/primordialweave/WeavePivot/releases/latest") })
    }

    func testPublishedChecksumMustBeUniqueAndMatchTheSelectedFilename() {
        let asset = "WeavePivot-v0.1.0-arm64.dmg"
        let digest = String(repeating: "a", count: 64)
        let entry = "\(digest)  \(asset)"
        XCTAssertEqual(AppUpdateChecksum.publishedDigest(in: Data(entry.utf8), for: asset), digest)
        XCTAssertNil(AppUpdateChecksum.publishedDigest(in: Data("\(entry)\n\(entry)".utf8), for: asset))
        XCTAssertNil(AppUpdateChecksum.publishedDigest(in: Data(entry.utf8), for: asset + ".other"))
        XCTAssertNil(AppUpdateChecksum.publishedDigest(in: Data("garbage  \(asset)".utf8), for: asset))
    }

    func testInstallerVerificationRejectsCorruptionAndSizeMismatch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("fixture.dmg")
        let data = Data([68, 77, 71, 0, 1, 2, 3])
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        try data.write(to: file)
        try AppUpdateChecksum.verify(file: file, size: Int64(data.count), expected: hash)
        XCTAssertThrowsError(try AppUpdateChecksum.verify(file: file, size: Int64(data.count - 1), expected: hash))
        try Data([68, 77, 71, 0, 1, 2, 4]).write(to: file)
        XCTAssertThrowsError(try AppUpdateChecksum.verify(file: file, size: Int64(data.count), expected: hash))
    }

    @MainActor
    func testDownloadSessionReportsProgressAndCancelsOversizedResponses() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UpdateDownloadProtocolFixture.self]
        let root = try AppUpdateInstaller.makePrivateDirectory(in: FileManager.default.temporaryDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = try XCTUnwrap(URL(string: "https://fixture.invalid/WeavePivot-arm64.dmg"))
        let size = UpdateDownloadProtocolFixture.length
        let asset = AppUpdateAsset(name: url.lastPathComponent, size: Int64(size), digest: nil, url: url)
        let destination = root.appendingPathComponent("complete")
        let client = AppUpdateHTTPClient()

        let (events, readings) = AsyncStream<Double>.makeStream()
        try await client.download(asset, to: destination, configuration: configuration) { value in
            if let value { readings.yield(value) }
        }
        readings.finish()
        var reported: [Double] = []
        for await progress in events { reported.append(progress) }
        XCTAssertTrue(reported.contains { $0 > 0 && $0 < 1 })
        XCTAssertEqual(reported.last, 1)
        XCTAssertEqual(try Data(contentsOf: destination), Data(repeating: 7, count: size))

        let oversized = AppUpdateAsset(name: asset.name, size: 1, digest: nil, url: url)
        let rejected = root.appendingPathComponent("oversized")
        do {
            try await client.download(oversized, to: rejected, configuration: configuration) { _ in }
            XCTFail("The transfer should reject a response larger than release metadata")
        } catch let error as AppUpdateError {
            XCTAssertEqual(error, .checksumMismatch)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: rejected.path))
    }

    func testInstallDestinationIsRestrictedToStandardApplicationLocations() {
        let home = URL(fileURLWithPath: "/test-home", isDirectory: true)
        XCTAssertTrue(AppUpdateInstaller.isStandardDestination(URL(fileURLWithPath: "/Applications/WeavePivot.app"), home: home))
        XCTAssertTrue(AppUpdateInstaller.isStandardDestination(URL(fileURLWithPath: "/test-home/Applications/WeavePivot.app"), home: home))
        XCTAssertFalse(AppUpdateInstaller.isStandardDestination(URL(fileURLWithPath: "/Applications/Copy.app"), home: home))
        XCTAssertFalse(AppUpdateInstaller.isStandardDestination(URL(fileURLWithPath: "/Applications/Sub/WeavePivot.app"), home: home))
        XCTAssertFalse(AppUpdateInstaller.isStandardDestination(URL(fileURLWithPath: "/test-home/.build/WeavePivot.app"), home: home))
    }

    func testVerifiedInstallerPreservesQuarantineAndAnInUseImageUntilEjected() throws {
        let manager = FileManager.default
        let root = try AppUpdateInstaller.makePrivateDirectory(in: manager.temporaryDirectory)
        defer { try? manager.removeItem(at: root) }
        let transfer = try AppUpdateInstaller.makePrivateDirectory(in: root)
        let file = transfer.appendingPathComponent("WeavePivot-arm64.dmg")
        try Data("fixture".utf8).write(to: file)
        let first = try XCTUnwrap(URL(string: releasePath + "/v1.2.3/WeavePivot-arm64.dmg"))
        let other = try XCTUnwrap(URL(string: releasePath + "/v1.2.4/WeavePivot-arm64.dmg"))
        try AppUpdateInstaller.markWebDownload(at: file, source: first)
        let original = try XCTUnwrap(file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties)
        try AppUpdateInstaller.markWebDownload(at: file, source: other)
        let installer = try AppUpdateInstaller.retainVerifiedDownload(at: file, version: "1.2.3", in: root)
        let properties = try XCTUnwrap(installer.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties)
        XCTAssertEqual(properties[kLSQuarantineTypeKey as String] as? String, kLSQuarantineTypeWebDownload as String)
        XCTAssertTrue((original as NSDictionary).isEqual(to: properties))
        XCTAssertFalse(manager.fileExists(atPath: transfer.path))
        AppUpdateInstaller.pruneInstalledDownloads(through: try XCTUnwrap(AppUpdateVersion("1.2.2")), in: root)
        XCTAssertTrue(manager.fileExists(atPath: installer.path))

        let installed = try XCTUnwrap(AppUpdateVersion("1.2.3"))
        let descriptor = open(installer.path, O_RDONLY | O_SHLOCK | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return XCTFail("Could not open the fixture as a mounted image") }
        AppUpdateInstaller.pruneInstalledDownloads(through: installed, in: root)
        XCTAssertTrue(manager.fileExists(atPath: installer.path))
        close(descriptor)
        AppUpdateInstaller.pruneInstalledDownloads(through: installed, in: root)
        XCTAssertFalse(manager.fileExists(atPath: installer.deletingLastPathComponent().path))
    }

    func testNewerInstalledCopyIsPreservedAfterAStaleDownload() throws {
        try withInstallationFixture(installed: "1.2.5") { target, staged, next in
            XCTAssertThrowsError(try AppUpdateInstaller.commitInstallation(
                staged: staged, target: target, nextVersion: next,
                willReplace: { XCTFail("A newer installation must be kept") },
                relaunch: { _, _, _ in XCTFail("A stale update must not relaunch") }
            ))
            XCTAssertEqual(AppUpdateInstaller.FileIdentity(directoryAt: target.url), target.identity)
            XCTAssertFalse(FileManager.default.fileExists(atPath: staged.deletingLastPathComponent().path))
        }
    }

    func testARejectedRelaunchRestoresTheOriginalBundle() throws {
        try withInstallationFixture(installed: "1.2.2") { target, staged, next in
            let candidate = try XCTUnwrap(AppUpdateInstaller.FileIdentity(directoryAt: staged))
            var scheduled = false
            XCTAssertThrowsError(try AppUpdateInstaller.commitInstallation(
                staged: staged, target: target, nextVersion: next, willReplace: {},
                relaunch: { destination, _, _ in
                    scheduled = true
                    XCTAssertEqual(AppUpdateInstaller.FileIdentity(directoryAt: destination.url), candidate)
                    XCTAssertEqual(AppUpdateInstaller.FileIdentity(directoryAt: staged), target.identity)
                    throw AppUpdateError.installationFailed
                }
            ))
            XCTAssertTrue(scheduled)
            XCTAssertEqual(AppUpdateInstaller.FileIdentity(directoryAt: target.url), target.identity)
            XCTAssertFalse(FileManager.default.fileExists(atPath: staged.deletingLastPathComponent().path))
        }
    }

    func testAdHocHardenedSigningInfoRequiresAdHocRuntimeAndNoTeamIdentifier() {
        let validFlags = SecCodeSignatureFlags.adhoc.rawValue | SecCodeSignatureFlags.runtime.rawValue
        XCTAssertTrue(AppUpdateInstaller.isAdHocHardenedSigningInfo([
            kSecCodeInfoFlags as String: NSNumber(value: validFlags)
        ]))
        // Missing hardened runtime flag must be rejected.
        XCTAssertFalse(AppUpdateInstaller.isAdHocHardenedSigningInfo([
            kSecCodeInfoFlags as String: NSNumber(value: SecCodeSignatureFlags.adhoc.rawValue)
        ]))
        // Missing ad-hoc flag must be rejected.
        XCTAssertFalse(AppUpdateInstaller.isAdHocHardenedSigningInfo([
            kSecCodeInfoFlags as String: NSNumber(value: SecCodeSignatureFlags.runtime.rawValue)
        ]))
        // Any team-signed bundle must never be classified as ad-hoc.
        XCTAssertFalse(AppUpdateInstaller.isAdHocHardenedSigningInfo([
            kSecCodeInfoFlags as String: NSNumber(value: validFlags),
            kSecCodeInfoTeamIdentifier as String: "ABCDE12345"
        ]))
    }

    func testAdHocHardenedBundleVerificationAndNoDeveloperIDDowngrade() throws {
        let manager = FileManager.default
        let root = try AppUpdateInstaller.makePrivateDirectory(in: manager.temporaryDirectory)
        defer { try? manager.removeItem(at: root) }

        let validBundle = try makeSignedFixtureBundle(
            in: root,
            name: "ValidWeavePivot.app",
            bundleID: "com.willxue.pw.weavepivot",
            hardenedRuntime: true
        )
        XCTAssertTrue(AppUpdateInstaller.matchesAdHocHardenedBundle(at: validBundle))
        XCTAssertTrue(AppUpdateInstaller.matchesCandidateBundle(at: validBundle, trustMode: .adHocHardened))
        // Strict monotonic trust: a Developer ID installation must never accept an ad-hoc candidate.
        XCTAssertFalse(AppUpdateInstaller.matchesCandidateBundle(
            at: validBundle, trustMode: .developerID(team: "ABCDE12345")
        ))

        // Bundle signed without hardened runtime must be rejected.
        let unhardened = try makeSignedFixtureBundle(
            in: root,
            name: "Unhardened.app",
            bundleID: "com.willxue.pw.weavepivot",
            hardenedRuntime: false
        )
        XCTAssertFalse(AppUpdateInstaller.matchesAdHocHardenedBundle(at: unhardened))
        XCTAssertFalse(AppUpdateInstaller.matchesCandidateBundle(at: unhardened, trustMode: .adHocHardened))

        // Bundle with mismatched identifier must be rejected.
        let wrongID = try makeSignedFixtureBundle(
            in: root,
            name: "Other.app",
            bundleID: "com.example.untrusted",
            hardenedRuntime: true
        )
        XCTAssertFalse(AppUpdateInstaller.matchesAdHocHardenedBundle(at: wrongID))

        // Tampering with a sealed file after signing must fail strict signature validation.
        let tamperTarget = validBundle.appendingPathComponent("Contents/Resources/payload.txt")
        try Data("tampered".utf8).write(to: tamperTarget)
        XCTAssertFalse(AppUpdateInstaller.matchesAdHocHardenedBundle(at: validBundle))
        XCTAssertFalse(AppUpdateInstaller.matchesCandidateBundle(at: validBundle, trustMode: .adHocHardened))
    }

    private func makeSignedFixtureBundle(
        in root: URL,
        name: String,
        bundleID: String,
        hardenedRuntime: Bool
    ) throws -> URL {
        let manager = FileManager.default
        let bundle = root.appendingPathComponent(name, isDirectory: true)
        let macOS = bundle.appendingPathComponent("Contents/MacOS", isDirectory: true)
        let resources = bundle.appendingPathComponent("Contents/Resources", isDirectory: true)
        try manager.createDirectory(at: macOS, withIntermediateDirectories: true)
        try manager.createDirectory(at: resources, withIntermediateDirectories: true)

        let executable = macOS.appendingPathComponent("WeavePivotFixture")
        try manager.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: executable)
        try Data("sealed".utf8).write(to: resources.appendingPathComponent("payload.txt"))

        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleExecutable": "WeavePivotFixture",
            "CFBundleName": "WeavePivot",
            "CFBundleShortVersionString": "1.2.3",
            "CFBundleVersion": "123",
            "CFBundlePackageType": "APPL"
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: bundle.appendingPathComponent("Contents/Info.plist"))

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        var args = ["--force", "--sign", "-", "--identifier", bundleID]
        if hardenedRuntime {
            args.append(contentsOf: ["--options", "runtime"])
        }
        args.append(bundle.path)
        process.arguments = args
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "codesign fixture failed for \(name)")
        return bundle
    }

    private func withInstallationFixture(
        installed: String, _ check: (AppUpdateInstaller.Target, URL, AppUpdateVersion) throws -> Void
    ) throws {
        let manager = FileManager.default
        let root = try AppUpdateInstaller.makePrivateDirectory(in: manager.temporaryDirectory)
        defer { try? manager.removeItem(at: root) }
        let target = root.appendingPathComponent("Fixture.app")
        let contents = target.appendingPathComponent("Contents")
        try manager.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleShortVersionString": installed], format: .binary, options: 0
        )
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        let stage = try AppUpdateInstaller.makePrivateDirectory(in: root).appendingPathComponent("WeavePivot.app")
        try manager.createDirectory(at: stage, withIntermediateDirectories: false)
        let original = try XCTUnwrap(AppUpdateInstaller.FileIdentity(directoryAt: target))
        try check(.init(url: target, trustMode: .adHocHardened, identity: original),
                  stage, XCTUnwrap(AppUpdateVersion("1.2.3")))
    }
}

private final class UpdateDownloadProtocolFixture: URLProtocol, @unchecked Sendable {
    static let length = 32 * 1024

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "fixture.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Length": String(Self.length)]
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let chunk = Data(repeating: 7, count: Self.length / 4)
        for _ in 0..<4 {
            client?.urlProtocol(self, didLoad: chunk)
            Thread.sleep(forTimeInterval: 0.02)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class UpdateCheckProtocolFixture: URLProtocol, @unchecked Sendable {
    private final class Store: @unchecked Sendable {
        let lock = NSLock()
        var manifestStatus = 404
        var manifestBody = Data()
        var apiStatus = 404
        var apiBody = Data()
        var requestedURLs: [String] = []
    }

    private static let store = Store()

    static var requestedURLs: [String] {
        store.lock.withLock { store.requestedURLs }
    }

    static func configure(manifestStatus: Int, manifestBody: Data, apiStatus: Int, apiBody: Data) {
        store.lock.withLock {
            store.manifestStatus = manifestStatus
            store.manifestBody = manifestBody
            store.apiStatus = apiStatus
            store.apiBody = apiBody
            store.requestedURLs = []
        }
    }

    static func reset() {
        configure(manifestStatus: 404, manifestBody: Data(), apiStatus: 404, apiBody: Data())
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host?.lowercased() else { return false }
        return host == "github.com" || host == "api.github.com"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let (status, body): (Int, Data) = Self.store.lock.withLock {
            Self.store.requestedURLs.append(url.absoluteString)
            if url.host?.lowercased() == "github.com" {
                return (Self.store.manifestStatus, Self.store.manifestBody)
            }
            return (Self.store.apiStatus, Self.store.apiBody)
        }
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Length": String(body.count)]
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !body.isEmpty {
            client?.urlProtocol(self, didLoad: body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
