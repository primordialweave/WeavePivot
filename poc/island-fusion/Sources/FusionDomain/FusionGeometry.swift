import CoreGraphics
import Foundation

public enum IslandState: String, Sendable, CaseIterable {
    case dormant, awake, compact, result, expanded, error
}

public enum FusionMode: String, Sendable {
    case notchFused
    case detachedCapsule
}

public enum PointerZone: String, Sendable {
    case outside
    /// Hovering here wakes a dormant island. The window still ignores the mouse.
    case wake
    case island
}

/// Point-space description of one display's top edge. Never pixels.
public struct ScreenTop: Sendable, Equatable {
    public let displayID: UInt32
    public let frame: CGRect
    public let visibleFrame: CGRect
    public let safeAreaTop: CGFloat
    public let auxiliaryTopLeft: CGRect?
    public let auxiliaryTopRight: CGRect?

    public init(displayID: UInt32, frame: CGRect, visibleFrame: CGRect, safeAreaTop: CGFloat,
                auxiliaryTopLeft: CGRect?, auxiliaryTopRight: CGRect?) {
        self.displayID = displayID
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeft = auxiliaryTopLeft
        self.auxiliaryTopRight = auxiliaryTopRight
    }

    public var isUsable: Bool {
        frame.usable && visibleFrame.usable && safeAreaTop.isFinite
            && safeAreaTop >= 0 && safeAreaTop < frame.size.height
    }

    /// A positive inset alone is not a notch: both auxiliary areas must flank it.
    public var cameraGap: CGRect? {
        guard isUsable, safeAreaTop > 0,
              let left = auxiliaryTopLeft, let right = auxiliaryTopRight,
              left.usable, right.usable else { return nil }
        let tolerance: CGFloat = 0.5
        let bandBottom = frame.maxY - safeAreaTop
        guard abs(left.minX - frame.minX) <= tolerance,
              abs(right.maxX - frame.maxX) <= tolerance,
              abs(left.maxY - frame.maxY) <= tolerance,
              abs(right.maxY - frame.maxY) <= tolerance,
              left.minY >= bandBottom - tolerance, right.minY >= bandBottom - tolerance,
              left.maxX < right.minX else { return nil }
        return CGRect(x: left.maxX, y: bandBottom, width: right.minX - left.maxX, height: safeAreaTop)
    }
}

public struct IslandLayout: Sendable, Equatable {
    public let mode: FusionMode
    public let state: IslandState
    /// Window frame in AppKit screen points. Identical for every state.
    public let canvasFrame: CGRect
    /// Island body inside the canvas, y pointing down from the canvas top.
    public let islandRect: CGRect
    /// Hardware camera cutout inside the canvas. Content must stay out of it.
    public let cameraExclusion: CGRect?
    public let neckHeight: CGFloat
    public let earRadius: CGFloat
    public let bottomRadius: CGFloat
    /// Width of each menu-bar side covered by the island, ears included.
    public let occludedLeft: CGFloat
    public let occludedRight: CGFloat

    public var islandScreenRect: CGRect {
        CGRect(x: canvasFrame.minX + islandRect.minX, y: canvasFrame.maxY - islandRect.maxY,
               width: islandRect.width, height: islandRect.height)
    }

    public func zone(at point: CGPoint) -> PointerZone {
        let rect = islandScreenRect
        if state == .dormant {
            return rect.insetBy(dx: 0, dy: -1).contains(point) ? .wake : .outside
        }
        return rect.contains(point) ? .island : .outside
    }

    /// Leaving this closes a hover-opened island. Wider than the body so a
    /// pointer skimming the edge does not flap.
    public var closeRect: CGRect { islandScreenRect.insetBy(dx: -12, dy: -12) }
}

public enum FusionLayout {
    /// WEAVE_ISLAND_SPEC section 2.2.
    public static let earRadius: CGFloat = 10
    public static let bleed: CGFloat = 24
    public static let maxBodyWidth: CGFloat = 520
    public static let maxBodyBelowNeck: CGFloat = 258
    public static let capsuleGap: CGFloat = 8

