import CoreServices
import Darwin
import Foundation
import Security

enum AppUpdateInstaller {
    private static let bundleName = "WeavePivot.app"
    private static let bundleIdentifier = "com.willxue.pw.weavepivot"
    private static let downloadsFolder = "WeavePivot-VerifiedInstallers"

    enum TrustMode: Equatable, Sendable {
        case developerID(team: String)
        case adHocHardened
    }

    struct Target {
        let url: URL
        let trustMode: TrustMode
        let identity: FileIdentity
    }

    struct FileIdentity: Equatable {
        let device: dev_t
        let inode: ino_t

        var statIdentity: String { "\(device):\(inode)" }

        init?(directoryAt url: URL) {
            var attributes = stat()
            guard lstat(url.path, &attributes) == 0, (attributes.st_mode & S_IFMT) == S_IFDIR else { return nil }
            device = attributes.st_dev
            inode = attributes.st_ino
        }
    }

    static func installationTarget() -> Target? {
        let bundle = Bundle.main
        let url = bundle.bundleURL.standardizedFileURL
        let manager = FileManager.default
        guard bundle.bundleIdentifier == bundleIdentifier,
              isStandardDestination(url, home: manager.homeDirectoryForCurrentUser),
              url.resolvingSymlinksInPath().path == url.path,
              manager.isWritableFile(atPath: url.deletingLastPathComponent().path),
              let identity = FileIdentity(directoryAt: url),
              let trustMode = runningTrustMode(),
              matchesInstalledBundle(at: url, trustMode: trustMode) else { return nil }
        return Target(url: url, trustMode: trustMode, identity: identity)
    }

    static func isStandardDestination(_ url: URL, home: URL) -> Bool {
        guard url.isFileURL, url.lastPathComponent == bundleName else { return false }
        let parent = url.deletingLastPathComponent().standardizedFileURL.path
        return parent == "/Applications" || parent == home.appendingPathComponent("Applications").standardizedFileURL.path
    }

    static func makePrivateDirectory(in parent: URL) throws -> URL {
        let path = parent.resolvingSymlinksInPath().appendingPathComponent(
            ".WeavePivot-update-\(UUID().uuidString)", isDirectory: true
        )
        do {
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            return path
        } catch {
            throw AppUpdateError.installationFailed
        }
    }

