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
}

/// Platform haptics broker (ADR-016 / ADR-018).
/// Silently degrades when Reduce Motion is active or on Macs without a Force Touch trackpad.
public struct SystemHapticsPerformer: WeaveHapticsPerforming {
    public init() {}

    @MainActor
    public func perform(_ kind: WeaveHapticKind, reduceMotion: Bool) {
        guard !reduceMotion else { return }
        let pattern: NSHapticFeedbackManager.FeedbackPattern = switch kind {
        case .alignment: .alignment
        case .confirmation: .generic
        }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
