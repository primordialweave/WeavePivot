import AppKit
import Foundation
import os
import WeavePluginKit
import WeaveKernelCore

/// Errors emitted by the macOS 27+ pure-public Control Center native switch engine (`ADR-037`).
public enum MenuBarNativeSwitchError: Error, LocalizedError, Equatable, Sendable {
    case authorizationRequired
    case invalidBookmark
    case preferencesUnreadable(String)
    case trackedApplicationsMissing
    case malformedTrackedApplicationsPayload
    case commandTimedOut
    case commandFailed(status: Int32, detail: String)

    public var errorDescription: String? {
        switch self {
        case .authorizationRequired:
            "Control Center container authorization is required"
        case .invalidBookmark:
            "Control Center container security-scoped bookmark could not be resolved"
        case .preferencesUnreadable(let detail):
            "Control Center preferences could not be read: \(detail)"
        case .trackedApplicationsMissing:
            "trackedApplications key is absent from Control Center preferences"
        case .malformedTrackedApplicationsPayload:
            "trackedApplications binary plist payload has an unexpected layout"
        case .commandTimedOut:
            "/usr/bin/defaults timed out while accessing Control Center preferences"
        case .commandFailed(let status, let detail):
            "/usr/bin/defaults exited with status \(status): \(detail)"
        }
    }
}

/// Summary returned after reconciling 敛星's desired hidden apps against macOS native switches (`ADR-037`).
public struct MenuBarNativeSwitchApplyReport: Sendable, Equatable {
    /// Canonical tracked bundle IDs whose `isAllowed` boolean or `menuItemLocations` actually changed.
    public let changedBundleIDs: Set<String>
    /// Canonical tracked bundle IDs whose `menuItemLocations` array was repaired to include a matched bundle ID.
    public let repairedMenuItemLocationBundleIDs: Set<String>
    /// Bundle IDs requested to be hidden that were not yet tracked by macOS Control Center.
    public let untrackedBundleIDs: Set<String>
    /// Updated persisted baseline mapping each currently suppressed canonical bundle ID to its pre-WeavePivot `isAllowed` value.
    public let updatedBaseline: [String: Bool]
    /// Number of canonical apps currently suppressed by WeavePivot (`updatedBaseline.count`).
    public var activeSuppressedCount: Int {
        updatedBaseline.count
    }

    public init(
        changedBundleIDs: Set<String>,
        repairedMenuItemLocationBundleIDs: Set<String> = [],
        untrackedBundleIDs: Set<String>,
        updatedBaseline: [String: Bool]
    ) {
        self.changedBundleIDs = changedBundleIDs
        self.repairedMenuItemLocationBundleIDs = repairedMenuItemLocationBundleIDs
        self.untrackedBundleIDs = untrackedBundleIDs
        self.updatedBaseline = updatedBaseline
    }
}

/// Decoded read-only entry from `group.com.apple.controlcenter`'s `trackedApplications` payload.
public struct MenuBarTrackedApplicationEntry: Sendable, Equatable {
    public let pairIndex: Int
    public let bundleID: String?
    public let menuItemBundleIDs: Set<String>
    public let isAllowed: Bool

    public init(
        pairIndex: Int,
        bundleID: String?,
        menuItemBundleIDs: Set<String> = [],
        isAllowed: Bool
    ) {
        self.pairIndex = pairIndex
        self.bundleID = bundleID
        self.menuItemBundleIDs = menuItemBundleIDs
        self.isAllowed = isAllowed
    }
}

/// Result of reconciling desired hidden bundle IDs and persisted baseline against a `trackedApplications` payload.
public struct MenuBarTrackedApplicationsReconcileResult: Sendable, Equatable {
    public let updatedPlistData: Data
    public let changedBundleIDs: Set<String>
    public let repairedMenuItemLocationBundleIDs: Set<String>
    public let untrackedBundleIDs: Set<String>
    public let updatedBaseline: [String: Bool]
    public let addedLocations: [String: Set<String>]
    public let originalLocationCounts: [String: [String: Int]]
    public let matchedEntryCount: Int

    public init(
        updatedPlistData: Data,
        changedBundleIDs: Set<String>,
        repairedMenuItemLocationBundleIDs: Set<String>,
        untrackedBundleIDs: Set<String>,
        updatedBaseline: [String: Bool],
        addedLocations: [String: Set<String>] = [:],
        originalLocationCounts: [String: [String: Int]] = [:],
        matchedEntryCount: Int
    ) {
        self.updatedPlistData = updatedPlistData
        self.changedBundleIDs = changedBundleIDs
        self.repairedMenuItemLocationBundleIDs = repairedMenuItemLocationBundleIDs
        self.untrackedBundleIDs = untrackedBundleIDs
        self.updatedBaseline = updatedBaseline
        self.addedLocations = addedLocations
        self.originalLocationCounts = originalLocationCounts
        self.matchedEntryCount = matchedEntryCount
    }
}

/// Pure, zero-I/O codec for macOS 27+ `group.com.apple.controlcenter.plist` → `trackedApplications` (`ADR-037`).
///
/// Format empirically verified on macOS 27.2.1 (`Build 26B131`):
/// - Top-level plist is a dictionary containing `trackedApplications: Data` alongside sibling keys
///   such as `remoteLiveActivityApplications`.
/// - `trackedApplications` is a binary plist produced by Swift `PropertyListEncoder` encoding
///   `Dictionary<AppKey, AppState>` as an alternating flat array `[key0, val0, key1, val1, ...]`.
/// - `key` is either `["bundle": ["_0": "<bundleID>"]]` or `["adhocBinary": ["_0": ["relative": "file:///..."]]]`.
/// - `val` is a dictionary containing `"isAllowed": Bool` plus `"location"`, `"menuItemLocations"`, etc.
///
/// Every patch operation is strictly surgical: unknown sibling keys, `adhocBinary` entries, and unknown
/// fields inside `val` are preserved verbatim, and protected bundle IDs (`ownBundleID` and `com.apple.*`)
/// are never permitted to be set to `isAllowed = false`.
public enum MenuBarTrackedApplicationsCodec {
    public static let containerName = "group.com.apple.controlcenter"
    public static let preferencesRelativePath = "Library/Preferences/group.com.apple.controlcenter.plist"
    public static let preferencesDomainRelativePath = "Library/Preferences/group.com.apple.controlcenter"
    public static let trackedApplicationsKey = "trackedApplications"

