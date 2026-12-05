#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
/// Spacing, corner radius, typography and motion tokens of DESIGN_SYSTEM.md sections 4, 5 and 7,
/// as pure values in points and milliseconds.

#if DEBUG || WEAVE_DEV_UI
public enum WeaveSpacing: Double, CaseIterable, Sendable {
    case xxs = 4, xs = 8, sm = 12, md = 16, lg = 24, xl = 32
}

public enum WeaveRadius: CaseIterable, Sendable {
    case xs, sm, md, lg

    /// `lg` is frozen at 24 pt per ADR-003 (2026-11-25 ruling).
    /// `radius.pill` is a capsule, not a number, and is left to the shape.
    public var value: Double {
        switch self {
        case .xs: 8
        case .sm: 12
        case .md: 16
        case .lg: 24
        }
    }

    public var points: ClosedRange<Double> {
        value...value
    }
}

public enum WeaveTypography: String, CaseIterable, Sendable {
    case pageTitle = "typography.pageTitle"
    case sectionTitle = "typography.sectionTitle"
    case cardTitle = "typography.cardTitle"
    case body = "typography.body"
    case caption = "typography.caption"
    case compactLabel = "typography.compactLabel"
    case codeSnippet = "typography.codeSnippet"

    public enum Weight: Sendable { case regular, medium, semibold }

    public var metrics: (size: Double, lineHeight: Double, weight: Weight, monospaced: Bool) {
        switch self {
        case .pageTitle: (28, 36, .semibold, false)
        case .sectionTitle: (20, 28, .semibold, false)
        case .cardTitle: (16, 24, .medium, false)
        case .body: (14, 22, .regular, false)
        case .caption: (12, 18, .regular, false)
        case .compactLabel: (11, 16, .medium, false)
        case .codeSnippet: (12.5, 19, .regular, true)
        }
    }
}
#endif

/// ADR-012 & DESIGN_SYSTEM.md section 7 (collapse Reduce Motion locked to 80 ms linear fade on 2026-11-25).
/// `reducedMotionMilliseconds` is the opacity transition duration under Reduce Motion (no size bounce).
public enum WeaveMotion: String, CaseIterable, Sendable {
    case hoverWake = "motion.hoverWake"
    case compactExpand = "motion.compactExpand"
    case fullExpand = "motion.fullExpand"
    case collapse = "motion.collapse"
    case completionHold = "motion.completionHold"

    public enum Curve: Equatable, Sendable {
        case easeOut, easeIn
        case spring(bounce: Double)
        case hold
    }

    public var milliseconds: Int {
        switch self {
        case .hoverWake: 150
        case .compactExpand: 220
        case .fullExpand: 280
        case .collapse: 180
        case .completionHold: 600
        }
    }

    public var curve: Curve {
        switch self {
        case .hoverWake: .easeOut
        case .compactExpand: .spring(bounce: 0.15)
        case .fullExpand: .spring(bounce: 0.12)
        case .collapse: .easeIn
        case .completionHold: .hold
        }
    }

    public var reducedMotionMilliseconds: Int {
        switch self {
        case .hoverWake: 0
        case .compactExpand: 100
        case .fullExpand: 120
        case .collapse: 80
        case .completionHold: 600
        }
    }
}
