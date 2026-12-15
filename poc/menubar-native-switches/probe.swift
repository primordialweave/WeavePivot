import AppKit
import CoreFoundation
import Darwin
import Foundation

// Isolated macOS 27+ PoC: verify Control Center's per-app native menu bar switches
// (`trackedApplications` in `~/Library/Group Containers/group.com.apple.controlcenter`)
// across three access paths:
//   Path A: Direct file read (`Data(contentsOf:)` + `PropertyListSerialization`)
//   Path B: In-process `_CFPreferences*WithContainer` CoreFoundation SPI (PoC-only)
//   Path C: Child `/usr/bin/defaults export` subprocess
//
// Strictly isolated in `poc/` per AGENTS.md §7. Never imported by production targets.

private let containerFolderName = "group.com.apple.controlcenter"
private let preferencesDomain = "group.com.apple.controlcenter"
private let trackedAppsKey = "trackedApplications"

private struct CLIOptions {
    var interactive: Bool = false
    var toggleBundleID: String?
    var writeMethod: String = "cfprefs"
    var holdSeconds: Double = 3.0
}

private func parseOptions() -> CLIOptions {
    var options = CLIOptions()
    let args = Array(CommandLine.arguments.dropFirst())
    var index = 0
    while index < args.count {
        switch args[index] {
        case "--interactive":
            options.interactive = true
        case "--baseline":
            options.interactive = false
        case "--toggle":
            if index + 1 < args.count {
                options.toggleBundleID = args[index + 1]
                options.interactive = true
                index += 1
            }
        case "--method":
            if index + 1 < args.count {
                options.writeMethod = args[index + 1]
                index += 1
            }
        case "--hold":
            if index + 1 < args.count, let parsed = Double(args[index + 1]), parsed > 0, parsed <= 15 {
                options.holdSeconds = parsed
                index += 1
            }
        default:
            break
        }
        index += 1
    }
    return options
}

private func redactPath(_ raw: String) -> String {
    let home = NSHomeDirectory()
    if raw.hasPrefix(home) {
        return "~" + raw.dropFirst(home.count)
    }
    return raw
}

// MARK: - CoreFoundation Private SPI Bridge (PoC Only)

private final class CFPreferencesContainerSPI {
    typealias CopyValueFn = @convention(c) (
        CFString, CFString, CFString, CFString, CFString
    ) -> Unmanaged<CFTypeRef>?
    typealias SetValueFn = @convention(c) (
        CFString, CFTypeRef?, CFString, CFString, CFString, CFString
    ) -> Void
    typealias SynchronizeFn = @convention(c) (
        CFString, CFString, CFString, CFString
    ) -> DarwinBoolean

    private let handle: UnsafeMutableRawPointer?
    let copyValue: CopyValueFn?
    let setValue: SetValueFn?
    let synchronize: SynchronizeFn?

    init() {
        let h = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_LAZY)
        self.handle = h
        if let h {
            self.copyValue = dlsym(h, "_CFPreferencesCopyValueWithContainer").map {
                unsafeBitCast($0, to: CopyValueFn.self)
            }
            self.setValue = dlsym(h, "_CFPreferencesSetValueWithContainer").map {
                unsafeBitCast($0, to: SetValueFn.self)
            }
            self.synchronize = dlsym(h, "_CFPreferencesSynchronizeWithContainer").map {
                unsafeBitCast($0, to: SynchronizeFn.self)
            }
        } else {
            self.copyValue = nil
            self.setValue = nil
            self.synchronize = nil
        }
    }

    deinit {
        if let handle {
            dlclose(handle)
        }
    }

    func copyTrackedApplicationsData(containerPath: String) -> Data? {
        guard let copyValue else { return nil }
        guard let unmanaged = copyValue(
            trackedAppsKey as CFString,
            preferencesDomain as CFString,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost,
            containerPath as CFString
        ) else {
            return nil
        }
        let obj = unmanaged.takeRetainedValue()
        return obj as? Data
    }

    func writeTrackedApplicationsData(_ data: Data, containerPath: String) -> Bool {
        guard let setValue, let synchronize else { return false }
        setValue(
            trackedAppsKey as CFString,
            data as CFData,
            preferencesDomain as CFString,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost,
            containerPath as CFString
        )
        let synced = synchronize(
            preferencesDomain as CFString,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost,
            containerPath as CFString
        )
        return synced.boolValue
    }
}

// MARK: - Tracked Applications Parsing

private struct TrackedAppSummary {
    let index: Int
    let bundleID: String
    let displayName: String
    let isAllowed: Bool?
    let keys: [String]
}

