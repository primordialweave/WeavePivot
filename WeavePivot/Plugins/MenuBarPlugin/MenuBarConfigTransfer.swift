import Foundation

/// Errors thrown when exporting or importing 敛星 JSON configuration snapshots (`MB-P4-01`).
public enum MenuBarConfigTransferError: Error, Sendable, Equatable {
    case payloadTooLarge(maxBytes: Int)
    case invalidJSON
    case unsupportedSchemaVersion(Int)
    case invalidBundleIdentifier(String)
}

/// Summary returned after safely importing a 敛星 JSON configuration snapshot (`MB-P4-01`).
public struct MenuBarConfigImportReport: Sendable, Equatable {
    public let schemaVersion: Int
    public let restoredTieredAppCount: Int
    public let restoredPinnedCount: Int
    public let filteredProtectedBundleCount: Int

    public init(
        schemaVersion: Int,
        restoredTieredAppCount: Int,
        restoredPinnedCount: Int,
        filteredProtectedBundleCount: Int
    ) {
        self.schemaVersion = schemaVersion
        self.restoredTieredAppCount = restoredTieredAppCount
        self.restoredPinnedCount = restoredPinnedCount
        self.filteredProtectedBundleCount = filteredProtectedBundleCount
    }
}

/// Portable, versioned JSON snapshot for 敛星 (`MB-P4-01`).
///
/// Security invariant: privilege-sensitive and event-monitor switches
/// (`systemBarHidingEnabled`, `enginePreference`, `hoverRevealPopoverEnabled`,
/// `menuBarScrollRevealEnabled`) are deliberately excluded so importing a file
/// never escalates permissions or silently enables hiding / global monitors.
public struct MenuBarConfigurationSnapshot: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public static let maxImportBytes = 512 * 1024

    public let schemaVersion: Int
    public let exportedAt: String
    public let hiddenBundleIDs: [String]
    public let alwaysHiddenBundleIDs: [String]
    public let pinnedVisibleBundleIDs: [String]
    public let knownAppNames: [String: String]
    public let pinnedBundleIDs: [String]
    public let pinnedOrder: [String]
    public let autoHidePolicy: MenuBarAutoHidePolicy
    public let autoRehidePolicy: MenuBarAutoRehidePolicy
    public let wideDisplayPolicy: MenuBarWideDisplayPolicy
    public let wideDisplayHiddenBundleIDs: [String]
    public let mistShieldPolicy: MenuBarMistShieldPolicy
    public let mistShieldHiddenBundleIDs: [String]
    public let scenarioLinkageEnabled: Bool
    public let scenarioBindings: [String: MenuBarScenarioProfileBinding]
    public let batteryRevealEnabled: Bool
    public let batteryVisibleBundleIDs: [String]
    public let deckDisplayMode: MenuBarDeckDisplayMode

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        exportedAt: String,
        hiddenBundleIDs: [String],
        alwaysHiddenBundleIDs: [String],
        pinnedVisibleBundleIDs: [String],
        knownAppNames: [String: String],
        pinnedBundleIDs: [String],
        pinnedOrder: [String],
        autoHidePolicy: MenuBarAutoHidePolicy,
        autoRehidePolicy: MenuBarAutoRehidePolicy,
        wideDisplayPolicy: MenuBarWideDisplayPolicy,
        wideDisplayHiddenBundleIDs: [String],
        mistShieldPolicy: MenuBarMistShieldPolicy,
        mistShieldHiddenBundleIDs: [String],
        scenarioLinkageEnabled: Bool,
        scenarioBindings: [String: MenuBarScenarioProfileBinding],
        batteryRevealEnabled: Bool,
        batteryVisibleBundleIDs: [String],
        deckDisplayMode: MenuBarDeckDisplayMode
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.hiddenBundleIDs = hiddenBundleIDs
        self.alwaysHiddenBundleIDs = alwaysHiddenBundleIDs
        self.pinnedVisibleBundleIDs = pinnedVisibleBundleIDs
        self.knownAppNames = knownAppNames
        self.pinnedBundleIDs = pinnedBundleIDs
        self.pinnedOrder = pinnedOrder
        self.autoHidePolicy = autoHidePolicy
        self.autoRehidePolicy = autoRehidePolicy
        self.wideDisplayPolicy = wideDisplayPolicy
        self.wideDisplayHiddenBundleIDs = wideDisplayHiddenBundleIDs
        self.mistShieldPolicy = mistShieldPolicy
        self.mistShieldHiddenBundleIDs = mistShieldHiddenBundleIDs
        self.scenarioLinkageEnabled = scenarioLinkageEnabled
        self.scenarioBindings = scenarioBindings
        self.batteryRevealEnabled = batteryRevealEnabled
        self.batteryVisibleBundleIDs = batteryVisibleBundleIDs
        self.deckDisplayMode = deckDisplayMode
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case exportedAt
        case hiddenBundleIDs
        case alwaysHiddenBundleIDs
        case pinnedVisibleBundleIDs
        case knownAppNames
        case pinnedBundleIDs
        case pinnedOrder
        case autoHidePolicy
        case autoRehidePolicy
        case wideDisplayPolicy
        case wideDisplayHiddenBundleIDs
        case mistShieldPolicy
        case mistShieldHiddenBundleIDs
        case scenarioLinkageEnabled
        case scenarioBindings
        case batteryRevealEnabled
        case batteryVisibleBundleIDs
        case deckDisplayMode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        self.exportedAt = try container.decodeIfPresent(String.self, forKey: .exportedAt) ?? ""
        self.hiddenBundleIDs = try container.decodeIfPresent([String].self, forKey: .hiddenBundleIDs) ?? []
        self.alwaysHiddenBundleIDs = try container.decodeIfPresent([String].self, forKey: .alwaysHiddenBundleIDs) ?? []
        self.pinnedVisibleBundleIDs = try container.decodeIfPresent([String].self, forKey: .pinnedVisibleBundleIDs) ?? []
        self.knownAppNames = try container.decodeIfPresent([String: String].self, forKey: .knownAppNames) ?? [:]
        self.pinnedBundleIDs = try container.decodeIfPresent([String].self, forKey: .pinnedBundleIDs) ?? []
        self.pinnedOrder = try container.decodeIfPresent([String].self, forKey: .pinnedOrder) ?? []
        self.autoHidePolicy = try container.decodeIfPresent(MenuBarAutoHidePolicy.self, forKey: .autoHidePolicy) ?? .off
        self.autoRehidePolicy = try container.decodeIfPresent(MenuBarAutoRehidePolicy.self, forKey: .autoRehidePolicy) ?? .after3Seconds
        self.wideDisplayPolicy = try container.decodeIfPresent(MenuBarWideDisplayPolicy.self, forKey: .wideDisplayPolicy) ?? .followDefault
        self.wideDisplayHiddenBundleIDs = try container.decodeIfPresent([String].self, forKey: .wideDisplayHiddenBundleIDs) ?? []
        self.mistShieldPolicy = try container.decodeIfPresent(MenuBarMistShieldPolicy.self, forKey: .mistShieldPolicy) ?? .hideAllThirdParty
        self.mistShieldHiddenBundleIDs = try container.decodeIfPresent([String].self, forKey: .mistShieldHiddenBundleIDs) ?? []
        self.scenarioLinkageEnabled = try container.decodeIfPresent(Bool.self, forKey: .scenarioLinkageEnabled) ?? true
        self.scenarioBindings = try container.decodeIfPresent([String: MenuBarScenarioProfileBinding].self, forKey: .scenarioBindings) ?? [:]
        self.batteryRevealEnabled = try container.decodeIfPresent(Bool.self, forKey: .batteryRevealEnabled) ?? false
        self.batteryVisibleBundleIDs = try container.decodeIfPresent([String].self, forKey: .batteryVisibleBundleIDs) ?? []
        self.deckDisplayMode = try container.decodeIfPresent(MenuBarDeckDisplayMode.self, forKey: .deckDisplayMode) ?? .detailedList
    }
}

