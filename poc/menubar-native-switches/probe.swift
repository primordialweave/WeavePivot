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
    var toggleAuto: Bool = false
    var writeMethod: String = "defaults"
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
        case "--toggle-auto":
            options.toggleAuto = true
            options.interactive = true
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
    let pairIndex: Int
    let valueIndex: Int
    let kind: String
    let bundleID: String
    let displayName: String
    let isAllowed: Bool?
    let keys: [String]
}

private func extractRelativeFilePath(from value: Any?) -> String? {
    if let str = value as? String {
        return URL(string: str)?.path ?? str
    }
    if let dict = value as? [String: Any], let rel = dict["relative"] as? String {
        return URL(string: rel)?.path ?? rel
    }
    return nil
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

    // macOS 27 encodes `Dictionary<AppKey, AppState>` via Swift PropertyListEncoder as
    // alternating `[keyDict, valueDict]` pairs:
    //   keyDict:   ["bundle": ["_0": "<bundleID>"]] or ["adhocBinary": ["_0": ["relative": "file://..."]]]
    //   valueDict: ["isAllowed": Bool, "location": ["relative": "file://..."], "menuItemLocations": ...]
    guard rawArray.count % 2 == 0 else {
        fputs("  [parse] unexpected odd element count (\(rawArray.count)) in trackedApplications\n", stdout)
        return nil
    }

    var summaries: [TrackedAppSummary] = []
    for pairIndex in stride(from: 0, to: rawArray.count, by: 2) {
        let keyDict = rawArray[pairIndex]
        let valueDict = rawArray[pairIndex + 1]
        let keys = (keyDict.allKeys.compactMap { $0 as? String } + valueDict.allKeys.compactMap { $0 as? String }).sorted()
        let isAllowed = valueDict["isAllowed"] as? Bool

        var kind = "unknown"
        var bundleID = "<unknown>"
        var displayName = "<unknown>"

        if let bundleContainer = keyDict["bundle"] as? [String: Any],
           let bid = bundleContainer["_0"] as? String {
            kind = "bundle"
            bundleID = bid
            displayName = bid
        } else if let adhocContainer = keyDict["adhocBinary"] as? [String: Any],
                  let binaryPath = extractRelativeFilePath(from: adhocContainer["_0"]) {
            kind = "adhoc"
            let name = URL(fileURLWithPath: binaryPath).lastPathComponent
            bundleID = "adhoc:\(name)"
            displayName = name
        }

        if let locationPath = extractRelativeFilePath(from: valueDict["location"]) {
            let url = URL(fileURLWithPath: locationPath)
            if let bundle = Bundle(url: url) {
                if bundleID == "<unknown>" {
                    bundleID = bundle.bundleIdentifier ?? url.deletingPathExtension().lastPathComponent
                }
                displayName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
            } else {
                displayName = url.deletingPathExtension().lastPathComponent
            }
        }

        summaries.append(TrackedAppSummary(
            pairIndex: pairIndex / 2,
            valueIndex: pairIndex + 1,
            kind: kind,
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
    print("  Total app pairs: \(summaries.count) (allowed=\(allowedCount), hidden=\(hiddenCount))")
    print("  Entry dict keys: \(allKeys.joined(separator: ", "))")
    for item in summaries {
        let state = item.isAllowed.map { $0 ? "ALLOW" : "HIDE " } ?? "UNSET"
        print("  [\(String(format: "%02d", item.pairIndex))] \(state) [\(item.kind)] \(item.bundleID)  (\(item.displayName))")
    }
}

// MARK: - Interactive NSOpenPanel Single-Folder Grant

@MainActor
private final class ControlCenterPanelDelegate: NSObject, NSOpenSavePanelDelegate {
    let expectedURL: URL
    weak var panel: NSOpenPanel?

    init(expectedURL: URL) {
        self.expectedURL = expectedURL.standardizedFileURL
    }

    func panel(_ sender: Any, validate url: URL) throws {
        let chosen = url.standardizedFileURL
        guard chosen == expectedURL else {
            panel?.message = "当前选中的是「\(chosen.lastPathComponent)」，并非目标目录。请直接定位或选中「\(expectedURL.lastPathComponent)」后再点确认。"
            throw NSError(
                domain: "com.primordialweave.native-switch-poc",
                code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey: "请选中「\(expectedURL.lastPathComponent)」文件夹本身（不要选外层 \(chosen.lastPathComponent)）。"
                ]
            )
        }
    }
}

@MainActor
private func requestSingleFolderGrant(defaultContainerURL: URL, isWriteTest: Bool) -> URL? {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    app.finishLaunching()
    NSRunningApplication.current.activate(options: [.activateAllWindows])
    app.activate()

    let panel = NSOpenPanel()
    let delegate = ControlCenterPanelDelegate(expectedURL: defaultContainerURL)
    delegate.panel = panel
    panel.delegate = delegate
    if isWriteTest {
        panel.title = "WeavePivot 原生开关 PoC — 无损写入与即时生效验证"
        panel.message = "顶部目录栏应显示「group.com.apple.controlcenter」；授权后将自动选定 1 个可见第三方图标，切换隐藏 3 秒后按原字节自动还原。"
        panel.prompt = "授权并开始无损测试"
    } else {
        panel.title = "WeavePivot 原生开关 PoC — 精确目录只读验证"
        panel.message = "顶部目录栏应显示「group.com.apple.controlcenter」；直接点击右下角「授权此目录（只读）」即可（若停在 Group Containers，请先单击列表中的 group.com.apple.controlcenter）。"
        panel.prompt = "授权此目录（只读）"
    }
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = false
    panel.showsHiddenFiles = true
    panel.level = .floating
    panel.directoryURL = defaultContainerURL
    panel.orderFrontRegardless()

    let response = panel.runModal()
    withExtendedLifetime(delegate) {}
    guard response == .OK, let selected = panel.url else {
        print("  NSOpenPanel cancelled by user.")
        return nil
    }
    print("  NSOpenPanel selected: \(redactPath(selected.path))")
    do {
        let bookmark = try selected.bookmarkData(options: [.withSecurityScope])
        print("  Security-scoped bookmark created: \(bookmark.count) bytes")
    } catch {
        print("  Security-scoped bookmark error: \(error.localizedDescription)")
    }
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
        let errPipe = Pipe()
        importProc.standardInput = inPipe
        importProc.standardOutput = FileHandle.nullDevice
        importProc.standardError = errPipe
        try importProc.run()
        inPipe.fileHandleForWriting.write(updatedBytes)
        try? inPipe.fileHandleForWriting.close()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        importProc.waitUntilExit()
        if importProc.terminationStatus != 0 {
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            print("    [defaults import stderr] status=\(importProc.terminationStatus) \(errText)")
            return false
        }
        return true
    } catch {
        return false
    }
}

private func visibleStatusBarWindowCount(forBundleID bundleID: String) -> Int {
    let pids = Set(
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { !$0.isTerminated }
            .map(\.processIdentifier)
    )
    guard !pids.isEmpty,
          let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
        return 0
    }
    var count = 0
    for entry in list {
        guard let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              pids.contains(pid),
              let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue,
              layer == 25,
              let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict),
              bounds.width > 1, bounds.height > 1, bounds.height <= 48 else {
            continue
        }
        count += 1
    }
    return count
}

