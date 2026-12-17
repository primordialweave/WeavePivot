import CryptoKit
import Darwin
import Foundation

public struct AppUpdateRelease: Equatable, Identifiable, Sendable {
    public let version: String
    public let notes: String
    public let downloadSize: Int64
    public let canInstallAutomatically: Bool

    public var id: String { version }

    let asset: AppUpdateAsset
    let sha256: String
}

public enum AppUpdateProgress: Equatable, Sendable {
    case downloading(Double?)
    case verifying
    case installing
}

public enum AppUpdateResult: Sendable {
    case restartScheduled
    case downloadedInstaller(URL)
}

public enum AppUpdateError: Error, Equatable, Sendable {
    case invalidRelease
    case network
    case checksumMismatch
    case installationFailed
}

/// First-party update client. The installed program is changed only after explicit download and platform trust validation.
public struct AppUpdateService: Sendable {
    public init() {}

    @concurrent public func checkForUpdate(currentVersion: String) async throws -> AppUpdateRelease? {
        guard let current = AppUpdateVersion(currentVersion) else { throw AppUpdateError.invalidRelease }
        AppUpdateInstaller.pruneInstalledDownloads(through: current, in: FileManager.default.temporaryDirectory)
        let client = AppUpdateHTTPClient()
        guard let data = try await client.metadata(at: AppUpdateOrigin.latest, limit: 1024 * 1024, missingIsEmpty: true) else {
            return nil
        }
        let release = try AppUpdateReleaseMetadata.decode(data)
        guard !release.draft, !release.prerelease else { return nil }
        guard release.tagName.hasPrefix("v"), let version = AppUpdateVersion(String(release.tagName.dropFirst())) else {
            throw AppUpdateError.invalidRelease
        }
        guard version > current else { return nil }
        let asset = try release.installer(architecture: .current)
        let digest: String
        if let field = asset.digest {
            guard field.hasPrefix("sha256:"),
                  let sha256 = AppUpdateChecksum.normalized(String(field.dropFirst(7))) else {
                throw AppUpdateError.invalidRelease
            }
            digest = sha256
        } else {
            // Older releases include a checksum list instead of per-asset digest metadata.
            let checksums = try release.asset(named: "SHA256SUMS.txt")
            guard let contents = try await client.metadata(at: checksums.url, limit: 128 * 1024),
                  let sha256 = AppUpdateChecksum.publishedDigest(in: contents, for: asset.name) else {
                throw AppUpdateError.invalidRelease
            }
            digest = sha256
        }
        try Task.checkCancellation()
        return AppUpdateRelease(
            version: version.string,
            notes: release.changeNotes,
            downloadSize: asset.size,
            canInstallAutomatically: AppUpdateInstaller.installationTarget() != nil,
            asset: asset,
            sha256: digest
        )
    }

    @concurrent public func downloadAndInstall(
        _ release: AppUpdateRelease,
        progress: @escaping @Sendable (AppUpdateProgress) -> Void
    ) async throws -> AppUpdateResult {
        try Task.checkCancellation()
        let directory = try AppUpdateInstaller.makePrivateDirectory(in: FileManager.default.temporaryDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }

        let destination = directory.appendingPathComponent(release.asset.name, isDirectory: false)
        let client = AppUpdateHTTPClient()
        progress(.downloading(0))
        try await client.download(release.asset, to: destination) { progress(.downloading($0)) }
        try Task.checkCancellation()
        progress(.verifying)
        try AppUpdateChecksum.verify(file: destination, size: release.downloadSize, expected: release.sha256)
        guard let target = AppUpdateInstaller.installationTarget() else {
            try Task.checkCancellation()
            try AppUpdateInstaller.markWebDownload(at: destination, source: release.asset.url)
            let installer = try AppUpdateInstaller.retainVerifiedDownload(
                at: destination, version: release.version, in: FileManager.default.temporaryDirectory
            )
            return .downloadedInstaller(installer)
        }
        try await AppUpdateInstaller.installImage(
            destination, version: release.version, target: target,
            willReplace: { progress(.installing) }
        )
        return .restartScheduled
    }
}

struct AppUpdateVersion: Comparable {
    private let components: [UInt64]

    init?(_ value: String) {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        let numbers = parts.compactMap { part -> UInt64? in
            guard !part.isEmpty, part.count == 1 || part.first != "0",
                  part.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return UInt64(part)
        }
        guard numbers.count == parts.count else { return nil }
        components = numbers
    }

    var string: String { components.map(String.init).joined(separator: ".") }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.components.lexicographicallyPrecedes(rhs.components)
    }
}

enum AppUpdateArchitecture: String {
    case arm64
    case x86_64