/// Pure JSON configuration serializer & strict validator for 敛星 (`MB-P4-01`, `TC-MB-401`).
public enum MenuBarConfigTransfer {
    private static let knownSelfBundleIDs: Set<String> = [
        "com.willxue.pw.weavepivot",
        "com.primordialweave.WeavePivot",
        "com.primordialweave.weavepivot"
    ]

    /// Strict reverse-DNS bundle identifier validator.
    /// Rejects whitespace, path separators, traversal sequences (`..`), control chars, and non-ASCII bytes.
    public static func isValidBundleIdentifier(_ raw: String) -> Bool {
        guard !raw.isEmpty, raw.utf8.count <= 255 else { return false }
        guard !raw.hasPrefix("."), !raw.hasSuffix(".") else { return false }
        var hasDot = false
        var previousWasDot = false
        for byte in raw.utf8 {
            if byte == 0x2E { // '.'
                if previousWasDot { return false }
                hasDot = true
                previousWasDot = true
                continue
            }
            previousWasDot = false
            let isUpper = (byte >= 0x41 && byte <= 0x5A)
            let isLower = (byte >= 0x61 && byte <= 0x7A)
            let isDigit = (byte >= 0x30 && byte <= 0x39)
            let isDashOrUnderscore = (byte == 0x2D || byte == 0x5F)
            if !(isUpper || isLower || isDigit || isDashOrUnderscore) {
                return false
            }
        }
        return hasDot
    }

