import CoreGraphics
import Foundation

public enum CaptureGeometryError: Error, Equatable, Sendable {
    case invalidDisplay
    case invalidSelection
    case emptySelection
    case outsideDisplay
    case invalidPixelBudget
    case pixelBudgetExceeded
}

public struct CaptureRegion: Equatable, Sendable {
    public let displayID: UInt32
    public let sourceRect: CGRect
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(displayID: UInt32, sourceRect: CGRect, pixelWidth: Int, pixelHeight: Int) {
        self.displayID = displayID
        self.sourceRect = sourceRect
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

/// Converts AppKit global bottom-left points into display-local top-left points.
/// It does not capture a screen or prove that a platform crop has been verified.
public struct CaptureDisplayGeometry: Sendable {
    public let id: UInt32
    public let frame: CGRect
    public let scale: CGFloat
    public let maxPixelCount: Int

    /// The default is a PoC allocation guard, not a product/release pixel budget.
    /// Callers can provide an explicit budget for the experiment being measured.
    public init(id: UInt32, frame: CGRect, scale: CGFloat, maxPixelCount: Int = 64_000_000) {
        self.id = id
        self.frame = frame
        self.scale = scale
        self.maxPixelCount = maxPixelCount
    }

    public func region(fromGlobal selection: CGRect) throws -> CaptureRegion {
        guard maxPixelCount > 0 else { throw CaptureGeometryError.invalidPixelBudget }
        guard frame.hasFiniteEdges, frame.size.width > 0, frame.size.height > 0,
              scale.isFinite, scale > 0 else { throw CaptureGeometryError.invalidDisplay }
        guard selection.hasFiniteEdges else { throw CaptureGeometryError.invalidSelection }
        guard selection.width != 0, selection.height != 0 else {
            throw CaptureGeometryError.emptySelection
        }

        // A negative width/height encodes a drag in the opposite direction.
        let clipped = frame.intersection(selection.standardized)
        guard !clipped.isNull, !clipped.isEmpty else { throw CaptureGeometryError.outsideDisplay }

        let source = CGRect(x: clipped.minX - frame.minX,
                            y: frame.maxY - clipped.maxY,
                            width: clipped.width, height: clipped.height)
        guard source.hasFiniteEdges, source.minX >= 0, source.minY >= 0 else {
            throw CaptureGeometryError.invalidSelection
        }

        // Cover fractional pixel edges without truncating the selected content.
        // sourceRect remains points; it is not multiplied or pixel-aligned here.
        let minPixelX = floor(source.minX * scale)
        let maxPixelX = ceil(source.maxX * scale)
        let minPixelY = floor(source.minY * scale)
        let maxPixelY = ceil(source.maxY * scale)
        guard let width = Int(exactly: maxPixelX - minPixelX),
              let height = Int(exactly: maxPixelY - minPixelY),
              width > 0, height > 0 else { throw CaptureGeometryError.pixelBudgetExceeded }
        // Division avoids overflowing width*height while enforcing the budget.
        guard width <= maxPixelCount / height else { throw CaptureGeometryError.pixelBudgetExceeded }
        return CaptureRegion(displayID: id, sourceRect: source, pixelWidth: width, pixelHeight: height)
    }
}

private extension CGRect {
    /// Check the raw edges before standardizing negative drag sizes. Finite
    /// origin and size alone are insufficient when their addition overflows.
    var hasFiniteEdges: Bool {
        origin.x.isFinite && origin.y.isFinite && size.width.isFinite && size.height.isFinite
            && (origin.x + size.width).isFinite && (origin.y + size.height).isFinite
    }
}