private func parseTrackedApplications(from rawData: Data) -> ([NSMutableDictionary], [TrackedAppSummary])? {
    var format = PropertyListSerialization.PropertyListFormat.binary
    guard let plist = try? PropertyListSerialization.propertyList(
        from: rawData,
        options: .mutableContainersAndLeaves,
        format: &format
    ) else {
        return nil
    }

    guard let rawArray = plist as? [NSMutableDictionary] else {
        fputs("  [parse] top-level trackedApplications type is \(type(of: plist)), expected Array<Dict>\n", stdout)
        return nil
    }

    var summaries: [TrackedAppSummary] = []
    for (idx, dict) in rawArray.enumerated() {
        let keys = dict.allKeys.compactMap { $0 as? String }.sorted()
        let isAllowed = dict["isAllowed"] as? Bool
        var bundleID = "<unknown>"
        var displayName = "<unknown>"

        if let location = dict["location"] as? String {
            let url = URL(fileURLWithPath: location)
            if let bundle = Bundle(url: url) {
                bundleID = bundle.bundleIdentifier ?? url.deletingPathExtension().lastPathComponent
                displayName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
            } else {
                displayName = url.deletingPathExtension().lastPathComponent
            }
        } else if let bid = dict["bundleIdentifier"] as? String {
            bundleID = bid
            displayName = bid
        }

        summaries.append(TrackedAppSummary(
            index: idx,
            bundleID: bundleID,
            displayName: displayName,
            isAllowed: isAllowed,
            keys: keys
        ))
    }
    return (rawArray, summaries)
}

// MARK: - Access Path Probes

private func probePathADirectFileRead(plistURL: URL) -> Data? {
    print("\n--- [Path A] Direct File Read (`Data(contentsOf:)`) ---")
    do {
        let fileData = try Data(contentsOf: plistURL)
        print("  Read plist bytes: \(fileData.count)")
        let plist = try PropertyListSerialization.propertyList(from: fileData, options: [], format: nil)
        if let dict = plist as? [String: Any] {
            let sortedKeys = dict.keys.sorted()
            print("  Top-level keys (\(sortedKeys.count)): \(sortedKeys.joined(separator: ", "))")
            if let trackedData = dict[trackedAppsKey] as? Data {
                print("  trackedApplications Data bytes: \(trackedData.count)")
                return trackedData
            } else if let trackedVal = dict[trackedAppsKey] {
                print("  trackedApplications unexpected type: \(type(of: trackedVal))")
            } else {
                print("  trackedApplications key absent in plist")
            }
        }
    } catch {
        print("  ERROR: \(error.localizedDescription)")
    }
    return nil
}

private func probePathBCFPreferences(spi: CFPreferencesContainerSPI, containerPath: String) -> Data? {
    print("\n--- [Path B] In-Process `_CFPreferencesCopyValueWithContainer` ---")
    if let data = spi.copyTrackedApplicationsData(containerPath: containerPath) {
        print("  SUCCESS: returned Data (\(data.count) bytes)")
        return data
    } else {
        print("  NIL: returned nil (no consent or key absent)")
        return nil
    }
}

private func probePathCDefaultsSubprocess(plistPathWithoutExtension: String) -> Data? {
    print("\n--- [Path C] Child `/usr/bin/defaults export` ---")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
    process.arguments = ["export", plistPathWithoutExtension, "-"]
    let outPipe = Pipe()
    let errPipe = Pipe()
    process.standardOutput = outPipe
    process.standardError = errPipe
    do {
        try process.run()
        process.waitUntilExit()
        let stdoutData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        print("  exitStatus=\(process.terminationStatus), stdoutBytes=\(stdoutData.count)")
        if !stderrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            print("  stderr: \(stderrText.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        if let dict = try? PropertyListSerialization.propertyList(from: stdoutData, options: [], format: nil) as? [String: Any] {
            let keys = dict.keys.sorted()
            print("  Top-level keys (\(keys.count)): \(keys.joined(separator: ", "))")
            if let trackedData = dict[trackedAppsKey] as? Data {
                print("  trackedApplications Data bytes: \(trackedData.count)")
                return trackedData
            }
        }
    } catch {
        print("  ERROR: \(error.localizedDescription)")
    }
    return nil
}

private func printSummaries(_ summaries: [TrackedAppSummary]) {
    let allowedCount = summaries.filter { $0.isAllowed == true }.count
    let hiddenCount = summaries.filter { $0.isAllowed == false }.count
    let allKeys = Set(summaries.flatMap(\.keys)).sorted()
    print("\n--- Decoded `trackedApplications` Schema ---")
    print("  Total entries: \(summaries.count) (allowed=\(allowedCount), hidden=\(hiddenCount))")
    print("  Entry dict keys: \(allKeys.joined(separator: ", "))")
    for item in summaries {
        let state = item.isAllowed.map { $0 ? "ALLOW" : "HIDE " } ?? "UNSET"
        print("  [\(String(format: "%02d", item.index))] \(state)  \(item.bundleID)  (\(item.displayName))")
    }
}

