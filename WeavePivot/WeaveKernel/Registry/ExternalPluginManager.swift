import Darwin
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Review summary presented to the user before installing or upgrading a local `.weaveplugin` bundle (`ADR-022`, `ADR-026`).
public struct ExternalPluginInstallReview: Sendable, Equatable {
    public let validationReport: PluginPackageValidationReport
    public let capabilityDiff: PluginCapabilityDiff?
    public let appexInspection: ExtensionKitBundleInspection?
    public let isUpgrade: Bool
    public let bundleDigestSHA256: String?
    public let catalogMatch: PluginBundleCatalogMatch?

    public var canInstall: Bool {
        guard validationReport.isValid,
              let manifest = validationReport.manifest,
              catalogMatch?.isDigestMismatch != true else {
            return false
        }
        if manifest.tier == .extensionKit {
            return appexInspection?.hasValidCodeSignature == true
                && appexInspection?.matchesWeaveExtensionPoint == true
        }
        return true
    }

    public init(
        validationReport: PluginPackageValidationReport,
        capabilityDiff: PluginCapabilityDiff?,
        appexInspection: ExtensionKitBundleInspection?,
        isUpgrade: Bool,
        bundleDigestSHA256: String? = nil,
        catalogMatch: PluginBundleCatalogMatch? = nil
    ) {
        self.validationReport = validationReport
        self.capabilityDiff = capabilityDiff
        self.appexInspection = appexInspection
        self.isUpgrade = isUpgrade
        self.bundleDigestSHA256 = bundleDigestSHA256
        self.catalogMatch = catalogMatch
    }
}

public struct InstalledExternalPluginRecord: Codable, Sendable, Equatable, Identifiable {
    public let pluginID: String
    public let tier: PluginTier
    public let version: String
    public let installedBundlePath: String
    public let installedAt: Date

    public var id: String { pluginID }

    public init(
        pluginID: String,
        tier: PluginTier,
        version: String,
        installedBundlePath: String,
        installedAt: Date = Date()
    ) {
        self.pluginID = pluginID
        self.tier = tier
        self.version = version
        self.installedBundlePath = installedBundlePath
        self.installedAt = installedAt
    }
}

public enum ExternalPluginInstallError: Error, Equatable, Sendable {
    case validationFailed([PluginPackageIssue])
    case capabilityApprovalRequired(PluginCapabilityDiff)
    case catalogIntegrityMismatch(expected: String, actual: String)
    case copyFailed(String)
    case loadFailed(String)
    case notInstalled(String)
}

