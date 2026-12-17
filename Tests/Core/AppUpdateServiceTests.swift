import CoreServices
import CryptoKit
import Darwin
import Foundation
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
        try check(.init(url: target, teamIdentifier: "fixture", identity: original),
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