// MARK: - Interactive NSOpenPanel Single-Folder Grant

@MainActor
private func requestSingleFolderGrant(defaultContainerURL: URL) -> URL? {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    app.finishLaunching()
    NSRunningApplication.current.activate(options: [.activateAllWindows])
    app.activate()

    let panel = NSOpenPanel()
    panel.title = "WeavePivot Native Switch PoC — Single-Folder Access Test"
    panel.message = "Select ONLY 'group.com.apple.controlcenter' to test macOS 27.2.1 read/write WITHOUT Full Disk Access."
    panel.prompt = "Grant Folder (PoC)"
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.showsHiddenFiles = true
    panel.level = .floating
    panel.directoryURL = defaultContainerURL
    panel.orderFrontRegardless()

    let response = panel.runModal()
    guard response == .OK, let selected = panel.url else {
        print("  NSOpenPanel cancelled by user.")
        return nil
    }
    print("  NSOpenPanel selected: \(redactPath(selected.path))")
    return selected
}

// MARK: - Optional Lossless Toggle Round-Trip

private func writeTrackedApplicationsViaDefaults(
    _ data: Data,
    plistPathWithoutExtension: String
) -> Bool {
    let exportProc = Process()
    exportProc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
    exportProc.arguments = ["export", plistPathWithoutExtension, "-"]
    let outPipe = Pipe()
    exportProc.standardOutput = outPipe
    exportProc.standardError = FileHandle.nullDevice
    do {
        try exportProc.run()
        exportProc.waitUntilExit()
        guard exportProc.terminationStatus == 0 else { return false }
        let existingBytes = outPipe.fileHandleForReading.readDataToEndOfFile()
        guard var dict = try PropertyListSerialization.propertyList(
            from: existingBytes,
            options: .mutableContainersAndLeaves,
            format: nil
        ) as? [String: Any], !dict.isEmpty else {
            return false
        }
        dict[trackedAppsKey] = data
        let updatedBytes = try PropertyListSerialization.data(
            fromPropertyList: dict,
            format: .binary,
            options: 0
        )
        let importProc = Process()
        importProc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        importProc.arguments = ["import", plistPathWithoutExtension, "-"]
        let inPipe = Pipe()
        importProc.standardInput = inPipe
        importProc.standardOutput = FileHandle.nullDevice
        importProc.standardError = FileHandle.nullDevice
        try importProc.run()
        inPipe.fileHandleForWriting.write(updatedBytes)
        try? inPipe.fileHandleForWriting.close()
        importProc.waitUntilExit()
        return importProc.terminationStatus == 0
    } catch {
        return false
    }
}

private func runLosslessToggle(
    bundleID targetBundleID: String,
    method: String,
    holdSeconds: Double,
    containerPath: String,
    plistPathWithoutExtension: String,
    originalData: Data,
    spi: CFPreferencesContainerSPI
) {
    print("\n=== Lossless Live Toggle Test (bundleID=\(targetBundleID), method=\(method), hold=\(holdSeconds)s) ===")
    let backupURL = URL(fileURLWithPath: "/tmp/weavepivot-native-switch-backup.bin")
    do {
        try originalData.write(to: backupURL, options: .atomic)
        print("  Saved exact raw backup to \(backupURL.path) (\(originalData.count) bytes)")
    } catch {
        print("  ABORT: failed to save backup: \(error.localizedDescription)")
        return
    }

    guard let (mutableEntries, summaries) = parseTrackedApplications(from: originalData),
          let match = summaries.first(where: { $0.bundleID == targetBundleID }) else {
        print("  ABORT: bundleID '\(targetBundleID)' not found in trackedApplications.")
        return
    }

    let originalAllowed = match.isAllowed ?? true
    let toggledAllowed = !originalAllowed
    print("  Target found at index \(match.index): current isAllowed=\(originalAllowed) -> flipping to \(toggledAllowed)")

    mutableEntries[match.index]["isAllowed"] = toggledAllowed
    guard let mutatedData = try? PropertyListSerialization.data(
        fromPropertyList: mutableEntries,
        format: .binary,
        options: 0
    ) else {
        print("  ABORT: failed to serialize mutated binary plist.")
        return
    }

    func performWrite(_ payload: Data) -> Bool {
        if method == "defaults" {
            return writeTrackedApplicationsViaDefaults(
                payload,
                plistPathWithoutExtension: plistPathWithoutExtension
            )
        }
        return spi.writeTrackedApplicationsData(payload, containerPath: containerPath)
    }

    func restoreOriginal() {
        let t0 = ContinuousClock.now
        let restored = performWrite(originalData)
        let elapsed = t0.duration(to: .now)
        let readback = spi.copyTrackedApplicationsData(containerPath: containerPath)
        let exactMatch = (readback == originalData)
        print("  [RESTORE] method=\(method) synced=\(restored) elapsed=\(elapsed) exactByteMatch=\(exactMatch)")
    }

    defer {
        restoreOriginal()
    }

    let tWrite = ContinuousClock.now
    let synced = performWrite(mutatedData)
    let writeElapsed = tWrite.duration(to: .now)
    print("  [WRITE] method=\(method) synced=\(synced) elapsed=\(writeElapsed)")

    if let readback = spi.copyTrackedApplicationsData(containerPath: containerPath),
       let (_, afterSummaries) = parseTrackedApplications(from: readback),
       let afterMatch = afterSummaries.first(where: { $0.bundleID == targetBundleID }) {
        print("  [READBACK] isAllowed=\(String(describing: afterMatch.isAllowed)) (expected \(toggledAllowed))")
    } else {
        print("  [READBACK] failed to decode after write")
    }

    print("  Holding toggled state for \(holdSeconds)s — observe menu bar & Clock now...")
    Thread.sleep(forTimeInterval: holdSeconds)
}

