import AppKit
import CoreGraphics
import CoreText
import Foundation
import SwiftUI

/// Lightweight capture annotation toolset (`CAP-02`, `PROTO-CAP-02`, `TC-CAP-04`).
public enum CaptureAnnotationTool: String, CaseIterable, Sendable, Equatable {
    case rectangle
    case arrow
    case mosaic
    case text
}

/// Normalized (`0...1` in top-left image coordinates) annotation item so rendering is resolution-independent.
public struct CaptureAnnotationItem: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let tool: CaptureAnnotationTool
    public var startNormalized: CGPoint
    public var endNormalized: CGPoint
    public var text: String
    public var strokeHex: UInt32

    public init(
        id: UUID = UUID(),
        tool: CaptureAnnotationTool,
        startNormalized: CGPoint,
        endNormalized: CGPoint,
        text: String = "",
        strokeHex: UInt32 = 0x67D0B1
    ) {
        self.id = id
        self.tool = tool
        self.startNormalized = startNormalized
        self.endNormalized = endNormalized
        self.text = text
        self.strokeHex = strokeHex
    }

    public var normalizedBoundingRect: CGRect {
        CGRect(
            x: min(startNormalized.x, endNormalized.x),
            y: min(startNormalized.y, endNormalized.y),
            width: abs(endNormalized.x - startNormalized.x),
            height: abs(endNormalized.y - startNormalized.y)
        )
    }
}

/// Pure undo/redo state machine + deterministic CoreGraphics renderer for `CAP-02` lightweight annotations.
public struct CaptureAnnotationDocument: Sendable, Equatable {
    public private(set) var items: [CaptureAnnotationItem] = []
    private var redoStack: [CaptureAnnotationItem] = []

    public init(items: [CaptureAnnotationItem] = []) {
        self.items = items
    }

    public var canUndo: Bool { !items.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public mutating func append(_ item: CaptureAnnotationItem) {
        items.append(item)
        redoStack.removeAll()
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let last = items.popLast() else { return false }
        redoStack.append(last)
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let restored = redoStack.popLast() else { return false }
        items.append(restored)
        return true
    }

    public mutating func clearAll() {
        items.removeAll()
        redoStack.removeAll()
    }

    /// Renders all annotations onto a fresh RGBA `CGImage` matching `baseImage` pixel dimensions.
    public func render(onto baseImage: CGImage) -> CGImage? {
        guard !items.isEmpty else { return baseImage }

        let width = baseImage.width
        let height = baseImage.height
        guard width > 0, height > 0 else { return nil }

        let bytesPerRow = width * 4
        var pixelBuffer = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        return pixelBuffer.withUnsafeMutableBytes { rawPtr -> CGImage? in
            guard let baseAddress = rawPtr.baseAddress,
                  let ctx = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return nil
            }

            ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: width, height: height))

            // Apply block-pixelation mosaic items directly in buffer coordinates (top-left origin).
            let rawBytes = baseAddress.assumingMemoryBound(to: UInt8.self)
            for item in items where item.tool == .mosaic {
                Self.applyMosaic(
                    rectNormalized: item.normalizedBoundingRect,
                    buffer: rawBytes,
                    width: width,
                    height: height,
                    bytesPerRow: bytesPerRow
                )
            }

            // Draw vector strokes & text labels in CoreGraphics bottom-left coordinates.
            let wF = CGFloat(width)
            let hF = CGFloat(height)
            let scale = max(1.0, min(wF, hF) / 600.0)

            for item in items where item.tool != .mosaic {
                let strokeColor = Self.cgColor(hex: item.strokeHex)
                ctx.setStrokeColor(strokeColor)
                ctx.setFillColor(strokeColor)
                ctx.setLineWidth(3.0 * scale)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)

                let p1 = CGPoint(x: item.startNormalized.x * wF, y: (1.0 - item.startNormalized.y) * hF)
                let p2 = CGPoint(x: item.endNormalized.x * wF, y: (1.0 - item.endNormalized.y) * hF)

