import CoreGraphics
import Foundation

/// SIG-01 Ink Bloom specification (`WEAVE_ISLAND_SPEC` section 6.1).
/// Canvas rasterization runs strictly on main thread and ONLY while `blurRadius > activeThreshold`.
public enum InkBloomSpec {
    public static let duration: TimeInterval = 0.12
    public static let maxBlurRadius: CGFloat = 10
    public static let activeThreshold: CGFloat = 0.05
    public static let reducedMotionFadeDuration: TimeInterval = 0.10

    /// `progress` runs 0 -> 1 over `duration`; blur tightens from `maxBlurRadius` -> 0.
    public static func blurRadius(atProgress progress: CGFloat, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 0 }
        let clamped = min(max(progress, 0), 1)
        return maxBlurRadius * (1 - clamped)
    }

    public static func shouldRenderCanvas(blurRadius: CGFloat, reduceMotion: Bool) -> Bool {
        !reduceMotion && blurRadius > activeThreshold
    }
}

/// SIG-02 Return Flight specification (`WEAVE_ISLAND_SPEC` section 6.2, ADR-019 <= 400 ms cap).
public struct ReturnFlightSpec: Sendable, Equatable {
    public static let duration: TimeInterval = 0.32
    public static let maxAllowedDuration: TimeInterval = 0.40
    public static let minCaptureArrivalDuration: TimeInterval = 0.26
    public static let maxCaptureArrivalDuration: TimeInterval = 0.34
    public static let strokeWidth: CGFloat = 1.5
    public static let maxThumbnailSide: CGFloat = 32
    public static let maxCapturePlaqueSide: CGFloat = 64
    public static let minCapturePlaqueSide: CGFloat = 18

    public let start: CGPoint
    public let control: CGPoint
    public let end: CGPoint
    public let flightDuration: TimeInterval

    public init(start: CGPoint, end: CGPoint) {
        self.start = start
        self.end = end
        self.control = CGPoint(
            x: start.x + (end.x - start.x) * 0.25,
            y: end.y + (start.y - end.y) * 0.10
        )
        self.flightDuration = Self.duration
    }

    public init(start: CGPoint, control: CGPoint, end: CGPoint, flightDuration: TimeInterval = ReturnFlightSpec.duration) {
        self.start = start
        self.control = control
        self.end = end
        self.flightDuration = min(Self.maxAllowedDuration, max(0.12, flightDuration))
    }

    /// Distance-adaptive quadratic Bézier flight curve for screenshot & recording arrival (`MOTION_STANDARD.md §8.2`).
    /// Coordinates are in top-down overlay canvas points (`y = 0` at top edge of display).
    /// - Duration scales smoothly in `260–340 ms` (`<= 400 ms` ADR-019 cap).
    /// - Control point sits at the upper `1/3` span with a subtle lateral bow, flattening near the top edge so it never clips above `y = 4`.
    public static func captureArrival(start: CGPoint, end: CGPoint) -> ReturnFlightSpec {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let distance = hypot(dx, dy)
        let normalizedSpan = min(1.0, max(0.0, (distance - 80.0) / 860.0))
        let resolvedDuration = minCaptureArrivalDuration
            + Double(normalizedSpan) * (maxCaptureArrivalDuration - minCaptureArrivalDuration)

        // Upper 1/3 anchor along the segment (`t = 0.67` from start toward top-edge Island).
        let anchorX = start.x + dx * 0.66
        let anchorY = start.y + dy * 0.67
        // Dampen upward/lateral arch when the selection is already close to the physical notch (< 70 pt).
        let proximityDamping = min(1.0, max(0.0, distance / 70.0))
        let upwardLift = min(38.0, distance * 0.08) * proximityDamping
        let lateralSign: CGFloat = abs(dx) < 6.0 ? 0.0 : (dx > 0 ? -1.0 : 1.0)
        let lateralBow = lateralSign * min(42.0, abs(dx) * 0.14) * proximityDamping

        let control = CGPoint(
            x: anchorX + lateralBow,
            y: max(4.0, anchorY - upwardLift)
        )
        return ReturnFlightSpec(
            start: start,
            control: control,
            end: end,
            flightDuration: resolvedDuration
        )
    }

