import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import WeaveKernelCore
import WeaveServices

/// Post-selection default behavior for interactive region capture (`CAP-P1-03`, `CAP-P1-07`).
public enum CapturePostSelectionMode: String, CaseIterable, Codable, Sendable, Equatable {
    /// Stay in place on the frozen screen with floating Liquid Celadon inline annotation toolbar (default).
    case inlineAnnotate
    /// Immediately commit and push a stackable Liquid Celadon Quick Access corner card.
    case quickAccess
    /// Immediately collect to Desk + Golden Weft and copy to system pasteboard.
    case autoHangWeft
}

/// Interactive aspect-ratio lock modes cycled via `R` during region selection or crop (`CAP-P1-02`, `CAP-P1-05`).
public enum CaptureAspectRatioLock: String, CaseIterable, Codable, Sendable, Equatable {
    case free
    case square1x1
    case standard4x3
    case wide16x9
    case portrait3x4

    public var ratio: CGFloat? {
        switch self {
        case .free: nil
        case .square1x1: 1.0
        case .standard4x3: 4.0 / 3.0
        case .wide16x9: 16.0 / 9.0
        case .portrait3x4: 3.0 / 4.0
        }
    }

    public var badgeLabel: String {
        switch self {
        case .free: "Free"
        case .square1x1: "1:1"
        case .standard4x3: "4:3"
        case .wide16x9: "16:9"
        case .portrait3x4: "3:4"
        }
    }

    public var next: CaptureAspectRatioLock {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .free }
        return all[(idx + 1) % all.count]
    }

    /// Constrains an end point relative to `origin` so the resulting rectangle matches `ratio` (preserving drag quadrant).
    public func constrainedEndPoint(from origin: CGPoint, to end: CGPoint) -> CGPoint {
        guard let targetRatio = ratio else { return end }
        let dx = end.x - origin.x
        let dy = end.y - origin.y
        let absW = abs(dx)
        let absH = abs(dy)
        guard absW > 0.5 || absH > 0.5 else { return end }

        let signX: CGFloat = dx >= 0 ? 1 : -1
        let signY: CGFloat = dy >= 0 ? 1 : -1

        // Fit inside the larger drag axis so dragging feels responsive and predictable.
        let widthDrivenH = absW / targetRatio
        let heightDrivenW = absH * targetRatio
        if widthDrivenH >= absH {
            return CGPoint(x: origin.x + signX * absW, y: origin.y + signY * widthDrivenH)
        } else {
            return CGPoint(x: origin.x + signX * heightDrivenW, y: origin.y + signY * absH)
        }
    }
}

/// Visual guide segment emitted when visual/window magnetic edge snapping locks onto a coordinate (`CAP-P1-01`).
public struct CaptureSnapGuide: Equatable, Sendable {
    public enum Axis: Sendable, Equatable {
        case vertical
        case horizontal
    }

    public let axis: Axis
    /// Global AppKit point coordinate (`x` for vertical guide, `y` for horizontal guide).
    public let globalCoordinate: CGFloat

    public init(axis: Axis, globalCoordinate: CGFloat) {
        self.axis = axis
        self.globalCoordinate = globalCoordinate
    }
}

/// Result of magnetic point snapping combining gradient edges and on-screen window borders (`CAP-P1-01`).
public struct CapturePointSnapResult: Equatable, Sendable {
    public let point: CGPoint
    public let guides: [CaptureSnapGuide]

    public init(point: CGPoint, guides: [CaptureSnapGuide]) {
        self.point = point
        self.guides = guides
    }
}

/// Precomputed downsampled luminance edge map for one display enabling sub-millisecond,
/// zero-Accessibility-permission visual edge snapping during freeze-frame selection (`CAP-P1-01`).
public struct CaptureDisplayEdgeMap: Sendable {
    public let displayID: CGDirectDisplayID
    public let framePoints: CGRect
    public let gridWidth: Int
    public let gridHeight: Int
    /// Vertical edge strength (`|∂L/∂x|`) indexed `y * gridWidth + x` (top-left origin).
    public let verticalEdgeStrength: [UInt8]
    /// Horizontal edge strength (`|∂L/∂y|`) indexed `y * gridWidth + x` (top-left origin).
    public let horizontalEdgeStrength: [UInt8]

