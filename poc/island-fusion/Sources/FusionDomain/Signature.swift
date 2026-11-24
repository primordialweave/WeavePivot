import CoreGraphics
import Foundation

/// SIG-01. The outline swells like ink on paper, then tightens.
public enum InkBloom {
    public static let duration: TimeInterval = 0.12
    public static let maxBlur: CGFloat = 10
    public static let reducedMotionFade: TimeInterval = 0.10

    /// `amount` runs from 1 at the first frame to 0 when settled.
    public static func blurRadius(amount: CGFloat, reduceMotion: Bool) -> CGFloat {
        reduceMotion ? 0 : maxBlur * min(max(amount, 0), 1)
    }

    /// Lower than 0.5 lets the blurred edge spread outward.
    public static func alphaThreshold(amount: CGFloat) -> CGFloat {
        0.5 - 0.3 * min(max(amount, 0), 1)
    }

    /// Deterministic wet-edge drops along the bottom. None while the body is still inside the neck.
    public static func drops(body: CGRect, neckHeight: CGFloat, amount: CGFloat) -> [CGRect] {
        guard amount > 0, body.height > neckHeight + 8, body.width > 120 else { return [] }
        let count = Int(body.width / 64)
        return (0..<count).map { index in
            let phase = CGFloat((index * 37) % 11) / 10
            let radius = (5 + 4 * phase) * amount
            let x = body.minX + 28 + (body.width - 56) * (CGFloat(index) + 0.5) / CGFloat(count)
            return CGRect(x: x - radius, y: body.maxY - radius * 0.7, width: radius * 2, height: radius * 2)
        }
    }
}

/// SIG-02. Only deliberate actions draw a flight.
public enum FlightTrigger: Sendable {
    case captureFinished
    case collectToDesk
    case passiveClipboard
}

public struct FlightPath: Sendable, Equatable {
    public static let duration: TimeInterval = 0.32
    /// Hard deadline for the overlay window. ADR-019 caps its life at 400 ms, and a
    /// sleep always overshoots, so the deadline leaves room below the cap.
    public static let overlayLifetime: TimeInterval = 0.36
    public static let overlayCap: TimeInterval = 0.40
    public static let thumbnailSide: CGFloat = 32

    public let start: CGPoint
    public let control: CGPoint
    public let end: CGPoint

    /// Points share one coordinate space. The curve climbs first, then slides in.
    public init(start: CGPoint, end: CGPoint) {
        self.start = start
        self.end = end
        control = CGPoint(x: start.x + (end.x - start.x) * 0.25, y: end.y + (start.y - end.y) * 0.1)
    }

    public func point(at progress: CGFloat) -> CGPoint {
        let t = min(max(progress, 0), 1)
        let u = 1 - t
        return CGPoint(x: u * u * start.x + 2 * u * t * control.x + t * t * end.x,
                       y: u * u * start.y + 2 * u * t * control.y + t * t * end.y)
    }

    public func thumbnailScale(at progress: CGFloat) -> CGFloat {
        1 - 0.7 * min(max(progress, 0), 1)
    }

    public static func shouldDraw(_ trigger: FlightTrigger, sameDisplay: Bool, reduceMotion: Bool) -> Bool {
        trigger != .passiveClipboard && sameDisplay && !reduceMotion
    }
}