    /// Canonical container URL under the current user's Library:
    /// `~/Library/Group Containers/group.com.apple.controlcenter`.
    public static func defaultContainerURL(
        homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        homeDirectoryURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Group Containers", isDirectory: true)
            .appendingPathComponent(containerName, isDirectory: true)
            .standardizedFileURL
    }

    /// Decodes all entries from a `trackedApplications` binary plist payload.
    public static func decodeEntries(from payload: Data) throws -> [MenuBarTrackedApplicationEntry] {
        let obj = try PropertyListSerialization.propertyList(from: payload, options: [], format: nil)
        guard let flat = obj as? [Any], flat.count.isMultiple(of: 2) else {
            throw MenuBarNativeSwitchError.malformedTrackedApplicationsPayload
        }

        var entries: [MenuBarTrackedApplicationEntry] = []
        entries.reserveCapacity(flat.count / 2)

        var idx = 0
        while idx + 1 < flat.count {
            let keyDict = flat[idx] as? [String: Any]
            let valDict = flat[idx + 1] as? [String: Any]
            let bundleID = extractBundleID(from: keyDict)
            let menuItemBundleIDs = valDict.map(extractMenuItemBundleIDs(from:)) ?? []
            let isAllowed = (valDict?["isAllowed"] as? Bool) ?? true
            entries.append(
                MenuBarTrackedApplicationEntry(
                    pairIndex: idx / 2,
                    bundleID: bundleID,
                    menuItemBundleIDs: menuItemBundleIDs,
                    isAllowed: isAllowed
                )
            )
            idx += 2
        }
        return entries
    }

