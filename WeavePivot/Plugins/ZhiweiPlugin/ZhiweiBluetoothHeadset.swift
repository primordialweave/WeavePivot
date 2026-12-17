import Foundation
import WeavePluginKit

// MARK: - ADR-036 Bluetooth Headset Model Catalog, Continuity BLE Parser & Reconciler (100% Pure & Testable)

/// Resolved headset model metadata from Apple Vendor/Product IDs or device names (`ADR-036`).
public struct ZhiweiHeadsetModelInfo: Sendable, Equatable {
    public let modelName: String
    public let silhouette: JadeHeadsetSilhouetteKind
    public let isDualBudWithCase: Bool

    public init(modelName: String, silhouette: JadeHeadsetSilhouetteKind, isDualBudWithCase: Bool) {
        self.modelName = modelName
        self.silhouette = silhouette
        self.isDualBudWithCase = isDualBudWithCase
    }
}

/// Official Apple Bluetooth Product ID (`0x004C`) & third-party wireless headset model catalog (`ADR-036`).
public enum ZhiweiHeadsetModelCatalog {
    public static let appleVendorID: UInt16 = 0x004C

    /// Resolves exact Apple AirPods / Beats model metadata from `(vendorID, productID)`.
    public static func resolve(vendorID: UInt16?, productID: UInt16?, fallbackName: String = "") -> ZhiweiHeadsetModelInfo {
        if let pid = productID, vendorID == nil || vendorID == appleVendorID {
            if let apple = appleModels[pid] {
                return apple
            }
        }
        return inferFromName(fallbackName)
    }

    /// Returns true if the device is a non-audio HID peripheral (Magic Mouse / Keyboard / Trackpad) that must NEVER render as a headset card.
    public static func isNonAudioHIDPeripheral(vendorID: UInt16?, productID: UInt16?, name: String) -> Bool {
        if vendorID == appleVendorID, let pid = productID, pid != 0, (pid & 0xFF00) != 0x2000 {
            return true
        }
        let lower = name.lowercased()
        let hidKeywords = [
            "magic mouse", "magic keyboard", "magic trackpad",
            "trackpad", "mouse", "keyboard", "gamepad", "controller",
            "鼠标", "键盘", "触控板",
        ]
        return hidKeywords.contains { lower.contains($0) }
    }

    /// Maps Apple BLE Continuity big-endian 16-bit model code (e.g. `0x0E20` -> `0x200E`) to canonical `productID`.
    public static func productID(fromBLEModelCode bigEndianCode: UInt16) -> UInt16 {
        bigEndianCode.byteSwapped
    }

