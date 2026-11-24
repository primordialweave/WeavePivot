import Foundation

/// What to try against the activation a drag hovering over the target causes.
///
/// The second real run showed the app becoming active about a second into the hover,
/// with the button still down. Each remedy is a guess until a real drag has run it.
public enum ActivationRemedy: String, Sendable, CaseIterable {
    /// Hand the foreground back once the drag is over. What the second real run used.
    case afterDrag = "A"
    /// Hand it back the moment this app becomes active, even with the file still held.
    case atOnce = "B"
    /// Forbid activation for the length of the drag. `afterDrag` stays behind it.
    case prohibit = "C"
}

/// Decides when the foreground should be handed back after a drop.
///
/// Taking a drop made the experiment the active app in the first real run, although its
/// panel never became key. This keeps the bookkeeping for undoing that: which app was in
/// front when the drag came near, and whether an activation belongs to that drag at all.
/// Process identifiers only; it never learns which app they belong to.
public struct ActivationGuard: Sendable, Equatable {
    /// How long after a drag over the target an activation still counts as caused by it. A starting value.
    public static let window: TimeInterval = 1.5
    /// A hovering drag may activate the app again after each hand-back. Stop asking after this many.
    public static let maxHandBacksDuringDrag = 3

    public private(set) var returnTo: Int32?
    public private(set) var activatedDuringDrag = false
    private var armedUntil: TimeInterval?
    private var handBacksDuringDrag = 0

    public init() {}

    /// A file drag came near. `frontmost` is the app in front at that moment.
    public mutating func dragApproached(frontmost: Int32?, selfPID: Int32) {
        activatedDuringDrag = false
        armedUntil = nil
        handBacksDuringDrag = 0
        // If this app was already in front, the user put it there. Nothing to undo.
        returnTo = frontmost == selfPID ? nil : frontmost
    }

    /// This app became active. Returns the process to hand the foreground to right now.
    ///
    /// `atOnce` asks for the hand-back even while the drag is in progress. Whether that
    /// costs the drop is exactly what the remedy is there to find out.
    public mutating func becameActive(at time: TimeInterval, dragInProgress: Bool, atOnce: Bool = false) -> Int32? {
        guard let target = returnTo else { return nil }
        if dragInProgress {
            // Remembered either way, so the end of the drag hands back whatever is left.
            activatedDuringDrag = true
            guard atOnce, handBacksDuringDrag < Self.maxHandBacksDuringDrag else { return nil }
            handBacksDuringDrag += 1
            return target
        }
        guard let until = armedUntil, time <= until else { return nil }
        armedUntil = nil
        returnTo = nil
        return target
    }

    /// The drag is over. Returns the process to hand the foreground to right now.
    public mutating func dragFinished(at time: TimeInterval, touchedTarget: Bool) -> Int32? {
        defer { activatedDuringDrag = false }
        guard let target = returnTo else { return nil }
        if activatedDuringDrag {
            returnTo = nil
            armedUntil = nil
            return target
        }
        if touchedTarget {
            armedUntil = time + Self.window
        } else {
            returnTo = nil
        }
        return nil
    }
}