    /// Walks up from an embedded helper/LoginItem bundle URL (e.g.
    /// `Foo.app/Contents/Library/LoginItems/FooMonitor.app`) to its enclosing `.app` bundle URL, if any.
    public static func enclosingAppBundleURL(for bundleURL: URL) -> URL? {
        var cursor = bundleURL.standardizedFileURL.deletingLastPathComponent()
        for _ in 0..<8 {
            if cursor.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
                return cursor
            }
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path {
                break
            }
            cursor = parent
        }
        return nil
    }

    /// Resolves embedded LoginItem/Helper bundle IDs among currently running apps to their enclosing parent `.app`
    /// bundle ID using public `NSWorkspace` + `Bundle` APIs.
    @MainActor
    public static func runningEmbeddedParentBundleIDs() -> [String: String] {
        var mapping: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications {
            guard let childID = app.bundleIdentifier,
                  !childID.isEmpty,
                  let childURL = app.bundleURL,
                  let parentURL = enclosingAppBundleURL(for: childURL),
                  let parentID = Bundle(url: parentURL)?.bundleIdentifier,
                  !parentID.isEmpty,
                  parentID != childID
            else {
                continue
            }
            mapping[childID] = parentID
        }
        return mapping
    }

    /// Reconciles desired hidden bundle IDs and persisted canonical baseline against the full
    /// `group.com.apple.controlcenter.plist` (`ADR-037`).
    ///
    /// Handles three macOS 27 `MenuBarAgent` invariants empirically verified on `Build 26B131`:
    /// 1. Embedded LoginItems/Helpers (e.g. `LemonMonitor` under `Tencent Lemon`) are stored under the parent
    ///    `.app`'s top-level bundle key with the child in `menuItemLocations` (or matched via `parentBundleIDByChild`).
    /// 2. `MenuBarAgent`'s live preference-change callback only matches live status items whose location is in
    ///    `trackedApp.menuItemLocations` (never checking `trackedApp.location` directly). When suppressing an entry
    ///    whose `menuItemLocations` array omits a matched bundle ID, this method appends the missing bundle location
    ///    while preserving every existing element verbatim so live hiding takes effect immediately.
    /// 3. Baseline restoration is keyed by canonical top-level bundle ID so multi-child shared parents stay hidden
    ///    until all hidden children are released and then restore losslessly.
    public static func reconcilePreferencesPlist(
        _ plistData: Data,
        desiredHidden: Set<String>,
        managedBaseline: [String: Bool],
        ownBundleID: String,
        parentBundleIDByChild: [String: String] = [:],
        addedLocations: [String: Set<String>] = [:],
        originalLocationCounts: [String: [String: Int]] = [:]
    ) throws -> MenuBarTrackedApplicationsReconcileResult {
        let topObj = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)
        guard var topDict = topObj as? [String: Any] else {
            throw MenuBarNativeSwitchError.preferencesUnreadable("top-level plist is not a dictionary")
        }
        guard let trackedData = topDict[trackedApplicationsKey] as? Data else {
            throw MenuBarNativeSwitchError.trackedApplicationsMissing
        }

        let inner = try reconcileTrackedApplications(
            trackedData,
            desiredHidden: desiredHidden,
            managedBaseline: managedBaseline,
            ownBundleID: ownBundleID,
            parentBundleIDByChild: parentBundleIDByChild,
            addedLocations: addedLocations,
            originalLocationCounts: originalLocationCounts
        )

        guard !inner.changedBundleIDs.isEmpty else {
            return MenuBarTrackedApplicationsReconcileResult(
                updatedPlistData: plistData,
                changedBundleIDs: [],
                repairedMenuItemLocationBundleIDs: [],
                untrackedBundleIDs: inner.untrackedBundleIDs,
                updatedBaseline: inner.updatedBaseline,
                addedLocations: inner.addedLocations,
                originalLocationCounts: inner.originalLocationCounts,
                matchedEntryCount: inner.matchedEntryCount
            )
        }

        topDict[trackedApplicationsKey] = inner.updatedPlistData
        let updatedTopPlist = try PropertyListSerialization.data(
            fromPropertyList: topDict,
            format: .binary,
            options: 0
        )
        return MenuBarTrackedApplicationsReconcileResult(
            updatedPlistData: updatedTopPlist,
            changedBundleIDs: inner.changedBundleIDs,
            repairedMenuItemLocationBundleIDs: inner.repairedMenuItemLocationBundleIDs,
            untrackedBundleIDs: inner.untrackedBundleIDs,
            updatedBaseline: inner.updatedBaseline,
            addedLocations: inner.addedLocations,
            originalLocationCounts: inner.originalLocationCounts,
            matchedEntryCount: inner.matchedEntryCount
        )
    }

    /// Reconciles desired hidden bundle IDs and persisted baseline against a raw `trackedApplications` payload.
    public static func reconcileTrackedApplications(
        _ payload: Data,
        desiredHidden: Set<String>,
        managedBaseline: [String: Bool],
        ownBundleID: String,
        parentBundleIDByChild: [String: String] = [:],
        addedLocations: [String: Set<String>] = [:],
        originalLocationCounts: [String: [String: Int]] = [:]
    ) throws -> MenuBarTrackedApplicationsReconcileResult {
        let obj = try PropertyListSerialization.propertyList(from: payload, options: [], format: nil)
        guard var flat = obj as? [Any], flat.count.isMultiple(of: 2) else {
            throw MenuBarNativeSwitchError.malformedTrackedApplicationsPayload
        }

        let ownLowercased = ownBundleID.lowercased()
        let desiredByLowercased: [String: String] = Dictionary(
            desiredHidden
                .filter { bundleID in
                    !bundleID.isEmpty
                        && bundleID.lowercased() != ownLowercased
                        && !MenuBarAllowlist.isAppleProcess(bundleID)
                }
                .sorted()
                .map { ($0.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let sanitizedDesired = Set(desiredByLowercased.values)

        let parentByChildLowercased: [String: String] = Dictionary(
            parentBundleIDByChild.map { ($0.key.lowercased(), $0.value) },
            uniquingKeysWith: { first, _ in first }
        )
        var desiredChildrenByParentLowercased: [String: Set<String>] = [:]
        for childID in sanitizedDesired {
            if let parentID = parentByChildLowercased[childID.lowercased()],
               !parentID.isEmpty,
               parentID.lowercased() != ownLowercased,
               !MenuBarAllowlist.isAppleProcess(parentID)
            {
                desiredChildrenByParentLowercased[parentID.lowercased(), default: []].insert(childID)
            }
        }

        var updatedBaseline = managedBaseline
        var additions = addedLocations
        var originalCounts = originalLocationCounts
        var changedBundleIDs: Set<String> = []
        var repairedMenuItemLocationBundleIDs: Set<String> = []
        var matchedDesiredIDs: Set<String> = []
        var seenCanonicalIDs: Set<String> = []
        var matchedEntryCount = 0

        var idx = 0
        while idx + 1 < flat.count {
            if let keyDict = flat[idx] as? [String: Any],
               let canonicalID = extractBundleID(from: keyDict),
               var valDict = flat[idx + 1] as? [String: Any]
            {
                seenCanonicalIDs.insert(canonicalID)
                let existingMenuItemIDs = extractMenuItemBundleIDs(from: valDict)
                let existingMenuItemLowercased = Set(existingMenuItemIDs.map { $0.lowercased() })
                let isProtected = canonicalID.lowercased() == ownLowercased
                    || MenuBarAllowlist.isAppleProcess(canonicalID)
                    || existingMenuItemLowercased.contains(ownLowercased)

                var matchedDesiredForEntry: Set<String> = []
                if !isProtected {
                    if let exact = desiredByLowercased[canonicalID.lowercased()] {
                        matchedDesiredForEntry.insert(exact)
                    }
                    for menuID in existingMenuItemIDs {
                        if let exact = desiredByLowercased[menuID.lowercased()] {
                            matchedDesiredForEntry.insert(exact)
                        }
                    }
                    if let childIDs = desiredChildrenByParentLowercased[canonicalID.lowercased()] {
                        matchedDesiredForEntry.formUnion(childIDs)
                    }
                }

                let currentAllowed = (valDict["isAllowed"] as? Bool) ?? true

                if !matchedDesiredForEntry.isEmpty {
                    matchedEntryCount += 1
                    matchedDesiredIDs.formUnion(matchedDesiredForEntry)
                    if updatedBaseline[canonicalID] == nil {
                        updatedBaseline[canonicalID] = currentAllowed
                    }

                    var entryMutated = false
                    if currentAllowed != false {
                        valDict["isAllowed"] = false
                        entryMutated = true
                    }
                    if ensureMenuItemLocations(&valDict, includes: matchedDesiredForEntry) {
                        let addedIDs = Set(matchedDesiredForEntry.filter {
                            !existingMenuItemLowercased.contains($0.lowercased())
                        })
                        additions[canonicalID, default: []].formUnion(addedIDs)
                        let locations = (valDict["menuItemLocations"] as? [Any]) ?? []
                        for id in addedIDs {
                            let canonicalEntry = ["bundle": ["_0": id]]
                            let count = locations.filter { ($0 as? NSDictionary)?.isEqual(to: canonicalEntry) == true }.count
                            originalCounts[canonicalID, default: [:]][id] = max(0, count - 1)
                        }
                        repairedMenuItemLocationBundleIDs.insert(canonicalID)
                        entryMutated = true
                    }
                    if entryMutated {
                        flat[idx + 1] = valDict
                        changedBundleIDs.insert(canonicalID)
                    }
                } else if let originalAllowed = managedBaseline[canonicalID] {
                    var mutated = false
                    if let added = additions.removeValue(forKey: canonicalID),
                       var locations = valDict["menuItemLocations"] as? [Any] {
                        let priorCounts = originalCounts.removeValue(forKey: canonicalID) ?? [:]
                        for id in added {
                            // Remove only identical entries beyond the user's pre-existing count.
                            let canonicalEntry = ["bundle": ["_0": id]]
                            let originalCount = priorCounts[id, default: 0]
                            if locations.filter({ ($0 as? NSDictionary)?.isEqual(to: canonicalEntry) == true }).count > originalCount,
                               let index = locations.lastIndex(where: {
                                   ($0 as? NSDictionary)?.isEqual(to: canonicalEntry) == true
                               }) {
                                locations.remove(at: index)
                                mutated = true
                            }
                        }
                        valDict["menuItemLocations"] = locations
                    }
                    if currentAllowed != originalAllowed && (!isProtected || originalAllowed) {
                        valDict["isAllowed"] = originalAllowed
                        mutated = true
                    }
                    if mutated {
                        flat[idx + 1] = valDict
                        changedBundleIDs.insert(canonicalID)
                    }
                    updatedBaseline.removeValue(forKey: canonicalID)
                }
            }
            idx += 2
        }

        // Prune baseline keys whose trackedApplications entries were removed by macOS (e.g. app uninstalled).
        for baselineKey in Array(updatedBaseline.keys) where !seenCanonicalIDs.contains(baselineKey) {
            if desiredByLowercased[baselineKey.lowercased()] == nil {
                updatedBaseline.removeValue(forKey: baselineKey)
                additions.removeValue(forKey: baselineKey)
                originalCounts.removeValue(forKey: baselineKey)
            }
        }

        let untracked = sanitizedDesired.subtracting(matchedDesiredIDs)
        guard !changedBundleIDs.isEmpty else {
            return MenuBarTrackedApplicationsReconcileResult(
                updatedPlistData: payload,
                changedBundleIDs: [],
                repairedMenuItemLocationBundleIDs: [],
                untrackedBundleIDs: untracked,
                updatedBaseline: updatedBaseline,
                addedLocations: additions,
                originalLocationCounts: originalCounts,
                matchedEntryCount: matchedEntryCount
            )
        }

        let updatedPayload = try PropertyListSerialization.data(
            fromPropertyList: flat,
            format: .binary,
            options: 0
        )
        return MenuBarTrackedApplicationsReconcileResult(
            updatedPlistData: updatedPayload,
            changedBundleIDs: changedBundleIDs,
            repairedMenuItemLocationBundleIDs: repairedMenuItemLocationBundleIDs,
            untrackedBundleIDs: untracked,
            updatedBaseline: updatedBaseline,
            addedLocations: additions,
            originalLocationCounts: originalCounts,
            matchedEntryCount: matchedEntryCount
        )
    }

    private static func extractBundleID(from locationDict: [String: Any]?) -> String? {
        guard let id = (locationDict?["bundle"] as? [String: Any])?["_0"] as? String,
              !id.isEmpty else {
            return nil
        }
        return id
    }

    private static func extractMenuItemBundleIDs(from valDict: [String: Any]) -> Set<String> {
        guard let locations = valDict["menuItemLocations"] as? [Any] else {
            return []
        }
        var result: Set<String> = []
        for rawLocation in locations {
            if let id = extractBundleID(from: rawLocation as? [String: Any]) {
                result.insert(id)
            }
        }
        return result
    }

    /// Ensures every bundle ID in `requiredBundleIDs` is present in `valDict["menuItemLocations"]`
    /// when `menuItemLocations` uses the standard macOS array schema, preserving all existing entries verbatim.
    /// Returns `true` if any missing location was appended.
    private static func ensureMenuItemLocations(
        _ valDict: inout [String: Any],
        includes requiredBundleIDs: Set<String>
    ) -> Bool {
        guard !requiredBundleIDs.isEmpty,
              var locations = valDict["menuItemLocations"] as? [Any] else {
            return false
        }
        var existingLowercased = Set(extractMenuItemBundleIDs(from: valDict).map { $0.lowercased() })
        var didMutate = false
        for bundleID in requiredBundleIDs.sorted() where !existingLowercased.contains(bundleID.lowercased()) {
            locations.append(["bundle": ["_0": bundleID]])
            existingLowercased.insert(bundleID.lowercased())
            didMutate = true
        }
        if didMutate {
            valDict["menuItemLocations"] = locations
        }
        return didMutate
    }

    /// Surgically patches `isAllowed` booleans inside a `trackedApplications` binary plist payload.
    ///
    /// - Parameters:
    ///   - overrides: Desired `bundleID -> isAllowed` targets.
    ///   - payload: Live `trackedApplications` binary plist data.
    ///   - ownBundleID: WeavePivot's bundle identifier (never allowed to be set `false`).
    /// - Returns: Updated binary plist (identical to `payload` if nothing changed), the set of bundle IDs
    ///   that actually changed, the previous `isAllowed` values for all matched bundle IDs, and the set of
    ///   requested bundle IDs not found in `payload`.
    public static func applyOverrides(
        _ overrides: [String: Bool],
        to payload: Data,
        ownBundleID: String
    ) throws -> (
        data: Data,
        changedBundleIDs: Set<String>,
        previousValues: [String: Bool],
        untrackedBundleIDs: Set<String>
    ) {
        let sanitizedOverrides = sanitizeOverrides(overrides, ownBundleID: ownBundleID)
        let overridesByLowercased: [String: (key: String, allowed: Bool)] = Dictionary(
            sanitizedOverrides
                .sorted(by: { $0.key < $1.key })
                .map { ($0.key.lowercased(), (key: $0.key, allowed: $0.value)) },
            uniquingKeysWith: { first, _ in first }
        )
        let obj = try PropertyListSerialization.propertyList(from: payload, options: [], format: nil)
        guard var flat = obj as? [Any], flat.count.isMultiple(of: 2) else {
            throw MenuBarNativeSwitchError.malformedTrackedApplicationsPayload
        }

        var changedBundleIDs: Set<String> = []
        var previousValues: [String: Bool] = [:]
        var foundLowercased: Set<String> = []

        var idx = 0
        while idx + 1 < flat.count {
            if let keyDict = flat[idx] as? [String: Any],
               let bundleID = (keyDict["bundle"] as? [String: Any])?["_0"] as? String,
               let match = overridesByLowercased[bundleID.lowercased()],
               var valDict = flat[idx + 1] as? [String: Any]
            {
                foundLowercased.insert(bundleID.lowercased())
                let currentAllowed = (valDict["isAllowed"] as? Bool) ?? true
                previousValues[bundleID] = currentAllowed
                if currentAllowed != match.allowed {
                    valDict["isAllowed"] = match.allowed
                    flat[idx + 1] = valDict
                    changedBundleIDs.insert(bundleID)
                }
            }
            idx += 2
        }

        let untracked = Set(
            overridesByLowercased
                .filter { !foundLowercased.contains($0.key) }
                .values
                .map(\.key)
        )
        guard !changedBundleIDs.isEmpty else {
            return (payload, [], previousValues, untracked)
        }

        let updatedPayload = try PropertyListSerialization.data(
            fromPropertyList: flat,
            format: .binary,
            options: 0
        )
        return (updatedPayload, changedBundleIDs, previousValues, untracked)
    }

    /// Surgically patches `trackedApplications` inside the full `group.com.apple.controlcenter.plist`
    /// while preserving every other top-level key (`remoteLiveActivityApplications`, etc.).
    public static func patchPreferencesPlist(
        _ plistData: Data,
        overrides: [String: Bool],
        ownBundleID: String
    ) throws -> (
        updatedPlistData: Data,
        changedBundleIDs: Set<String>,
        previousValues: [String: Bool],
        untrackedBundleIDs: Set<String>
    ) {
        let topObj = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)
        guard var topDict = topObj as? [String: Any] else {
            throw MenuBarNativeSwitchError.preferencesUnreadable("top-level plist is not a dictionary")
        }
        guard let trackedData = topDict[trackedApplicationsKey] as? Data else {
            throw MenuBarNativeSwitchError.trackedApplicationsMissing
        }

        let patched = try applyOverrides(overrides, to: trackedData, ownBundleID: ownBundleID)
        guard !patched.changedBundleIDs.isEmpty else {
            return (plistData, [], patched.previousValues, patched.untrackedBundleIDs)
        }

        topDict[trackedApplicationsKey] = patched.data
        let updatedTopPlist = try PropertyListSerialization.data(
            fromPropertyList: topDict,
            format: .binary,
            options: 0
        )
        return (updatedTopPlist, patched.changedBundleIDs, patched.previousValues, patched.untrackedBundleIDs)
    }

    /// Blocks hiding WeavePivot itself or any `com.apple.*` process while still permitting restores (`true`).
    private static func sanitizeOverrides(_ overrides: [String: Bool], ownBundleID: String) -> [String: Bool] {
        let ownLowercased = ownBundleID.lowercased()
        var result: [String: Bool] = [:]
        result.reserveCapacity(overrides.count)
        for (bundleID, desiredAllowed) in overrides {
            guard !bundleID.isEmpty else { continue }
            if !desiredAllowed && (bundleID.lowercased() == ownLowercased || MenuBarAllowlist.isAppleProcess(bundleID)) {
                continue
            }
            result[bundleID] = desiredAllowed
        }
        return result
    }
}

/// Protocol wrapping macOS 27+ pure-public Control Center per-app native switches (`ADR-037`).
@MainActor
public protocol MenuBarNativeSwitchControlling: AnyObject {
    /// `true` when a valid security-scoped container bookmark is currently active.
    var isAuthorized: Bool { get }
    /// `true` while at least one app is currently suppressed via native switches by WeavePivot.
    var isActive: Bool { get }
    /// Pre-WeavePivot `isAllowed` values recorded for currently suppressed bundle IDs.
    var managedBaseline: [String: Bool] { get }

    /// Restores security-scoped container access from persisted bookmark data.
    /// Returns updated (refreshed) bookmark data if macOS marked the bookmark stale, or `nil` if unchanged.
    func installBookmark(_ bookmarkData: Data) -> Result<Data?, Error>
    /// Seeds the persisted baseline (e.g. after app relaunch) so WeavePivot can always restore prior state.
    func seedBaseline(_ baseline: [String: Bool])
    func loadRecovery(from directory: (any PluginDataDirectoryBroker)?) async throws
    /// Applies desired hidden bundle IDs via fresh read-modify-write, restoring any bundle ID no longer hidden.
    func applyHiddenBundleIDs(
        _ desiredHidden: Set<String>,
        ownBundleID: String
    ) async -> Result<MenuBarNativeSwitchApplyReport, Error>
    /// Restores every app in `managedBaseline` back to its original pre-WeavePivot `isAllowed` value.
    func restoreAllManagedApps(ownBundleID: String) async -> Result<MenuBarNativeSwitchApplyReport, Error>
    /// Stops security-scoped access and clears in-memory authorization state.
    func clearAuthorization()
}

/// Low-level transport abstraction for reading and writing `group.com.apple.controlcenter` preferences,
/// enabling deterministic unit testing of read-modify-write & baseline restoration without touching the host plist.
public protocol MenuBarNativeSwitchPreferencesTransport: Sendable {
    func exportPreferencesPlist(domainPath: String) async throws -> Data
    func importPreferencesPlist(_ plistData: Data, domainPath: String) async throws
}

/// Bounded `/usr/bin/defaults export/import` transport (`ADR-037`).
///
/// Uses 100% public CLI `/usr/bin/defaults` so `cfprefsd` flushes and notifies `MenuBarAgent` immediately
/// without private APIs, without Full Disk Access, and without restarting Control Center.
public struct DefaultsCLINativeSwitchTransport: MenuBarNativeSwitchPreferencesTransport, Sendable {
    public let timeoutSeconds: TimeInterval

    public init(timeoutSeconds: TimeInterval = 4.0) {
        self.timeoutSeconds = timeoutSeconds
    }

    public func exportPreferencesPlist(domainPath: String) async throws -> Data {
        try await runDefaults(arguments: ["export", domainPath, "-"], stdinData: nil)
    }

    public func importPreferencesPlist(_ plistData: Data, domainPath: String) async throws {
        _ = try await runDefaults(arguments: ["import", domainPath, "-"], stdinData: plistData)
    }

    private func runDefaults(arguments: [String], stdinData: Data?) async throws -> Data {
        let timeout = timeoutSeconds
        return try await Task.detached(priority: .userInitiated) {
            try Self.runProcessBlocking(
                executablePath: "/usr/bin/defaults",
                arguments: arguments,
                stdinData: stdinData,
                timeoutSeconds: timeout
            )
        }.value
    }

    static func runProcessBlocking(
        executablePath: String,
        arguments: [String],
        stdinData: Data?,
        timeoutSeconds: TimeInterval
    ) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stdinPipe: Pipe?
        if stdinData != nil {
            let pipe = Pipe()
            process.standardInput = pipe
            stdinPipe = pipe
        } else {
            stdinPipe = nil
        }

        final class TimeoutFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            func markTimedOut() { lock.withLock { value = true } }
            var didTimeOut: Bool { lock.withLock { value } }
        }
        let timeoutFlag = TimeoutFlag()

        do {
            try process.run()
        } catch {
            throw MenuBarNativeSwitchError.commandFailed(status: -1, detail: error.localizedDescription)
        }
        try? stdoutPipe.fileHandleForWriting.close()
        try? stderrPipe.fileHandleForWriting.close()
        try? stdinPipe?.fileHandleForReading.close()

        let watchdog = DispatchWorkItem {
            guard process.isRunning else { return }
            timeoutFlag.markTimedOut()
            process.terminate()
            let pid = process.processIdentifier
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.15) {
                if process.isRunning {
                    kill(pid, SIGKILL)
                }
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeoutSeconds, execute: watchdog)

        // Drain stdout/stderr concurrently to avoid pipe buffer deadlocks on large plists.
        final class DataBox: @unchecked Sendable {
            var data = Data()
        }
        let outBox = DataBox()
        let errBox = DataBox()
        let ioGroup = DispatchGroup()

        ioGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outBox.data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            ioGroup.leave()
        }
        ioGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBox.data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            ioGroup.leave()
        }

        if let stdinData, let stdinPipe {
            let writeHandle = stdinPipe.fileHandleForWriting
            let writeFD = writeHandle.fileDescriptor
            if writeFD >= 0 {
                _ = fcntl(writeFD, F_SETNOSIGPIPE, 1)
            }
            defer { try? writeHandle.close() }
            do {
                try writeHandle.write(contentsOf: stdinData)
            } catch {
                // Child exited early or closed stdin (EPIPE); fall through so exit status + stderr report the failure.
            }
        }

        process.waitUntilExit()
        watchdog.cancel()
        ioGroup.wait()

        if timeoutFlag.didTimeOut {
            throw MenuBarNativeSwitchError.commandTimedOut
        }
        guard process.terminationStatus == 0 else {
            let errText = String(data: errBox.data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw MenuBarNativeSwitchError.commandFailed(
                status: process.terminationStatus,
                detail: errText.isEmpty ? "exit \(process.terminationStatus)" : errText
            )
        }
        return outBox.data
    }
}