    private static let appleModels: [UInt16: ZhiweiHeadsetModelInfo] = [
        // AirPods family
        0x2002: ZhiweiHeadsetModelInfo(modelName: "AirPods", silhouette: .airPodsStem, isDualBudWithCase: true),
        0x200F: ZhiweiHeadsetModelInfo(modelName: "AirPods (2nd Gen)", silhouette: .airPodsStem, isDualBudWithCase: true),
        0x2013: ZhiweiHeadsetModelInfo(modelName: "AirPods (3rd Gen)", silhouette: .airPodsStem, isDualBudWithCase: true),
        0x2019: ZhiweiHeadsetModelInfo(modelName: "AirPods 4", silhouette: .airPodsStem, isDualBudWithCase: true),
        0x201B: ZhiweiHeadsetModelInfo(modelName: "AirPods 4 (ANC)", silhouette: .airPodsStem, isDualBudWithCase: true),
        0x200E: ZhiweiHeadsetModelInfo(modelName: "AirPods Pro", silhouette: .airPodsPro, isDualBudWithCase: true),
        0x2014: ZhiweiHeadsetModelInfo(modelName: "AirPods Pro 2", silhouette: .airPodsPro, isDualBudWithCase: true),
        0x2024: ZhiweiHeadsetModelInfo(modelName: "AirPods Pro 2 (USB-C)", silhouette: .airPodsPro, isDualBudWithCase: true),
        0x2027: ZhiweiHeadsetModelInfo(modelName: "AirPods Pro 3", silhouette: .airPodsPro, isDualBudWithCase: true),
        0x200A: ZhiweiHeadsetModelInfo(modelName: "AirPods Max", silhouette: .airPodsMax, isDualBudWithCase: false),
        0x201F: ZhiweiHeadsetModelInfo(modelName: "AirPods Max (USB-C)", silhouette: .airPodsMax, isDualBudWithCase: false),
        // Beats family
        0x200B: ZhiweiHeadsetModelInfo(modelName: "Powerbeats Pro", silhouette: .beatsBuds, isDualBudWithCase: true),
        0x201D: ZhiweiHeadsetModelInfo(modelName: "Powerbeats Pro 2", silhouette: .beatsBuds, isDualBudWithCase: true),
        0x2011: ZhiweiHeadsetModelInfo(modelName: "Beats Studio Buds", silhouette: .beatsBuds, isDualBudWithCase: true),
        0x2016: ZhiweiHeadsetModelInfo(modelName: "Beats Studio Buds +", silhouette: .beatsBuds, isDualBudWithCase: true),
        0x2012: ZhiweiHeadsetModelInfo(modelName: "Beats Fit Pro", silhouette: .beatsBuds, isDualBudWithCase: true),
        0x2026: ZhiweiHeadsetModelInfo(modelName: "Beats Solo Buds", silhouette: .beatsBuds, isDualBudWithCase: true),
        0x2003: ZhiweiHeadsetModelInfo(modelName: "Powerbeats3", silhouette: .genericEarbuds, isDualBudWithCase: false),
        0x2005: ZhiweiHeadsetModelInfo(modelName: "BeatsX", silhouette: .genericEarbuds, isDualBudWithCase: false),
        0x200D: ZhiweiHeadsetModelInfo(modelName: "Powerbeats", silhouette: .genericEarbuds, isDualBudWithCase: false),
        0x2010: ZhiweiHeadsetModelInfo(modelName: "Beats Flex", silhouette: .genericEarbuds, isDualBudWithCase: false),
        0x2006: ZhiweiHeadsetModelInfo(modelName: "Beats Solo3", silhouette: .genericOverEar, isDualBudWithCase: false),
        0x2009: ZhiweiHeadsetModelInfo(modelName: "Beats Studio3", silhouette: .genericOverEar, isDualBudWithCase: false),
        0x200C: ZhiweiHeadsetModelInfo(modelName: "Beats Solo Pro", silhouette: .genericOverEar, isDualBudWithCase: false),
        0x2017: ZhiweiHeadsetModelInfo(modelName: "Beats Studio Pro", silhouette: .genericOverEar, isDualBudWithCase: false),
        0x2025: ZhiweiHeadsetModelInfo(modelName: "Beats Solo 4", silhouette: .genericOverEar, isDualBudWithCase: false),
    ]

    public static func inferFromName(_ rawName: String) -> ZhiweiHeadsetModelInfo {
        let lower = rawName.lowercased()
        let cleaned = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let display = cleaned.isEmpty ? "Bluetooth Headset" : cleaned
        if lower.contains("airpods max") {
            return ZhiweiHeadsetModelInfo(modelName: "AirPods Max", silhouette: .airPodsMax, isDualBudWithCase: false)
        }
        if lower.contains("airpods pro") {
            return ZhiweiHeadsetModelInfo(modelName: "AirPods Pro", silhouette: .airPodsPro, isDualBudWithCase: true)
        }
        if lower.contains("airpods") {
            return ZhiweiHeadsetModelInfo(modelName: "AirPods", silhouette: .airPodsStem, isDualBudWithCase: true)
        }
        if lower.contains("beats") && (lower.contains("buds") || lower.contains("fit") || lower.contains("powerbeats pro")) {
            return ZhiweiHeadsetModelInfo(modelName: display, silhouette: .beatsBuds, isDualBudWithCase: true)
        }
        if lower.contains("wh-1000") || lower.contains("quietcomfort") || lower.contains("bose")
            || lower.contains("studio") || lower.contains("solo") || lower.contains("momentum")
            || lower.contains("marshall") || lower.contains("headphone") {
            return ZhiweiHeadsetModelInfo(modelName: display, silhouette: .genericOverEar, isDualBudWithCase: false)
        }
        return ZhiweiHeadsetModelInfo(modelName: display, silhouette: .genericEarbuds, isDualBudWithCase: false)
    }
}

