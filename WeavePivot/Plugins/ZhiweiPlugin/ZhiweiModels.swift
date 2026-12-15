import Foundation
import WeavePluginKit

/// Decoupled host hooks for `WeaveZhiweiPlugin` (`知微`, ADR-034) so it stays zero-UI
/// and strictly isolated from sibling plugins (`BKD-03`, `BKD-08`).
public struct ZhiweiPluginHostActions: Sendable {
    public var isMistEnabled: @Sendable () -> Bool
    public var localize: @Sendable (String) -> String
    public var onLiveStateChanged: @Sendable () -> Void
    public var onSettingsChanged: @Sendable () -> Void
    public var onTransientPulse: @Sendable (IslandTransientPulse) -> Void
    public var onDismissTransientPulses: @Sendable () -> Void
    public var onOpenCompartment: @Sendable () -> Void
    public var openFile: @Sendable (URL) -> Bool
    public var revealInFinder: @Sendable (URL) -> Void
    public var collectFileToDesk: @Sendable (URL) async -> Bool
    public var ejectVolume: @Sendable (URL) async -> Bool
    public var setAutoMistEnabled: @Sendable (Bool) -> Void
    public var copyTextToClipboard: @Sendable (String) -> Void
    public var playCompletionFeedback: @Sendable () -> Void

    public init(
        isMistEnabled: @escaping @Sendable () -> Bool = { false },
        localize: @escaping @Sendable (String) -> String = { $0 },
        onLiveStateChanged: @escaping @Sendable () -> Void = {},
        onSettingsChanged: @escaping @Sendable () -> Void = {},
        onTransientPulse: @escaping @Sendable (IslandTransientPulse) -> Void = { _ in },
        onDismissTransientPulses: @escaping @Sendable () -> Void = {},
        onOpenCompartment: @escaping @Sendable () -> Void = {},
        openFile: @escaping @Sendable (URL) -> Bool = { _ in false },
        revealInFinder: @escaping @Sendable (URL) -> Void = { _ in },
        collectFileToDesk: @escaping @Sendable (URL) async -> Bool = { _ in false },
        ejectVolume: @escaping @Sendable (URL) async -> Bool = { _ in false },
        setAutoMistEnabled: @escaping @Sendable (Bool) -> Void = { _ in },
        copyTextToClipboard: @escaping @Sendable (String) -> Void = { _ in },
        playCompletionFeedback: @escaping @Sendable () -> Void = {}
    ) {
        self.isMistEnabled = isMistEnabled
        self.localize = localize
        self.onLiveStateChanged = onLiveStateChanged
        self.onSettingsChanged = onSettingsChanged
        self.onTransientPulse = onTransientPulse
        self.onDismissTransientPulses = onDismissTransientPulses
        self.onOpenCompartment = onOpenCompartment
        self.openFile = openFile
        self.revealInFinder = revealInFinder
        self.collectFileToDesk = collectFileToDesk
        self.ejectVolume = ejectVolume
        self.setAutoMistEnabled = setAutoMistEnabled
        self.copyTextToClipboard = copyTextToClipboard
        self.playCompletionFeedback = playCompletionFeedback
    }
}

/// User-configurable toggles and thresholds for `WeaveZhiweiPlugin` (`ADR-034`).
public struct ZhiweiConfiguration: Codable, Sendable, Equatable {
    public var powerEnabled: Bool
    public var mediaHardwareEnabled: Bool
    public var volumeEnabled: Bool
    public var brightnessEnabled: Bool
    public var downloadsEnabled: Bool
    public var timerEnabled: Bool
    public var bluetoothEnabled: Bool
    public var bluetoothEnhancedBridgeEnabled: Bool
    public var networkEnabled: Bool
    public var displayEnabled: Bool
    public var inputSourceEnabled: Bool
    public var externalVolumesEnabled: Bool
    public var agentHooksEnabled: Bool
    public var autoMistOnScreenShareEnabled: Bool
    public var focusQuietEnabled: Bool
    public var completionChimeEnabled: Bool
    public var finderCopyProgressEnabled: Bool
    public var volumeKeyHudTakeoverEnabled: Bool
    public var transientPulsesEnabled: Bool
    public var lowBatteryThreshold: Int
    public var pomodoroMinutes: Int
    public var shortBreakMinutes: Int

    public init(
        powerEnabled: Bool = true,
        mediaHardwareEnabled: Bool = true,
        volumeEnabled: Bool = true,
        brightnessEnabled: Bool = true,
        downloadsEnabled: Bool = true,
        timerEnabled: Bool = true,
        bluetoothEnabled: Bool = true,
        bluetoothEnhancedBridgeEnabled: Bool = true,
        networkEnabled: Bool = true,
        displayEnabled: Bool = true,
        inputSourceEnabled: Bool = true,
        externalVolumesEnabled: Bool = true,
        agentHooksEnabled: Bool = true,
        autoMistOnScreenShareEnabled: Bool = true,
        focusQuietEnabled: Bool = false,
        completionChimeEnabled: Bool = true,
        finderCopyProgressEnabled: Bool = false,
        volumeKeyHudTakeoverEnabled: Bool = false,
        transientPulsesEnabled: Bool = true,
        lowBatteryThreshold: Int = 20,
        pomodoroMinutes: Int = 25,
        shortBreakMinutes: Int = 5
    ) {
        self.powerEnabled = powerEnabled
        self.mediaHardwareEnabled = mediaHardwareEnabled
        self.volumeEnabled = volumeEnabled
        self.brightnessEnabled = brightnessEnabled
        self.downloadsEnabled = downloadsEnabled
        self.timerEnabled = timerEnabled
        self.bluetoothEnabled = bluetoothEnabled
        self.bluetoothEnhancedBridgeEnabled = bluetoothEnhancedBridgeEnabled
        self.networkEnabled = networkEnabled
        self.displayEnabled = displayEnabled
        self.inputSourceEnabled = inputSourceEnabled
        self.externalVolumesEnabled = externalVolumesEnabled
        self.agentHooksEnabled = agentHooksEnabled
        self.autoMistOnScreenShareEnabled = autoMistOnScreenShareEnabled
        self.focusQuietEnabled = focusQuietEnabled
        self.completionChimeEnabled = completionChimeEnabled
        self.finderCopyProgressEnabled = finderCopyProgressEnabled
        self.volumeKeyHudTakeoverEnabled = volumeKeyHudTakeoverEnabled
        self.transientPulsesEnabled = transientPulsesEnabled
        self.lowBatteryThreshold = min(35, max(5, lowBatteryThreshold))
        self.pomodoroMinutes = min(90, max(5, pomodoroMinutes))
        self.shortBreakMinutes = min(30, max(1, shortBreakMinutes))
    }