    static var current: Self {
        #if arch(arm64)
        return .arm64
        #else
        // An Intel process running under Rosetta can relaunch the native Apple silicon update.
        var translated: Int32 = 0
        var size = MemoryLayout.size(ofValue: translated)
        let status = sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0)
        return status == 0 && translated == 1 ? .arm64 : .x86_64
        #endif
    }

    var machType: Int {
        switch self {
        case .arm64: 0x0100000C
        case .x86_64: 0x01000007
        }
    }
}

struct AppUpdateAsset: Equatable, Sendable {
    let name: String
    let size: Int64
    let digest: String?
    let url: URL
}

struct AppUpdateReleaseMetadata: Decodable {
    struct Asset: Decodable {
        let name: String
        let size: Int64
        let digest: String?
        let browserDownloadUrl: URL
    }

    let tagName: String
    let body: String?
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    var changeNotes: String {
        // Older releases put the packaging appendix first. New releases put it last.
        let separator = "\n\n---\n\n"
        let sections = (body ?? "").replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: separator)
        let notes = sections.filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("## 安装包与校验（Downloads & Verification）")
        }.joined(separator: separator)
        let lines = notes.components(separatedBy: "\n").filter {
            !($0.hasPrefix("<!-- Release notes generated using configuration in ") && $0.hasSuffix("-->"))
        }
        return String(lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines).prefix(24_000))
    }

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let release = try? decoder.decode(Self.self, from: data)
        else { throw AppUpdateError.invalidRelease }
        return release
    }

    func installer(architecture: AppUpdateArchitecture) throws -> AppUpdateAsset {
        let candidates = [
            "WeavePivot-\(architecture.rawValue).dmg",
            "WeavePivot-\(tagName)-\(architecture.rawValue).dmg",
            "WeavePivot-universal.dmg",
            "WeavePivot-\(tagName)-universal.dmg",
        ]
        guard let name = candidates.first(where: { name in assets.contains { $0.name == name } }) else {
            throw AppUpdateError.invalidRelease
        }
        let installer = try asset(named: name)
        guard installer.size <= 512 * 1024 * 1024 else { throw AppUpdateError.invalidRelease }
        return installer
    }

    func asset(named name: String) throws -> AppUpdateAsset {
        let matching = assets.filter { $0.name == name }
        guard matching.count == 1, let asset = matching.first, asset.size > 0,
              let url = AppUpdateOrigin.asset(tag: tagName, name: name, advertisedAt: asset.browserDownloadUrl) else {
            throw AppUpdateError.invalidRelease
        }
        return AppUpdateAsset(name: name, size: asset.size, digest: asset.digest, url: url)
    }
}

enum AppUpdateOrigin {
    private static let repositoryPath = "/primordialweave/WeavePivot"
    static let latest = URL(string: "https://api.github.com/repos" + repositoryPath + "/releases/latest")!
    private static let assetHosts: Set<String> = [
        "release-assets.githubusercontent.com", "objects.githubusercontent.com"
    ]

    static func asset(tag: String, name: String, advertisedAt url: URL) -> URL? {
        let prefix = repositoryPath + "/releases/download/"
        let suffix = tag + "/" + name
        guard tag.hasPrefix("v"), AppUpdateVersion(String(tag.dropFirst())) != nil,
              let advertised = secureComponents(url), advertised.host?.lowercased() == "github.com",
              advertised.query == nil,
              advertised.percentEncodedPath.lowercased().hasPrefix(prefix.lowercased()),
              advertised.percentEncodedPath.dropFirst(prefix.count) == suffix
        else { return nil }
        return URL(string: "https://github.com" + prefix + suffix)
    }

    static func isAssetRedirect(_ destination: URL) -> Bool {
        guard let value = secureComponents(destination), let host = value.host?.lowercased(),
              assetHosts.contains(host) else { return false }
        return value.percentEncodedPath.hasPrefix("/github-production-release-asset")
    }

    private static func secureComponents(_ url: URL) -> URLComponents? {
        guard let value = URLComponents(url: url, resolvingAgainstBaseURL: false),
              value.scheme?.lowercased() == "https", value.user == nil, value.password == nil,
              value.fragment == nil, value.port == nil || value.port == 443 else { return nil }
        return value
    }
}