    public static func isProtectedBundleIdentifier(_ bundleID: String, ownBundleID: String) -> Bool {
        let lower = bundleID.lowercased()
        if MenuBarAllowlist.isAppleProcess(bundleID) { return true }
        if !ownBundleID.isEmpty && lower == ownBundleID.lowercased() { return true }
        return knownSelfBundleIDs.contains(lower) || knownSelfBundleIDs.contains(bundleID)
    }

    /// Exports a clean, deterministic, versioned JSON snapshot from `state`.
    public static func exportJSONData(
        from state: MenuBarPersistedState,
        ownBundleID: String,
        exportedAt: Date = Date()
    ) throws -> Data {
        func sanitizedSorted(_ ids: Set<String>) -> [String] {
            ids.filter {
                isValidBundleIdentifier($0) && !isProtectedBundleIdentifier($0, ownBundleID: ownBundleID)
            }.sorted()
        }

        let hidden = sanitizedSorted(state.hiddenBundleIDs)
        let alwaysHidden = sanitizedSorted(state.alwaysHiddenBundleIDs)
        let pinnedVisible = sanitizedSorted(state.pinnedVisibleBundleIDs)
        let pinnedSet = Set(sanitizedSorted(state.pinnedBundleIDs))
        let pinnedOrder = MenuBarPersistedState.normalizedPinnedOrder(
            state.pinnedOrder.filter { pinnedSet.contains($0) },
            pinnedSet: pinnedSet
        )
        let wideHidden = sanitizedSorted(state.wideDisplayHiddenBundleIDs)
        let mistHidden = sanitizedSorted(state.mistShieldHiddenBundleIDs)
        let batteryVisible = sanitizedSorted(state.batteryVisibleBundleIDs)

        var sanitizedBindings: [String: MenuBarScenarioProfileBinding] = [:]
        for (scenarioID, binding) in state.scenarioBindings {
            let trimmedKey = scenarioID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedKey.isEmpty else { continue }
            sanitizedBindings[trimmedKey] = MenuBarScenarioProfileBinding(
                mode: binding.mode,
                customHiddenBundleIDs: Set(sanitizedSorted(binding.customHiddenBundleIDs))
            )
        }

        let referencedIDs = Set(hidden)
            .union(alwaysHidden)
            .union(pinnedVisible)
            .union(pinnedSet)
            .union(wideHidden)
            .union(mistHidden)
            .union(batteryVisible)
            .union(sanitizedBindings.values.flatMap(\.customHiddenBundleIDs))

        var sanitizedNames: [String: String] = [:]
        for (bundleID, name) in state.knownAppNames {
            guard referencedIDs.contains(bundleID),
                  isValidBundleIdentifier(bundleID),
                  !isProtectedBundleIdentifier(bundleID, ownBundleID: ownBundleID) else {
                continue
            }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                sanitizedNames[bundleID] = String(trimmed.prefix(120))
            }
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        let snapshot = MenuBarConfigurationSnapshot(
            schemaVersion: MenuBarConfigurationSnapshot.currentSchemaVersion,
            exportedAt: formatter.string(from: exportedAt),
            hiddenBundleIDs: hidden,
            alwaysHiddenBundleIDs: alwaysHidden,
            pinnedVisibleBundleIDs: pinnedVisible,
            knownAppNames: sanitizedNames,
            pinnedBundleIDs: pinnedSet.sorted(),
            pinnedOrder: pinnedOrder,
            autoHidePolicy: state.autoHidePolicy,
            autoRehidePolicy: state.autoRehidePolicy,
            wideDisplayPolicy: state.wideDisplayPolicy,
            wideDisplayHiddenBundleIDs: wideHidden,
            mistShieldPolicy: state.mistShieldPolicy,
            mistShieldHiddenBundleIDs: mistHidden,
            scenarioLinkageEnabled: state.scenarioLinkageEnabled,
            scenarioBindings: sanitizedBindings,
            batteryRevealEnabled: state.batteryRevealEnabled,
            batteryVisibleBundleIDs: batteryVisible,
            deckDisplayMode: state.deckDisplayMode
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(snapshot)
    }

    /// Validates and atomically merges an imported JSON snapshot into `existing`, returning a new state.
    /// Rejects malformed JSON, unsupported `schemaVersion`, or syntactically illegal bundle identifiers without
    /// modifying `existing`. Automatically strips `com.apple.*` and own bundle IDs and preserves all
    /// privilege-sensitive / monitor switches from `existing`.
    public static func importJSONData(
        _ data: Data,
        into existing: MenuBarPersistedState,
        ownBundleID: String
    ) throws -> (state: MenuBarPersistedState, report: MenuBarConfigImportReport) {
        guard data.count <= MenuBarConfigurationSnapshot.maxImportBytes else {
            throw MenuBarConfigTransferError.payloadTooLarge(maxBytes: MenuBarConfigurationSnapshot.maxImportBytes)
        }

        let decoder = JSONDecoder()

        struct VersionProbe: Decodable {
            let schemaVersion: Int
        }
        let versionProbe: VersionProbe
        do {
            versionProbe = try decoder.decode(VersionProbe.self, from: data)
        } catch {
            throw MenuBarConfigTransferError.invalidJSON
        }
        guard (1...MenuBarConfigurationSnapshot.currentSchemaVersion).contains(versionProbe.schemaVersion) else {
            throw MenuBarConfigTransferError.unsupportedSchemaVersion(versionProbe.schemaVersion)
        }

        let snapshot: MenuBarConfigurationSnapshot
        do {
            snapshot = try decoder.decode(MenuBarConfigurationSnapshot.self, from: data)
        } catch {
            throw MenuBarConfigTransferError.invalidJSON
        }

        var filteredProtectedIDs = Set<String>()

        func validateAndFilter(_ ids: [String]) throws -> Set<String> {
            var accepted = Set<String>()
            for id in ids {
                guard isValidBundleIdentifier(id) else {
                    throw MenuBarConfigTransferError.invalidBundleIdentifier(id)
                }
                if isProtectedBundleIdentifier(id, ownBundleID: ownBundleID) {
                    filteredProtectedIDs.insert(id)
                    continue
                }
                accepted.insert(id)
            }
            return accepted
        }

        let alwaysHidden = try validateAndFilter(snapshot.alwaysHiddenBundleIDs)
        let collected = try validateAndFilter(snapshot.hiddenBundleIDs).subtracting(alwaysHidden)
        let pinnedVisible = try validateAndFilter(snapshot.pinnedVisibleBundleIDs)
            .subtracting(alwaysHidden)
            .subtracting(collected)

        let pinnedSet = try validateAndFilter(snapshot.pinnedBundleIDs)
        var filteredPinnedOrder: [String] = []
        for id in snapshot.pinnedOrder {
            guard isValidBundleIdentifier(id) else {
                throw MenuBarConfigTransferError.invalidBundleIdentifier(id)
            }
            if isProtectedBundleIdentifier(id, ownBundleID: ownBundleID) {
                filteredProtectedIDs.insert(id)
                continue
            }
            if pinnedSet.contains(id) && !filteredPinnedOrder.contains(id) {
                filteredPinnedOrder.append(id)
            }
        }
        let normalizedOrder = MenuBarPersistedState.normalizedPinnedOrder(filteredPinnedOrder, pinnedSet: pinnedSet)

        let wideHidden = try validateAndFilter(snapshot.wideDisplayHiddenBundleIDs)
        let mistHidden = try validateAndFilter(snapshot.mistShieldHiddenBundleIDs)
        let batteryVisible = try validateAndFilter(snapshot.batteryVisibleBundleIDs)

        var validatedBindings: [String: MenuBarScenarioProfileBinding] = [:]
        for (scenarioID, binding) in snapshot.scenarioBindings {
            let trimmedKey = scenarioID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedKey.isEmpty, trimmedKey.utf8.count <= 128 else {
                throw MenuBarConfigTransferError.invalidJSON
            }
            let filteredCustom = try validateAndFilter(Array(binding.customHiddenBundleIDs))
            validatedBindings[trimmedKey] = MenuBarScenarioProfileBinding(
                mode: binding.mode,
                customHiddenBundleIDs: filteredCustom
            )
        }

        var validatedNames = existing.knownAppNames.filter {
            isValidBundleIdentifier($0.key) && !isProtectedBundleIdentifier($0.key, ownBundleID: ownBundleID)
        }
        for (bundleID, name) in snapshot.knownAppNames {
            guard isValidBundleIdentifier(bundleID) else {
                throw MenuBarConfigTransferError.invalidBundleIdentifier(bundleID)
            }
            if isProtectedBundleIdentifier(bundleID, ownBundleID: ownBundleID) {
                filteredProtectedIDs.insert(bundleID)
                continue
            }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                validatedNames[bundleID] = String(trimmed.prefix(120))
            }
        }

        let importedAllBundleIDs = alwaysHidden
            .union(collected)
            .union(pinnedVisible)
            .union(pinnedSet)
            .union(wideHidden)
            .union(mistHidden)
            .union(batteryVisible)
            .union(validatedBindings.values.flatMap(\.customHiddenBundleIDs))

        let mergedKnown = existing.knownBundleIDs
            .filter { isValidBundleIdentifier($0) && !isProtectedBundleIdentifier($0, ownBundleID: ownBundleID) }
            .union(importedAllBundleIDs)

        // Preserve privilege-sensitive & monitor switches from `existing` (never escalated by import).
        let updated = MenuBarPersistedState(
            hiddenBundleIDs: collected,
            knownBundleIDs: mergedKnown,
            knownAppNames: validatedNames,
            pinnedBundleIDs: pinnedSet,
            systemBarHidingEnabled: existing.systemBarHidingEnabled,
            autoHideNewApps: snapshot.autoHidePolicy != .off,
            enginePreference: existing.enginePreference,
            alwaysHiddenBundleIDs: alwaysHidden,
            pinnedVisibleBundleIDs: pinnedVisible,
            pinnedOrder: normalizedOrder,
            autoRehidePolicy: snapshot.autoRehidePolicy,
            wideDisplayPolicy: snapshot.wideDisplayPolicy,
            wideDisplayHiddenBundleIDs: wideHidden,
            mistShieldPolicy: snapshot.mistShieldPolicy,
            mistShieldHiddenBundleIDs: mistHidden,
            scenarioLinkageEnabled: snapshot.scenarioLinkageEnabled,
            scenarioBindings: validatedBindings,
            autoHidePolicy: snapshot.autoHidePolicy,
            batteryRevealEnabled: snapshot.batteryRevealEnabled,
            batteryVisibleBundleIDs: batteryVisible,
            deckDisplayMode: snapshot.deckDisplayMode,
            hoverRevealPopoverEnabled: existing.hoverRevealPopoverEnabled,
            menuBarScrollRevealEnabled: existing.menuBarScrollRevealEnabled,
            showSystemIndicatorsGuide: existing.showSystemIndicatorsGuide,
            nativeSwitchOriginalAllowedByBundleID: existing.nativeSwitchOriginalAllowedByBundleID
        )

        let report = MenuBarConfigImportReport(
            schemaVersion: snapshot.schemaVersion,
            restoredTieredAppCount: alwaysHidden.union(collected).union(pinnedVisible).count,
            restoredPinnedCount: pinnedSet.count,
            filteredProtectedBundleCount: filteredProtectedIDs.count
        )
        return (updated, report)
    }
}
