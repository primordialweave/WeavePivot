import SwiftUI

/// Square top hidden against the physical cutout; rounded bottom extends the
/// silhouette rather than placing a separate pill below its curved corners.
struct NotchRestingShape: InsettableShape {
    var contentRect: CGRect?
    private var insetAmount: CGFloat = 0
    init(contentRect: CGRect? = nil) { self.contentRect = contentRect }
    func inset(by amount: CGFloat) -> NotchRestingShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
    func path(in rect: CGRect) -> Path {
        let rect = (contentRect ?? rect).intersection(rect).insetBy(dx: insetAmount, dy: insetAmount)
        let radius = min(max(0, 8 - insetAmount), rect.width / 2, rect.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - radius), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