    /// Builds a compact downsampled edge map (~2–4 ms on Retina display) from a frozen `CGImage`.
    public static func build(
        displayID: CGDirectDisplayID,
        framePoints: CGRect,
        image: CGImage,
        maxDimension: Int = 720
    ) -> CaptureDisplayEdgeMap? {
        guard image.width >= 4, image.height >= 4, framePoints.width > 1, framePoints.height > 1 else {
            return nil
        }
        let scale = min(1.0, CGFloat(maxDimension) / CGFloat(max(image.width, image.height)))
        let gridW = max(4, Int((CGFloat(image.width) * scale).rounded()))
        let gridH = max(4, Int((CGFloat(image.height) * scale).rounded()))

        var gray = [UInt8](repeating: 0, count: gridW * gridH)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let rendered: Bool = gray.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: gridW,
                      height: gridH,
                      bitsPerComponent: 8,
                      bytesPerRow: gridW,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: gridW, height: gridH))
            return true
        }
        guard rendered else { return nil }

        var vEdges = [UInt8](repeating: 0, count: gridW * gridH)
        var hEdges = [UInt8](repeating: 0, count: gridW * gridH)

        for y in 1..<(gridH - 1) {
            let row = y * gridW
            let rowUp = (y - 1) * gridW
            let rowDn = (y + 1) * gridW
            for x in 1..<(gridW - 1) {
                let gx = abs(Int(gray[row + x + 1]) - Int(gray[row + x - 1]))
                let gy = abs(Int(gray[rowDn + x]) - Int(gray[rowUp + x]))
                vEdges[row + x] = UInt8(min(255, gx))
                hEdges[row + x] = UInt8(min(255, gy))
            }
        }

        return CaptureDisplayEdgeMap(
            displayID: displayID,
            framePoints: framePoints,
            gridWidth: gridW,
            gridHeight: gridH,
            verticalEdgeStrength: vEdges,
            horizontalEdgeStrength: hEdges
        )
    }

    /// Snaps a global AppKit point to the strongest nearby vertical and/or horizontal visual edge.
    public func snap(
        globalPoint: CGPoint,
        radiusPoints: CGFloat = 8.0,
        edgeThreshold: Int = 26
    ) -> CapturePointSnapResult {
        guard framePoints.contains(globalPoint), gridWidth > 2, gridHeight > 2 else {
            return CapturePointSnapResult(point: globalPoint, guides: [])
        }
        let localXFrac = (globalPoint.x - framePoints.minX) / framePoints.width
        // Top-left grid Y corresponds to AppKit maxY.
        let localYFrac = (framePoints.maxY - globalPoint.y) / framePoints.height

        let cx = min(gridWidth - 2, max(1, Int((localXFrac * CGFloat(gridWidth - 1)).rounded())))
        let cy = min(gridHeight - 2, max(1, Int((localYFrac * CGFloat(gridHeight - 1)).rounded())))

        let rx = max(1, Int((radiusPoints / framePoints.width * CGFloat(gridWidth)).rounded(.up)))
        let ry = max(1, Int((radiusPoints / framePoints.height * CGFloat(gridHeight)).rounded(.up)))

        // Average vertical edge energy over a small vertical band around `cy` to suppress single-pixel text noise.
        let bandYMin = max(1, cy - 4)
        let bandYMax = min(gridHeight - 2, cy + 4)
        let bandYCount = max(1, bandYMax - bandYMin + 1)

        var bestX = cx
        var bestXScore = 0
        for x in max(1, cx - rx)...min(gridWidth - 2, cx + rx) {
            var sum = 0
            for y in bandYMin...bandYMax {
                sum += Int(verticalEdgeStrength[y * gridWidth + x])
            }
            let avg = sum / bandYCount
            if avg >= edgeThreshold {
                let distPenalty = abs(x - cx) * 3
                let score = avg - distPenalty
                if score > bestXScore {
                    bestXScore = score
                    bestX = x
                }
            }
        }

        let bandXMin = max(1, cx - 4)
        let bandXMax = min(gridWidth - 2, cx + 4)
        let bandXCount = max(1, bandXMax - bandXMin + 1)

        var bestY = cy
        var bestYScore = 0
        for y in max(1, cy - ry)...min(gridHeight - 2, cy + ry) {
            var sum = 0
            for x in bandXMin...bandXMax {
                sum += Int(horizontalEdgeStrength[y * gridWidth + x])
            }
            let avg = sum / bandXCount
            if avg >= edgeThreshold {
                let distPenalty = abs(y - cy) * 3
                let score = avg - distPenalty
                if score > bestYScore {
                    bestYScore = score
                    bestY = y
                }
            }
        }

        var snapped = globalPoint
        var guides: [CaptureSnapGuide] = []
        if bestXScore > 0 {
            let xGlobal = framePoints.minX + (CGFloat(bestX) / CGFloat(gridWidth - 1)) * framePoints.width
            snapped.x = xGlobal.rounded()
            guides.append(CaptureSnapGuide(axis: .vertical, globalCoordinate: snapped.x))
        }
        if bestYScore > 0 {
            let yGlobal = framePoints.maxY - (CGFloat(bestY) / CGFloat(gridHeight - 1)) * framePoints.height
            snapped.y = yGlobal.rounded()
            guides.append(CaptureSnapGuide(axis: .horizontal, globalCoordinate: snapped.y))
        }
        return CapturePointSnapResult(point: snapped, guides: guides)
    }
}