private func selectAutoToggleTarget(from summaries: [TrackedAppSummary]) -> TrackedAppSummary? {
    let excludedPrefixes = ["com.apple.", "com.willxue.pw.weavepivot", "com.anthropic."]
    let candidates = summaries.filter { item in
        item.kind == "bundle"
            && item.isAllowed == true
            && !excludedPrefixes.contains(where: { item.bundleID.hasPrefix($0) })
    }
    // Prefer a running app that currently has an on-screen layer-25 status bar window right now.
    if let visible = candidates.first(where: { visibleStatusBarWindowCount(forBundleID: $0.bundleID) > 0 }) {
        return visible
    }
    // Fallback to any running allowed third-party app in trackedApplications.
    if let running = candidates.first(where: {
        !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID).filter { !$0.isTerminated }.isEmpty
    }) {
        return running
    }
    return candidates.first
}

private func pollStatusWindowTransition(
    bundleID: String,
    expectVisible: Bool,
    maxWaitSeconds: Double
) -> (reached: Bool, elapsedMs: Int, finalCount: Int) {
    let start = ContinuousClock.now
    let deadline = start + .milliseconds(Int(maxWaitSeconds * 1000))
    var lastCount = visibleStatusBarWindowCount(forBundleID: bundleID)
    while true {
        lastCount = visibleStatusBarWindowCount(forBundleID: bundleID)
        let matches = expectVisible ? (lastCount > 0) : (lastCount == 0)
        if matches {
            let d = start.duration(to: .now)
            let ms = Int(d.components.seconds * 1000) + Int(d.components.attoseconds / 1_000_000_000_000_000)
            return (true, ms, lastCount)
        }
        if ContinuousClock.now >= deadline {
            let d = start.duration(to: .now)
            let ms = Int(d.components.seconds * 1000) + Int(d.components.attoseconds / 1_000_000_000_000_000)
            return (false, ms, lastCount)
        }
        Thread.sleep(forTimeInterval: 0.05)
    }
}