    public static let defaults = ZhiweiConfiguration()
}

/// Public IOKit power source snapshot (`IOPSCopyPowerSourcesInfo`).
public struct ZhiweiPowerSnapshot: Sendable, Equatable {
    public let hasBattery: Bool
    public let percentage: Int?
    public let isCharging: Bool
    public let isPluggedIn: Bool
    public let isLowPowerMode: Bool
    public let timeRemainingMinutes: Int?

    public init(
        hasBattery: Bool = false,
        percentage: Int? = nil,
        isCharging: Bool = false,
        isPluggedIn: Bool = true,
        isLowPowerMode: Bool = false,
        timeRemainingMinutes: Int? = nil
    ) {
        self.hasBattery = hasBattery
        self.percentage = percentage.map { min(100, max(0, $0)) }
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.isLowPowerMode = isLowPowerMode
        self.timeRemainingMinutes = timeRemainingMinutes.flatMap { $0 > 0 ? $0 : nil }
    }

    public func isLowBattery(threshold: Int) -> Bool {
        guard hasBattery, !isCharging, !isPluggedIn, let pct = percentage else { return false }
        return pct <= threshold
    }
}

/// Public CoreAudio snapshot (volume, mute, output routing, microphone in-use & mute).
public struct ZhiweiAudioSnapshot: Sendable, Equatable {
    public let outputVolume: Double
    public let isOutputMuted: Bool
    public let defaultOutputDeviceID: String
    public let defaultOutputDeviceName: String
    public let outputDevices: [JadeLivePulseAudioDevice]
    public let isMicrophoneInUse: Bool
    public let isMicrophoneMuted: Bool

    public init(
        outputVolume: Double = 0.5,
        isOutputMuted: Bool = false,
        defaultOutputDeviceID: String = "",
        defaultOutputDeviceName: String = "",
        outputDevices: [JadeLivePulseAudioDevice] = [],
        isMicrophoneInUse: Bool = false,
        isMicrophoneMuted: Bool = false
    ) {
        self.outputVolume = min(1.0, max(0.0, outputVolume))
        self.isOutputMuted = isOutputMuted
        self.defaultOutputDeviceID = defaultOutputDeviceID
        self.defaultOutputDeviceName = defaultOutputDeviceName
        self.outputDevices = outputDevices
        self.isMicrophoneInUse = isMicrophoneInUse
        self.isMicrophoneMuted = isMicrophoneMuted
    }
}

/// Public CoreMediaIO camera in-use snapshot.
public struct ZhiweiCameraSnapshot: Sendable, Equatable {
    public let isCameraInUse: Bool
    public let activeDeviceCount: Int

    public init(isCameraInUse: Bool = false, activeDeviceCount: Int = 0) {
        self.isCameraInUse = isCameraInUse
        self.activeDeviceCount = max(0, activeDeviceCount)
    }
}

/// Browser download item tracked from `~/Downloads` (read-only, non-destructive).
public struct ZhiweiDownloadEntry: Sendable, Equatable, Identifiable {
    public let id: String
    public let fileName: String
    public let browserLabel: String?
    public let bytesCompleted: Int64
    public let bytesTotal: Int64?
    public let fractionOverride: Double?
    public let bytesPerSecond: Double?
    public let isCompleted: Bool
    public let targetURL: URL?
    public let updatedAt: Date

    public init(
        id: String,
        fileName: String,
        browserLabel: String? = nil,
        bytesCompleted: Int64,
        bytesTotal: Int64? = nil,
        fractionOverride: Double? = nil,
        bytesPerSecond: Double? = nil,
        isCompleted: Bool = false,
        targetURL: URL? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.fileName = fileName
        self.browserLabel = browserLabel
        self.bytesCompleted = max(0, bytesCompleted)
        self.bytesTotal = bytesTotal.flatMap { $0 > 0 ? $0 : nil }
        self.fractionOverride = fractionOverride.map { min(1.0, max(0.0, $0)) }
        self.bytesPerSecond = bytesPerSecond.flatMap { $0 > 0 ? $0 : nil }
        self.isCompleted = isCompleted
        self.targetURL = targetURL
        self.updatedAt = updatedAt
    }

    public var progress: Double? {
        if isCompleted { return 1.0 }
        if let bytesTotal, bytesTotal > 0 {
            return min(1.0, max(0.0, Double(bytesCompleted) / Double(bytesTotal)))
        }
        return fractionOverride
    }
}

