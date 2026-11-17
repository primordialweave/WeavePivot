import AppKit
import NotchDomain

enum MotionTokens {
    static let hoverWake: UInt64 = 150_000_000
    static let completionHold: UInt64 = 600_000_000
    static let spacing: CGFloat = 8
    static let radius: CGFloat = 12

    static func duration(for state: IslandPresentation, reduced: Bool, dragging: Bool) -> Double {
        if reduced || dragging { return 0 }
        switch state {
        case .awake: return 0.15
        case .compact: return 0.22
        case .expanded, .error: return 0.28
        case .dormant: return 0.18
        case .result: return 0.22
        }
    }
}
