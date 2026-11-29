import CoreGraphics
import Foundation

/// Single pointer + drag-pasteboard sample without touching any file URL or payload contents.
public struct DragSample: Sendable, Equatable {
    public let time: TimeInterval
    public let primaryButtonDown: Bool
    public let pointer: CGPoint
    public let pasteboardChangeCount: Int

    public init(
        time: TimeInterval,
        primaryButtonDown: Bool,
        pointer: CGPoint,
        pasteboardChangeCount: Int
    ) {
        self.time = time
        self.primaryButtonDown = primaryButtonDown
        self.pointer = pointer
        self.pasteboardChangeCount = pasteboardChangeCount
    }
}

public enum DragApproachPhase: String, Sendable, Equatable {
    case idle
    case pressed
    case draggingFiles
    case draggingOther
    case spent
}

public enum DragMagnetSignal: Sendable, Equatable {
    case approached
    case retreated
    case ended(wasFileDrag: Bool)
}

/// Detects external or internal `public.file-url` drags approaching Weave Island (SIG-05).
/// Only inspects `pasteboardChangeCount` delta during the active mouse press + type names;
/// stale pasteboard entries from previous drags never trigger false openings.
public struct DragApproachDetector: Sendable, Equatable {
    public private(set) var phase: DragApproachPhase = .idle
    public private(set) var isNear = false
    public private(set) var baselineChangeCount: Int?
    private var lastCountWhileUp: Int?
    private var classifiedAtChangeCount: Int?
    private var latchedMouseDownBaseline: Int?

    public init() {}

    /// Latches the drag pasteboard's `changeCount` synchronously on `.leftMouseDown`
    /// so an 8 Hz idle poll cannot miss a quick prior click or pre-drag baseline (`ISL-MT-13`).
    public mutating func noteMouseDown(pasteboardChangeCount: Int) {
        latchedMouseDownBaseline = pasteboardChangeCount
        // Every physical `.leftMouseDown` begins a fresh press even if an 8 Hz idle tick
        // missed the preceding `.leftMouseUp`.
        baselineChangeCount = pasteboardChangeCount
        phase = .pressed
        isNear = false
        classifiedAtChangeCount = nil
    }

    public mutating func process(
        _ sample: DragSample,
        screenFrame: CGRect,
        horizontalRange: ClosedRange<CGFloat>,
        hasFileURL: () -> Bool
    ) -> [DragMagnetSignal] {
        guard sample.primaryButtonDown else {
            var signals: [DragMagnetSignal] = []
            if isNear { signals.append(.retreated) }
            if phase == .draggingFiles {
                signals.append(.ended(wasFileDrag: true))
            } else if phase == .draggingOther {
                signals.append(.ended(wasFileDrag: false))
            }
            phase = .idle
            isNear = false
            baselineChangeCount = nil
            classifiedAtChangeCount = nil
            latchedMouseDownBaseline = nil
            lastCountWhileUp = sample.pasteboardChangeCount
            return signals
        }

        if phase == .spent {
            return []
        }

        if phase == .idle {
            baselineChangeCount = latchedMouseDownBaseline ?? lastCountWhileUp ?? sample.pasteboardChangeCount
            phase = .pressed
        }

        var signals: [DragMagnetSignal] = []
        if sample.pasteboardChangeCount != baselineChangeCount,
           sample.pasteboardChangeCount != classifiedAtChangeCount {
            classifiedAtChangeCount = sample.pasteboardChangeCount
            let isFileDrag = hasFileURL()
            if !isFileDrag && isNear {
                isNear = false
                signals.append(.retreated)
            }
            phase = isFileDrag ? .draggingFiles : .draggingOther
        }

        guard phase == .draggingFiles else { return signals }

        let inside = IslandLayout.containsInDragMagnetZone(
            sample.pointer,
            screenFrame: screenFrame,
            horizontalRange: horizontalRange,
            alreadyInside: isNear
        )
        if inside != isNear {
            isNear = inside
            signals.append(inside ? .approached : .retreated)
        }
        return signals
    }

    public mutating func sessionEnded() -> [DragMagnetSignal] {
        guard phase == .draggingFiles || phase == .draggingOther else { return [] }
        var signals: [DragMagnetSignal] = []
        if isNear { signals.append(.retreated) }
        signals.append(.ended(wasFileDrag: phase == .draggingFiles))
        phase = .spent
        isNear = false
        classifiedAtChangeCount = nil
        return signals
    }
}

/// Anti-activation countermeasure for SIG-05 (ADR-018 / HANDOFF section 7.3).
/// Prohibits activation ONLY when WeavePivot is NOT already the frontmost application,
/// and provides capped immediate hand-back if macOS activates WeavePivot anyway.
public struct DragActivationGuard: Sendable, Equatable {
    public static let policyRestoreDelay: TimeInterval = 1.5
    public static let dropGraceWindow: TimeInterval = 0.5
    public static let maxHandBacksPerDrag = 3

    public private(set) var approachFrontmostPID: Int32?
    public private(set) var selfPID: Int32 = 0
    public private(set) var policyProhibited = false
    public private(set) var policyGeneration: UInt64 = 0
    public private(set) var handBackCount = 0
    public private(set) var activatedDuringDrag = false
    private var postDragHandBackUntil: TimeInterval?

    public init() {}

    public func shouldProhibitActivation(frontmostPID: Int32?, selfPID: Int32) -> Bool {
        guard let frontmostPID else { return false }
        return frontmostPID != selfPID
    }

    public mutating func beginApproachedDrag(frontmostPID: Int32?, selfPID: Int32) -> Bool {
        self.selfPID = selfPID
        activatedDuringDrag = false
        postDragHandBackUntil = nil
        handBackCount = 0
        if shouldProhibitActivation(frontmostPID: frontmostPID, selfPID: selfPID) {
            approachFrontmostPID = frontmostPID
            return true
        }
        approachFrontmostPID = nil
        return false
    }

    public mutating func setPolicyProhibited(_ prohibited: Bool) -> UInt64 {
        policyGeneration &+= 1
        policyProhibited = prohibited
        return policyGeneration
    }

    public mutating func becameActive(at time: TimeInterval, dragInProgress: Bool) -> Int32? {
        guard let target = approachFrontmostPID else { return nil }
        if dragInProgress {
            activatedDuringDrag = true
            guard handBackCount < Self.maxHandBacksPerDrag else { return nil }
            handBackCount += 1
            return target
        }
        guard let deadline = postDragHandBackUntil, time <= deadline else { return nil }
        postDragHandBackUntil = nil
        approachFrontmostPID = nil
        return target
    }

    public mutating func finishDrag(at time: TimeInterval, touchedTarget: Bool) -> Int32? {
        defer { activatedDuringDrag = false }
        guard let target = approachFrontmostPID else { return nil }
        if activatedDuringDrag {
            approachFrontmostPID = nil
            postDragHandBackUntil = nil
            return target
        }
        if touchedTarget {
            postDragHandBackUntil = time + Self.policyRestoreDelay
        } else {
            approachFrontmostPID = nil
        }
        return nil
    }

    public mutating func resetForNewDrag() {
        approachFrontmostPID = nil
        handBackCount = 0
        activatedDuringDrag = false
        postDragHandBackUntil = nil
    }
}