/// Live macOS 27+ Control Center native switch controller (`ADR-037`).
///
/// Guarantees:
/// - Single-folder security-scoped access is cleanly released on `clearAuthorization()` and `deinit`.
/// - All read-modify-write operations are strictly serialized (no concurrent `defaults export/import` races).
/// - Every write reads the live plist first so external System Settings edits are never clobbered.
/// - Every app modified by WeavePivot has its original `isAllowed` recorded and cleanly restored.
@MainActor
public final class LiveMenuBarNativeSwitchController: MenuBarNativeSwitchControlling {
    private static let logger = Logger(subsystem: "com.primordialweave.weavepivot", category: "MenuBarNativeSwitch")

    /// Thread-safe holder ensuring `stopAccessingSecurityScopedResource()` always executes on `deinit`.
    private final class SecurityScopeBox: @unchecked Sendable {
        private let lock = NSLock()
        private var activeEntry: (url: URL, isSecurityScoped: Bool)?

        var currentURL: URL? {
            lock.withLock { activeEntry?.url }
        }

        func replace(with newURL: URL?, isSecurityScoped: Bool) {
            let previous: (url: URL, isSecurityScoped: Bool)? = lock.withLock {
                let old = activeEntry
                activeEntry = newURL.map { ($0, isSecurityScoped) }
                return old
            }
            if let previous, previous.isSecurityScoped {
                previous.url.stopAccessingSecurityScopedResource()
            }
        }