/// Pure multi-display magnetic snap engine combining window edges + visual luminance gradients (`CAP-P1-01`).
public struct CaptureVisualSnapEngine: Sendable {
    public let edgeMapsByDisplayID: [CGDirectDisplayID: CaptureDisplayEdgeMap]
    public let windowHints: [CaptureWindowHint]
    public let excludedBundleID: String?

    public init(
        edgeMapsByDisplayID: [CGDirectDisplayID: CaptureDisplayEdgeMap] = [:],
        windowHints: [CaptureWindowHint] = [],
        excludedBundleID: String? = Bundle.main.bundleIdentifier
    ) {
        self.edgeMapsByDisplayID = edgeMapsByDisplayID
        self.windowHints = windowHints
        self.excludedBundleID = excludedBundleID
    }

    public static func build(from snapshot: CaptureFrozenSnapshot) -> CaptureVisualSnapEngine {
        var maps: [CGDirectDisplayID: CaptureDisplayEdgeMap] = [:]
        for display in snapshot.displays {
            if let img = snapshot.framesByDisplayID[display.displayID],
               let map = CaptureDisplayEdgeMap.build(
                   displayID: display.displayID,
                   framePoints: display.framePoints,
                   image: img
               ) {
                maps[display.displayID] = map
            }
        }
        return CaptureVisualSnapEngine(
            edgeMapsByDisplayID: maps,
            windowHints: snapshot.windowHints,
            excludedBundleID: snapshot.includesOwnWindows ? nil : Bundle.main.bundleIdentifier
        )
    }

    /// Finds the topmost eligible window containing `globalPoint`.
    public func hoveredWindow(at globalPoint: CGPoint) -> CaptureWindowHint? {
        for hint in windowHints {
            if let excludedBundleID, hint.ownerBundleID == excludedBundleID {
                continue
            }
            if hint.frameGlobalPoints.contains(globalPoint),
               hint.frameGlobalPoints.width >= 24,
               hint.frameGlobalPoints.height >= 24 {
                return hint
            }
        }
        return nil
    }

    /// Snaps `globalPoint` first to nearby window borders (`±7 pt`), then falls back to visual gradient edges (`±8 pt`).
    public func snap(globalPoint: CGPoint, radiusPoints: CGFloat = 8.0) -> CapturePointSnapResult {
        var snappedX: CGFloat?
        var bestXDist = min(7.0, radiusPoints)
        var snappedY: CGFloat?
        var bestYDist = min(7.0, radiusPoints)

        for hint in windowHints {
            if let excludedBundleID, hint.ownerBundleID == excludedBundleID { continue }
            let r = hint.frameGlobalPoints
            // Only snap to edges of windows roughly overlapping the cursor's band.
            if globalPoint.y >= r.minY - 24 && globalPoint.y <= r.maxY + 24 {
                for candidateX in [r.minX, r.maxX] {
                    let d = abs(globalPoint.x - candidateX)
                    if d <= bestXDist {
                        bestXDist = d
                        snappedX = candidateX
                    }
                }
            }
            if globalPoint.x >= r.minX - 24 && globalPoint.x <= r.maxX + 24 {
                for candidateY in [r.minY, r.maxY] {
                    let d = abs(globalPoint.y - candidateY)
                    if d <= bestYDist {
                        bestYDist = d
                        snappedY = candidateY
                    }
                }
            }
        }

        // Fill any unsnapped axis using the visual luminance gradient edge map (zero Accessibility permission!).
        if snappedX == nil || snappedY == nil {
            if let map = edgeMapsByDisplayID.values.first(where: { $0.framePoints.contains(globalPoint) }) {
                let visual = map.snap(globalPoint: globalPoint, radiusPoints: radiusPoints)
                for guide in visual.guides {
                    switch guide.axis {
                    case .vertical where snappedX == nil:
                        snappedX = guide.globalCoordinate
                    case .horizontal where snappedY == nil:
                        snappedY = guide.globalCoordinate
                    default:
                        break
                    }
                }
            }
        }

        var result = globalPoint
        var guides: [CaptureSnapGuide] = []
        if let x = snappedX {
            result.x = x
            guides.append(CaptureSnapGuide(axis: .vertical, globalCoordinate: x))
        }
        if let y = snappedY {
            result.y = y
            guides.append(CaptureSnapGuide(axis: .horizontal, globalCoordinate: y))
        }
        return CapturePointSnapResult(point: result, guides: guides)
    }
}