                switch item.tool {
                case .rectangle:
                    let rect = CGRect(
                        x: min(p1.x, p2.x),
                        y: min(p1.y, p2.y),
                        width: abs(p2.x - p1.x),
                        height: abs(p2.y - p1.y)
                    )
                    ctx.stroke(rect)

                case .arrow:
                    ctx.beginPath()
                    ctx.move(to: p1)
                    ctx.addLine(to: p2)
                    ctx.strokePath()

                    let angle = atan2(p2.y - p1.y, p2.x - p1.x)
                    let headLength = 14.0 * scale
                    let wingAngle: CGFloat = .pi / 6.5
                    let wing1 = CGPoint(
                        x: p2.x - headLength * cos(angle - wingAngle),
                        y: p2.y - headLength * sin(angle - wingAngle)
                    )
                    let wing2 = CGPoint(
                        x: p2.x - headLength * cos(angle + wingAngle),
                        y: p2.y - headLength * sin(angle + wingAngle)
                    )
                    ctx.beginPath()
                    ctx.move(to: p2)
                    ctx.addLine(to: wing1)
                    ctx.move(to: p2)
                    ctx.addLine(to: wing2)
                    ctx.strokePath()

                case .text:
                    let label = item.text.isEmpty ? "Note" : item.text
                    let fontSize = max(14.0, 18.0 * scale)
                    let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, fontSize, nil)
                    let attrs: [NSAttributedString.Key: Any] = [
                        NSAttributedString.Key(kCTFontAttributeName as String): font,
                        NSAttributedString.Key(kCTForegroundColorAttributeName as String): strokeColor
                    ]
                    let attrString = NSAttributedString(string: label, attributes: attrs)
                    let line = CTLineCreateWithAttributedString(attrString)
                    ctx.textPosition = CGPoint(x: p1.x, y: max(8, p1.y - fontSize))
                    CTLineDraw(line, ctx)

                case .mosaic:
                    break
                }
            }

            return ctx.makeImage()
        }
    }

    private static func applyMosaic(
        rectNormalized: CGRect,
        buffer: UnsafeMutablePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) {
        let minX = max(0, min(width, Int((rectNormalized.minX * CGFloat(width)).rounded(.down))))
        let maxX = max(0, min(width, Int((rectNormalized.maxX * CGFloat(width)).rounded(.up))))
        let minY = max(0, min(height, Int((rectNormalized.minY * CGFloat(height)).rounded(.down))))
        let maxY = max(0, min(height, Int((rectNormalized.maxY * CGFloat(height)).rounded(.up))))
        guard maxX > minX, maxY > minY else { return }

        let blockSize = max(8, min(width, height) / 36)
        var by = minY
        while by < maxY {
            let endY = min(maxY, by + blockSize)
            var bx = minX
            while bx < maxX {
                let endX = min(maxX, bx + blockSize)
                var sumR = 0, sumG = 0, sumB = 0, sumA = 0, count = 0
                for py in by..<endY {
                    let rowOffset = py * bytesPerRow
                    for px in bx..<endX {
                        let offset = rowOffset + px * 4
                        sumR += Int(buffer[offset])
                        sumG += Int(buffer[offset + 1])
                        sumB += Int(buffer[offset + 2])
                        sumA += Int(buffer[offset + 3])
                        count += 1
                    }
                }
                if count > 0 {
                    let r = UInt8(sumR / count)
                    let g = UInt8(sumG / count)
                    let b = UInt8(sumB / count)
                    let a = UInt8(sumA / count)
                    for py in by..<endY {
                        let rowOffset = py * bytesPerRow
                        for px in bx..<endX {
                            let offset = rowOffset + px * 4
                            buffer[offset] = r
                            buffer[offset + 1] = g
                            buffer[offset + 2] = b
                            buffer[offset + 3] = a
                        }
                    }
                }
                bx += blockSize
            }
            by += blockSize
        }
    }

    private static func cgColor(hex: UInt32) -> CGColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return CGColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }
}

/// Lightweight floating annotation studio window (`CAP-02`, `PROTO-CAP-02`).
final class CaptureAnnotationWindow: NSPanel, NSWindowDelegate {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    private var onCancelHandler: (@MainActor () -> Void)?
    private var completedExplicitly = false

