import AppKit
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

public enum WeaveHapticKind: Sendable, Equatable {
    case alignment
    case confirmation
}

public protocol WeaveHapticsPerforming: Sendable {
    @MainActor func perform(_ kind: WeaveHapticKind, reduceMotion: Bool)
    @MainActor func perform(_ kind: WeaveHapticKind, style: GeneralHapticStyle, reduceMotion: Bool)
}

public extension WeaveHapticsPerforming {
    @MainActor func perform(_ kind: WeaveHapticKind, style: GeneralHapticStyle, reduceMotion: Bool) {
        guard style != .off else { return }
        perform(kind, reduceMotion: reduceMotion)
    }
}

/// Platform haptics broker (ADR-016 / ADR-018 / ADR-027).
/// Silently degrades when Reduce Motion is active, when global haptics are off, or on Macs without a Force Touch trackpad.
public struct SystemHapticsPerformer: WeaveHapticsPerforming {
    public init() {}

    @MainActor
    public func perform(_ kind: WeaveHapticKind, reduceMotion: Bool) {
        perform(kind, style: .gentle, reduceMotion: reduceMotion)
    }

    @MainActor
    public func perform(_ kind: WeaveHapticKind, style: GeneralHapticStyle, reduceMotion: Bool) {
        guard !reduceMotion, style != .off else { return }
        let pattern: NSHapticFeedbackManager.FeedbackPattern = switch (style, kind) {
        case (.off, _):
            .alignment
        case (.gentle, .alignment):
            .alignment
        case (.gentle, .confirmation):
            .generic
        case (.crisp, .alignment):
            .levelChange
        case (.crisp, .confirmation):
            .generic
        }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
