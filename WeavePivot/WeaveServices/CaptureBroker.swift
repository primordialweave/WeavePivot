import AppKit
import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Output of a completed screen region capture holding exact pixel geometry and PNG data.
public struct CaptureOutput: Sendable {
    public let region: CaptureRegion
    public let pngData: Data
    public let cgImage: CGImage

    public init(region: CaptureRegion, pngData: Data, cgImage: CGImage) {
        self.region = region
        self.pngData = pngData
        self.cgImage = cgImage
    }
}

/// Errors thrown during live ScreenCaptureKit region capture.
public enum CaptureBrokerError: Error, LocalizedError, Sendable {
    case permissionDenied
    case displayNotFound(CGDirectDisplayID)
    case encodingFailed
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is required."
        case .displayNotFound:
            return "Target display is no longer available."
        case .encodingFailed:
            return "Unable to encode captured image as PNG."
        case .cancelled:
            return "Capture was cancelled."
        }
    }
}

/// Protocol abstracting macOS Screen Recording TCC checks so tests and smoke runs avoid TCC prompts.
public protocol ScreenCapturePermissionProviding: Sendable {
    func currentPermissionState() -> PermissionState
    @MainActor func requestPermission() -> Bool
    @MainActor func openScreenRecordingSettings()
}

/// Protocol abstracting region capture over ScreenCaptureKit or test doubles.
public protocol ScreenRegionCapturing: Sendable {
    func capture(region: CaptureRegion) async throws -> CaptureOutput
}

/// Live macOS TCC permission provider for Screen Recording.
public struct SystemScreenCapturePermissionProvider: ScreenCapturePermissionProviding {
    public init() {}

    public func currentPermissionState() -> PermissionState {
        CGPreflightScreenCaptureAccess() ? .granted : .notDetermined
    }

    @MainActor
    public func requestPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    @MainActor
    public func openScreenRecordingSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}

/// Live ScreenCaptureKit implementation of `ScreenRegionCapturing` using `SCScreenshotManager`.
public struct SystemScreenCaptureBroker: ScreenRegionCapturing {
    public init() {}

    public func capture(region: CaptureRegion) async throws -> CaptureOutput {
        let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = shareable.displays.first(where: { $0.displayID == region.displayID }) else {
            throw CaptureBrokerError.displayNotFound(region.displayID)
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = region.displayLocalSourceRect
        config.width = region.pixelWidth
        config.height = region.pixelHeight
        config.scalesToFit = true
        config.showsCursor = false

        let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let pngData = try Self.encodePNG(from: cgImage)
        return CaptureOutput(region: region, pngData: pngData, cgImage: cgImage)
    }

    public static func encodePNG(from cgImage: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw CaptureBrokerError.encodingFailed
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CaptureBrokerError.encodingFailed
        }
        return data as Data
    }
}

/// Safe non-TCC capture broker used during `--smoke` automated verification and headless runs.
public struct NoOpAutomatedCaptureBroker: ScreenCapturePermissionProviding, ScreenRegionCapturing {
    public init() {}

    public func currentPermissionState() -> PermissionState {
        .notDetermined
    }

    @MainActor
    public func requestPermission() -> Bool {
        false
    }

    @MainActor
    public func openScreenRecordingSettings() {}

    public func capture(region: CaptureRegion) async throws -> CaptureOutput {
        throw CaptureBrokerError.permissionDenied
    }
}
