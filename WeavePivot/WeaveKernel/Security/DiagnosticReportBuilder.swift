import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public struct DiagnosticSnapshot: Codable, Sendable, Equatable {
    public let appVersion: String
    public let osVersion: String
    public let storageMode: String
    public let isStorageDegraded: Bool
    public let storageDegradedReason: String?
    public let schemaVersion: Int32
    public let activePluginIDs: [String]
    public let quarantinedPluginIDs: [String]
    public let safeModeActive: Bool
    public let clipboardItemCount: Int
    public let deskItemCount: Int
    public let customWorkflowCount: Int
    public let mistShieldEnabled: Bool
    public let pluginDiagnostics: [String: [String: String]]

    public init(
        appVersion: String,
        osVersion: String,
        storageMode: String,
        isStorageDegraded: Bool = false,
        storageDegradedReason: String? = nil,
        schemaVersion: Int32,
        activePluginIDs: [String],
        quarantinedPluginIDs: [String] = [],
        safeModeActive: Bool = false,
        clipboardItemCount: Int,
        deskItemCount: Int,
        customWorkflowCount: Int,
        mistShieldEnabled: Bool,
        pluginDiagnostics: [String: [String: String]] = [:]
    ) {
        self.appVersion = LogRedactor.redact(appVersion)
        self.osVersion = LogRedactor.redact(osVersion)
        self.storageMode = LogRedactor.redact(storageMode)
        self.isStorageDegraded = isStorageDegraded
        self.storageDegradedReason = storageDegradedReason.map(LogRedactor.redact)
        self.schemaVersion = schemaVersion
        self.activePluginIDs = activePluginIDs.sorted()
        self.quarantinedPluginIDs = quarantinedPluginIDs.sorted()
        self.safeModeActive = safeModeActive
        self.clipboardItemCount = max(0, clipboardItemCount)
        self.deskItemCount = max(0, deskItemCount)
        self.customWorkflowCount = max(0, customWorkflowCount)
        self.mistShieldEnabled = mistShieldEnabled
        var sanitizedPlugins: [String: [String: String]] = [:]
        for (pid, metrics) in pluginDiagnostics {
            let cleanPID = LogRedactor.redact(pid)
            var cleanMetrics: [String: String] = [:]
            for (k, v) in metrics {
                cleanMetrics[LogRedactor.redact(k)] = LogRedactor.redact(v)
            }
            sanitizedPlugins[cleanPID] = cleanMetrics
        }
        self.pluginDiagnostics = sanitizedPlugins
    }
}

/// Builds 100% redacted non-PII diagnostic summaries (`DATA-01`, `TC-SEC-01/02`, `DIST-01`).
/// Zero user paths, asset titles, clipboard bodies, or credentials ever enter the report.
public enum DiagnosticReportBuilder {
    public static func buildJSON(_ snapshot: DiagnosticSnapshot) -> String {
        let redacted = DiagnosticSnapshot(
            appVersion: snapshot.appVersion,
            osVersion: snapshot.osVersion,
            storageMode: snapshot.storageMode,
            isStorageDegraded: snapshot.isStorageDegraded,
            storageDegradedReason: snapshot.storageDegradedReason,
            schemaVersion: snapshot.schemaVersion,
            activePluginIDs: snapshot.activePluginIDs,
            quarantinedPluginIDs: snapshot.quarantinedPluginIDs,
            safeModeActive: snapshot.safeModeActive,
            clipboardItemCount: snapshot.clipboardItemCount,
            deskItemCount: snapshot.deskItemCount,
            customWorkflowCount: snapshot.customWorkflowCount,
            mistShieldEnabled: snapshot.mistShieldEnabled,
            pluginDiagnostics: snapshot.pluginDiagnostics
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(redacted),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }
}