// MARK: - Entry Point

@MainActor
private func runMain() {
    setbuf(stdout, nil)
    let options = parseOptions()
    let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
    let defaultContainerURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/\(containerFolderName)", isDirectory: true)

    print("============================================================")
    print("WeavePivot PoC: macOS Native Menu Bar Switches (`trackedApplications`)")
    print("OS: \(osVersion)")
    print("Mode: \(options.interactive ? "interactive (NSOpenPanel)" : "baseline (headless, no consent)")")
    print("Target Container: \(redactPath(defaultContainerURL.path))")
    print("============================================================")

    let spi = CFPreferencesContainerSPI()
    print("\n--- CoreFoundation SPI Symbol Check ---")
    print("  _CFPreferencesCopyValueWithContainer:   \(spi.copyValue != nil ? "PRESENT" : "MISSING")")
    print("  _CFPreferencesSetValueWithContainer:    \(spi.setValue != nil ? "PRESENT" : "MISSING")")
    print("  _CFPreferencesSynchronizeWithContainer: \(spi.synchronize != nil ? "PRESENT" : "MISSING")")

    var activeContainerURL = defaultContainerURL
    var didStartSecurityScope = false
    if options.interactive {
        print("\n--- Requesting Single-Folder NSOpenPanel Grant ---")
        guard let grantedURL = requestSingleFolderGrant(defaultContainerURL: defaultContainerURL) else {
            exit(2)
        }
        activeContainerURL = grantedURL
        didStartSecurityScope = activeContainerURL.startAccessingSecurityScopedResource()
        print("  startAccessingSecurityScopedResource: \(didStartSecurityScope)")
    }
    defer {
        if didStartSecurityScope {
            activeContainerURL.stopAccessingSecurityScopedResource()
        }
    }

    let plistURL = activeContainerURL
        .appendingPathComponent("Library/Preferences/\(preferencesDomain).plist")
    let plistWithoutExt = activeContainerURL
        .appendingPathComponent("Library/Preferences/\(preferencesDomain)").path

    let dataA = probePathADirectFileRead(plistURL: plistURL)
    let dataB = probePathBCFPreferences(spi: spi, containerPath: activeContainerURL.path)
    let dataC = probePathCDefaultsSubprocess(plistPathWithoutExtension: plistWithoutExt)

    let bestData = dataB ?? dataA ?? dataC
    if let bestData, let (_, summaries) = parseTrackedApplications(from: bestData) {
        printSummaries(summaries)
        if let targetBundleID = options.toggleBundleID {
            runLosslessToggle(
                bundleID: targetBundleID,
                method: options.writeMethod,
                holdSeconds: options.holdSeconds,
                containerPath: activeContainerURL.path,
                plistPathWithoutExtension: plistWithoutExt,
                originalData: bestData,
                spi: spi
            )
        }
    } else {
        print("\n--- Result Summary ---")
        print("  No readable `trackedApplications` payload in current mode.")
        if !options.interactive {
            print("  Next step: run with `--interactive` to test single-folder NSOpenPanel grant (no FDA required).")
        }
    }
}

MainActor.assumeIsolated {
    runMain()
}
