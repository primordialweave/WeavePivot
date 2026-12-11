import AVFoundation
import Foundation
import WeavePluginKit
import WeaveKernelCore

extension WeaveAsset {
    var isCaptureHistoryMP4: Bool {
        guard kind == .file, contentFingerprint.hasPrefix("capture-rec-"),
              case .managedBlob(_, "mp4") = payloadLocation else { return false }
        return true
    }
}

extension CaptureCoordinator {
    /// Resolves only the current capture history's managed MP4s, including copies from earlier launches.
    public func recordingVideoURL(for assetID: UUID) async -> URL? {
        await resolveRecordingVideo(assetID)?.url
    }

    /// Exports a separate managed asset using the same destination rules as a completed recording.
    public func trimRecordingVideo(assetID: UUID, range: CaptureRecordingTrimRange) async -> WeaveAsset? {
        let generation = lifecycleGeneration
        let resultGeneration = recordingResultGeneration
        let repository = repository
        guard !range.isFullRange, let source = await resolveRecordingVideo(assetID) else { return nil }

        let worker = Task.detached(priority: .userInitiated) {
            try await Self.exportTrimmedVideo(from: source.url, range: range)
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard isAvailable, lifecycleGeneration == generation, self.repository === repository,
                  recordingResultGeneration == resultGeneration, !isMistShieldActive(),
                  !Task.isCancelled else { return nil }
            let title = localize("capture.video.trimmedTitle")
            return await publishRecordingOrAnimationBlob(
                data: result.data,
                fileExtension: "mp4",
                kind: .file,
                titlePrefix: title,
                pixelWidth: result.pixelWidth,
                pixelHeight: result.pixelHeight,
                fingerprintPrefix: "capture-rec-trim-mp4",
                title: title,
                sourceBundleID: source.asset.sourceBundleID,
                recordingResult: result
            )
        } catch {
            if !Task.isCancelled, isAvailable, lifecycleGeneration == generation, !isMistShieldActive() {
                lastErrorMessage = localize("capture.video.trimFailed")
            }
            return nil
        }
    }

    private func resolveRecordingVideo(_ assetID: UUID) async -> (asset: WeaveAsset, url: URL)? {
        let repository = repository
        let generation = lifecycleGeneration
        let resultGeneration = recordingResultGeneration
        guard isAvailable, !isMistShieldActive(), !Task.isCancelled,
              let asset = try? await repository.asset(id: assetID, in: .captureHistory),
              asset.isCaptureHistoryMP4,
              case let .managedBlob(blobID, fileExtension) = asset.payloadLocation,
              let url = await repository.managedBlobURL(id: blobID, fileExtension: fileExtension),
              isAvailable, !isMistShieldActive(), lifecycleGeneration == generation,
              recordingResultGeneration == resultGeneration, self.repository === repository,
              !Task.isCancelled else { return nil }
        return (asset, url)
    }

    private nonisolated static func exportTrimmedVideo(
        from sourceURL: URL,
        range: CaptureRecordingTrimRange
    ) async throws -> CaptureRecordingResult {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent("weave-clip-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: directory) }

        let output = directory.appendingPathComponent("clip.mp4")
        _ = try await CaptureRecordingTrimmer.trimMP4(sourceURL: sourceURL, outputURL: output, range: range)
        try Task.checkCancellation()

        let clip = AVURLAsset(url: output)
        let duration = try await clip.load(.duration).seconds
        guard duration.isFinite, duration > 0,
              let track = try await clip.loadTracks(withMediaType: .video).first else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
        let bounds = CGRect(origin: .zero, size: size).applying(transform)
        guard let width = Int(exactly: bounds.width.rounded()),
              let height = Int(exactly: bounds.height.rounded()) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return CaptureRecordingResult(
            format: .mp4,
            data: try Data(contentsOf: output, options: .mappedIfSafe),
            pixelWidth: width,
            pixelHeight: height,
            durationSeconds: duration,
            frameCount: 0
        )
    }
}