/// Rich Bluetooth headset telemetry record unified from IOBluetooth bridge, `SPBluetoothDataType`, or BLE Continuity (`ADR-036`).
public struct ZhiweiBluetoothHeadsetTelemetry: Sendable, Equatable, Identifiable {
    public let id: String
    public let address: String?
    public let name: String
    public let vendorID: UInt16?
    public let productID: UInt16?
    public let modelName: String
    public let silhouette: JadeHeadsetSilhouetteKind
    public let isConnected: Bool
    public let singlePercent: Int?
    public let leftPercent: Int?
    public let rightPercent: Int?
    public let casePercent: Int?
    public let isSingleCharging: Bool
    public let isLeftCharging: Bool
    public let isRightCharging: Bool
    public let isCaseCharging: Bool
    public let isLeftInEar: Bool?
    public let isRightInEar: Bool?
    public let supportsANC: Bool
    public let listeningMode: JadeHeadsetListeningMode?
    public let isProximityLidOpen: Bool
    public let updatedAt: Date

    public init(
        id: String,
        address: String? = nil,
        name: String,
        vendorID: UInt16? = nil,
        productID: UInt16? = nil,
        modelName: String? = nil,
        silhouette: JadeHeadsetSilhouetteKind? = nil,
        isConnected: Bool = true,
        singlePercent: Int? = nil,
        leftPercent: Int? = nil,
        rightPercent: Int? = nil,
        casePercent: Int? = nil,
        isSingleCharging: Bool = false,
        isLeftCharging: Bool = false,
        isRightCharging: Bool = false,
        isCaseCharging: Bool = false,
        isLeftInEar: Bool? = nil,
        isRightInEar: Bool? = nil,
        supportsANC: Bool = false,
        listeningMode: JadeHeadsetListeningMode? = nil,
        isProximityLidOpen: Bool = false,
        updatedAt: Date = Date()
    ) {
        let resolved = ZhiweiHeadsetModelCatalog.resolve(vendorID: vendorID, productID: productID, fallbackName: name)
        self.id = id
        self.address = address
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? resolved.modelName : name
        self.vendorID = vendorID
        self.productID = productID
        self.modelName = modelName ?? resolved.modelName
        self.silhouette = silhouette ?? resolved.silhouette
        self.isConnected = isConnected
        self.singlePercent = singlePercent.map { min(100, max(0, $0)) }
        self.leftPercent = leftPercent.map { min(100, max(0, $0)) }
        self.rightPercent = rightPercent.map { min(100, max(0, $0)) }
        self.casePercent = casePercent.map { min(100, max(0, $0)) }
        self.isSingleCharging = isSingleCharging
        self.isLeftCharging = isLeftCharging
        self.isRightCharging = isRightCharging
        self.isCaseCharging = isCaseCharging
        self.isLeftInEar = isLeftInEar
        self.isRightInEar = isRightInEar
        self.supportsANC = supportsANC
        self.listeningMode = listeningMode
        self.isProximityLidOpen = isProximityLidOpen
        self.updatedAt = updatedAt
    }

    public var hasAnyBattery: Bool {
        singlePercent != nil || leftPercent != nil || rightPercent != nil || casePercent != nil
    }

    public func makeHeadsetCard() -> IslandTransientPulseHeadsetCard {
        IslandTransientPulseHeadsetCard(
            deviceName: name,
            modelName: modelName,
            silhouette: silhouette,
            address: address,
            singlePercent: singlePercent,
            leftPercent: leftPercent,
            rightPercent: rightPercent,
            casePercent: casePercent,
            isSingleCharging: isSingleCharging,
            isLeftCharging: isLeftCharging,
            isRightCharging: isRightCharging,
            isCaseCharging: isCaseCharging,
            isLeftInEar: isLeftInEar,
            isRightInEar: isRightInEar,
            supportsANC: supportsANC,
            listeningMode: listeningMode,
            isProximityLidOpen: isProximityLidOpen
        )
    }
}