        deinit {
            let entry: (url: URL, isSecurityScoped: Bool)? = lock.withLock {
                let old = activeEntry
                activeEntry = nil
                return old
            }
            if let entry, entry.isSecurityScoped {
                entry.url.stopAccessingSecurityScopedResource()
            }
        }
    }

    private let expectedContainerURL: URL
    private let transport: any MenuBarNativeSwitchPreferencesTransport
    private let parentBundleIDProvider: @MainActor () -> [String: String]
    private let scopeBox = SecurityScopeBox()
    private struct Recovery: Codable, Equatable {
        var baseline: [String: Bool]
        var addedLocations: [String: Set<String>]
        var originalLocationCounts: [String: [String: Int]]

        private enum CodingKeys: String, CodingKey {
            case baseline
            case addedLocations
            case originalLocationCounts
        }

        init(
            baseline: [String: Bool],
            addedLocations: [String: Set<String>],
            originalLocationCounts: [String: [String: Int]]
        ) {
            self.baseline = baseline
            self.addedLocations = addedLocations
            self.originalLocationCounts = originalLocationCounts
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            baseline = try container.decode([String: Bool].self, forKey: .baseline)
            addedLocations = try container.decodeIfPresent([String: Set<String>].self, forKey: .addedLocations) ?? [:]
            originalLocationCounts = try container.decodeIfPresent([String: [String: Int]].self, forKey: .originalLocationCounts) ?? [:]
        }
    }