/// Manages local installation, capability upgrade review, loading, and non-destructive uninstallation of
/// `.weaveplugin` bundles (`JavaScriptCore` and `ExtensionKit`) inside WeavePivot's managed directory.
public actor ExternalPluginManager {
    public enum Mode: Sendable, Equatable {
        case persistent(directoryURL: URL)
        case ephemeral
    }

    public nonisolated let mode: Mode
    private let registry: PluginRegistry
    private let settingsStore: PluginSettingsStore
    private let dataStore: PluginDataStore
    private let secretStore: PluginSecretStore?
    private let networkGateway: PluginNetworkGateway?
    private let catalogStore: PluginCatalogStore?
    private var installedRecords: [String: InstalledExternalPluginRecord] = [:]

    public init(
        mode: Mode,
        registry: PluginRegistry,
        settingsStore: PluginSettingsStore,
        dataStore: PluginDataStore,
        secretStore: PluginSecretStore? = nil,
        networkGateway: PluginNetworkGateway? = nil,
        catalogStore: PluginCatalogStore? = nil
    ) {
        self.mode = mode
        self.registry = registry
        self.settingsStore = settingsStore
        self.dataStore = dataStore
        self.secretStore = secretStore
        self.networkGateway = networkGateway
        self.catalogStore = catalogStore
    }

    public static func defaultDirectoryURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport
            .appendingPathComponent("WeavePivot", isDirectory: true)
            .appendingPathComponent("InstalledPlugins", isDirectory: true)
    }

    public func installedPlugins() -> [InstalledExternalPluginRecord] {
        installedRecords.values.sorted { $0.pluginID < $1.pluginID }
    }

    public func isInstalledExternal(pluginID: String) -> Bool {
        installedRecords[pluginID] != nil
    }

    /// Offline-validates a `.weaveplugin` directory and computes capability escalation diffs without executing code.
    public func reviewBundle(at bundleURL: URL) async -> ExternalPluginInstallReview {
        let allowed = await registry.allowedCapabilitiesByTier
        let report = PluginPackageValidator.validate(
            bundleURL: bundleURL,
            currentKernelVersion: registry.kernelVersion,
            allowedCapabilitiesByTier: allowed
        )
        guard let manifest = report.manifest else {
            return ExternalPluginInstallReview(
                validationReport: report,
                capabilityDiff: nil,
                appexInspection: nil,
                isUpgrade: false
            )
        }
        let existingSnapshot = await registry.snapshot(id: manifest.id)
        let diff = PluginCapabilityDiff.compute(previous: existingSnapshot?.manifest, incoming: manifest)
        let appexInspection: ExtensionKitBundleInspection? = manifest.tier == .extensionKit
            ? WeaveBoundaryDiagnostics.run(
                domain: .plugin,
                operation: "review.inspectExtensionKitBundle",
                { try ExtensionKitBundleInspector.inspect(bundleURL: bundleURL) }
              )
            : nil
        let catalogMatch: PluginBundleCatalogMatch?
        let digest: String?
        if let catalogStore {
            catalogMatch = await WeaveBoundaryDiagnostics.runAsync(
                domain: .plugin,
                operation: "review.matchCatalog",
                suppressNotFound: true,
                { try await catalogStore.matchBundle(at: bundleURL, pluginID: manifest.id, version: manifest.version) }
            )
            digest = catalogMatch?.digestSHA256 ?? WeaveBoundaryDiagnostics.run(
                domain: .plugin,
                operation: "review.computeBundleDigest",
                { try PluginBundleDigest.computeSHA256(bundleURL: bundleURL) }
            )
        } else {
            digest = WeaveBoundaryDiagnostics.run(
                domain: .plugin,
                operation: "review.computeBundleDigest",
                { try PluginBundleDigest.computeSHA256(bundleURL: bundleURL) }
            )
            catalogMatch = digest.map { .unlisted(digest: $0) }
        }
        return ExternalPluginInstallReview(
            validationReport: report,
            capabilityDiff: diff,
            appexInspection: appexInspection,
            isUpgrade: existingSnapshot != nil,
            bundleDigestSHA256: digest,
            catalogMatch: catalogMatch
        )
    }

    /// Installs (or upgrades) a reviewed `.weaveplugin` bundle after explicit capability approval,
    /// registers it in `PluginRegistry`, and activates it if `.onLaunch` or `activateImmediately == true`.
    @discardableResult
    public func installBundle(
        at sourceURL: URL,
        approvedCapabilities: Bool,
        activateImmediately: Bool = true,
        disabledPluginIDs: Set<String> = []
    ) async throws -> InstalledExternalPluginRecord {
        let review = await reviewBundle(at: sourceURL)
        if case .digestMismatch(_, _, let expected, let actual) = review.catalogMatch {
            throw ExternalPluginInstallError.catalogIntegrityMismatch(expected: expected, actual: actual)
        }
        guard review.canInstall, let manifest = review.validationReport.manifest else {
            throw ExternalPluginInstallError.validationFailed(review.validationReport.issues)
        }
        if let diff = review.capabilityDiff, diff.requiresUserApproval, !approvedCapabilities {
            throw ExternalPluginInstallError.capabilityApprovalRequired(diff)
        }

        let previous = await registry.snapshot(id: manifest.id)
        guard previous?.manifest.tier != .builtInCore else {
            throw PluginRegistryError.duplicatePluginID(manifest.id)
        }

        // Stage into a private `0o700` directory, re-validate + re-verify SHA-256 digest on the staged copy,
        // and swap atomically with rollback if instantiation or registration fails (`P1-6`).
        let staged = try await stageAndReverifyBundle(
            sourceURL: sourceURL,
            expectedManifest: manifest,
            expectedDigest: review.bundleDigestSHA256
        )
        defer {
            if let stagingParent = staged.stagingParent {
                WeaveBoundaryDiagnostics.run(domain: .plugin, operation: "install.cleanupStaging", suppressNotFound: true) {
                    try FileManager.default.removeItem(at: stagingParent)
                }
            }
        }

        let (targetURL, backupURL) = try promoteStagedBundle(staged.bundleURL, pluginID: manifest.id)
        var succeeded = false
        defer {
            if let backupURL {
                if succeeded {
                    WeaveBoundaryDiagnostics.run(domain: .plugin, operation: "install.cleanupBackup", suppressNotFound: true) {
                        try FileManager.default.removeItem(at: backupURL)
                    }
                } else {
                    WeaveBoundaryDiagnostics.run(domain: .plugin, operation: "install.rollbackRemoveTarget", suppressNotFound: true) {
                        try FileManager.default.removeItem(at: targetURL)
                    }
                    WeaveBoundaryDiagnostics.run(domain: .plugin, operation: "install.rollbackRestoreBackup") {
                        try FileManager.default.moveItem(at: backupURL, to: targetURL)
                    }
                }
            } else if !succeeded, case .persistent = mode {
                WeaveBoundaryDiagnostics.run(domain: .plugin, operation: "install.rollbackRemovePartialTarget", suppressNotFound: true) {
                    try FileManager.default.removeItem(at: targetURL)
                }
            }
        }

        let plugin = try await instantiatePlugin(at: targetURL, manifest: manifest)
        if previous != nil {
            await WeaveBoundaryDiagnostics.runAsync(domain: .plugin, operation: "install.unregisterPrevious") {
                try await registry.unregister(id: manifest.id)
            }
        }

        let disabled = manifest.canDisable && disabledPluginIDs.contains(manifest.id)
        try await registry.register(
            plugin,
            initiallyDisabled: disabled,
            menuBarIconTemplateData: Self.menuBarIconTemplateData(for: plugin, at: targetURL)
        )

        if !disabled, activateImmediately || manifest.activationEvents.contains(.onLaunch),
           await !registry.isSafeModeActive {
            do {
                try await registry.activate(id: manifest.id)
            } catch PluginRegistryError.blockedBySafeMode { }
        }

        succeeded = true
        let record = InstalledExternalPluginRecord(
            pluginID: manifest.id,
            tier: manifest.tier,
            version: manifest.version,
            installedBundlePath: targetURL.path
        )
        installedRecords[manifest.id] = record
        return record
    }

    /// Scans managed `InstalledPlugins/` on cold start and loads all valid bundles (honoring Safe Mode & quarantine).
    @discardableResult
    public func loadPersistedBundles(
        activateLaunchOnly: Bool = true,
        disabledPluginIDs: Set<String> = []
    ) async -> [String: String] {
        guard case .persistent = mode else { return [:] }
        var errors: [String: String] = [:]
        let rootDir: URL
        do {
            guard let resolved = try resolvedManagedRoot(createIfMissing: false) else { return [:] }
            rootDir = resolved
        } catch {
            return ["managed_root": String(describing: error)]
        }
        let contents: [String]
        do {
            contents = try FileManager.default.contentsOfDirectory(atPath: rootDir.path)
        } catch {
            return ["managed_root": String(describing: error)]
        }
        for name in contents.sorted()
            where !name.hasPrefix(".") && name.hasSuffix(".\(PluginPackageValidator.bundleExtension)") {
            let bundleURL = rootDir.appendingPathComponent(name, isDirectory: true)
            let review = await reviewBundle(at: bundleURL)
            guard review.canInstall, let manifest = review.validationReport.manifest else {
                errors[name] = "validation_failed"
                continue
            }
            do {
                let plugin = try await instantiatePlugin(at: bundleURL, manifest: manifest)
                let disabled = manifest.canDisable && disabledPluginIDs.contains(manifest.id)
                try await registry.register(
                    plugin,
                    initiallyDisabled: disabled,
                    menuBarIconTemplateData: Self.menuBarIconTemplateData(for: plugin, at: bundleURL)
                )
                installedRecords[manifest.id] = InstalledExternalPluginRecord(
                    pluginID: manifest.id,
                    tier: manifest.tier,
                    version: manifest.version,
                    installedBundlePath: bundleURL.path
                )
                if !disabled, !activateLaunchOnly || manifest.activationEvents.contains(.onLaunch),
                   await !registry.isSafeModeActive {
                    await WeaveBoundaryDiagnostics.runAsync(domain: .plugin, operation: "loadPersisted.activatePlugin") {
                        try await registry.activate(id: manifest.id)
                    }
                }
            } catch {
                errors[manifest.id] = String(describing: error)
            }
        }
        return errors
    }

    /// Cleanly uninstalls an external plugin: unregisters, removes managed bundle copy, and wipes its
    /// isolated settings & data store without ever touching external user files (`ADR-006`, `ADR-022`).
    public func uninstallPlugin(id: String) async throws {
        guard let record = installedRecords[id] else {
            throw ExternalPluginInstallError.notInstalled(id)
        }
        var managedRootFD: Int32?
        var managedBundleName: String?
        defer {
            if let managedRootFD { Darwin.close(managedRootFD) }
        }
        if case .persistent = mode {
            guard let rootHandle = try openManagedRoot(createIfMissing: false) else {
                throw ExternalPluginInstallError.loadFailed("managed_plugin_root_missing")
            }
            managedRootFD = rootHandle.fileDescriptor
            let bundleName = "\(PluginDataStore.sanitizedDirectoryName(for: id)).\(PluginPackageValidator.bundleExtension)"
            let expectedBundleURL = rootHandle.url.appendingPathComponent(bundleName, isDirectory: true).standardizedFileURL
            let bundleURL = URL(fileURLWithPath: record.installedBundlePath).standardizedFileURL
            guard bundleURL == expectedBundleURL else {
                throw ExternalPluginInstallError.loadFailed("installed_bundle_outside_managed_root")
            }
            var bundleInfo = stat()
            if fstatat(rootHandle.fileDescriptor, bundleName, &bundleInfo, AT_SYMLINK_NOFOLLOW) == 0 {
                guard (bundleInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else {
                    throw ExternalPluginInstallError.loadFailed("installed_bundle_is_not_managed_directory")
                }
                managedBundleName = bundleName
            } else if errno != ENOENT {
                throw ExternalPluginInstallError.loadFailed("installed_bundle_is_not_managed_directory")
            }
        }

        let pluginIsRegistered = await registry.snapshot(id: id) != nil
        if pluginIsRegistered {
            try await registry.unregister(id: id)
        }
        try settingsStore.removeAll(for: id)
        try await dataStore.removeAllData(for: id)
        if let secretStore {
            try await secretStore.removeAllSecrets(for: id)
        }
        if let networkGateway {
            await networkGateway.removeState(for: id)
        }
        if let managedRootFD, let managedBundleName {
            try Self.removeManagedDirectory(named: managedBundleName, parentFD: managedRootFD)
        }
        installedRecords.removeValue(forKey: id)
    }

    private func stageAndReverifyBundle(
        sourceURL: URL,
        expectedManifest: PluginManifest,
        expectedDigest: String?
    ) async throws -> (bundleURL: URL, stagingParent: URL?) {
        switch mode {
        case .ephemeral:
            // Even in ephemeral mode, re-verify digest if computed so source tampering between review and load fails.
            if let expectedDigest {
                let currentDigest = WeaveBoundaryDiagnostics.run(
                    domain: .plugin,
                    operation: "stage.recomputeEphemeralDigest",
                    { try PluginBundleDigest.computeSHA256(bundleURL: sourceURL) }
                )
                if currentDigest != expectedDigest {
                    throw ExternalPluginInstallError.catalogIntegrityMismatch(
                        expected: expectedDigest,
                        actual: currentDigest ?? "unreadable"
                    )
                }
            }
            return (sourceURL, nil)

        case .persistent(let rootDir):
            let fm = FileManager.default
            let stagingParent: URL
            let stagedBundleURL: URL
            do {
                guard let safeRoot = try resolvedManagedRoot(rootURL: rootDir, createIfMissing: true) else {
                    throw ExternalPluginInstallError.loadFailed("managed_plugin_root_unavailable")
                }
                stagingParent = safeRoot.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
                try fm.createDirectory(
                    at: stagingParent,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
                let sanitized = PluginDataStore.sanitizedDirectoryName(for: expectedManifest.id)
                stagedBundleURL = stagingParent.appendingPathComponent(
                    "\(sanitized).\(PluginPackageValidator.bundleExtension)",
                    isDirectory: true
                )
                try fm.copyItem(at: sourceURL, to: stagedBundleURL)
            } catch let err as ExternalPluginInstallError {
                throw err
            } catch {
                throw ExternalPluginInstallError.copyFailed(error.localizedDescription)
            }

            // Re-validate the private staged copy to eliminate TOCTOU swap between review and install (`P1-6`).
            let allowed = await registry.allowedCapabilitiesByTier
            let stagedReport = PluginPackageValidator.validate(
                bundleURL: stagedBundleURL,
                currentKernelVersion: registry.kernelVersion,
                allowedCapabilitiesByTier: allowed
            )
            guard stagedReport.isValid, let stagedManifest = stagedReport.manifest else {
                WeaveBoundaryDiagnostics.run(domain: .plugin, operation: "stage.cleanupInvalidStaging", suppressNotFound: true) {
                    try fm.removeItem(at: stagingParent)
                }
                throw ExternalPluginInstallError.validationFailed(stagedReport.issues)
            }
            guard stagedManifest == expectedManifest else {
                WeaveBoundaryDiagnostics.run(domain: .plugin, operation: "stage.cleanupManifestChanged", suppressNotFound: true) {
                    try fm.removeItem(at: stagingParent)
                }
                throw ExternalPluginInstallError.loadFailed("manifest_changed_since_review")
            }
            if let expectedDigest {
                let stagedDigest = WeaveBoundaryDiagnostics.run(
                    domain: .plugin,
                    operation: "stage.computeStagedDigest",
                    { try PluginBundleDigest.computeSHA256(bundleURL: stagedBundleURL) }
                )
                guard stagedDigest == expectedDigest else {
                    WeaveBoundaryDiagnostics.run(domain: .plugin, operation: "stage.cleanupDigestMismatch", suppressNotFound: true) {
                        try fm.removeItem(at: stagingParent)
                    }
                    throw ExternalPluginInstallError.catalogIntegrityMismatch(
                        expected: expectedDigest,
                        actual: stagedDigest ?? "unreadable"
                    )
                }
            }
            return (stagedBundleURL, stagingParent)
        }
    }

    private func promoteStagedBundle(_ stagedBundleURL: URL, pluginID: String) throws -> (targetURL: URL, backupURL: URL?) {
        switch mode {
        case .ephemeral:
            return (stagedBundleURL, nil)

        case .persistent(let rootDir):
            let fm = FileManager.default
            do {
                guard let safeRoot = try resolvedManagedRoot(rootURL: rootDir, createIfMissing: true) else {
                    throw ExternalPluginInstallError.loadFailed("managed_plugin_root_unavailable")
                }
                let sanitized = PluginDataStore.sanitizedDirectoryName(for: pluginID)
                let destination = safeRoot.appendingPathComponent(
                    "\(sanitized).\(PluginPackageValidator.bundleExtension)",
                    isDirectory: true
                )
                var backupURL: URL?
                if fm.fileExists(atPath: destination.path) {
                    let backup = safeRoot.appendingPathComponent(
                        ".backup-\(sanitized)-\(UUID().uuidString).\(PluginPackageValidator.bundleExtension)",
                        isDirectory: true
                    )
                    try fm.moveItem(at: destination, to: backup)
                    backupURL = backup
                }
                do {
                    try fm.moveItem(at: stagedBundleURL, to: destination)
                } catch {
                    if let backupURL {
                        WeaveBoundaryDiagnostics.run(domain: .plugin, operation: "promote.rollbackRestoreBackup") {
                            try fm.moveItem(at: backupURL, to: destination)
                        }
                    }
                    throw error
                }
                return (destination, backupURL)
            } catch let err as ExternalPluginInstallError {
                throw err
            } catch {
                throw ExternalPluginInstallError.copyFailed(error.localizedDescription)
            }
        }
    }

    private func instantiatePlugin(at bundleURL: URL, manifest: PluginManifest) async throws -> any WeavePlugin {
        let allowed = await registry.allowedCapabilitiesByTier
        do {
            let plugin: any WeavePlugin
            switch manifest.tier {
            case .jscScript:
                plugin = try JSCSandboxedPlugin.load(
                    bundleURL: bundleURL,
                    currentKernelVersion: registry.kernelVersion,
                    allowedCapabilitiesByTier: allowed
                )
            case .extensionKit:
                plugin = try ExtensionKitHostPlugin.load(
                    bundleURL: bundleURL,
                    currentKernelVersion: registry.kernelVersion,
                    allowedCapabilitiesByTier: allowed
                )
            case .builtInCore:
                throw ExternalPluginInstallError.validationFailed([.reservedBuiltInTierRejected])
            }
            guard plugin.manifest == manifest else {
                throw ExternalPluginInstallError.loadFailed("manifest_changed_since_review")
            }
            return plugin
        } catch let err as ExternalPluginInstallError {
            throw err
        } catch {
            throw ExternalPluginInstallError.loadFailed(String(describing: error))
        }
    }

    private static func menuBarIconTemplateData(for plugin: any WeavePlugin, at bundleURL: URL) -> Data? {
        guard (plugin as? any MenuBarContributing)?.supportsMenuBarPin == true else { return nil }
        let directoryFD = open(bundleURL.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directoryFD >= 0 else { return nil }
        defer { Darwin.close(directoryFD) }

        let iconFD = openat(directoryFD, "icon-template.pdf", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard iconFD >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: iconFD, closeOnDealloc: true)
        var info = stat()
        let maxBytes = 256 * 1024
        guard fstat(iconFD, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_nlink == 1, info.st_size > 0, info.st_size <= maxBytes,
              let data = WeaveBoundaryDiagnostics.runOptional(
                domain: .plugin,
                operation: "menuBarIcon.readTemplatePDF",
                { try file.read(upToCount: maxBytes + 1) }
              ), data.count <= maxBytes,
              data.starts(with: "%PDF-".utf8) else { return nil }
        return data
    }

    private struct ManagedRootHandle {
        let fileDescriptor: Int32
        let url: URL
    }

    private func resolvedManagedRoot(
        rootURL: URL? = nil,
        createIfMissing: Bool
    ) throws -> URL? {
        guard let rootHandle = try openManagedRoot(rootURL: rootURL, createIfMissing: createIfMissing) else {
            return nil
        }
        defer { Darwin.close(rootHandle.fileDescriptor) }
        return rootHandle.url
    }

    private func openManagedRoot(
        rootURL: URL? = nil,
        createIfMissing: Bool
    ) throws -> ManagedRootHandle? {
        let configuredRoot: URL
        if let rootURL {
            configuredRoot = rootURL
        } else if case .persistent(let persistentRoot) = mode {
            configuredRoot = persistentRoot
        } else {
            return nil
        }
        guard configuredRoot.isFileURL else { return nil }

        var rootInfo = stat()
        if lstat(configuredRoot.path, &rootInfo) != 0 {
            guard errno == ENOENT else {
                throw ExternalPluginInstallError.loadFailed("managed_plugin_root_unreadable")
            }
            guard createIfMissing else { return nil }
            try FileManager.default.createDirectory(
                at: configuredRoot,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            guard lstat(configuredRoot.path, &rootInfo) == 0 else {
                throw ExternalPluginInstallError.loadFailed("managed_plugin_root_unreadable")
            }
        }
        if (rootInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFLNK) {
            throw ExternalPluginInstallError.loadFailed("managed_plugin_root_symlink_rejected")
        }
        guard (rootInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else {
            throw ExternalPluginInstallError.loadFailed("managed_plugin_root_must_be_directory")
        }

        let directoryFD = open(configuredRoot.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directoryFD >= 0 else {
            throw ExternalPluginInstallError.loadFailed("managed_plugin_root_symlink_rejected")
        }
        var openedInfo = stat()
        guard fstat(directoryFD, &openedInfo) == 0,
              (openedInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              openedInfo.st_uid == geteuid(),
              openedInfo.st_dev == rootInfo.st_dev,
              openedInfo.st_ino == rootInfo.st_ino else {
            Darwin.close(directoryFD)
            throw ExternalPluginInstallError.loadFailed("managed_plugin_root_not_owned")
        }

        guard let resolvedPath = realpath(configuredRoot.path, nil) else {
            Darwin.close(directoryFD)
            throw ExternalPluginInstallError.loadFailed("managed_plugin_root_unreadable")
        }
        defer { free(resolvedPath) }
        let canonicalPath = String(cString: resolvedPath)
        var canonicalInfo = stat()
        guard lstat(canonicalPath, &canonicalInfo) == 0,
              (canonicalInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              canonicalInfo.st_uid == openedInfo.st_uid,
              canonicalInfo.st_dev == openedInfo.st_dev,
              canonicalInfo.st_ino == openedInfo.st_ino else {
            Darwin.close(directoryFD)
            throw ExternalPluginInstallError.loadFailed("managed_plugin_root_changed")
        }
        return ManagedRootHandle(
            fileDescriptor: directoryFD,
            url: URL(fileURLWithPath: canonicalPath, isDirectory: true)
        )
    }

    private static func removeManagedDirectory(named name: String, parentFD: Int32) throws {
        var initialInfo = stat()
        if fstatat(parentFD, name, &initialInfo, AT_SYMLINK_NOFOLLOW) != 0 {
            if errno == ENOENT { return }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard (initialInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else {
            throw ExternalPluginInstallError.loadFailed("installed_bundle_is_not_managed_directory")
        }

        let directoryFD = openat(parentFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directoryFD >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        defer { Darwin.close(directoryFD) }

        var openedInfo = stat()
        guard fstat(directoryFD, &openedInfo) == 0,
              openedInfo.st_dev == initialInfo.st_dev,
              openedInfo.st_ino == initialInfo.st_ino else {
            throw ExternalPluginInstallError.loadFailed("installed_bundle_changed")
        }

        for child in try listDirectoryEntries(directoryFD) {
            var childInfo = stat()
            if fstatat(directoryFD, child, &childInfo, AT_SYMLINK_NOFOLLOW) != 0 {
                if errno == ENOENT { continue }
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            if (childInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) {
                try removeManagedDirectory(named: child, parentFD: directoryFD)
            } else {
                var currentInfo = stat()
                guard fstatat(directoryFD, child, &currentInfo, AT_SYMLINK_NOFOLLOW) == 0,
                      currentInfo.st_dev == childInfo.st_dev,
                      currentInfo.st_ino == childInfo.st_ino else {
                    throw ExternalPluginInstallError.loadFailed("installed_bundle_changed")
                }
                guard unlinkat(directoryFD, child, 0) == 0 else {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
            }
        }

        var currentInfo = stat()
        guard fstatat(parentFD, name, &currentInfo, AT_SYMLINK_NOFOLLOW) == 0,
              currentInfo.st_dev == openedInfo.st_dev,
              currentInfo.st_ino == openedInfo.st_ino else {
            throw ExternalPluginInstallError.loadFailed("installed_bundle_changed")
        }
        guard unlinkat(parentFD, name, AT_REMOVEDIR) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    private static func listDirectoryEntries(_ directoryFD: Int32) throws -> [String] {
        let duplicatedFD = openat(directoryFD, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard duplicatedFD >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard let directory = fdopendir(duplicatedFD) else {
            Darwin.close(duplicatedFD)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        defer { closedir(directory) }

        var names: [String] = []
        errno = 0
        while let entry = readdir(directory) {
            let name = withUnsafePointer(to: entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { cString in
                    String(cString: cString)
                }
            }
            if name != "." && name != ".." {
                names.append(name)
            }
        }
        guard errno == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return names.sorted()
    }
}