/// Parsed Apple BLE Continuity Proximity Pairing (`0x004C`, type `0x07`) advertisement frame (`ADR-036`).
public struct ZhiweiContinuityHeadsetFrame: Sendable, Equatable {
    public let productID: UInt16
    public let modelInfo: ZhiweiHeadsetModelInfo
    public let leftPercent: Int?
    public let rightPercent: Int?
    public let casePercent: Int?
    public let singlePercent: Int?
    public let isLeftCharging: Bool
    public let isRightCharging: Bool
    public let isCaseCharging: Bool
    public let isSingleCharging: Bool
    public let isLeftInEar: Bool
    public let isRightInEar: Bool
    public let isLidOpen: Bool
    public let lidOpenCounter: UInt8
    public let rssi: Int
    public let seenAt: Date

    public init(
        productID: UInt16,
        modelInfo: ZhiweiHeadsetModelInfo,
        leftPercent: Int?,
        rightPercent: Int?,
        casePercent: Int?,
        singlePercent: Int?,
        isLeftCharging: Bool,
        isRightCharging: Bool,
        isCaseCharging: Bool,
        isSingleCharging: Bool,
        isLeftInEar: Bool,
        isRightInEar: Bool,
        isLidOpen: Bool,
        lidOpenCounter: UInt8,
        rssi: Int,
        seenAt: Date = Date()
    ) {
        self.productID = productID
        self.modelInfo = modelInfo
        self.leftPercent = leftPercent
        self.rightPercent = rightPercent
        self.casePercent = casePercent
        self.singlePercent = singlePercent
        self.isLeftCharging = isLeftCharging
        self.isRightCharging = isRightCharging
        self.isCaseCharging = isCaseCharging
        self.isSingleCharging = isSingleCharging
        self.isLeftInEar = isLeftInEar
        self.isRightInEar = isRightInEar
        self.isLidOpen = isLidOpen
        self.lidOpenCounter = lidOpenCounter
        self.rssi = rssi
        self.seenAt = seenAt
    }
}