    init(
        output: CaptureOutput,
        localize: @escaping (String) -> String,
        onCommit: @escaping @MainActor (CaptureOutput) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        let size = CGSize(width: 720, height: 540)
        super.init(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        self.onCancelHandler = onCancel
        title = localize("capture.annotate.title")
        isFloatingPanel = true
        level = .floating
        isReleasedWhenClosed = false
        minSize = NSSize(width: 560, height: 420)
        delegate = self
        center()

        contentView = NSHostingView(
            rootView: CaptureAnnotationStudioView(
                output: output,
                localize: localize,
                onCommit: { [weak self] updated in
                    self?.completedExplicitly = true
                    onCommit(updated)
                },
                onCancel: { [weak self] in
                    self?.completedExplicitly = true
                    onCancel()
                }
            )
        )
    }

    func suppressCancelOnClose() {
        completedExplicitly = true
    }

    func windowWillClose(_ notification: Notification) {
        guard !completedExplicitly, let onCancelHandler else { return }
        completedExplicitly = true
        self.onCancelHandler = nil
        onCancelHandler()
    }
}

private struct CaptureAnnotationStudioView: View {
    let output: CaptureOutput
    let localize: (String) -> String
    let onCommit: @MainActor (CaptureOutput) -> Void
    let onCancel: @MainActor () -> Void

    @State private var document = CaptureAnnotationDocument()
    @State private var renderedCGImage: CGImage
    @State private var activeTool: CaptureAnnotationTool = .rectangle
    @State private var activeColorHex: UInt32 = 0x67D0B1
    @State private var textAnnotationInput: String = ""
    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?

    private let palette: [UInt32] = [0x67D0B1, 0xD94F3D, 0xE6A23C, 0xFFFFFF]

    init(
        output: CaptureOutput,
        localize: @escaping (String) -> String,
        onCommit: @escaping @MainActor (CaptureOutput) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.output = output
        self.localize = localize
        self.onCommit = onCommit
        self.onCancel = onCancel
        _renderedCGImage = State(initialValue: output.cgImage)
    }

    private func refreshRenderedImage() {
        renderedCGImage = document.render(onto: output.cgImage) ?? output.cgImage
    }

    var body: some View {
        VStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            toolbar

            GeometryReader { geo in
                let fitted = fittedImageRect(in: geo.size)
                ZStack(alignment: .topLeading) {
                    Image(nsImage: NSImage(cgImage: renderedCGImage, size: fitted.size))
                        .resizable()
                        .frame(width: fitted.width, height: fitted.height)
                        .clipShape(RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
                        .position(x: fitted.midX, y: fitted.midY)
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    let normStart = normalizedPoint(value.startLocation, in: fitted)
                                    let normCurrent = normalizedPoint(value.location, in: fitted)
                                    dragStart = normStart
                                    dragCurrent = normCurrent
                                }
                                .onEnded { value in
                                    let normStart = normalizedPoint(value.startLocation, in: fitted)
                                    let normEnd = normalizedPoint(value.location, in: fitted)
                                    dragStart = nil
                                    dragCurrent = nil
                                    document.append(
                                        CaptureAnnotationItem(
                                            tool: activeTool,
                                            startNormalized: normStart,
                                            endNormalized: normEnd,
                                            text: textAnnotationInput,
                                            strokeHex: activeColorHex
                                        )
                                    )
                                    refreshRenderedImage()
                                }
                        )

                    if let s = dragStart, let c = dragCurrent {
                        let p1 = CGPoint(x: fitted.minX + s.x * fitted.width, y: fitted.minY + s.y * fitted.height)
                        let p2 = CGPoint(x: fitted.minX + c.x * fitted.width, y: fitted.minY + c.y * fitted.height)
                        Path { path in
                            if activeTool == .arrow {
                                path.move(to: p1)
                                path.addLine(to: p2)
                            } else {
                                path.addRect(CGRect(
                                    x: min(p1.x, p2.x),
                                    y: min(p1.y, p2.y),
                                    width: abs(p2.x - p1.x),
                                    height: abs(p2.y - p1.y)
                                ))
                            }
                        }
                        .stroke(WeaveColorToken.jadePrimary.color, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    }
                }
            }
            .background(WeaveColorToken.surfacePanelSubtle.color, in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.md.value), style: .continuous))