/// Optional Accessibility element-tree inspector (`CAP-P1-01`).
/// Strictly passive: checks `AXIsProcessTrusted()` and NEVER triggers an OS permission prompt.
public enum CaptureAXElementInspector {
    /// Returns the AppKit global frame of a sub-window UI element under `globalPoint` when Accessibility
    /// is ALREADY granted, or `nil` otherwise.
    ///
    /// Queries the specific external `targetPID` via `AXUIElementCreateApplication` rather than
    /// `AXUIElementCreateSystemWide()` so HIServices never short-circuits in-process into our own
    /// `.screenSaver`-level capture overlay's `@MainActor` `NSView.hitTest(_:)` on a background thread.
    public static func elementFrameGlobalPoints(
        at globalPoint: CGPoint,
        primaryDisplayHeight: CGFloat,
        targetPID: pid_t,
        excludingPID: pid_t = ProcessInfo.processInfo.processIdentifier
    ) -> CGRect? {
        guard targetPID > 0, targetPID != excludingPID, AXIsProcessTrusted() else { return nil }
        let quartzX = Float(globalPoint.x)
        let quartzY = Float(primaryDisplayHeight - globalPoint.y)

        let appElement = AXUIElementCreateApplication(targetPID)
        AXUIElementSetMessagingTimeout(appElement, 0.04)
        var elementRef: AXUIElement?
        guard AXUIElementCopyElementAtPosition(appElement, quartzX, quartzY, &elementRef) == .success,
              let element = elementRef else {
            return nil
        }
        AXUIElementSetMessagingTimeout(element, 0.04)

        var pid: pid_t = 0
        if AXUIElementGetPid(element, &pid) == .success, pid == excludingPID {
            return nil
        }

        var posValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let posAX = posValue,
              let sizeAX = sizeValue,
              CFGetTypeID(posAX) == AXValueGetTypeID(),
              CFGetTypeID(sizeAX) == AXValueGetTypeID() else {
            return nil
        }

        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posAX as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeAX as! AXValue, .cgSize, &size),
              size.width >= 16,
              size.height >= 16,
              size.width <= 4000,
              size.height <= 4000 else {
            return nil
        }

        let appKitY = primaryDisplayHeight - (origin.y + size.height)
        return CGRect(x: origin.x, y: appKitY, width: size.width, height: size.height)
    }
}

/// Formats capture export filenames from user templates (`CAP-P1-07`).
/// Supported tokens: `{date}`, `{time}`, `{timestamp}`, `{app}`, `{width}`, `{height}`.
public enum CaptureFilenameFormatter {
    public static let defaultTemplate = "WeavePivot_{date}_{time}"

    public static func normalizedTemplate(_ raw: String?) -> String {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? defaultTemplate : trimmed
    }

    public static func format(
        template: String,
        date: Date = Date(),
        appName: String? = nil,
        pixelWidth: Int,
        pixelHeight: Int,
        extension ext: String
    ) -> String {
        let baseTemplate = normalizedTemplate(template)

        let dateFmt = DateFormatter()
        dateFmt.locale = Locale(identifier: "en_US_POSIX")
        dateFmt.dateFormat = "yyyy-MM-dd"
        let dateToken = dateFmt.string(from: date)

        let timeFmt = DateFormatter()
        timeFmt.locale = Locale(identifier: "en_US_POSIX")
        timeFmt.dateFormat = "HH-mm-ss"
        let timeToken = timeFmt.string(from: date)

        let cleanApp = sanitizeComponent(appName ?? "Screen")
        var rendered = baseTemplate
            .replacingOccurrences(of: "{date}", with: dateToken)
            .replacingOccurrences(of: "{time}", with: timeToken)
            .replacingOccurrences(of: "{timestamp}", with: "\(Int(date.timeIntervalSince1970))")
            .replacingOccurrences(of: "{app}", with: cleanApp.isEmpty ? "Screen" : cleanApp)
            .replacingOccurrences(of: "{width}", with: "\(max(1, pixelWidth))")
            .replacingOccurrences(of: "{height}", with: "\(max(1, pixelHeight))")

        rendered = sanitizeComponent(rendered)
        if rendered.isEmpty {
            rendered = "WeavePivot_\(dateToken)_\(timeToken)"
        }
        let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        return cleanExt.isEmpty ? rendered : "\(rendered).\(cleanExt)"
    }

    private static func sanitizeComponent(_ raw: String) -> String {
        let disallowed = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let parts = raw.components(separatedBy: disallowed)
        return parts.joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