/// Pure decoder for Apple Continuity BLE Proximity Pairing (`0x004C` type `0x07`) manufacturer advertisements (`ADR-036`).
public enum ZhiweiAppleContinuityBLEParser {
    /// Parses raw `CBAdvertisementDataManufacturerDataKey` bytes (including the 2-byte little-endian `0x4C 0x00` Apple prefix).
    public static func parse(manufacturerData: Data, rssi: Int, now: Date = Date()) -> ZhiweiContinuityHeadsetFrame? {
        let bytes = [UInt8](manufacturerData)
        // Minimum layout: [0..1] Apple 0x4C 0x00, [2] 0x07 Proximity Pairing, [3] length >= 0x19,
        // [4] prefix/pairing status, [5..6] model ID, [7] status flags, [8] L/R battery, [9] charge/case, [10] lid counter.
        guard bytes.count >= 11,
              bytes[0] == 0x4C,
              bytes[1] == 0x00,
              bytes[2] == 0x07,
              bytes[3] >= 0x13 else {
            return nil
        }

        let rawModelBE = (UInt16(bytes[5]) << 8) | UInt16(bytes[6])
        let productID = ZhiweiHeadsetModelCatalog.productID(fromBLEModelCode: rawModelBE)
        let modelInfo = ZhiweiHeadsetModelCatalog.resolve(
            vendorID: ZhiweiHeadsetModelCatalog.appleVendorID,
            productID: productID
        )

        let status = bytes[7]
        let isFlipped = (status & 0x20) == 0
        let primaryInEar = (status & 0x02) != 0
        let secondaryInEar = (status & 0x08) != 0

        let budsByte = bytes[8]
        let primaryRaw = Int((budsByte >> 4) & 0x0F)
        let secondaryRaw = Int(budsByte & 0x0F)

        let chargeCaseByte = bytes[9]
        let caseRaw = Int(chargeCaseByte & 0x0F)
        let chargeFlags = (chargeCaseByte >> 4) & 0x0F
        let primaryCharging = (chargeFlags & 0x01) != 0
        let secondaryCharging = (chargeFlags & 0x02) != 0
        let caseCharging = (chargeFlags & 0x04) != 0

        let lidByte = bytes[10]
        // Lid counter increments on lid open; bit 3 (0x08) indicates lid-open state on AirPods/Beats cases.
        let isLidOpen = (lidByte & 0x08) == 0 && caseRaw <= 10

        func decodeNibble(_ nibble: Int) -> Int? {
            guard nibble >= 0 && nibble <= 10 else { return nil }
            return min(100, nibble * 10)
        }

        let primaryPct = decodeNibble(primaryRaw)
        let secondaryPct = decodeNibble(secondaryRaw)
        let casePct = decodeNibble(caseRaw)

        if !modelInfo.isDualBudWithCase {
            let single = primaryPct ?? secondaryPct
            return ZhiweiContinuityHeadsetFrame(
                productID: productID,
                modelInfo: modelInfo,
                leftPercent: nil,
                rightPercent: nil,
                casePercent: nil,
                singlePercent: single,
                isLeftCharging: false,
                isRightCharging: false,
                isCaseCharging: false,
                isSingleCharging: primaryCharging || secondaryCharging,
                isLeftInEar: primaryInEar,
                isRightInEar: primaryInEar,
                isLidOpen: false,
                lidOpenCounter: lidByte,
                rssi: rssi,
                seenAt: now
            )
        }

        let leftPct = isFlipped ? secondaryPct : primaryPct
        let rightPct = isFlipped ? primaryPct : secondaryPct
        let leftCharging = isFlipped ? secondaryCharging : primaryCharging
        let rightCharging = isFlipped ? primaryCharging : secondaryCharging
        let leftInEar = isFlipped ? secondaryInEar : primaryInEar
        let rightInEar = isFlipped ? primaryInEar : secondaryInEar

        guard leftPct != nil || rightPct != nil || casePct != nil else { return nil }

        return ZhiweiContinuityHeadsetFrame(
            productID: productID,
            modelInfo: modelInfo,
            leftPercent: leftPct,
            rightPercent: rightPct,
            casePercent: casePct,
            singlePercent: nil,
            isLeftCharging: leftCharging,
            isRightCharging: rightCharging,
            isCaseCharging: caseCharging,
            isSingleCharging: false,
            isLeftInEar: leftInEar,
            isRightInEar: rightInEar,
            isLidOpen: isLidOpen,
            lidOpenCounter: lidByte,
            rssi: rssi,
            seenAt: now
        )
    }
}

/// Pure JSON parser for macOS `system_profiler SPBluetoothDataType -json` (zero Bluetooth TCC fallback, `ADR-036`).
public enum ZhiweiSystemProfilerBluetoothParser {
    public static func parseConnectedHeadsets(jsonData: Data, now: Date = Date()) -> [ZhiweiBluetoothHeadsetTelemetry] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let entries = root["SPBluetoothDataType"] as? [[String: Any]] else {
            return []
        }

