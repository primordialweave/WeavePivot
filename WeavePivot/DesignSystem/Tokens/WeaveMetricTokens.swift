/// Spacing, corner radius, typography and motion tokens of DESIGN_SYSTEM.md sections 4, 5 and 7,
/// as pure values in points and milliseconds.

public enum WeaveSpacing: Double, CaseIterable, Sendable {
    case xxs = 4, xs = 8, sm = 12, md = 16, lg = 24, xl = 32
}

public enum WeaveRadius: CaseIterable, Sendable {
    case xs, sm, md, lg

    /// `lg` is a range in the specification ("22–24 pt"); the component picks within it.
    /// `radius.pill` is a capsule, not a number, and is left to the shape.
    public var points: ClosedRange<Double> {
        switch self {
        case .xs: 8...8
        case .sm: 12...12
        case .md: 16...16
        case .lg: 22...24
        }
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

/// ADR-012. `reducedMotionMilliseconds` is the longest the Reduce Motion replacement may take;
/// the replacement is an opacity change with no size animation.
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