    /// Extra height below the neck, from WEAVE_ISLAND_SPEC section 3 with a 32 pt neck.
    static func metrics(_ state: IslandState, gapWidth: CGFloat) -> (width: CGFloat, below: CGFloat, ear: CGFloat, bottom: CGFloat) {
        switch state {
        case .dormant: return (gapWidth, 0, 0, 10)
        case .awake: return (gapWidth + 56, 6, 8, 14)
        case .compact: return (460, 38, earRadius, 18)
        case .result: return (450, 12, earRadius, 16)
        case .expanded: return (maxBodyWidth, 220, earRadius, 22)
        case .error: return (480, 124, earRadius, 20)
        }
    }

    public static func mode(for screen: ScreenTop, forceDetached: Bool = false) -> FusionMode? {
        guard screen.isUsable else { return nil }
        return !forceDetached && screen.cameraGap != nil ? .notchFused : .detachedCapsule
    }

    public static func layout(_ state: IslandState, on screen: ScreenTop,
                              forceDetached: Bool = false) -> IslandLayout? {
        guard let mode = mode(for: screen, forceDetached: forceDetached) else { return nil }
        let gap = mode == .notchFused ? screen.cameraGap : nil
        let neck = gap?.height ?? 0
        let centerX = gap?.midX ?? screen.frame.midX
        let canvasWidth = maxBodyWidth + 2 * earRadius + 2 * bleed
        let canvasHeight = neck + maxBodyBelowNeck + bleed
        let canvasTop: CGFloat
        if mode == .notchFused {
            canvasTop = screen.frame.maxY
        } else {
            canvasTop = floor(min(screen.visibleFrame.maxY, screen.frame.maxY - screen.safeAreaTop) - capsuleGap)
        }
        guard canvasWidth <= screen.frame.width, canvasTop - canvasHeight >= screen.frame.minY else { return nil }
        let canvasX = min(max(floor(centerX - canvasWidth / 2), screen.frame.minX),
                          screen.frame.maxX - canvasWidth)
        let canvas = CGRect(x: canvasX, y: canvasTop - canvasHeight, width: canvasWidth, height: canvasHeight)

        let metric = metrics(state, gapWidth: gap?.width ?? 120)
        let width = min(metric.width, maxBodyWidth)
        let height: CGFloat
        if mode == .notchFused {
            height = neck + metric.below
        } else {
            height = max(28, metric.below + 12)
        }
        let localCenter = centerX - canvas.minX
        let island = CGRect(x: localCenter - width / 2, y: 0, width: width, height: height)
        let ear = mode == .notchFused ? metric.ear : 0
        let exclusion = gap.map { CGRect(x: $0.minX - canvas.minX, y: 0, width: $0.width, height: $0.height) }

        var left: CGFloat = 0
        var right: CGFloat = 0
        if mode == .notchFused {
            let minX = canvas.minX + island.minX - ear
            let maxX = canvas.minX + island.maxX + ear
            if let area = screen.auxiliaryTopLeft { left = max(0, min(area.maxX, maxX) - max(area.minX, minX)) }
            if let area = screen.auxiliaryTopRight { right = max(0, min(area.maxX, maxX) - max(area.minX, minX)) }
        }
        return IslandLayout(mode: mode, state: state, canvasFrame: canvas, islandRect: island,
                            cameraExclusion: exclusion, neckHeight: neck, earRadius: ear,
                            bottomRadius: mode == .notchFused ? metric.bottom : min(metric.bottom, height / 2),
                            occludedLeft: left, occludedRight: right)
    }
}

/// How often the pointer is read. Adapted from cyclop's measured schedule (MIT, idea only).
public enum PointerSamplingPolicy {
    public static let active: TimeInterval = 1.0 / 60.0
    public static let idle: TimeInterval = 1.0 / 8.0
    public static let stillness: TimeInterval = 3

    public static func interval(sinceMovement: TimeInterval, nearTopEdge: Bool,
                                islandOpen: Bool, displayAsleep: Bool) -> TimeInterval? {
        if displayAsleep { return nil }
        if (nearTopEdge || islandOpen) && sinceMovement < stillness { return active }
        return idle
    }
}

extension CGRect {
    /// `width`/`height` standardise negative sizes, so inspect the stored size.
    var usable: Bool {
        origin.x.isFinite && origin.y.isFinite && size.width.isFinite && size.height.isFinite
            && size.width > 0 && size.height > 0
    }
}