    private static let recoveryFile = "native-switch-recovery.json"
    private static let corruptRecoveryFile = "native-switch-recovery.corrupt.json"
    private var recoveryDirectory: (any PluginDataDirectoryBroker)?
    private var addedLocations: [String: Set<String>] = [:]
    private var originalLocationCounts: [String: [String: Int]] = [:]
    private var baseline: [String: Bool] = [:]
    private let requiresRecoveryStore: Bool

    public func loadRecovery(from directory: (any PluginDataDirectoryBroker)?) async {
        recoveryDirectory = directory
        guard let directory else { return }
        do {
            guard try await directory.listFiles().contains(Self.recoveryFile) else { return }
            let bytes = try await directory.readFile(relativePath: Self.recoveryFile)
            do {
                let state = try JSONDecoder().decode(Recovery.self, from: bytes)
                baseline = state.baseline
                addedLocations = state.addedLocations
                originalLocationCounts = state.originalLocationCounts
            } catch {
                // Corrupt recovery JSON must not abort MenuBarPlugin activation (`P2-8`): quarantine and preserve
                // any baseline already seeded from `menubar-state-v1.json`. Only delete the original once quarantined.
                var quarantineSucceeded = bytes.isEmpty
                if !bytes.isEmpty {
                    do {
                        try await directory.writeFile(bytes, relativePath: Self.corruptRecoveryFile)
                        quarantineSucceeded = true
                    } catch {
                        Self.logger.error(
                            "Failed to quarantine corrupt native switch recovery file: \(LogRedactor.redact(error.localizedDescription), privacy: .public)"
                        )
                    }
                }
                if quarantineSucceeded {
                    try? await directory.deleteFile(relativePath: Self.recoveryFile)
                }
                addedLocations = [:]
                originalLocationCounts = [:]
                Self.logger.error(
                    "Native switch recovery file was corrupt and has been quarantined: \(LogRedactor.redact(error.localizedDescription), privacy: .public)"
                )
            }
        } catch {
            Self.logger.error(
                "Native switch recovery load failed: \(LogRedactor.redact(error.localizedDescription), privacy: .public)"
            )
        }
    }