        var results: [ZhiweiBluetoothHeadsetTelemetry] = []
        for controller in entries {
            guard let connectedList = controller["device_connected"] as? [[String: Any]] else { continue }
            for wrapper in connectedList {
                for (deviceName, rawInfo) in wrapper {
                    guard let info = rawInfo as? [String: Any] else { continue }
                    let minorType = (info["device_minorType"] as? String ?? "").lowercased()
                    let vendorID = parseHexUInt16(info["device_vendorID"] as? String)
                    let productID = parseHexUInt16(info["device_productID"] as? String)
                    let left = parsePercent(info["device_batteryLevelLeft"] as? String)
                    let right = parsePercent(info["device_batteryLevelRight"] as? String)
                    let box = parsePercent(info["device_batteryLevelCase"] as? String)
                    let main = parsePercent(info["device_batteryLevelMain"] as? String)

                    let isAppleAudio = vendorID == ZhiweiHeadsetModelCatalog.appleVendorID
                        && productID.map { ($0 & 0xFF00) == 0x2000 } == true
                    let isAudioMinor = minorType.contains("headphone")
                        || minorType.contains("headset")
                        || minorType.contains("speaker")
                        || minorType.contains("audio")
                    let isHIDMinor = minorType.contains("mouse")
                        || minorType.contains("keyboard")
                        || minorType.contains("trackpad")
                        || minorType.contains("pointing")
                        || ZhiweiHeadsetModelCatalog.isNonAudioHIDPeripheral(vendorID: vendorID, productID: productID, name: deviceName)
                    guard !isHIDMinor, isAppleAudio || isAudioMinor || left != nil || right != nil || box != nil else { continue }

                    let address = (info["device_address"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let id = (address?.isEmpty == false)
                        ? "bt:\(address!.lowercased())"
                        : "bt:\(deviceName.lowercased())"
                    results.append(
                        ZhiweiBluetoothHeadsetTelemetry(
                            id: id,
                            address: address,
                            name: deviceName,
                            vendorID: vendorID,
                            productID: productID,
                            isConnected: true,
                            singlePercent: (left == nil && right == nil) ? main : nil,
                            leftPercent: left,
                            rightPercent: right,
                            casePercent: box,
                            updatedAt: now
                        )
                    )
                }
            }
        }
        return results
    }

    public static func parseHexUInt16(_ raw: String?) -> UInt16? {
        guard let raw else { return nil }
        let token = raw.split(separator: " ").first.map(String.init) ?? raw
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("0x") {
            return UInt16(trimmed.dropFirst(2), radix: 16)
        }
        return UInt16(trimmed, radix: 10)
    }

    public static func parsePercent(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let digits = raw.filter(\.isNumber)
        guard let val = Int(digits) else { return nil }
        return min(100, max(0, val))
    }
}

/// Pure reconciler fusing CoreAudio devices, IOBluetooth/SPBluetoothDataType 1% telemetry, IOKit HID batteries,
/// and CoreBluetooth BLE Continuity charging ⚡ & proximity frames (`ADR-036`).
public enum ZhiweiHeadsetStateReconciler {
    /// Enriches a connected headset telemetry record with charging ⚡ flags & missing component batteries from a fresh BLE frame.
    public static func enrich(
        headset: ZhiweiBluetoothHeadsetTelemetry,
        with bleFrame: ZhiweiContinuityHeadsetFrame?,
        maxBLEAgeSeconds: TimeInterval = 30,
        now: Date = Date()
    ) -> ZhiweiBluetoothHeadsetTelemetry {
        guard let ble = bleFrame,
              now.timeIntervalSince(ble.seenAt) <= maxBLEAgeSeconds else {
            return headset
        }
        let productMatches: Bool = if let pid = headset.productID {
            pid == ble.productID
        } else {
            headset.silhouette == ble.modelInfo.silhouette
        }
        guard productMatches else { return headset }

        return ZhiweiBluetoothHeadsetTelemetry(
            id: headset.id,
            address: headset.address,
            name: headset.name,
            vendorID: headset.vendorID ?? ZhiweiHeadsetModelCatalog.appleVendorID,
            productID: headset.productID ?? ble.productID,
            modelName: headset.modelName,
            silhouette: headset.silhouette,
            isConnected: headset.isConnected,
            singlePercent: headset.singlePercent ?? ble.singlePercent,
            leftPercent: headset.leftPercent ?? ble.leftPercent,
            rightPercent: headset.rightPercent ?? ble.rightPercent,
            casePercent: headset.casePercent ?? ble.casePercent,
            isSingleCharging: headset.isSingleCharging || ble.isSingleCharging,
            isLeftCharging: headset.isLeftCharging || ble.isLeftCharging,
            isRightCharging: headset.isRightCharging || ble.isRightCharging,
            isCaseCharging: headset.isCaseCharging || ble.isCaseCharging,
            isLeftInEar: headset.isLeftInEar ?? ble.isLeftInEar,
            isRightInEar: headset.isRightInEar ?? ble.isRightInEar,
            supportsANC: headset.supportsANC,
            listeningMode: headset.listeningMode,
            isProximityLidOpen: headset.isProximityLidOpen || ble.isLidOpen,
            updatedAt: now
        )
    }

