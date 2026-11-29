import Foundation

public struct DiagnosticSnapshot: Codable, Sendable, Equatable {
    public let appVersion: String
    public let osVersion: String
    public let storageMode: String
    public let isStorageDegraded: Bool
    public let storageDegradedReason: String?
    public let schemaVersion: Int32
    public let activePluginIDs: [String]
    public let clipboardItemCount: Int
    public let deskItemCount: Int
    public let customWorkflowCount: Int
    public let mistShieldEnabled: Bool

    public init(
        appVersion: String,
        osVersion: String,
        storageMode: String,
        isStorageDegraded: Bool = false,
        storageDegradedReason: String? = nil,
        schemaVersion: Int32,
        activePluginIDs: [String],
        clipboardItemCount: Int,
        deskItemCount: Int,
        customWorkflowCount: Int,
        mistShieldEnabled: Bool
    ) {
        self.appVersion = LogRedactor.redact(appVersion)
        self.osVersion = LogRedactor.redact(osVersion)
        self.storageMode = LogRedactor.redact(storageMode)
        self.isStorageDegraded = isStorageDegraded
        self.storageDegradedReason = storageDegradedReason.map(LogRedactor.redact)
        self.schemaVersion = schemaVersion
        self.activePluginIDs = activePluginIDs.sorted()
        self.clipboardItemCount = max(0, clipboardItemCount)
        self.deskItemCount = max(0, deskItemCount)
        self.customWorkflowCount = max(0, customWorkflowCount)
        self.mistShieldEnabled = mistShieldEnabled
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
            clipboardItemCount: snapshot.clipboardItemCount,
            deskItemCount: snapshot.deskItemCount,
            customWorkflowCount: snapshot.customWorkflowCount,
            mistShieldEnabled: snapshot.mistShieldEnabled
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
