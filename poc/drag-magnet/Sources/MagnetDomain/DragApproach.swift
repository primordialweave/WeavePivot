import CoreGraphics
import Foundation

/// One reading of the three things the detector may look at. No pasteboard contents.
public struct DragSample: Sendable, Equatable {
    public var time: TimeInterval
    public var primaryButtonDown: Bool
    public var pointer: CGPoint
    /// Change count of the drag pasteboard.
    public var changeCount: Int

    public init(time: TimeInterval, primaryButtonDown: Bool, pointer: CGPoint, changeCount: Int) {
        self.time = time
        self.primaryButtonDown = primaryButtonDown
        self.pointer = pointer
        self.changeCount = changeCount
    }
}

/// The band below the top edge of one display, in AppKit screen points.
public struct MagnetZone: Sendable, Equatable {
    public var screenFrame: CGRect
    /// ADR-018: 60 pt.
    public var enterDistance: CGFloat
    /// Wider than `enterDistance` so a pointer resting on the line does not flap. A starting value, not a spec.
    public var leaveDistance: CGFloat
    /// ADR-018 gives no horizontal limit. `nil` reads it literally: the whole width of the display.
    public var horizontalRange: ClosedRange<CGFloat>?

    public init(screenFrame: CGRect, enterDistance: CGFloat = 60, leaveDistance: CGFloat = 84,
                horizontalRange: ClosedRange<CGFloat>? = nil) {
        self.screenFrame = screenFrame
        self.enterDistance = enterDistance
        self.leaveDistance = max(leaveDistance, enterDistance)
        self.horizontalRange = horizontalRange
    }

    public func distanceFromTop(_ point: CGPoint) -> CGFloat { screenFrame.maxY - point.y }

    public func contains(_ point: CGPoint, alreadyInside: Bool) -> Bool {
        // Raw sizes: CGRect.width normalises a negative size and would hide a bad frame.
        guard screenFrame.size.width > 0, screenFrame.size.height > 0,
              point.x.isFinite, point.y.isFinite else { return false }
        let range = horizontalRange ?? screenFrame.minX...screenFrame.maxX
        guard range.contains(point.x), point.x >= screenFrame.minX, point.x <= screenFrame.maxX else { return false }
        let distance = distanceFromTop(point)
        // The pointer can sit exactly on the top edge.
        return distance >= -1 && distance <= (alreadyInside ? leaveDistance : enterDistance)
    }
}

public enum DragKind: String, Sendable, Equatable {
    case files, other
}

public enum DragMagnetEvent: Sendable, Equatable {
    case approached
    case retreated
    /// The button came up after the drag pasteboard had changed during this press.
    case ended(DragKind)
}

/// Decides from pointer, button and drag-pasteboard change count alone whether a file drag
/// has come near the top edge. It never learns what is being dragged beyond "files or not".
public struct DragApproachDetector: Sendable, Equatable {
    public enum Phase: String, Sendable, Equatable {
        case idle, pressed, draggingFiles, draggingOther
        /// This press's drag is over but the button has not been seen up yet: it was cancelled,
        /// or its drop was delivered before the release was sampled. Nothing starts until release.
        case spent
    }

    public private(set) var phase: Phase = .idle
    public private(set) var isNear = false
    /// Change count the current press is compared against.
    public private(set) var baseline: Int?
    private var lastCountWhileUp: Int?
    private var classifiedAt: Int?

    public init() {}

    /// `containsFiles` is asked at most once per change of the drag pasteboard during a press,
    /// and never while the button is up.
    public mutating func process(_ sample: DragSample, zone: MagnetZone, containsFiles: () -> Bool) -> [DragMagnetEvent] {
        guard sample.primaryButtonDown else {
            var events: [DragMagnetEvent] = []
            if isNear { events.append(.retreated) }
            if phase == .draggingFiles { events.append(.ended(.files)) }
            if phase == .draggingOther { events.append(.ended(.other)) }
            phase = .idle
            isNear = false
            baseline = nil
            classifiedAt = nil
            lastCountWhileUp = sample.changeCount
            return events
        }
        if phase == .spent { return [] }
        if phase == .idle {
            // The drag pasteboard keeps the last drag's contents after it ends, so "it holds
            // files" proves nothing. Only a change since the button was last seen up does.
            // With no earlier reading there is nothing to compare with, so this press never fires.
            baseline = lastCountWhileUp ?? sample.changeCount
            phase = .pressed
        }
        var events: [DragMagnetEvent] = []
        if sample.changeCount != baseline, sample.changeCount != classifiedAt {
            classifiedAt = sample.changeCount
            let files = containsFiles()
            if !files, isNear {
                isNear = false
                events.append(.retreated)
            }
            phase = files ? .draggingFiles : .draggingOther
        }
        guard phase == .draggingFiles else { return events }
        let inside = zone.contains(sample.pointer, alreadyInside: isNear)
        if inside != isNear {
            isNear = inside
            events.append(inside ? .approached : .retreated)
        }
        return events
    }

    /// The system has said the drag session is over. The button may still be down.
    public mutating func sessionEnded() -> [DragMagnetEvent] {
        guard phase == .draggingFiles || phase == .draggingOther else { return [] }
        var events: [DragMagnetEvent] = []
        if isNear { events.append(.retreated) }
        events.append(.ended(phase == .draggingFiles ? .files : .other))
        phase = .spent
        isNear = false
        classifiedAt = nil
        return events
    }
}

public enum MagnetSampling {
    /// Slow while nothing is held; fast enough to follow a drag once the button is down.
    public static func interval(primaryButtonDown: Bool) -> TimeInterval {
        primaryButtonDown ? 1.0 / 60 : 1.0 / 8
    }
}
