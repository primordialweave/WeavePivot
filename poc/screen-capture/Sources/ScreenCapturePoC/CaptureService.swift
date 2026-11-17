import AppKit
import CaptureDomain
import ScreenCaptureKit

@MainActor
enum CaptureService {
    enum Failure: Error, Equatable { case notAuthorized, missingDisplay, fixtureNotFound, invalidGeometry, encoding }

    static func configuration(width: Int, height: Int) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.width = width; config.height = height
        config.showsCursor = false; config.capturesAudio = false
        config.ignoreShadowsSingleWindow = true
        return config
    }

    /// Only called after explicit manual region selection. Never used by self-test.
    static func captureRegion(screen: NSScreen, globalRect: CGRect) async throws -> CGImage {
        guard CGPreflightScreenCaptureAccess() else { throw Failure.notAuthorized }
        try Task.checkCancellation()
        let content = try await SCShareableContent.current
        try Task.checkCancellation()
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        guard let display = content.displays.first(where: { $0.displayID == number?.uint32Value }) else {
            throw Failure.missingDisplay
        }
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let geometry = CaptureDisplayGeometry(id: display.displayID, frame: screen.frame,
                                              scale: CGFloat(filter.pointPixelScale))
        let region = try geometry.region(fromGlobal: globalRect)
        let config = configuration(width: region.pixelWidth, height: region.pixelHeight)
        config.sourceRect = region.sourceRect // Points, not backing pixels.
        try Task.checkCancellation()
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// SDK-documented current-process capability. It cannot fall back to a display
    /// or another process when the exact synthetic fixture window is unavailable.
    static func captureFixture(_ window: NSWindow) async throws -> (CGImage, CGFloat) {
        guard let windowID = UInt32(exactly: window.windowNumber), windowID > 0 else { throw Failure.fixtureNotFound }
        try Task.checkCancellation()
        let content = try await SCShareableContent.currentProcess
        try Task.checkCancellation()
        guard let target = content.windows.first(where: {
            $0.windowID == windowID
                && $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
        }) else { throw Failure.fixtureNotFound }
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let scale = CGFloat(filter.pointPixelScale)
        let rect = filter.contentRect
        guard rect.width > 0, rect.height > 0, scale.isFinite, scale > 0,
              let width = Int(exactly: ceil(rect.width * scale)),
              let height = Int(exactly: ceil(rect.height * scale)),
              width > 0, height > 0, width <= 64_000_000 / height else {
            throw Failure.invalidGeometry
        }
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter,
                                configuration: configuration(width: width, height: height))
        return (image, scale)
    }

    static func png(_ image: CGImage) throws -> Data {
        guard let bytes = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw Failure.encoding
        }
        return bytes
    }
}