private func runSingleMethodToggle(
    match: TrackedAppSummary,
    method: String,
    holdSeconds: Double,
    containerPath: String,
    plistPathWithoutExtension: String,
    originalData: Data,
    mutatedData: Data,
    toggledAllowed: Bool,
    spi: CFPreferencesContainerSPI
) -> Bool {
    print("\n--- [Toggle Trial] method=\(method) target=\(match.bundleID) (\(match.displayName)) ---")
    let beforeWindows = visibleStatusBarWindowCount(forBundleID: match.bundleID)
    print("  [BEFORE] onScreenStatusWindows=\(beforeWindows)")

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
        let readbackCF = spi.copyTrackedApplicationsData(containerPath: containerPath)
        let exactMatch = (readbackCF == originalData)
        print("  [RESTORE] method=\(method) synced=\(restored) elapsed=\(elapsed) exactByteMatch=\(exactMatch)")
        if beforeWindows > 0 {
            let reappear = pollStatusWindowTransition(
                bundleID: match.bundleID,
                expectVisible: true,
                maxWaitSeconds: 2.5
            )
            print("  [RESTORE-UI] reappeared=\(reappear.reached) elapsedMs=\(reappear.elapsedMs) statusWindows=\(reappear.finalCount)")
        }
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
       let afterMatch = afterSummaries.first(where: { $0.bundleID == match.bundleID }) {
        print("  [READBACK-CFPREFS] isAllowed=\(String(describing: afterMatch.isAllowed)) (expected \(toggledAllowed))")
    } else {
        print("  [READBACK-CFPREFS] failed to decode after write")
    }

    var uiTransitioned = false
    if beforeWindows > 0 && toggledAllowed == false {
        let hideCheck = pollStatusWindowTransition(
            bundleID: match.bundleID,
            expectVisible: false,
            maxWaitSeconds: holdSeconds
        )
        uiTransitioned = hideCheck.reached
        print("  [HIDE-UI] disappeared=\(hideCheck.reached) elapsedMs=\(hideCheck.elapsedMs) statusWindows=\(hideCheck.finalCount)")
        if hideCheck.reached {
            let remaining = max(0.3, min(1.5, holdSeconds - Double(hideCheck.elapsedMs) / 1000.0))
            Thread.sleep(forTimeInterval: remaining)
        }
    } else {
        print("  Holding toggled state for \(holdSeconds)s...")
        Thread.sleep(forTimeInterval: holdSeconds)
    }
    return uiTransitioned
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
    print("\n=== Lossless Live Toggle Test (bundleID=\(targetBundleID), primaryMethod=\(method), hold=\(holdSeconds)s) ===")
    let backupURL = URL(fileURLWithPath: "/private/tmp/weavepivot-native-switch-backup.bin")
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
    print("  Target found at pair \(match.pairIndex) (valueIndex=\(match.valueIndex)): current isAllowed=\(originalAllowed) -> flipping to \(toggledAllowed)")

    mutableEntries[match.valueIndex]["isAllowed"] = toggledAllowed
    guard let mutatedData = try? PropertyListSerialization.data(
        fromPropertyList: mutableEntries,
        format: .binary,
        options: 0
    ) else {
        print("  ABORT: failed to serialize mutated binary plist.")
        return
    }

    let primaryHid = runSingleMethodToggle(
        match: match,
        method: method,
        holdSeconds: holdSeconds,
        containerPath: containerPath,
        plistPathWithoutExtension: plistPathWithoutExtension,
        originalData: originalData,
        mutatedData: mutatedData,
        toggledAllowed: toggledAllowed,
        spi: spi
    )

    // Compare the alternate method too if primary was "defaults" so we know whether BOTH or ONLY cfprefs triggers live MenuBarAgent updates!
    if method == "defaults" {
        print("\n=== Secondary Comparison Trial (`cfprefs` vs `defaults`, primaryHid=\(primaryHid)) ===")
        _ = runSingleMethodToggle(
            match: match,
            method: "cfprefs",
            holdSeconds: holdSeconds,
            containerPath: containerPath,
            plistPathWithoutExtension: plistPathWithoutExtension,
            originalData: originalData,
            mutatedData: mutatedData,
            toggledAllowed: toggledAllowed,
            spi: spi
        )
    }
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
        let isWriteTest = (options.toggleBundleID != nil || options.toggleAuto)
        guard let grantedURL = requestSingleFolderGrant(defaultContainerURL: defaultContainerURL, isWriteTest: isWriteTest) else {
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
        let resolvedTargetBundleID: String?
        if let explicit = options.toggleBundleID {
            resolvedTargetBundleID = explicit
        } else if options.toggleAuto {
            let picked = selectAutoToggleTarget(from: summaries)
            if let picked {
                print("\n  [AUTO-TARGET] Selected running visible app: \(picked.bundleID) (\(picked.displayName))")
            } else {
                print("\n  [AUTO-TARGET] No eligible third-party bundle found.")
            }
            resolvedTargetBundleID = picked?.bundleID
        } else {
            resolvedTargetBundleID = nil
        }

        if let targetBundleID = resolvedTargetBundleID {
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