    static func markWebDownload(at file: URL, source: URL) throws {
        // URLSession can deliver an unmarked file. Preserve any existing macOS quarantine decision.
        if try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil { return }
        let properties: [String: Any] = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload,
            kLSQuarantineDataURLKey as String: source
        ]
        try (file as NSURL).setResourceValue(properties, forKey: .quarantinePropertiesKey)
    }

    static func retainVerifiedDownload(at file: URL, version: String, in temporaryDirectory: URL) throws -> URL {
        let root = temporaryDirectory.appendingPathComponent(downloadsFolder, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        guard FileIdentity(directoryAt: root) != nil, AppUpdateVersion(version) != nil else {
            throw AppUpdateError.installationFailed
        }
        let receipt = root.appendingPathComponent("\(version)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.moveItem(at: file.deletingLastPathComponent(), to: receipt)
        return receipt.appendingPathComponent(file.lastPathComponent)
    }

    static func pruneInstalledDownloads(through version: AppUpdateVersion, in temporaryDirectory: URL) {
        let manager = FileManager.default
        let root = temporaryDirectory.appendingPathComponent(downloadsFolder, isDirectory: true)
        guard FileIdentity(directoryAt: root) != nil,
              let receipts = try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for receipt in receipts {
            let name = receipt.lastPathComponent.split(separator: "-", maxSplits: 1)
            guard name.count == 2, let installed = AppUpdateVersion(String(name[0])), installed <= version,
                  UUID(uuidString: String(name[1])) != nil, FileIdentity(directoryAt: receipt) != nil,
                  let files = try? manager.contentsOfDirectory(at: receipt, includingPropertiesForKeys: nil),
                  files.count == 1, let file = files.first, file.pathExtension == "dmg",
                  file.lastPathComponent.hasPrefix("WeavePivot-") else { continue }
            // DiskImageMounter holds a shared lock until eject. Try again on a later update check.
            let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK | O_CLOEXEC)
            guard descriptor >= 0 else { continue }
            defer { close(descriptor) }
            if unlink(file.path) == 0 { rmdir(receipt.path) }
        }
        pruneStaleUpdateBackups()
    }

    private static func pruneStaleUpdateBackups(olderThan seconds: TimeInterval = 300) {
        guard let parent = installationTarget()?.url.deletingLastPathComponent() else { return }
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isSymbolicLinkKey, .isDirectoryKey]
        guard FileIdentity(directoryAt: parent) != nil,
              let entries = try? manager.contentsOfDirectory(
                at: parent,
                includingPropertiesForKeys: keys,
                options: []
              ) else { return }
        let cutoff = Date().addingTimeInterval(-seconds)
        for entry in entries {
            let name = entry.lastPathComponent
            guard name.hasPrefix(".WeavePivot-update-"),
                  UUID(uuidString: String(name.dropFirst(".WeavePivot-update-".count))) != nil,
                  let values = try? entry.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true,
                  values.isDirectory == true,
                  let modified = values.contentModificationDate,
                  modified < cutoff else { continue }
            try? manager.removeItem(at: entry)
        }
    }

    static func installImage(
        _ image: URL,
        version: String,
        target: Target,
        willReplace: @Sendable () -> Void
    ) async throws {
        try Task.checkCancellation()
        guard let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let current = AppUpdateVersion(currentVersion), let next = AppUpdateVersion(version),
              next > current
        else { throw AppUpdateError.installationFailed }

        let staging = try makePrivateDirectory(in: target.url.deletingLastPathComponent())
        let staged = staging.appendingPathComponent(bundleName, isDirectory: true)
        do {
            try await stageImage(image, version: version, trustMode: target.trustMode, at: staged)
            try Task.checkCancellation()
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
        try commitInstallation(staged: staged, target: target, nextVersion: next, willReplace: willReplace)
    }

    static func commitInstallation(
        staged: URL, target: Target, nextVersion: AppUpdateVersion,
        willReplace: () -> Void, relaunch: (Target, URL, FileIdentity) throws -> Void = scheduleRelaunch
    ) throws {
        let staging = staged.deletingLastPathComponent()
        var retainBackup = false
        defer {
            if !retainBackup { try? FileManager.default.removeItem(at: staging) }
        }

        // Serialise other running copies during the short commit and re-read the on-disk Info.plist.
        // Bundle.main can still describe the old process after a separate install updated its path.
        let descriptor = open(target.url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw AppUpdateError.installationFailed }
        defer { close(descriptor) }
        let infoURL = target.url.appendingPathComponent("Contents/Info.plist")
        guard FileIdentity(directoryAt: target.url) == target.identity,
              target.url.resolvingSymlinksInPath().path == target.url.path,
              let data = try? Data(contentsOf: infoURL),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let string = info["CFBundleShortVersionString"] as? String,
              let installed = AppUpdateVersion(string), nextVersion > installed,
              let stagedIdentity = FileIdentity(directoryAt: staged)
        else { throw AppUpdateError.installationFailed }
        try Task.checkCancellation()

        // The switchover and relaunch scheduling are one non-cancellable commit.
        willReplace()
        guard swap(target.url, staged) else { throw AppUpdateError.installationFailed }
        retainBackup = true
        do {
            guard FileIdentity(directoryAt: staged) == target.identity else { throw AppUpdateError.installationFailed }
            try relaunch(target, staging, stagedIdentity)
        } catch {
            if FileIdentity(directoryAt: target.url) == stagedIdentity, swap(target.url, staged) { retainBackup = false }
            throw AppUpdateError.installationFailed
        }
    }

    private static func stageImage(_ image: URL, version: String, trustMode: TrustMode, at destination: URL) async throws {
        // Keep the mount separate from the download so cleanup cannot traverse a mounted volume.
        let mount = try makePrivateDirectory(in: FileManager.default.temporaryDirectory)
        let filesystem = volumeIdentity(at: mount)
        defer {
            if let current = volumeIdentity(at: mount), current == filesystem {
                try? FileManager.default.removeItem(at: mount)
            }
        }
        guard let filesystem else { throw AppUpdateError.installationFailed }

        let attach = await run("/usr/bin/hdiutil", [
            "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, image.path
        ])
        guard attach, let mountedVolume = volumeIdentity(at: mount), mountedVolume != filesystem else {
            // A partially successful attach still needs its own volume detached.
            if let current = volumeIdentity(at: mount), current != filesystem {
                _ = await run("/usr/bin/hdiutil", ["detach", mount.path])
            }
            throw AppUpdateError.installationFailed
        }

        let copied: Result<Void, Error>
        do {
            try Task.checkCancellation()
            let app = mount.appendingPathComponent(bundleName, isDirectory: true)
            guard app.resolvingSymlinksInPath().path == app.path,
                  FileIdentity(directoryAt: app) != nil,
                  matchesCandidateBundle(at: app, trustMode: trustMode) else {
                throw AppUpdateError.installationFailed
            }
            try FileManager.default.copyItem(at: app, to: destination)
            copied = .success(())
        } catch {
            copied = .failure(error)
        }

        let detached = await run("/usr/bin/hdiutil", ["detach", mount.path])
        try Task.checkCancellation()
        guard detached else { throw AppUpdateError.installationFailed }
        do {
            try copied.get()
        } catch {
            throw AppUpdateError.installationFailed
        }
        guard isExpectedBundle(at: destination, version: version),
              await verifyStagedCandidate(at: destination, trustMode: trustMode) else {
            throw AppUpdateError.installationFailed
        }
    }

    private static func isExpectedBundle(at url: URL, version: String) -> Bool {
        guard url.resolvingSymlinksInPath().path == url.path,
              FileIdentity(directoryAt: url) != nil,
              let app = Bundle(url: url), app.bundleIdentifier == bundleIdentifier,
              app.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version,
              let architectures = app.executableArchitectures,
              architectures.contains(where: { $0.intValue == AppUpdateArchitecture.current.machType })
        else { return false }
        return true
    }

    private static func runningTrustMode() -> TrustMode? {
        var running: SecCode?
        var code: SecStaticCode?
        var information: CFDictionary?
        guard SecCodeCopySelf(SecCSFlags(), &running) == errSecSuccess, let running,
              SecCodeCopyStaticCode(running, SecCSFlags(), &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let info = information as? [String: Any] else { return nil }

        // A team-signed build must satisfy strict Developer ID pinning and never downgrade to ad-hoc.
        if let team = info[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty {
            guard isValidTeamIdentifier(team),
                  let requirement = publisherRequirement(team: team, notarized: false),
                  SecCodeCheckValidity(running, SecCSFlags(), requirement) == errSecSuccess else { return nil }
            return .developerID(team: team)
        }

        // Official adhoc-hardened releases rely on pinned HTTPS origin + mandatory SHA-256 DMG checks
        // plus strict nested code-signature validation with hardened runtime enabled.
        guard isAdHocHardenedSigningInfo(info),
              let requirement = adHocRequirement(),
              SecCodeCheckValidity(running, SecCSFlags(), requirement) == errSecSuccess else { return nil }
        return .adHocHardened
    }

    private static func matchesInstalledBundle(at url: URL, trustMode: TrustMode) -> Bool {
        switch trustMode {
        case .developerID(let team):
            matchesPublisher(at: url, team: team, notarized: false)
        case .adHocHardened:
            matchesAdHocHardenedBundle(at: url)
        }
    }

    static func matchesCandidateBundle(at url: URL, trustMode: TrustMode) -> Bool {
        switch trustMode {
        case .developerID(let team):
            return matchesPublisher(at: url, team: team, notarized: true)
        case .adHocHardened:
            // Allow monotonic upgrades from adhoc-hardened releases to notarized Developer ID releases.
            if let team = signedTeamIdentifier(at: url) {
                return matchesPublisher(at: url, team: team, notarized: true)
            }
            return matchesAdHocHardenedBundle(at: url)
        }
    }

    private static func verifyStagedCandidate(at destination: URL, trustMode: TrustMode) async -> Bool {
        switch trustMode {
        case .developerID(let team):
            guard matchesPublisher(at: destination, team: team, notarized: true) else { return false }
            return await run("/usr/sbin/spctl", ["--assess", "--type", "execute", "--ignore-cache", destination.path])
        case .adHocHardened:
            if let team = signedTeamIdentifier(at: destination) {
                guard matchesPublisher(at: destination, team: team, notarized: true) else { return false }
                return await run("/usr/sbin/spctl", ["--assess", "--type", "execute", "--ignore-cache", destination.path])
            }
            return matchesAdHocHardenedBundle(at: destination)
        }
    }

    static func isAdHocHardenedSigningInfo(_ info: [String: Any]) -> Bool {
        if let team = info[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty {
            return false
        }
        guard let rawFlags = (info[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value else {
            return false
        }
        let required = SecCodeSignatureFlags.adhoc.rawValue | SecCodeSignatureFlags.runtime.rawValue
        return (rawFlags & required) == required
    }

    static func matchesAdHocHardenedBundle(at url: URL) -> Bool {
        guard let requirement = adHocRequirement() else { return false }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &code) == errSecSuccess, let code
        else { return false }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let info = information as? [String: Any],
              isAdHocHardenedSigningInfo(info) else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate |
                               kSecCSCheckNestedCode | kSecCSRestrictSymlinks)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    private static func signedTeamIdentifier(at url: URL) -> String? {
        var code: SecStaticCode?
        var information: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let team = (information as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
              isValidTeamIdentifier(team) else { return nil }
        return team
    }

    private static func isValidTeamIdentifier(_ team: String) -> Bool {
        team.utf8.count == 10
            && team.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) })
    }

    private static func adHocRequirement() -> SecRequirement? {
        let requirementText = #"identifier "\#(bundleIdentifier)""#
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(requirementText as CFString, SecCSFlags(), &requirement) == errSecSuccess
        else { return nil }
        return requirement
    }

    private static func publisherRequirement(team: String, notarized: Bool) -> SecRequirement? {
        // Apple Developer ID Application certificate and its issuing intermediate.
        let requirementText = """
            identifier "\(bundleIdentifier)" and anchor apple generic and
            certificate 1[field.1.2.840.113635.100.6.2.6] exists and
            certificate leaf[field.1.2.840.113635.100.6.1.13] exists and
            certificate leaf[subject.OU] = "\(team)"
            """ + (notarized ? " and notarized" : "")
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(requirementText as CFString, SecCSFlags(), &requirement) == errSecSuccess
        else { return nil }
        return requirement
    }

    private static func matchesPublisher(at url: URL, team: String, notarized: Bool) -> Bool {
        guard let requirement = publisherRequirement(team: team, notarized: notarized) else { return false }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &code) == errSecSuccess, let code
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate |
                               kSecCSCheckNestedCode | kSecCSRestrictSymlinks)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    private static func volumeIdentity(at url: URL) -> Data? {
        var filesystem = statfs()
        guard statfs(url.path, &filesystem) == 0 else { return nil }
        return withUnsafeBytes(of: filesystem.f_fsid) { Data($0) }
    }

    private static func swap(_ destination: URL, _ staged: URL) -> Bool {
        renamex_np(destination.path, staged.path, UInt32(RENAME_SWAP)) == 0
    }

    private static func run(_ executable: String, _ arguments: [String]) async -> Bool {
        await withCheckedContinuation { completion in
            let process = makeProcess(executable, arguments)
            process.terminationHandler = { child in
                completion.resume(returning: child.terminationReason == .exit && child.terminationStatus == 0)
            }
            do {
                try process.run()
            } catch {
                completion.resume(returning: false)
            }
        }
    }

    private static func makeProcess(_ executable: String, _ arguments: [String]) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }

    private static func scheduleRelaunch(target: Target, backupDirectory: URL, installed: FileIdentity) throws {
        guard let staging = FileIdentity(directoryAt: backupDirectory) else { throw AppUpdateError.installationFailed }
        // Values are positional arguments to a fixed, short-lived system helper.
        // After a failed launch, move the original app back before attempting to reopen it.
        let script = """
            same_directory() {
                [ -d "$1" ] && [ ! -L "$1" ] && [ "$(/usr/bin/stat -f '%d:%i' "$1")" = "$2" ]
            }
            elapsed=0
            while /bin/kill -0 "$1" 2>/dev/null; do
                [ "$elapsed" -lt 60 ] || exit 1
                /bin/sleep 1
                elapsed=$((elapsed + 1))
            done
            backup="$3/WeavePivot.app"
            pending="$3/Rejected"
            failed="$pending/WeavePivot.app"
            parent="${2%/*}"
            same_directory "$2" "$4" && same_directory "$backup" "$5" && same_directory "$3" "$6" || exit 1
            if /usr/bin/open -n -- "$2"; then
                if same_directory "$3" "$6" && same_directory "$backup" "$5"; then
                    /bin/rm -rf -- "$backup"
                    /bin/rmdir -- "$3"
                fi
                exit 0
            fi
            same_directory "$2" "$4" && same_directory "$backup" "$5" && same_directory "$3" "$6" || exit 1
            /bin/mkdir -- "$pending" && /bin/mv -n -- "$2" "$pending" || exit 1
            if same_directory "$failed" "$4" && same_directory "$backup" "$5"; then
                /bin/mv -n -- "$backup" "$parent"
            fi
            if same_directory "$2" "$5"; then
                if /usr/bin/open -n -- "$2" && same_directory "$3" "$6" && same_directory "$failed" "$4"; then
                    /bin/rm -rf -- "$failed"
                    /bin/rmdir -- "$pending" "$3"
                fi
            else
                # mv -n to the containing directory preserves a newly installed app at the destination.
                /bin/mv -n -- "$failed" "$parent"
            fi
            exit 1
            """
        let launcher = makeProcess("/bin/sh", [
            "-c", script, "WeavePivotUpdate", String(ProcessInfo.processInfo.processIdentifier),
            target.url.path, backupDirectory.path,
            installed.statIdentity, target.identity.statIdentity, staging.statIdentity
        ])
        try launcher.run()
    }
}
