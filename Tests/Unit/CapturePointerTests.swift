import CoreGraphics
import SwiftUI
import XCTest
@testable import WeaveCapturePlugin
@testable import WeaveMediaUI

@MainActor
final class CapturePointerTests: XCTestCase {
    func testSelectionPointerTracksTargetMarqueeAndSpacePanning() {
        let selection = CaptureSelectionSharedState()
        let target = CGRect(x: 40, y: 50, width: 100, height: 80)
        let center = CGPoint(x: target.midX, y: target.midY)

        XCTAssertEqual(selection.pointer(at: center), .crosshair)
        selection.hoveredAXRect = target
        XCTAssertEqual(selection.pointer(at: center), .target)
        XCTAssertEqual(selection.pointer(at: .zero), .crosshair)

        selection.dragInteraction = .marquee
        XCTAssertEqual(selection.pointer(at: center), .crosshair)
        selection.isSpacePanning = true
        XCTAssertEqual(selection.pointer(at: center), .grabbing)
        selection.dragInteraction = nil
        XCTAssertEqual(selection.pointer(at: center), .grab)

        selection.reset()
        XCTAssertEqual(selection.pointer(at: center), .crosshair)
    }

    func testSelectionPointerKeepsTheDragDirectionAcrossDisplays() {
        let selection = CaptureSelectionSharedState()
        let region = CGRect(x: -180, y: 50, width: 300, height: 100)
        selection.phase = .adjusting
        selection.dragOriginGlobal = region.origin
        selection.currentGlobal = CGPoint(x: region.maxX, y: region.maxY)

        for handle in CaptureLiveSelectionHandle.allCases {
            XCTAssertEqual(selection.pointer(at: handle.position(in: region)), .resize(handle))
        }
        let seam = CGPoint(x: 0, y: region.midY)
        XCTAssertEqual(selection.pointer(at: seam), .grab)
        XCTAssertEqual(selection.pointer(at: .zero), .crosshair)

        selection.dragInteraction = .resizing(.topLeft)
        XCTAssertEqual(selection.pointer(at: CGPoint(x: 500, y: 600)), .resize(.topLeft))
        selection.dragInteraction = .moving
        XCTAssertEqual(selection.pointer(at: CGPoint(x: 500, y: 600)), .grabbing)

        selection.dragInteraction = nil
        XCTAssertEqual(selection.pointer(at: seam), .grab)

        let small = CGRect(x: 0, y: 0, width: 6, height: 6)
        for handle in CaptureLiveSelectionHandle.allCases {
            XCTAssertEqual(CaptureLiveSelectionHandle.hitTest(handle.position(in: small), in: small), handle)
        }
    }

    func testAnnotationCanvasPaintingPointerStaysInsideTheImage() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let view = CaptureVectorAnnotationCanvas(
            baseImage: try XCTUnwrap(context.makeImage()),
            document: .constant(CaptureAnnotationDocument()),
            activeTool: .constant(.brush),
            selectedItemID: .constant(nil),
            activeColorHex: 0x225533,
            activeLineWidthScale: 1,
            defaultText: "",
            zoomScale: 1,
            localize: { $0 }
        )
        let imageRect = CGRect(x: 10, y: 10, width: 220, height: 120)
        let center = CGPoint(x: imageRect.midX, y: imageRect.midY)

        guard case .painting = view.canvasPointer(at: center, in: imageRect) else {
            XCTFail("The brush must use the canvas painting cursor inside the image")
            return
        }
        XCTAssertNil(view.canvasPointer(at: .zero, in: imageRect).style, "Outside the image")
        XCTAssertNil(view.canvasPointer(at: nil, in: imageRect).style, "After hover exit")
    }
}
