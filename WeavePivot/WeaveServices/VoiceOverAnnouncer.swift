import AppKit
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

/// Rate-limited VoiceOver live-region announcement coordinator (`A11Y-01` V1.0 Complete).
/// Coalesces rapid bursts (`minimumInterval = 1.2s`) and skips work cleanly when VoiceOver is disabled.
@MainActor
public final class VoiceOverAnnouncer {
    public let minimumInterval: TimeInterval
    public private(set) var announcedCount: Int = 0
    public private(set) var lastAnnouncement: String?

    private var lastAnnouncedUptime: TimeInterval?
    private let isVoiceOverEnabled: @MainActor () -> Bool
    private let sink: @MainActor (String) -> Void

    public init(
        minimumInterval: TimeInterval = 1.2,
        isVoiceOverEnabled: @escaping @MainActor () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled },
        sink: @escaping @MainActor (String) -> Void = { message in
            NSAccessibility.post(
                element: NSApp as Any,
                notification: .announcementRequested,
                userInfo: [
                    .announcement: message,
                    .priority: NSAccessibilityPriorityLevel.medium.rawValue
                ]
            )
        }
    ) {
        self.minimumInterval = max(0, minimumInterval)
        self.isVoiceOverEnabled = isVoiceOverEnabled
        self.sink = sink
    }

    @discardableResult
    public func announce(
        _ rawMessage: String,
        nowUptime: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Bool {
        let trimmed = rawMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, isVoiceOverEnabled() else { return false }
        if let lastAnnouncedUptime, (nowUptime - lastAnnouncedUptime) < minimumInterval {
            return false
        }
        self.lastAnnouncedUptime = nowUptime
        self.lastAnnouncement = trimmed
        self.announcedCount += 1
        sink(trimmed)
        return true
    }
}