/// Pure parsing & formatting helpers for `WeaveZhiweiPlugin`.
public enum ZhiweiFormatters {
    public static func formatClock(seconds rawSeconds: Int) -> String {
        let clamped = max(0, rawSeconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let seconds = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    public static func formatTimeRemaining(minutes: Int?) -> String? {
        guard let minutes, minutes > 0, minutes < 48 * 60 else { return nil }
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 {
            return "\(hours)h \(mins)m"
        }
        return "\(mins)m"
    }

    public static func formatBytes(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        let value = Double(clamped)
        if value >= 1_073_741_824 {
            return String(format: "%.1f GB", value / 1_073_741_824)
        }
        if value >= 1_048_576 {
            return String(format: "%.1f MB", value / 1_048_576)
        }
        if value >= 1_024 {
            return String(format: "%.0f KB", value / 1_024)
        }
        return "\(clamped) B"
    }

    public static func formatRate(_ bytesPerSecond: Double?) -> String? {
        guard let bytesPerSecond, bytesPerSecond >= 512 else { return nil }
        return "\(formatBytes(Int64(bytesPerSecond)))/s"
    }
}

/// Snapshot of a system-published `NSProgress` file operation inside `~/Downloads` (Chrome, Safari, Firefox, Finder, AirDrop).
public struct ZhiweiProgressObservation: Sendable, Equatable {
    public let id: String
    public let fileURL: URL?
    public let fileName: String
    public let operationLabel: String?
    public let bytesCompleted: Int64?
    public let bytesTotal: Int64?
    public let fractionCompleted: Double?
    public let bytesPerSecond: Double?

    public init(
        id: String,
        fileURL: URL?,
        fileName: String,
        operationLabel: String? = nil,
        bytesCompleted: Int64? = nil,
        bytesTotal: Int64? = nil,
        fractionCompleted: Double? = nil,
        bytesPerSecond: Double? = nil
    ) {
        self.id = id
        self.fileURL = fileURL
        self.fileName = fileName
        self.operationLabel = operationLabel
        self.bytesCompleted = bytesCompleted.flatMap { $0 >= 0 ? $0 : nil }
        self.bytesTotal = bytesTotal.flatMap { $0 > 0 ? $0 : nil }
        self.fractionCompleted = fractionCompleted.map { min(1.0, max(0.0, $0)) }
        self.bytesPerSecond = bytesPerSecond.flatMap { $0 > 0 ? $0 : nil }
    }
}

/// Pure parser for Safari `.download/Info.plist` bundles, Chromium/Firefox partial filenames, and `NSProgress` merging.
public enum ZhiweiDownloadParser {
    public struct SafariProgress: Sendable, Equatable {
        public let fileName: String
        public let bytesCompleted: Int64
        public let bytesTotal: Int64?
    }

    public struct PartialMatch: Sendable, Equatable {
        public let finalFileName: String
        public let browserLabel: String
        public let isSafariBundle: Bool
        public let isTemporaryUnconfirmedName: Bool

        public init(
            finalFileName: String,
            browserLabel: String,
            isSafariBundle: Bool,
            isTemporaryUnconfirmedName: Bool = false
        ) {
            self.finalFileName = finalFileName
            self.browserLabel = browserLabel
            self.isSafariBundle = isSafariBundle
            self.isTemporaryUnconfirmedName = isTemporaryUnconfirmedName
        }
    }

    /// Classifies a filename inside `~/Downloads` as an active browser partial download, if applicable.
    public static func classifyPartialFileName(_ name: String) -> PartialMatch? {
        let lower = name.lowercased()
        if lower.hasSuffix(".download"), name.count > 9 {
            let finalName = String(name.dropLast(9))
            return PartialMatch(finalFileName: finalName, browserLabel: "Safari", isSafariBundle: true)
        }
        if lower.hasSuffix(".crdownload"), name.count > 11 {
            let finalName = String(name.dropLast(11))
            let isUnconfirmed = finalName.lowercased().hasPrefix("unconfirmed ")
            return PartialMatch(
                finalFileName: finalName,
                browserLabel: "Chromium",
                isSafariBundle: false,
                isTemporaryUnconfirmedName: isUnconfirmed
            )
        }
        if lower.hasSuffix(".part"), name.count > 5 {
            let finalName = String(name.dropLast(5))
            return PartialMatch(finalFileName: finalName, browserLabel: "Firefox", isSafariBundle: false)
        }
        if lower.hasSuffix(".opdownload"), name.count > 11 {
            let finalName = String(name.dropLast(11))
            return PartialMatch(finalFileName: finalName, browserLabel: "Opera", isSafariBundle: false)
        }
        if lower.hasSuffix(".aria2"), name.count > 6 {
            let finalName = String(name.dropLast(6))
            return PartialMatch(finalFileName: finalName, browserLabel: "aria2", isSafariBundle: false)
        }
        if lower.hasSuffix(".downloading"), name.count > 12 {
            let finalName = String(name.dropLast(12))
            return PartialMatch(finalFileName: finalName, browserLabel: "Browser", isSafariBundle: false)
        }
        return nil
    }

    /// Parses Safari's `.download/Info.plist` XML or binary plist payload for exact download byte progress.
    public static func parseSafariDownloadPlist(data: Data, fallbackFileName: String) -> SafariProgress? {
        guard let raw = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = raw as? [String: Any] else {
            return nil
        }
        let soFar = (dict["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.int64Value ?? 0
        let totalRaw = (dict["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.int64Value
        let total = totalRaw.flatMap { $0 > 0 ? $0 : nil }
        let entryPath = dict["DownloadEntryPath"] as? String
        let resolvedName: String = if let entryPath, !entryPath.isEmpty {
            URL(fileURLWithPath: entryPath).lastPathComponent
        } else {
            fallbackFileName
        }
        return SafariProgress(
            fileName: resolvedName,
            bytesCompleted: max(0, soFar),
            bytesTotal: total
        )
    }

    /// Merges filesystem partial-file entries with live macOS `NSProgress` file-operation observations
    /// (Chrome, Safari, Firefox, Edge, Arc, Finder copies, AirDrop) without duplicate rows.
    public static func mergeActiveEntries(
        filesystemEntries: [ZhiweiDownloadEntry],
        progressObservations: [ZhiweiProgressObservation],
        downloadsDirectoryURL: URL,
        now: Date = Date()
    ) -> [ZhiweiDownloadEntry] {
        let normalizedDirPath = downloadsDirectoryURL.standardizedFileURL.path
        let validProgress = progressObservations.filter { obs in
            guard !obs.fileName.isEmpty else { return false }
            if let url = obs.fileURL, url.standardizedFileURL.path == normalizedDirPath {
                return false
            }
            return true
        }

        var consumedProgressIDs = Set<String>()
        var merged: [ZhiweiDownloadEntry] = []

        func cleanDisplayName(from rawName: String) -> String {
            if let match = classifyPartialFileName(rawName) {
                return match.finalFileName
            }
            return rawName
        }

        // 1. Pair each filesystem partial with any matching live `NSProgress` observation.
        var unmatchedUnconfirmedIndices: [Int] = []
        for fsItem in filesystemEntries {
            let fsPartialName = fsItem.targetURL?.lastPathComponent ?? ""
            let directMatch = validProgress.first { obs in
                guard !consumedProgressIDs.contains(obs.id) else { return false }
                let obsRawName = obs.fileURL?.lastPathComponent ?? obs.fileName
                let obsCleanName = cleanDisplayName(from: obsRawName)
                if !fsPartialName.isEmpty && obsRawName == fsPartialName { return true }
                if obsCleanName == fsItem.fileName || obs.fileName == fsItem.fileName { return true }
                return false
            }
            if let obs = directMatch {
                consumedProgressIDs.insert(obs.id)
                merged.append(combine(fsItem: fsItem, progress: obs, cleanName: cleanDisplayName(from: obs.fileName), now: now))
            } else {
                if fsItem.fileName.lowercased().hasPrefix("unconfirmed ") {
                    unmatchedUnconfirmedIndices.append(merged.count)
                }
                merged.append(fsItem)
            }
        }

        // 2. Pair unmatched Chromium `Unconfirmed *.crdownload` partials with unmatched `NSProgress` observations
        //    (Chrome often publishes `NSProgress` with the final target filename while writing to `Unconfirmed <id>.crdownload`).
        let remainingProgress = validProgress.filter { !consumedProgressIDs.contains($0.id) }
        if !unmatchedUnconfirmedIndices.isEmpty && !remainingProgress.isEmpty {
            var remainingCursor = 0
            for idx in unmatchedUnconfirmedIndices where remainingCursor < remainingProgress.count {
                let obs = remainingProgress[remainingCursor]
                remainingCursor += 1
                consumedProgressIDs.insert(obs.id)
                let fsItem = merged[idx]
                merged[idx] = combine(
                    fsItem: fsItem,
                    progress: obs,
                    cleanName: cleanDisplayName(from: obs.fileName),
                    now: now
                )
            }
        }

        // 3. Append any remaining standalone `NSProgress` observations (e.g. Finder file copy, AirDrop, or pre-rename Chrome progress).
        for obs in validProgress where !consumedProgressIDs.contains(obs.id) {
            let displayName = cleanDisplayName(from: obs.fileName)
            let inferredBrowser = obs.operationLabel
                ?? classifyPartialFileName(obs.fileURL?.lastPathComponent ?? obs.fileName)?.browserLabel
            merged.append(
                ZhiweiDownloadEntry(
                    id: "progress:\(obs.id)",
                    fileName: displayName,
                    browserLabel: inferredBrowser,
                    bytesCompleted: obs.bytesCompleted ?? 0,
                    bytesTotal: obs.bytesTotal,
                    fractionOverride: obs.fractionCompleted,
                    bytesPerSecond: obs.bytesPerSecond,
                    isCompleted: false,
                    targetURL: obs.fileURL,
                    updatedAt: now
                )
            )
        }

        merged.sort { $0.fileName.localizedCaseInsensitiveCompare($1.fileName) == .orderedAscending }
        return merged
    }

    private static func combine(
        fsItem: ZhiweiDownloadEntry,
        progress obs: ZhiweiProgressObservation,
        cleanName: String,
        now: Date
    ) -> ZhiweiDownloadEntry {
        let resolvedName: String = if !cleanName.isEmpty && !cleanName.lowercased().hasPrefix("unconfirmed ") {
            cleanName
        } else {
            fsItem.fileName
        }
        let bytesCompleted = max(fsItem.bytesCompleted, obs.bytesCompleted ?? 0)
        let bytesTotal = obs.bytesTotal ?? fsItem.bytesTotal
        let fraction = obs.fractionCompleted ?? fsItem.progress
        let rate = obs.bytesPerSecond ?? fsItem.bytesPerSecond
        return ZhiweiDownloadEntry(
            id: fsItem.id,
            fileName: resolvedName,
            browserLabel: fsItem.browserLabel ?? obs.operationLabel,
            bytesCompleted: bytesCompleted,
            bytesTotal: bytesTotal,
            fractionOverride: fraction,
            bytesPerSecond: rate,
            isCompleted: false,
            targetURL: fsItem.targetURL ?? obs.fileURL,
            updatedAt: now
        )
    }
}

// MARK: - Phase 2 Models & Pure Parsers (Bluetooth/HID Battery, Network/VPN, External Display)

/// Public IORegistry battery reading for a connected wireless peripheral (Bluetooth headset / keyboard / mouse / trackpad).
public struct ZhiweiPeripheralBatteryEntry: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let transport: String
    public let vendorID: Int?
    public let batteryPercent: Int?
    public let leftPercent: Int?
    public let rightPercent: Int?
    public let casePercent: Int?

    public init(
        id: String,
        name: String,
        transport: String = "Bluetooth",
        vendorID: Int? = nil,
        batteryPercent: Int? = nil,
        leftPercent: Int? = nil,
        rightPercent: Int? = nil,
        casePercent: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.transport = transport
        self.vendorID = vendorID
        self.batteryPercent = batteryPercent.map { min(100, max(0, $0)) }
        self.leftPercent = leftPercent.map { min(100, max(0, $0)) }
        self.rightPercent = rightPercent.map { min(100, max(0, $0)) }
        self.casePercent = casePercent.map { min(100, max(0, $0)) }
    }

    public var hasBatteryReading: Bool {
        batteryPercent != nil || leftPercent != nil || rightPercent != nil || casePercent != nil
    }
}

/// Pure parser & reconciler combining CoreAudio wireless output devices with public IOKit HID battery entries.
public enum ZhiweiPeripheralBatteryParser {
    public static func parse(properties: [String: Any], fallbackID: String = "") -> ZhiweiPeripheralBatteryEntry? {
        let transport = (properties["Transport"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let isWireless = transport.localizedCaseInsensitiveContains("bluetooth")
            || transport.localizedCaseInsensitiveContains("wireless")
        let single = intValue(properties["BatteryPercent"])
            ?? intValue(properties["BatteryPercentCombined"])
            ?? intValue(properties["BatteryPercentSingle"])
        let left = intValue(properties["BatteryPercentLeft"])
        let right = intValue(properties["BatteryPercentRight"])
        let box = intValue(properties["BatteryPercentCase"])
        guard isWireless || left != nil || right != nil || box != nil else { return nil }
        guard single != nil || left != nil || right != nil || box != nil else { return nil }

        let rawName = (properties["Product"] as? String ?? properties["Name"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let name = rawName.isEmpty ? "Bluetooth Device" : rawName
        let addr = (properties["DeviceAddress"] as? String ?? properties["SerialNumber"] as? String ?? fallbackID)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let id = addr.isEmpty ? "bt:\(name.lowercased())" : "bt:\(addr.lowercased())"
        return ZhiweiPeripheralBatteryEntry(
            id: id,
            name: name,
            transport: transport.isEmpty ? "Bluetooth" : transport,
            vendorID: intValue(properties["VendorID"]),
            batteryPercent: single,
            leftPercent: left,
            rightPercent: right,
            casePercent: box
        )
    }

    /// Merges connected CoreAudio Bluetooth/AirPlay devices with IOKit wireless HID battery readings
    /// so headsets show both active routing and any available single/per-bud/case battery percentages.
    public static func merge(
        audioDevices: [JadeLivePulseAudioDevice],
        peripheralBatteries: [ZhiweiPeripheralBatteryEntry]
    ) -> [JadeLivePulseBluetoothDevice] {
        var remainingBatteries = peripheralBatteries
        var result: [JadeLivePulseBluetoothDevice] = []

        for audio in audioDevices where audio.transport.isWirelessHeadsetOrAudio {
            let matchIndex = remainingBatteries.firstIndex { entry in
                namesLikelyMatch(audio.name, entry.name)
            }
            let matched = matchIndex.map { remainingBatteries.remove(at: $0) }
            result.append(
                JadeLivePulseBluetoothDevice(
                    id: "audio:\(audio.id)",
                    name: audio.name,
                    isAudioDevice: true,
                    isActiveOutput: audio.isDefault,
                    batteryPercent: matched?.batteryPercent,
                    leftPercent: matched?.leftPercent,
                    rightPercent: matched?.rightPercent,
                    casePercent: matched?.casePercent
                )
            )
        }

        for entry in remainingBatteries where entry.hasBatteryReading {
            result.append(
                JadeLivePulseBluetoothDevice(
                    id: entry.id,
                    name: entry.name,
                    isAudioDevice: false,
                    isActiveOutput: false,
                    batteryPercent: entry.batteryPercent,
                    leftPercent: entry.leftPercent,
                    rightPercent: entry.rightPercent,
                    casePercent: entry.casePercent
                )
            )
        }
        return result
    }

    private static func namesLikelyMatch(_ lhs: String, _ rhs: String) -> Bool {
        let a = lhs.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let b = rhs.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a == b || a.contains(b) || b.contains(a)
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let n = raw as? Int { return n }
        if let n = raw as? NSNumber { return n.intValue }
        return nil
    }
}

/// Public local network path & VPN snapshot (`NWPathMonitor` + `getifaddrs`; zero outbound network requests).
public struct ZhiweiNetworkSnapshot: Sendable, Equatable {
    public let kind: JadeLivePulseNetworkKind
    public let isOnline: Bool
    public let isVPNActive: Bool
    public let isExpensive: Bool
    public let interfaceName: String?

    public init(
        kind: JadeLivePulseNetworkKind = .wifi,
        isOnline: Bool = true,
        isVPNActive: Bool = false,
        isExpensive: Bool = false,
        interfaceName: String? = nil
    ) {
        self.kind = kind
        self.isOnline = isOnline
        self.isVPNActive = isVPNActive
        self.isExpensive = isExpensive
        self.interfaceName = interfaceName
    }

    public var declarativeState: JadeLivePulseNetworkState {
        JadeLivePulseNetworkState(
            kind: kind,
            isOnline: isOnline,
            isVPNActive: isVPNActive,
            isExpensive: isExpensive,
            interfaceName: interfaceName
        )
    }
}

/// Pure VPN & network-kind classification helpers.
public enum ZhiweiNetworkClassifier {
    public static func isTunnelInterfaceName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasPrefix("utun")
            || lower.hasPrefix("ipsec")
            || lower.hasPrefix("ppp")
            || lower.hasPrefix("tun")
    }

    public static func classify(
        isSatisfied: Bool,
        usesWiFi: Bool,
        usesWired: Bool,
        usesCellular: Bool,
        isExpensive: Bool,
        isVPNActive: Bool,
        primaryInterfaceName: String?
    ) -> ZhiweiNetworkSnapshot {
        guard isSatisfied else {
            return ZhiweiNetworkSnapshot(
                kind: .offline,
                isOnline: false,
                isVPNActive: false,
                isExpensive: false,
                interfaceName: nil
            )
        }
        let kind: JadeLivePulseNetworkKind = if usesWired {
            .wired
        } else if usesCellular || (usesWiFi && isExpensive) {
            .hotspot
        } else if usesWiFi {
            .wifi
        } else {
            .other
        }
        return ZhiweiNetworkSnapshot(
            kind: kind,
            isOnline: true,
            isVPNActive: isVPNActive,
            isExpensive: isExpensive,
            interfaceName: primaryInterfaceName
        )
    }
}

/// One online CoreGraphics display entry (`ADR-034` Phase 2).
public struct ZhiweiDisplayEntry: Sendable, Equatable, Identifiable {
    public let id: UInt32
    public let isBuiltIn: Bool
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let refreshRateHz: Int?

    public init(
        id: UInt32,
        isBuiltIn: Bool,
        pixelWidth: Int,
        pixelHeight: Int,
        refreshRateHz: Int? = nil
    ) {
        self.id = id
        self.isBuiltIn = isBuiltIn
        self.pixelWidth = max(0, pixelWidth)
        self.pixelHeight = max(0, pixelHeight)
        self.refreshRateHz = refreshRateHz.flatMap { $0 > 0 ? $0 : nil }
    }

    public var summaryLabel: String {
        if let hz = refreshRateHz {
            return "\(pixelWidth)×\(pixelHeight) · \(hz)Hz"
        }
        return "\(pixelWidth)×\(pixelHeight)"
    }
}

/// Public CoreGraphics display topology snapshot (`ADR-034` Phase 2).
public struct ZhiweiDisplaySnapshot: Sendable, Equatable {
    public let displays: [ZhiweiDisplayEntry]

    public init(displays: [ZhiweiDisplayEntry] = []) {
        self.displays = displays
    }

    public var externalDisplays: [ZhiweiDisplayEntry] {
        displays.filter { !$0.isBuiltIn }
    }

    public var declarativeState: JadeLivePulseDisplayState {
        JadeLivePulseDisplayState(
            totalCount: displays.count,
            externalCount: externalDisplays.count,
            primaryExternalSummary: externalDisplays.first?.summaryLabel
        )
    }
}

// MARK: - Phase 2 Completion Models (Input/CapsLock, External Disk, AI Agent Hook, Screen Sharing)

/// Keyboard input source & Caps Lock state (`Carbon.HIToolbox` + `NSEvent.flagsChanged`, `ADR-034` Phase 2).
public struct ZhiweiInputSnapshot: Sendable, Equatable {
    public let sourceID: String
    public let localizedName: String
    public let shortBadge: String
    public let isCapsLockOn: Bool

    public init(
        sourceID: String = "",
        localizedName: String = "",
        shortBadge: String? = nil,
        isCapsLockOn: Bool = false
    ) {
        self.sourceID = sourceID
        self.localizedName = localizedName
        self.shortBadge = shortBadge ?? ZhiweiInputSourceFormatter.shortBadge(localizedName: localizedName, sourceID: sourceID)
        self.isCapsLockOn = isCapsLockOn
    }
}

/// Pure compact badge formatter for macOS keyboard input sources (fits 40 pt symmetric Island wing cleanly).
public enum ZhiweiInputSourceFormatter {
    public static func shortBadge(localizedName: String, sourceID: String) -> String {
        let lowerID = sourceID.lowercased()
        let trimmedName = localizedName.trimmingCharacters(in: .whitespacesAndNewlines)
        if lowerID.contains("keylayout.abc") || lowerID.contains("keylayout.us") || trimmedName.uppercased() == "ABC" || trimmedName.uppercased() == "U.S." {
            return "ABC"
        }
        if lowerID.contains("pinyin") || lowerID.contains("scim") || lowerID.contains("wetype") || lowerID.contains("sogou") || lowerID.contains("rime") {
            return "拼"
        }
        if lowerID.contains("wubi") {
            return "五"
        }
        if lowerID.contains("zhuyin") || lowerID.contains("tcim") || lowerID.contains("cangjie") {
            return "繁"
        }
        if lowerID.contains("japanese") || lowerID.contains("kotoeri") || lowerID.contains("hiragana") {
            return "あ"
        }
        if lowerID.contains("korean") {
            return "한"
        }
        if !trimmedName.isEmpty {
            return String(trimmedName.prefix(3))
        }
        return "KB"
    }
}

/// One mounted external / removable disk volume (`DiskArbitration`, `ADR-034` Phase 2).
public struct ZhiweiExternalVolumeEntry: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let mountURL: URL
    public let isEjectable: Bool

    public init(id: String, name: String, mountURL: URL, isEjectable: Bool = true) {
        self.id = id
        self.name = name
        self.mountURL = mountURL
        self.isEjectable = isEjectable
    }

    public var declarativeItem: JadeLivePulseExternalVolume {
        JadeLivePulseExternalVolume(id: id, name: name, canEject: isEjectable)
    }
}

/// Pure eligibility filter for external / removable volumes (excludes root `/` & system APFS snapshots).
public enum ZhiweiExternalVolumeClassifier {
    public static func isEligibleExternalVolume(
        mountPath: String,
        isInternal: Bool?,
        isRemovable: Bool,
        isEjectable: Bool,
        isNetwork: Bool
    ) -> Bool {
        guard !mountPath.isEmpty,
              mountPath != "/",
              !mountPath.hasPrefix("/System/"),
              !mountPath.hasPrefix("/private/"),
              !isNetwork else {
            return false
        }
        let externalHardware = (isInternal == false) || isRemovable || isEjectable
        return externalHardware && mountPath.hasPrefix("/Volumes/")
    }
}

/// One local AI Coding Agent hook state entry (Claude Code / Codex / custom local agent, `ADR-034` Phase 2).
public struct ZhiweiAgentHookEntry: Sendable, Equatable, Identifiable {
    public let id: String
    public let agentName: String
    public let phase: JadeLivePulseAgentPhase
    public let toolName: String?
    public let summary: String?
    public let progress: Double?
    public let updatedAt: Date

    public init(
        id: String,
        agentName: String,
        phase: JadeLivePulseAgentPhase,
        toolName: String? = nil,
        summary: String? = nil,
        progress: Double? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.agentName = agentName
        self.phase = phase
        self.toolName = toolName
        self.summary = summary
        self.progress = progress.map { min(1.0, max(0.0, $0)) }
        self.updatedAt = updatedAt
    }

    public var declarativeSession: JadeLivePulseAgentSession {
        JadeLivePulseAgentSession(
            id: id,
            agentName: agentName,
            phase: phase,
            toolName: toolName,
            summary: summary,
            progress: progress
        )
    }
}

/// Forgiving pure JSON parser for local AI Coding Agent hook drops (native WeavePivot JSON, Claude Code hooks, Codex CLI notify).
public enum ZhiweiAgentHookParser {
    public static let defaultStaleThresholdSeconds: TimeInterval = 900

    public static func parse(
        data: Data,
        fileName: String,
        modifiedAt: Date,
        now: Date = Date(),
        staleThresholdSeconds: TimeInterval = defaultStaleThresholdSeconds
    ) -> ZhiweiAgentHookEntry? {
        guard now.timeIntervalSince(modifiedAt) <= staleThresholdSeconds else { return nil }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let stem = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
        let rawSessionID = (obj["session_id"] as? String)
            ?? (obj["thread-id"] as? String)
            ?? (obj["id"] as? String)
            ?? stem
        let id = rawSessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? stem : rawSessionID

        let rawAgent = (obj["agent"] as? String)
            ?? (obj["agent_name"] as? String)
            ?? inferAgentName(from: obj, fileNameStem: stem)
        let agentName = sanitizeShort(rawAgent, maxLength: 20) ?? "Agent"

        let toolName = sanitizeShort((obj["tool"] as? String) ?? (obj["tool_name"] as? String), maxLength: 24)
        let phase = resolvePhase(from: obj, hasToolName: toolName != nil)
        guard phase != .idle else { return nil }

        let rawSummary = (obj["summary"] as? String)
            ?? (obj["message"] as? String)
            ?? (obj["last-assistant-message"] as? String)
        let summary = sanitizeShort(rawSummary, maxLength: 64)

        let progress: Double? = if let p = obj["progress"] as? Double {
            min(1.0, max(0.0, p))
        } else if let n = obj["progress"] as? NSNumber {
            min(1.0, max(0.0, n.doubleValue))
        } else {
            nil
        }

        return ZhiweiAgentHookEntry(
            id: id,
            agentName: agentName,
            phase: phase,
            toolName: toolName,
            summary: summary,
            progress: progress,
            updatedAt: modifiedAt
        )
    }

    private static func inferAgentName(from obj: [String: Any], fileNameStem: String) -> String {
        if obj["hook_event_name"] != nil { return "Claude" }
        if let type = obj["type"] as? String, type.lowercased().contains("agent-turn") { return "Codex" }
        let lower = fileNameStem.lowercased()
        if lower.contains("claude") { return "Claude" }
        if lower.contains("codex") { return "Codex" }
        if lower.contains("gemini") || lower.contains("antigravity") { return "Gemini" }
        if lower.contains("opencode") { return "OpenCode" }
        return fileNameStem.isEmpty ? "Agent" : fileNameStem
    }

    private static func resolvePhase(from obj: [String: Any], hasToolName: Bool) -> JadeLivePulseAgentPhase {
        if let rawState = (obj["state"] as? String)?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
            switch rawState {
            case "thinking", "running", "working", "busy", "started":
                return hasToolName ? .tool : .thinking
            case "tool", "executing":
                return .tool
            case "waiting", "waiting_approval", "approval", "permission", "needs_input", "attention":
                return .waitingApproval
            case "done", "completed", "complete", "finished", "success":
                return .done
            case "error", "failed", "failure":
                return .error
            case "idle", "stopped", "clear":
                return .idle
            default:
                break
            }
        }
        // Raw Claude Code hook_event_name mapping
        if let hookEvent = (obj["hook_event_name"] as? String)?.lowercased() {
            switch hookEvent {
            case "pretooluse":
                return .tool
            case "posttooluse", "userpromptsubmit":
                return .thinking
            case "notification", "permissionrequest":
                return .waitingApproval
            case "stop", "subagentstop":
                return .done
            default:
                return .thinking
            }
        }
        // Raw OpenAI Codex CLI notify payload (`type == "agent-turn-complete"`)
        if let codexType = (obj["type"] as? String)?.lowercased() {
            if codexType.contains("complete") || codexType.contains("done") {
                return .done
            }
            if codexType.contains("approval") || codexType.contains("permission") {
                return .waitingApproval
            }
            if codexType.contains("error") || codexType.contains("fail") {
                return .error
            }
        }
        return hasToolName ? .tool : .thinking
    }

    private static func sanitizeShort(_ raw: String?, maxLength: Int) -> String? {
        guard let raw else { return nil }
        let cleaned = raw
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned.count <= maxLength { return cleaned }
        return String(cleaned.prefix(maxLength - 1)) + "…"
    }
}

/// Ready-to-paste local hook setup guide for Claude Code & Codex CLI (100% local file drop, zero open network ports).
public enum ZhiweiAgentHookSetupSnippets {
    public static func setupGuide(hooksDirectoryPath: String) -> String {
        """
        # WeavePivot 知微 — AI Coding Agent Local Hook Setup (100% Local File Drop, Zero Ports)
        # Drop directory: \(hooksDirectoryPath)

        # 1. Claude Code (~/.claude/settings.json -> "hooks"):
        #    Pipe hook stdin JSON straight into claude-code.json on PreToolUse / Notification / Stop:
        #    "command": "mkdir -p '\(hooksDirectoryPath)' && cat > '\(hooksDirectoryPath)/claude-code.json'"

        # 2. Codex CLI (~/.codex/config.toml -> notify):
        #    notify = ["/bin/sh", "-c", "mkdir -p '\(hooksDirectoryPath)' && printf '%s' \\"$1\\" > '\(hooksDirectoryPath)/codex.json'", "_"]

        # 3. Any script / custom agent quick test:
        mkdir -p "\(hooksDirectoryPath)" && printf '{"agent":"Claude","state":"thinking","tool":"SwiftBuild","summary":"Building target"}' > "\(hooksDirectoryPath)/claude-code.json"
        """
    }
}

/// Public screen-sharing / display-mirroring snapshot for automatic Mist Shield protection (`ADR-034` Phase 2).
public struct ZhiweiScreenShareSnapshot: Sendable, Equatable {
    public let isDisplayMirrored: Bool
    public let isSharingAgentRunning: Bool

    public init(isDisplayMirrored: Bool = false, isSharingAgentRunning: Bool = false) {
        self.isDisplayMirrored = isDisplayMirrored
        self.isSharingAgentRunning = isSharingAgentRunning
    }

    public var isActive: Bool {
        isDisplayMirrored || isSharingAgentRunning
    }
}

// MARK: - Phase 3 Models (System Focus Filter & Hardware Volume Key HUD Takeover)

/// State pushed by macOS System Focus Modes via `AppIntents.SetFocusFilterIntent` (`ADR-034` Phase 3).
public struct ZhiweiSystemFocusFilterState: Sendable, Equatable {
    public let isActive: Bool
    public let quietPulses: Bool
    public let enableMistShield: Bool

    public init(
        isActive: Bool = false,
        quietPulses: Bool = false,
        enableMistShield: Bool = false
    ) {
        self.isActive = isActive
        self.quietPulses = isActive && quietPulses
        self.enableMistShield = isActive && enableMistShield
    }
}

/// Built-in display brightness & Mac keyboard backlight snapshot (`ADR-035`).
public struct ZhiweiBrightnessSnapshot: Sendable, Equatable {
    public let displayBrightness: Double?
    public let canControlDisplay: Bool
    public let keyboardBacklight: Double?
    public let canControlKeyboardBacklight: Bool

    public init(
        displayBrightness: Double? = nil,
        canControlDisplay: Bool = false,
        keyboardBacklight: Double? = nil,
        canControlKeyboardBacklight: Bool = false
    ) {
        self.displayBrightness = displayBrightness.map { min(1.0, max(0.0, $0)) }
        self.canControlDisplay = canControlDisplay
        self.keyboardBacklight = keyboardBacklight.map { min(1.0, max(0.0, $0)) }
        self.canControlKeyboardBacklight = canControlKeyboardBacklight
    }
}

/// Decoded hardware auxiliary key command from public `NX_SYSDEFINED` (`CGEventTap`) events (`ADR-034`, `ADR-035`).
public enum ZhiweiHardwareVolumeKeyCommand: Sendable, Equatable {
    case volumeUp(step: Double)
    case volumeDown(step: Double)
    case toggleMute
    case brightnessUp(step: Double)
    case brightnessDown(step: Double)
    case keyboardBacklightUp(step: Double)
    case keyboardBacklightDown(step: Double)
    case keyboardBacklightToggle
}

/// Pure decoder for macOS `NX_SYSDEFINED` auxiliary control key events
/// (`SOUND_UP/DOWN/MUTE`, `BRIGHTNESS_UP/DOWN`, `ILLUMINATION_UP/DOWN/TOGGLE`).
public enum ZhiweiHardwareMediaKeyDecoder {
    public static let standardStep: Double = 1.0 / 16.0
    public static let fineStep: Double = 1.0 / 64.0

    /// Decodes an `NSEvent.data1` payload & modifier flags (fine step when Option + Shift are held).
    /// Returns `nil` for unrelated media keys (play/pause/next) or key-up releases.
    public static func decode(
        subtype: Int16,
        data1: Int,
        isOptionHeld: Bool,
        isShiftHeld: Bool
    ) -> ZhiweiHardwareVolumeKeyCommand? {
        // `NX_SUBTYPE_AUX_CONTROL_BUTTONS == 8`
        guard subtype == 8 else { return nil }
        let keyCode = (data1 & 0xFFFF_0000) >> 16
        let keyFlags = data1 & 0x0000_FFFF
        let keyState = (keyFlags & 0xFF00) >> 8
        // `0x0A` = key down (including repeat); `0x0B` = key up.
        guard keyState == 0x0A else { return nil }

        let step = (isOptionHeld && isShiftHeld) ? fineStep : standardStep
        switch keyCode {
        case 0: // NX_KEYTYPE_SOUND_UP
            return .volumeUp(step: step)
        case 1: // NX_KEYTYPE_SOUND_DOWN
            return .volumeDown(step: step)
        case 2: // NX_KEYTYPE_BRIGHTNESS_UP
            return .brightnessUp(step: step)
        case 3: // NX_KEYTYPE_BRIGHTNESS_DOWN
            return .brightnessDown(step: step)
        case 7: // NX_KEYTYPE_MUTE
            return .toggleMute
        case 21: // NX_KEYTYPE_ILLUMINATION_UP
            return .keyboardBacklightUp(step: step)
        case 22: // NX_KEYTYPE_ILLUMINATION_DOWN
            return .keyboardBacklightDown(step: step)
        case 23: // NX_KEYTYPE_ILLUMINATION_TOGGLE
            return .keyboardBacklightToggle
        default:
            return nil
        }
    }
}