    /// Aspect-preserving plaque dimensions (`width × height`) collapsing smoothly from `64 pt` max side down to `18 pt` into the notch.
    public func capturePlaqueSize(aspectRatio: CGFloat?, at progress: CGFloat) -> CGSize {
        let t = min(max(progress, 0), 1)
        let maxSide = Self.maxCapturePlaqueSide - (Self.maxCapturePlaqueSide - Self.minCapturePlaqueSide) * t
        let rawRatio = (aspectRatio ?? 1.0)
        let clampedRatio = rawRatio.isFinite && rawRatio > 0
            ? min(2.2, max(0.45, rawRatio))
            : 1.0
        if clampedRatio >= 1.0 {
            return CGSize(width: maxSide, height: max(8, maxSide / clampedRatio))
        } else {
            return CGSize(width: max(8, maxSide * clampedRatio), height: maxSide)
        }
    }

    public static func shouldAnimate(
        sourceScreenID: UInt32?,
        islandScreenID: UInt32?,
        reduceMotion: Bool
    ) -> Bool {
        guard !reduceMotion, let sourceScreenID, let islandScreenID else { return false }
        return sourceScreenID == islandScreenID
    }

    public func point(at progress: CGFloat) -> CGPoint {
        let t = min(max(progress, 0), 1)
        let u = 1 - t
        return CGPoint(
            x: u * u * start.x + 2 * u * t * control.x + t * t * end.x,
            y: u * u * start.y + 2 * u * t * control.y + t * t * end.y
        )
    }

    public func thumbnailScale(at progress: CGFloat) -> CGFloat {
        1 - 0.65 * min(max(progress, 0), 1)
    }
}

/// SIG-03 Keyboard-first search domain models (`WEAVE_ISLAND_SPEC` section 6.3).
public enum IslandSearchGroup: String, CaseIterable, Sendable {
    case clipboard
    case desk
    case command
}

public struct IslandSearchItem: Sendable, Equatable, Identifiable {
    public let id: String
    public let group: IslandSearchGroup
    public let title: String
    public let body: String
    public let kindLabel: String
    public let timeLabel: String

    public init(
        id: String,
        group: IslandSearchGroup,
        title: String,
        body: String = "",
        kindLabel: String,
        timeLabel: String = ""
    ) {
        self.id = id
        self.group = group
        self.title = title
        self.body = body
        self.kindLabel = kindLabel
        self.timeLabel = timeLabel
    }
}

public struct IslandSearchHit: Sendable, Equatable, Identifiable {
    public let id: String
    public let group: IslandSearchGroup
    public let displayTitle: String
    public let detailLabel: String
    public let isRedacted: Bool

    public init(
        id: String,
        group: IslandSearchGroup,
        displayTitle: String,
        detailLabel: String,
        isRedacted: Bool
    ) {
        self.id = id
        self.group = group
        self.displayTitle = displayTitle
        self.detailLabel = detailLabel
        self.isRedacted = isRedacted
    }
}

public enum IslandSearchEngine {
    public static let maxHitsPerGroup = 5

    public static func search(
        _ query: String,
        in items: [IslandSearchItem],
        mistEnabled: Bool
    ) -> [IslandSearchHit] {
        let needle = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return [] }

        var hits: [IslandSearchHit] = []
        for group in IslandSearchGroup.allCases {
            let groupMatches = items.filter { item in
                item.group == group && (fold(item.title).contains(needle) || fold(item.body).contains(needle))
            }
            for item in groupMatches.prefix(maxHitsPerGroup) {
                let redact = mistEnabled && group != .command
                hits.append(
                    IslandSearchHit(
                        id: item.id,
                        group: group,
                        displayTitle: redact ? item.kindLabel : item.title,
                        detailLabel: redact ? item.timeLabel : item.kindLabel,
                        isRedacted: redact
                    )
                )
            }
        }
        return hits
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

public enum IslandSearchActionEffect: Sendable, Equatable {
    case none
    case clearedQuery
    case collapseIsland
    case execute(id: String)
}

public struct IslandSearchSession: Sendable, Equatable {
    public private(set) var query: String = ""
    public private(set) var selectedIndex: Int = 0

    public init() {}

    public mutating func setQuery(_ text: String) {
        query = text
        selectedIndex = 0
    }

    public mutating func moveSelection(delta: Int, hitCount: Int) {
        guard hitCount > 0 else {
            selectedIndex = 0
            return
        }
        selectedIndex = min(max(selectedIndex + delta, 0), hitCount - 1)
    }

    /// Escape clears a non-empty search query first; a second press collapses the island.
    public mutating func handleEscape() -> IslandSearchActionEffect {
        if query.isEmpty {
            return .collapseIsland
        }
        query = ""
        selectedIndex = 0
        return .clearedQuery
    }

    public func submitSelection(hits: [IslandSearchHit]) -> IslandSearchActionEffect {
        guard hits.indices.contains(selectedIndex) else { return .none }
        return .execute(id: hits[selectedIndex].id)
    }
}
