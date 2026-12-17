import AppKit
import CoreGraphics
import XCTest
@testable import WeaveCapturePlugin
import WeaveMediaUI

final class CaptureRecordingFeedbackTests: XCTestCase {
    @MainActor
    func testRecordingHUDIsNonactivatingAndTracksHover() {
        _ = NSApplication.shared
        let panel = CaptureRecordingHUDPanel(
            state: CaptureRecordingHUDState(),
            localize: { $0 },
            onTogglePause: {},
            onStop: {},
            onCancel: {}
        )
        defer { panel.orderOut(nil) }

        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.acceptsMouseMovedEvents)
        XCTAssertEqual(panel.contentView?.acceptsFirstMouse(for: nil), true)
    }

    @MainActor
    func testRecordingPauseAndCancellationClearTheLiveShortcutBadge() async {
        let recorder = CaptureQuickRecorderSession()
        let state = recorder.hudState
        XCTAssertFalse(state.options.showsKeystrokes)

        state.options.showsKeystrokes = true
        state.isRecording = true
        state.latestKeystroke = CaptureRecordingKeystrokeBadge(label: "⌘K", timestamp: 1)
        recorder.togglePause()
        XCTAssertTrue(state.isPaused)
        XCTAssertNil(state.latestKeystroke)

        recorder.togglePause()
        state.latestKeystroke = CaptureRecordingKeystrokeBadge(label: "⌘L", timestamp: 2)
        await recorder.cancel()
        XCTAssertFalse(state.isRecording)
        XCTAssertNil(state.latestKeystroke)
    }

    func testKeystrokeBadgeChangesFrameWithoutClickRipplesAndExpires() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 320, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
        let frame = try XCTUnwrap(context.makeImage())
        let badge = CaptureRecordingKeystrokeBadge(label: "⌘K", timestamp: 1)

        let withBadge = CaptureRecordingOverlayCompositor.composite(frame: frame, at: 1.25, ripples: [], keystroke: badge)
        let afterExpiry = CaptureRecordingOverlayCompositor.composite(frame: frame, at: 2.5, ripples: [], keystroke: badge)

        let point = CGPoint(x: 0.5, y: 1 - 22.0 / 240)
        let rendered = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: withBadge, normalizedPoint: point))
        let original = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: frame, normalizedPoint: point))
        XCTAssertGreaterThan(Int(rendered.green), Int(original.green) + 8)
        XCTAssertTrue(afterExpiry === frame)
    }
}