    private func persistRecovery(_ state: Recovery) async throws {
        guard let recoveryDirectory else {
            if requiresRecoveryStore { throw CocoaError(.fileWriteUnknown) }
            return
        }
        let bytes = try JSONEncoder().encode(state)
        try await recoveryDirectory.writeFile(bytes, relativePath: Self.recoveryFile)
    }
    private var pendingOperation: Task<Void, Never>?

    public var isAuthorized: Bool {
        scopeBox.currentURL != nil
    }

    public var isActive: Bool {
        !baseline.isEmpty
    }

    public var managedBaseline: [String: Bool] {
        baseline
    }

    public init(
        expectedContainerURL: URL = MenuBarTrackedApplicationsCodec.defaultContainerURL(),
        transport: any MenuBarNativeSwitchPreferencesTransport = DefaultsCLINativeSwitchTransport(),
        preauthorizedContainerURL: URL? = nil,
        parentBundleIDProvider: @escaping @MainActor () -> [String: String] = {
            MenuBarTrackedApplicationsCodec.runningEmbeddedParentBundleIDs()
        }
    ) {
        self.expectedContainerURL = expectedContainerURL.resolvingSymlinksInPath().standardizedFileURL
        self.transport = transport
        self.requiresRecoveryStore = preauthorizedContainerURL == nil || transport is DefaultsCLINativeSwitchTransport
        self.parentBundleIDProvider = parentBundleIDProvider
        if let preauthorizedContainerURL {
            self.scopeBox.replace(
                with: preauthorizedContainerURL.resolvingSymlinksInPath().standardizedFileURL,
                isSecurityScoped: false
            )
        }
    }

    public func installBookmark(_ bookmarkData: Data) -> Result<Data?, Error> {
        var isStale = false
        guard let resolved = try? URL(
            resolvingBookmarkData: bookmarkData,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return .failure(MenuBarNativeSwitchError.invalidBookmark)
        }

        let canonicalResolved = resolved.resolvingSymlinksInPath().standardizedFileURL
        guard canonicalResolved == expectedContainerURL else {
            Self.logger.warning("Rejected mismatched Control Center container bookmark")
            return .failure(MenuBarNativeSwitchError.invalidBookmark)
        }

        guard resolved.startAccessingSecurityScopedResource() else {
            return .failure(MenuBarNativeSwitchError.authorizationRequired)
        }

        scopeBox.replace(with: resolved, isSecurityScoped: true)
        if isStale, let refreshed = try? resolved.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            return .success(refreshed)
        }
        return .success(nil)
    }

    public func seedBaseline(_ baseline: [String: Bool]) {
        self.baseline = baseline
        addedLocations = addedLocations.filter { baseline[$0.key] != nil }
        originalLocationCounts = originalLocationCounts.filter { baseline[$0.key] != nil }
    }

    public func clearAuthorization() {
        scopeBox.replace(with: nil, isSecurityScoped: false)
    }

    public func applyHiddenBundleIDs(
        _ desiredHidden: Set<String>,
        ownBundleID: String
    ) async -> Result<MenuBarNativeSwitchApplyReport, Error> {
        await serializeOperation { [self] in
            await self.performApply(desiredHidden: desiredHidden, ownBundleID: ownBundleID)
        }
    }

    public func restoreAllManagedApps(
        ownBundleID: String
    ) async -> Result<MenuBarNativeSwitchApplyReport, Error> {
        await applyHiddenBundleIDs([], ownBundleID: ownBundleID)
    }

    // MARK: - Internal Serialization & Read-Modify-Write

    private func serializeOperation<T: Sendable>(
        _ body: @escaping @MainActor () async -> T
    ) async -> T {
        let previous = pendingOperation
        var result: T?
        let task = Task { @MainActor in
            await previous?.value
            result = await body()
        }
        pendingOperation = task
        await task.value
        return result!
    }

    private func performApply(
        desiredHidden: Set<String>,
        ownBundleID: String
    ) async -> Result<MenuBarNativeSwitchApplyReport, Error> {
        guard let containerURL = scopeBox.currentURL else {
            return .failure(MenuBarNativeSwitchError.authorizationRequired)
        }

        let ownLowercased = ownBundleID.lowercased()
        let sanitizedDesired = Set(desiredHidden.filter { bundleID in
            !bundleID.isEmpty
                && bundleID.lowercased() != ownLowercased
                && !MenuBarAllowlist.isAppleProcess(bundleID)
        })

        // Fast path: nothing to hide and nothing previously suppressed -> zero subprocesses!
        if sanitizedDesired.isEmpty && baseline.isEmpty {
            return .success(
                MenuBarNativeSwitchApplyReport(
                    changedBundleIDs: [],
                    repairedMenuItemLocationBundleIDs: [],
                    untrackedBundleIDs: [],
                    updatedBaseline: baseline
                )
            )
        }

        let parentBundleIDByChild = parentBundleIDProvider()
        let domainPath = containerURL
            .appendingPathComponent(MenuBarTrackedApplicationsCodec.preferencesDomainRelativePath)
            .path

        do {
            let livePlistData = try await transport.exportPreferencesPlist(domainPath: domainPath)
            let reconciled = try MenuBarTrackedApplicationsCodec.reconcilePreferencesPlist(
                livePlistData,
                desiredHidden: sanitizedDesired,
                managedBaseline: baseline,
                ownBundleID: ownBundleID,
                parentBundleIDByChild: parentBundleIDByChild,
                addedLocations: addedLocations,
                originalLocationCounts: originalLocationCounts
            )

            let previous = Recovery(
                baseline: baseline, addedLocations: addedLocations,
                originalLocationCounts: originalLocationCounts
            )
            let next = Recovery(
                baseline: reconciled.updatedBaseline,
                addedLocations: reconciled.addedLocations,
                originalLocationCounts: reconciled.originalLocationCounts
            )
            // Keep old restore obligations until the system confirms the write.
            var pending = previous
            pending.baseline.merge(next.baseline) { original, _ in original }
            pending.addedLocations.merge(next.addedLocations) { $0.union($1) }
            pending.originalLocationCounts.merge(next.originalLocationCounts) { oldCounts, newCounts in
                oldCounts.merging(newCounts) { oldCount, _ in oldCount }
            }
            if pending != previous {
                try await persistRecovery(pending)
                baseline = pending.baseline
                addedLocations = pending.addedLocations
                originalLocationCounts = pending.originalLocationCounts
            }
            if !reconciled.changedBundleIDs.isEmpty {
                guard scopeBox.currentURL == containerURL else { throw MenuBarNativeSwitchError.authorizationRequired }
                try await transport.importPreferencesPlist(reconciled.updatedPlistData, domainPath: domainPath)
            }
            // ControlCenter now holds `next`; update in-memory state immediately so a post-import
            // recovery write failure cannot falsely report rollback or leave `baseline` stale (`P2-9`).
            baseline = next.baseline
            addedLocations = next.addedLocations
            originalLocationCounts = next.originalLocationCounts
            if next != pending {
                do {
                    try await persistRecovery(next)
                } catch {
                    Self.logger.error(
                        "Native switch post-import recovery persist failed: \(LogRedactor.redact(error.localizedDescription), privacy: .public)"
                    )
                }
            }

            if !reconciled.changedBundleIDs.isEmpty || !reconciled.untrackedBundleIDs.isEmpty {
                Self.logger.info(
                    "Native switch reconcile: desired=\(sanitizedDesired.count, privacy: .public) matched=\(reconciled.matchedEntryCount, privacy: .public) changed=\(reconciled.changedBundleIDs.count, privacy: .public) repairedLocations=\(reconciled.repairedMenuItemLocationBundleIDs.count, privacy: .public) untracked=\(reconciled.untrackedBundleIDs.count, privacy: .public)"
                )
            }

            return .success(
                MenuBarNativeSwitchApplyReport(
                    changedBundleIDs: reconciled.changedBundleIDs,
                    repairedMenuItemLocationBundleIDs: reconciled.repairedMenuItemLocationBundleIDs,
                    untrackedBundleIDs: reconciled.untrackedBundleIDs,
                    updatedBaseline: baseline
                )
            )
        } catch {
            Self.logger.error("Native switch apply failed: \(LogRedactor.redact(error.localizedDescription), privacy: .public)")
            return .failure(error)
        }
    }
}