enum AppUpdateChecksum {
    static func normalized(_ string: String) -> String? {
        guard string.utf8.count == 64,
              string.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) || (65...70).contains($0) })
        else { return nil }
        return string.lowercased()
    }

    static func publishedDigest(in data: Data, for assetName: String) -> String? {
        guard let content = String(data: data, encoding: .utf8) else { return nil }
        var matches: [String] = []
        for line in content.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count == 2, parts[1] == assetName || parts[1] == "*" + assetName else { continue }
            guard let digest = normalized(String(parts[0])) else { return nil }
            matches.append(digest)
        }
        return matches.count == 1 ? matches.first : nil
    }

    static func verify(file: URL, size: Int64, expected: String) throws {
        let resource = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard resource.isRegularFile == true, resource.isSymbolicLink != true,
              resource.fileSize.map(Int64.init) == size
        else { throw AppUpdateError.checksumMismatch }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let bytes = try handle.read(upToCount: 1024 * 1024), !bytes.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: bytes)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == expected else { throw AppUpdateError.checksumMismatch }
    }
}

struct AppUpdateHTTPClient {
    func metadata(at url: URL, limit: Int, missingIsEmpty: Bool = false) async throws -> Data? {
        let delegate = AppUpdateRedirectGuard(allowsAssetRedirects: url != AppUpdateOrigin.latest)
        let session = URLSession(configuration: Self.configuration(timeout: 20))
        defer { session.invalidateAndCancel() }
        var request = Self.request(url)
        if url == AppUpdateOrigin.latest {
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        }
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: delegate)
            guard let http = response as? HTTPURLResponse else { throw AppUpdateError.network }
            if missingIsEmpty, http.statusCode == 404 { return nil }
            guard http.statusCode == 200 else { throw AppUpdateError.network }
            guard http.expectedContentLength <= Int64(limit) else { throw AppUpdateError.invalidRelease }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { throw AppUpdateError.invalidRelease }
                data.append(byte)
            }
            return data
        } catch {
            try Task.checkCancellation()
            throw error as? AppUpdateError ?? .network
        }
    }

    func download(
        _ asset: AppUpdateAsset, to destination: URL,
        configuration: URLSessionConfiguration = Self.configuration(timeout: 900),
        progress: @escaping @Sendable (Double?) -> Void
    ) async throws {
        let (completion, signal) = AsyncThrowingStream<Void, any Error>.makeStream()
        let delegate = AppUpdateDownloadDelegate(size: asset.size, destination: destination, progress: progress, signal: signal)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        // The async download(for:) convenience API takes over progress delivery on macOS.
        let task = session.downloadTask(with: Self.request(asset.url))
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            task.resume()
            var result = completion.makeAsyncIterator()
            do {
                _ = try await result.next()
            } catch {
                try Task.checkCancellation()
                throw error
            }
            try Task.checkCancellation()
        } onCancel: {
            task.cancel()
        }
    }

    private static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue("WeavePivot-Update", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func configuration(timeout: TimeInterval) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = timeout
        return config
    }
}

private class AppUpdateRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let allowsAssetRedirects: Bool

    init(allowsAssetRedirects: Bool) {
        self.allowsAssetRedirects = allowsAssetRedirects
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard allowsAssetRedirects, request.httpMethod == "GET",
              let url = request.url, AppUpdateOrigin.isAssetRedirect(url) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

private final class AppUpdateDownloadDelegate: AppUpdateRedirectGuard, URLSessionDownloadDelegate, @unchecked Sendable {
    private let size: Int64
    private let destination: URL
    private let progress: @Sendable (Double?) -> Void
    private let signal: AsyncThrowingStream<Void, any Error>.Continuation
    // URLSession supplies a serial delegate queue when none is specified.
    private var reportedPercent: Int64 = 0
    private var failure: AppUpdateError?
    private var saved = false

    init(size: Int64, destination: URL, progress: @escaping @Sendable (Double?) -> Void,
         signal: AsyncThrowingStream<Void, any Error>.Continuation) {
        self.size = size
        self.destination = destination
        self.progress = progress
        self.signal = signal
        super.init(allowsAssetRedirects: true)
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesWritten <= size, totalBytesExpectedToWrite <= size else {
            failure = .checksumMismatch
            downloadTask.cancel()
            return
        }
        let percent = totalBytesWritten * 100 / size
        guard percent > reportedPercent else { return }
        reportedPercent = percent
        progress(Double(percent) / 100)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard failure == nil else { return }
        guard let response = downloadTask.response as? HTTPURLResponse, response.statusCode == 200 else {
            failure = .network
            return
        }
        do {
            let fileSize = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard fileSize.map(Int64.init) == size else {
                failure = .checksumMismatch
                return
            }
            try FileManager.default.moveItem(at: location, to: destination)
            saved = true
        } catch {
            failure = .installationFailed
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        signal.finish(throwing: failure ?? (error == nil && saved ? nil : .network))
    }
}