    /// Merges CoreAudio wireless audio devices, rich headset telemetry (`ADR-036`), and public IOKit HID battery entries
    /// for display inside Zhiwei's Live Pulse Deck.
    public static func mergeForDeck(
        audioDevices: [JadeLivePulseAudioDevice],
        headsets: [ZhiweiBluetoothHeadsetTelemetry],
        peripheralBatteries: [ZhiweiPeripheralBatteryEntry]
    ) -> [JadeLivePulseBluetoothDevice] {
        var remainingHeadsets = headsets
        var remainingBatteries = peripheralBatteries
        var result: [JadeLivePulseBluetoothDevice] = []

        for audio in audioDevices where audio.transport.isWirelessHeadsetOrAudio {
            let hsIdx = remainingHeadsets.firstIndex { namesLikelyMatch(audio.name, $0.name) || namesLikelyMatch(audio.name, $0.modelName) }
            let matchedHS = hsIdx.map { remainingHeadsets.remove(at: $0) }
            let batIdx = remainingBatteries.firstIndex { namesLikelyMatch(audio.name, $0.name) }
            let matchedBat = batIdx.map { remainingBatteries.remove(at: $0) }
            let inferred = ZhiweiHeadsetModelCatalog.inferFromName(audio.name)

            result.append(
                JadeLivePulseBluetoothDevice(
                    id: matchedHS?.id ?? "audio:\(audio.id)",
                    name: audio.name,
                    modelName: matchedHS?.modelName ?? inferred.modelName,
                    silhouette: matchedHS?.silhouette ?? inferred.silhouette,
                    address: matchedHS?.address,
                    isAudioDevice: true,
                    isActiveOutput: audio.isDefault,
                    batteryPercent: matchedHS?.singlePercent ?? matchedBat?.batteryPercent,
                    leftPercent: matchedHS?.leftPercent ?? matchedBat?.leftPercent,
                    rightPercent: matchedHS?.rightPercent ?? matchedBat?.rightPercent,
                    casePercent: matchedHS?.casePercent ?? matchedBat?.casePercent,
                    isSingleCharging: matchedHS?.isSingleCharging ?? false,
                    isLeftCharging: matchedHS?.isLeftCharging ?? false,
                    isRightCharging: matchedHS?.isRightCharging ?? false,
                    isCaseCharging: matchedHS?.isCaseCharging ?? false,
                    supportsANC: matchedHS?.supportsANC ?? false,
                    listeningMode: matchedHS?.listeningMode
                )
            )
        }

        for hs in remainingHeadsets where hs.isConnected {
            result.append(
                JadeLivePulseBluetoothDevice(
                    id: hs.id,
                    name: hs.name,
                    modelName: hs.modelName,
                    silhouette: hs.silhouette,
                    address: hs.address,
                    isAudioDevice: true,
                    isActiveOutput: false,
                    batteryPercent: hs.singlePercent,
                    leftPercent: hs.leftPercent,
                    rightPercent: hs.rightPercent,
                    casePercent: hs.casePercent,
                    isSingleCharging: hs.isSingleCharging,
                    isLeftCharging: hs.isLeftCharging,
                    isRightCharging: hs.isRightCharging,
                    isCaseCharging: hs.isCaseCharging,
                    supportsANC: hs.supportsANC,
                    listeningMode: hs.listeningMode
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

    public static func namesLikelyMatch(_ lhs: String, _ rhs: String) -> Bool {
        let a = lhs.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let b = rhs.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a == b || a.contains(b) || b.contains(a)
    }
}
