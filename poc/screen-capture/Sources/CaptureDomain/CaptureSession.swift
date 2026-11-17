public enum CapturePhase: String, Equatable, Sendable {
    case idle, selecting, capturing, preview, permissionNeeded, error
}

/// A pure capture lifecycle. The adapter owns real image bytes/files and must
/// check generation before retaining or exporting a completed platform result.
public struct CaptureSession: Equatable, Sendable {
    public private(set) var phase: CapturePhase = .idle
    public private(set) var generation: UInt64 = 0
    public private(set) var hasAsset = false

    public init() {}

    public mutating func begin(permissionGranted: Bool) {
        generation &+= 1
        hasAsset = false
        phase = permissionGranted ? .selecting : .permissionNeeded
    }

    public mutating func selectRegion() {
        guard phase == .selecting else { return }
        generation &+= 1
        phase = .capturing
        hasAsset = false
    }

    public mutating func cancel() {
        generation &+= 1
        phase = .idle
        hasAsset = false
    }

    public mutating func complete(generation expected: UInt64) {
        guard expected == generation, phase == .capturing else { return }
        generation &+= 1
        phase = .preview
        hasAsset = true
    }

    public mutating func fail(generation expected: UInt64) {
        guard expected == generation, phase == .capturing else { return }
        generation &+= 1
        phase = .error
        hasAsset = false
    }
}