/// Strict `NSOpenSavePanelDelegate` ensuring the user selects the exact Control Center container
/// (`~/Library/Group Containers/group.com.apple.controlcenter`) rather than a parent or sibling directory.
@MainActor
public final class MenuBarControlCenterPanelDelegate: NSObject, NSOpenSavePanelDelegate {
    private let expectedURL: URL

    public init(expectedURL: URL = MenuBarTrackedApplicationsCodec.defaultContainerURL()) {
        self.expectedURL = expectedURL.standardizedFileURL
    }

    public func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        let standardized = url.standardizedFileURL
        if standardized == expectedURL {
            return true
        }
        // Allow navigating down ancestor folders to reach the exact container.
        let expectedPath = expectedURL.path
        let candidatePath = standardized.path
        return expectedPath.hasPrefix(candidatePath.hasSuffix("/") ? candidatePath : candidatePath + "/")
    }

    public func panel(_ sender: Any, validate url: URL) throws {
        guard url.standardizedFileURL == expectedURL else {
            throw NSError(
                domain: "com.primordialweave.weavepivot.menubar",
                code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey: "Please confirm the pre-selected group.com.apple.controlcenter folder."
                ]
            )
        }
    }
}

/// Deterministic in-memory mock for unit tests & automated UI smoke runs (`ADR-037`).
/// Never touches the host machine's real `group.com.apple.controlcenter.plist`.
@MainActor
public final class MockMenuBarNativeSwitchController: MenuBarNativeSwitchControlling {
    public var isAuthorized: Bool
    public var isActive: Bool { !managedBaseline.isEmpty }
    public private(set) var managedBaseline: [String: Bool] = [:]
    public private(set) var appliedHiddenHistory: [Set<String>] = []
    public private(set) var installedBookmarks: [Data] = []
    public private(set) var restoreAllCount: Int = 0
    public private(set) var clearAuthorizationCount: Int = 0
    public func loadRecovery(from directory: (any PluginDataDirectoryBroker)?) async throws {}
    public var shouldFailApply: Error?
    public var shouldFailBookmark: Error?
    public var simulatedOriginalAllowed: [String: Bool] = [:]
    public var untrackedBundleIDs: Set<String> = []

    public init(isAuthorized: Bool = false) {
        self.isAuthorized = isAuthorized
    }

    public func installBookmark(_ bookmarkData: Data) -> Result<Data?, Error> {
        if let shouldFailBookmark {
            return .failure(shouldFailBookmark)
        }
        installedBookmarks.append(bookmarkData)
        isAuthorized = true
        return .success(nil)
    }

    public func seedBaseline(_ baseline: [String: Bool]) {
        managedBaseline = baseline
    }

    public func applyHiddenBundleIDs(
        _ desiredHidden: Set<String>,
        ownBundleID: String
    ) async -> Result<MenuBarNativeSwitchApplyReport, Error> {
        guard isAuthorized else {
            return .failure(MenuBarNativeSwitchError.authorizationRequired)
        }
        if let shouldFailApply {
            return .failure(shouldFailApply)
        }
        let sanitized = desiredHidden.filter { !$0.isEmpty && $0 != ownBundleID && !MenuBarAllowlist.isAppleProcess($0) }
        appliedHiddenHistory.append(sanitized)

        var changed: Set<String> = []
        let trackedDesired = sanitized.subtracting(untrackedBundleIDs)
        for id in trackedDesired {
            if managedBaseline[id] == nil {
                managedBaseline[id] = simulatedOriginalAllowed[id] ?? true
                changed.insert(id)
            }
        }
        for id in Array(managedBaseline.keys) where !trackedDesired.contains(id) {
            managedBaseline.removeValue(forKey: id)
            changed.insert(id)
        }
        return .success(
            MenuBarNativeSwitchApplyReport(
                changedBundleIDs: changed,
                untrackedBundleIDs: sanitized.intersection(untrackedBundleIDs),
                updatedBaseline: managedBaseline
            )
        )
    }

    public func restoreAllManagedApps(
        ownBundleID: String
    ) async -> Result<MenuBarNativeSwitchApplyReport, Error> {
        restoreAllCount += 1
        return await applyHiddenBundleIDs([], ownBundleID: ownBundleID)
    }

    public func clearAuthorization() {
        clearAuthorizationCount += 1
        isAuthorized = false
    }
}