            HStack {
                JadeButton(localize("component.action.cancel"), variant: .secondary, action: onCancel)
                Spacer()
                JadeButton(localize("component.action.confirm"), systemIcon: .flowSuccess, variant: .primary) {
                    let finalCG = renderedCGImage
                    if let png = try? SystemScreenCaptureBroker.encodePNG(from: finalCG) {
                        onCommit(CaptureOutput(region: output.region, pngData: png, cgImage: finalCG))
                    } else {
                        onCommit(output)
                    }
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .background(WeaveColorToken.surfaceCanvas.color)
    }

    private var toolbar: some View {
        let toolItems: [(CaptureAnnotationTool, JadeIconName, String)] = [
            (.rectangle, .rectShape, localize("capture.tool.rectangle")),
            (.arrow, .arrowDiagonal, localize("capture.tool.arrow")),
            (.mosaic, .mosaic, localize("capture.tool.mosaic")),
            (.text, .text, localize("capture.tool.text"))
        ]

        return HStack(spacing: 10) {
            JadeIconGroup {
                ForEach(toolItems, id: \.0) { tool, icon, label in
                    JadeIconButton(
                        icon: icon,
                        title: label,
                        selected: activeTool == tool,
                        size: 31,
                        standAlone: false
                    ) {
                        activeTool = tool
                    }
                }
            }

            if activeTool == .text {
                JadeTextField(
                    placeholder: localize("capture.annotate.textPlaceholder"),
                    text: $textAnnotationInput,
                    height: 31,
                    radius: 10
                )
                .frame(width: 164)
            }

            HStack(spacing: 6) {
                ForEach(palette, id: \.self) { hex in
                    let isSelected = activeColorHex == hex
                    Button {
                        activeColorHex = hex
                    } label: {
                        ZStack {
                            JadeStoneSurface(
                                shape: Circle(),
                                material: annotationSwatchMaterial(for: hex),
                                elevation: isSelected ? 1.05 : 0.72
                            )
                            .frame(width: 22, height: 22)
                            if isSelected {
                                Circle()
                                    .strokeBorder(JadePalette.deep, lineWidth: 2)
                                    .frame(width: 28, height: 28)
                            }
                        }
                        .frame(width: 30, height: 30)
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.94))
                    .jadeTooltip(annotationColorLabel(for: hex))
                    .accessibilityLabel(annotationColorLabel(for: hex))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            Spacer()

            JadeIconGroup {
                JadeIconButton(
                    icon: .undo,
                    title: localize("gallery.asset.annotation.undo"),
                    size: 30,
                    standAlone: false,
                    shortcut: "⌘Z"
                ) {
                    if document.undo() {
                        refreshRenderedImage()
                    }
                }
                .disabled(!document.canUndo)
                .keyboardShortcut("z", modifiers: .command)

                JadeIconButton(
                    icon: .redo,
                    title: localize("gallery.asset.annotation.redo"),
                    size: 30,
                    standAlone: false,
                    shortcut: "⇧⌘Z"
                ) {
                    if document.redo() {
                        refreshRenderedImage()
                    }
                }
                .disabled(!document.canRedo)
                .keyboardShortcut("z", modifiers: [.shift, .command])
            }
        }
    }

    private func annotationSwatchMaterial(for hex: UInt32) -> JadeMaterial {
        switch hex {
        case 0x67D0B1: .imperialEmerald
        case 0xD94F3D: .cinnabarRed
        case 0xE6A23C: .amberHoney
        default: .muttonFatWhite
        }
    }

    private func annotationColorLabel(for hex: UInt32) -> String {
        switch hex {
        case 0x67D0B1: localize("gallery.asset.color.jade")
        case 0xD94F3D: localize("gallery.asset.color.red")
        case 0xE6A23C: localize("gallery.asset.color.amber")
        default: localize("gallery.asset.color.white")
        }
    }

    private func fittedImageRect(in container: CGSize) -> CGRect {
        let imgW = max(1, CGFloat(output.cgImage.width))
        let imgH = max(1, CGFloat(output.cgImage.height))
        let scale = min(max(1, container.width - 16) / imgW, max(1, container.height - 16) / imgH)
        let w = imgW * scale
        let h = imgH * scale
        return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
    }

    private func normalizedPoint(_ point: CGPoint, in fitted: CGRect) -> CGPoint {
        let nx = min(1.0, max(0.0, (point.x - fitted.minX) / max(1, fitted.width)))
        let ny = min(1.0, max(0.0, (point.y - fitted.minY) / max(1, fitted.height)))
        return CGPoint(x: nx, y: ny)
    }
}
