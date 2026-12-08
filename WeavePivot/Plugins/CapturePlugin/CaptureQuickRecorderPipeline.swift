import AppKit
import ApplicationServices
@preconcurrency import AVFoundation
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI
import Carbon.HIToolbox
import CoreGraphics
import CoreMedia
import Foundation
import ImageIO
import Observation
@preconcurrency import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
import VideoToolbox

final class CaptureQuickRecorderPipeline: @unchecked Sendable {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    private let pipelineQueue = DispatchQueue(label: "com.weavepivot.capture.quickrecord.pipeline", qos: .userInitiated)
    private let options: CaptureRecordingOptions
    private let width: Int
    private let height: Int
    private let onFrameRecorded: @Sendable (Int) -> Void
    private let allowsHardwareEncoding: Bool

    private var videoWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var audioInput: AVAssetWriterInput?
    private var tempMP4URL: URL?
    private var gifFrames: [(image: CGImage, delaySeconds: Double)] = []
    private var previewPosterPNG: Data?
    private var lastFrameTimestamp: Double = -1
    private var sessionStartedWriting = false
    private var frameCount = 0
    private var isStopped = false
    private let startUptime: Double
    private let hostClockOrigin: CMTime
    private var mediaClock = CaptureRecordingClock(startUptime: 0)
    private var isPaused = false
    private var sourcePTSOrigin: CMTime?
    private var firstVideoPTS: CMTime?
    private var lastAudioPTS: CMTime?
    private var firstFrameActiveTime: Double?
    private var lastEncodedPTS: CMTime?
    private var lastEncodedElapsed: Double = -.infinity
    private var latestRawFrame: CGImage?
    private var latestSourcePTS: CMTime?
    private var captureEndElapsed: Double?
    private var resumedSourcePTS: CMTime?
    private var overlayWasEncoded = false
    private var overlayRefresh: DispatchWorkItem?
    private var overlayRefreshGeneration: UInt64 = 0
    private var overlayRefreshDeadline: Double = 0

    private var activeRipples: [CaptureRecordingClickRipple] = []
    private var latestKeystroke: CaptureRecordingKeystrokeBadge?

    static func anchorSourcePTSOrigin(
        startUptime: Double,
        nowUptime: Double = ProcessInfo.processInfo.systemUptime,
        hostClockTime: CMTime = CMClockGetTime(CMClockGetHostTimeClock())
    ) -> CMTime {
        CMTimeSubtract(hostClockTime, CMTime(seconds: max(0, nowUptime - startUptime), preferredTimescale: 60_000))
    }

    init(
        options: CaptureRecordingOptions,
        width: Int,
        height: Int,
        startUptime: Double = ProcessInfo.processInfo.systemUptime,
        nowUptime: Double? = nil,
        hostClockTime: CMTime? = nil,
        allowsHardwareEncoding: Bool = true,
        onFrameRecorded: @escaping @Sendable (Int) -> Void
    ) {
        self.options = options
        self.width = width
        self.height = height
        self.onFrameRecorded = onFrameRecorded
        self.allowsHardwareEncoding = allowsHardwareEncoding
        self.startUptime = startUptime
        let sampledUptime = nowUptime ?? ProcessInfo.processInfo.systemUptime
        let sampledHostClock = hostClockTime ?? CMClockGetTime(CMClockGetHostTimeClock())
        self.hostClockOrigin = Self.anchorSourcePTSOrigin(
            startUptime: startUptime,
            nowUptime: sampledUptime,
            hostClockTime: sampledHostClock
        )
    }

    deinit {
        overlayRefresh?.cancel()
        overlayRefresh = nil
        videoWriter?.cancelWriting()
        if let url = tempMP4URL {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func prepareMP4WriterIfNeeded() throws {
        guard options.format == .mp4 else { return }
        var setupError: Error?
        pipelineQueue.sync {
            do {
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("weavepivot-rec-\(UUID().uuidString).mp4")
                try? FileManager.default.removeItem(at: url)
                let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
                var videoSettings: [String: Any] = [
                    AVVideoCodecKey: AVVideoCodecType.h264,
                    AVVideoWidthKey: width,
                    AVVideoHeightKey: height,
                    AVVideoCompressionPropertiesKey: [
                        AVVideoAverageBitRateKey: max(2_000_000, width * height * 6),
                        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
                    ]
                ]
                if !allowsHardwareEncoding {
                    videoSettings[AVVideoEncoderSpecificationKey] = [
                        kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder as String: false
                    ]
                }
                let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
                vInput.expectsMediaDataInRealTime = true
                let adaptorAttrs: [String: Any] = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: width,
                    kCVPixelBufferHeightKey as String: height
                ]
                let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                    assetWriterInput: vInput,
                    sourcePixelBufferAttributes: adaptorAttrs
                )
                if writer.canAdd(vInput) { writer.add(vInput) }

                var aInput: AVAssetWriterInput?
                if options.capturesSystemAudio {
                    let audioSettings: [String: Any] = [
                        AVFormatIDKey: kAudioFormatMPEG4AAC,
                        AVNumberOfChannelsKey: 2,
                        AVSampleRateKey: 48_000,
                        AVEncoderBitRateKey: 128_000
                    ]
                    let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                    input.expectsMediaDataInRealTime = true
                    if writer.canAdd(input) {
                        writer.add(input)
                        aInput = input
                    }
                }

                self.videoWriter = writer
                self.videoInput = vInput
                self.pixelAdaptor = adaptor
                self.audioInput = aInput
                self.tempMP4URL = url
            } catch {
                setupError = error
            }
        }
        if let setupError { throw setupError }
    }

    func setPaused(_ paused: Bool) {
        let elapsed = currentElapsed()
        pipelineQueue.async {
            guard !self.isStopped, paused != self.isPaused else { return }
            self.cancelOverlayRefreshLocked()
            // A paused recording must not revive a badge from before the pause.
            self.activeRipples.removeAll()
            self.latestKeystroke = nil
            if paused {
                self.appendCachedFrameLocked(at: elapsed, force: true)
            }
            self.mediaClock.setPaused(paused, at: elapsed)
            self.isPaused = paused
            if !paused {
                self.resumedSourcePTS = self.sourcePTSOrigin.map {
                    CMTimeAdd($0, CMTime(seconds: elapsed, preferredTimescale: 60_000))
                }
                self.appendCachedFrameLocked(at: elapsed, force: true, allowMinimumAdvance: true)
            }
        }
    }

    func appendRipple(_ ripple: CaptureRecordingClickRipple) {
        pipelineQueue.async {
            guard !self.isStopped, !self.isPaused else { return }
            self.activeRipples.append(ripple)
            self.activeRipples = Array(self.activeRipples.suffix(32))
            self.overlayRefreshDeadline = max(self.overlayRefreshDeadline, ripple.timestamp + CaptureRecordingClickRipple.lifetimeSeconds + 1)
            self.refreshOverlayLocked()
        }
    }

    func clearRipples() {
        pipelineQueue.async {
            guard !self.isStopped else { return }
            self.activeRipples.removeAll()
            self.refreshOverlayLocked()
        }
    }

    func setLatestKeystroke(_ badge: CaptureRecordingKeystrokeBadge?) {
        pipelineQueue.async {
            guard !self.isStopped, !self.isPaused else { return }
            self.latestKeystroke = badge
            if let badge {
                self.overlayRefreshDeadline = max(self.overlayRefreshDeadline, badge.timestamp + CaptureRecordingKeystrokeBadge.lifetimeSeconds + 1)
            }
            self.refreshOverlayLocked()
        }
    }

    private func currentElapsed() -> Double {
        max(0, ProcessInfo.processInfo.systemUptime - startUptime)
    }

    private func cancelOverlayRefreshLocked() {
        overlayRefreshGeneration &+= 1
        overlayRefresh?.cancel()
        overlayRefresh = nil
    }

    private func pruneOverlaysLocked(at elapsed: Double) {
        activeRipples.removeAll { elapsed - $0.timestamp > CaptureRecordingClickRipple.lifetimeSeconds }
        if let badge = latestKeystroke,
           elapsed - badge.timestamp > CaptureRecordingKeystrokeBadge.lifetimeSeconds || IsSecureEventInputEnabled() {
            latestKeystroke = nil
        }
    }

    /// ScreenCaptureKit may emit no image frames for a stationary desktop. Only live
    /// input overlays request supplemental frames; a final clean frame erases them.
    private func refreshOverlayLocked() {
        cancelOverlayRefreshLocked()
        guard !isStopped, !isPaused, captureEndElapsed == nil, latestRawFrame != nil else { return }
        let elapsed = currentElapsed()
        pruneOverlaysLocked(at: elapsed)
        appendCachedFrameLocked(at: elapsed)
        scheduleOverlayRefreshLocked(at: elapsed)
    }

    private func scheduleOverlayRefreshLocked(at elapsed: Double) {
        cancelOverlayRefreshLocked()
        guard !isStopped, !isPaused, captureEndElapsed == nil, latestRawFrame != nil,
              !activeRipples.isEmpty || latestKeystroke != nil || overlayWasEncoded,
              elapsed <= overlayRefreshDeadline else { return }
        let generation = overlayRefreshGeneration
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.overlayRefreshGeneration == generation else { return }
            self.overlayRefresh = nil
            self.refreshOverlayLocked()
        }
        overlayRefresh = work
        let interval = 1 / Double(options.effectiveFPS)
        pipelineQueue.asyncAfter(deadline: .now() + max(interval, interval - (elapsed - lastEncodedElapsed)), execute: work)
    }

    func enqueueSampleBuffer(_ boxedBuffer: SendableSampleBufferBox, type: SCStreamOutputType, effectiveTime: Double) {
        pipelineQueue.async {
            self.processSampleBuffer(boxedBuffer.buffer, type: type, effectiveTime: effectiveTime)
        }
    }

    /// Freeze the endpoint before awaiting SCStream.stopCapture; late callbacks cannot
    /// extend a stopped recording while the asynchronous system teardown completes.
    func endCapture(at elapsed: Double) {
        pipelineQueue.async {
            guard self.captureEndElapsed == nil else { return }
            self.captureEndElapsed = elapsed
            self.cancelOverlayRefreshLocked()
        }
    }

    func finish(totalElapsed: Double) async -> CaptureRecordingResult? {
        enum FinishPlan {
            case gif(frames: [(image: CGImage, delaySeconds: Double)], poster: Data?, duration: Double)
            case mp4(writer: AVAssetWriter, vIn: AVAssetWriterInput?, aIn: AVAssetWriterInput?, url: URL, frameCount: Int, poster: Data?, duration: Double)
            case none
        }

        let plan: FinishPlan = await withCheckedContinuation { cont in
            pipelineQueue.async {
                self.cancelOverlayRefreshLocked()
                let endpoint = self.captureEndElapsed ?? self.currentElapsed()
                self.captureEndElapsed = endpoint
                self.pruneOverlaysLocked(at: endpoint)
                if self.options.format == .mp4, !self.isPaused {
                    self.appendCachedFrameLocked(at: max(0, endpoint - 1 / 60_000), force: true)
                }
                let duration = max(0.01, totalElapsed - (self.firstFrameActiveTime ?? 0))
                if self.options.format == .gif, !self.gifFrames.isEmpty {
                    self.gifFrames[self.gifFrames.count - 1].delaySeconds = max(0.02, totalElapsed - self.lastFrameTimestamp)
                }
                if let origin = self.sourcePTSOrigin, self.sessionStartedWriting {
                    var endPTS = CMTimeAdd(origin, CMTime(seconds: totalElapsed, preferredTimescale: 60_000))
                    if let lastPTS = self.lastEncodedPTS, CMTimeCompare(endPTS, lastPTS) <= 0 {
                        endPTS = CMTimeAdd(lastPTS, CMTime(value: 1, timescale: 60_000))
                    }
                    self.videoWriter?.endSession(atSourceTime: endPTS)
                }
                self.isStopped = true
                self.latestRawFrame = nil
                self.activeRipples.removeAll()
                self.latestKeystroke = nil
                switch self.options.format {
                case .gif:
                    let frames = self.gifFrames
                    let poster = self.previewPosterPNG
                    self.gifFrames = []
                    self.previewPosterPNG = nil
                    cont.resume(returning: frames.isEmpty ? .none : .gif(frames: frames, poster: poster, duration: duration))
                case .mp4:
                    let writer = self.videoWriter
                    let vIn = self.videoInput
                    let aIn = self.audioInput
                    let url = self.tempMP4URL
                    let started = self.sessionStartedWriting
                    let count = self.frameCount
                    let poster = self.previewPosterPNG
                    self.videoWriter = nil
                    self.videoInput = nil
                    self.pixelAdaptor = nil
                    self.audioInput = nil
                    self.tempMP4URL = nil
                    self.previewPosterPNG = nil
                    guard let writer, let url, started else {
                        if let url { try? FileManager.default.removeItem(at: url) }
                        cont.resume(returning: .none)
                        return
                    }
                    cont.resume(returning: .mp4(writer: writer, vIn: vIn, aIn: aIn, url: url, frameCount: count, poster: poster, duration: duration))
                }
            }
        }

        let w = max(16, width)
        let h = max(16, height)
        switch plan {
        case .none:
            return nil
        case .gif(let frames, let poster, let duration):
            let maxDim = options.maxGIFDimension
            return await Task.detached(priority: .userInitiated) {
                guard let gifData = CaptureDiffCurtainEngine.encodeAnimatedGIF(
                    frames: frames,
                    maxDimension: maxDim
                ) else {
                    return nil
                }
                return CaptureRecordingResult(
                    format: .gif,
                    data: gifData,
                    pixelWidth: w,
                    pixelHeight: h,
                    durationSeconds: duration,
                    frameCount: frames.count,
                    previewImageData: poster
                )
            }.value
        case .mp4(let writer, let vIn, let aIn, let url, let count, let poster, let duration):
            vIn?.markAsFinished()
            aIn?.markAsFinished()
            await writer.finishWriting()
            return await Task.detached(priority: .userInitiated) {
                defer { try? FileManager.default.removeItem(at: url) }
                guard writer.status == .completed,
                      let mp4Data = try? Data(contentsOf: url),
                      !mp4Data.isEmpty else {
                    return nil
                }
                return CaptureRecordingResult(
                    format: .mp4,
                    data: mp4Data,
                    pixelWidth: w,
                    pixelHeight: h,
                    durationSeconds: duration,
                    frameCount: count,
                    previewImageData: poster
                )
            }.value
        }
    }

    func cancelAndDiscard() {
        pipelineQueue.async {
            self.discardResourcesLocked()
        }
    }

    func abortSync() {
        pipelineQueue.sync {
            self.discardResourcesLocked()
        }
    }

    private func discardResourcesLocked() {
        isStopped = true
        cancelOverlayRefreshLocked()
        latestRawFrame = nil
        videoWriter?.cancelWriting()
        videoWriter = nil
        videoInput = nil
        pixelAdaptor = nil
        audioInput = nil
        if let url = tempMP4URL {
            try? FileManager.default.removeItem(at: url)
            tempMP4URL = nil
        }
        gifFrames = []
        previewPosterPNG = nil
        firstVideoPTS = nil
        lastAudioPTS = nil
        activeRipples = []
        latestKeystroke = nil
    }

    private func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, type: SCStreamOutputType, effectiveTime: Double) {
        guard !isStopped, captureEndElapsed.map({ effectiveTime <= $0 }) ?? true,
              CMSampleBufferIsValid(sampleBuffer), CMSampleBufferDataIsReady(sampleBuffer) else { return }
        if type == .audio {
            guard !isPaused, sessionStartedWriting, let firstVideoPTS,
                  let audioInput, audioInput.isReadyForMoreMediaData else { return }
            let rawAudioPTS = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            guard rawAudioPTS.isValid, rawAudioPTS.isNumeric else { return }
            if let resumedSourcePTS, CMTimeCompare(rawAudioPTS, resumedSourcePTS) < 0 { return }
            let offset = CMTime(seconds: mediaClock.pausedElapsed(at: effectiveTime), preferredTimescale: 60_000)
            let outputBuffer: CMSampleBuffer
            if CMTimeCompare(offset, .zero) > 0 {
                guard let shifted = Self.offsetSampleBufferTiming(sampleBuffer, by: CMTimeMultiply(offset, multiplier: -1)) else {
                    return
                }
                outputBuffer = shifted
            } else {
                outputBuffer = sampleBuffer
            }
            let audioPTS = CMSampleBufferGetPresentationTimeStamp(outputBuffer)
            guard audioPTS.isValid, audioPTS.isNumeric,
                  CMTimeCompare(audioPTS, firstVideoPTS) >= 0 else { return }
            if let lastAudioPTS, CMTimeCompare(audioPTS, lastAudioPTS) <= 0 { return }
            if audioInput.append(outputBuffer) {
                lastAudioPTS = audioPTS
            }
            return
        }
        guard type == .screen else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let status = attachments.first?[.status] as? Int,
           status != SCFrameStatus.complete.rawValue { return }
        let rawPTS = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard rawPTS.isNumeric, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // Reject delayed pre-resume callbacks before mutating the source cache;
        // future input overlays must not resurrect an out-of-date background.
        if !isPaused, let resumedSourcePTS, CMTimeCompare(rawPTS, resumedSourcePTS) < 0 { return }
        if let latestSourcePTS, CMTimeCompare(rawPTS, latestSourcePTS) <= 0 { return }
        latestSourcePTS = rawPTS
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let rawCG = Self.sharedCIContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        if sourcePTSOrigin == nil {
            let hostElapsed = CMTimeSubtract(rawPTS, hostClockOrigin).seconds
            if hostElapsed >= -0.05 && hostElapsed <= effectiveTime + 0.05 && (effectiveTime - hostElapsed) < 5.0 {
                sourcePTSOrigin = hostClockOrigin
            } else {
                sourcePTSOrigin = CMTimeSubtract(rawPTS, CMTime(seconds: effectiveTime, preferredTimescale: 60_000))
            }
        }
        // Retain one clean image, never an already composited overlay or SCK surface.
        latestRawFrame = rawCG
        guard !isPaused, let sourcePTSOrigin else { return }
        // Preserve source capture timing; callback scheduling latency must not drift
        // video away from audio. Supplemental frames share this source-clock origin.
        let sourceElapsed = CMTimeSubtract(rawPTS, sourcePTSOrigin).seconds
        pruneOverlaysLocked(at: sourceElapsed)
        appendCachedFrameLocked(at: sourceElapsed)
        scheduleOverlayRefreshLocked(at: currentElapsed())
    }

    private func appendCachedFrameLocked(at elapsed: Double, force: Bool = false, allowMinimumAdvance: Bool = false) {
        guard !isStopped, captureEndElapsed.map({ elapsed <= $0 }) ?? true,
              let rawCG = latestRawFrame, let origin = sourcePTSOrigin else { return }
        if options.format == .gif, gifFrames.count >= options.maxGIFFrames {
            // The bounded GIF buffer cannot accept an erasing frame. Replace its last
            // overlay-bearing frame with the clean source, then stop all refresh work.
            if overlayWasEncoded {
                gifFrames[gifFrames.count - 1].image = CaptureDiffCurtainEngine.downscaleIfNeeded(rawCG, maxDimension: options.maxGIFDimension)
            }
            overlayWasEncoded = false
            activeRipples.removeAll()
            latestKeystroke = nil
            cancelOverlayRefreshLocked()
            return
        }
        let interval = 1 / Double(options.effectiveFPS)
        guard force || elapsed - lastEncodedElapsed >= interval * 0.98 else { return }
        let activeTime = mediaClock.activeElapsed(at: elapsed)
        var adjustedPTS = CMTimeAdd(origin, CMTime(seconds: activeTime, preferredTimescale: 60_000))
        if let lastEncodedPTS, CMTimeCompare(adjustedPTS, lastEncodedPTS) <= 0 {
            guard allowMinimumAdvance else { return }
            adjustedPTS = CMTimeAdd(lastEncodedPTS, CMTime(value: 1, timescale: 60_000))
        }
        let composited = CaptureRecordingOverlayCompositor.composite(
            frame: rawCG, at: elapsed, ripples: activeRipples, keystroke: latestKeystroke
        )
        switch options.format {
        case .gif:
            guard gifFrames.count < options.maxGIFFrames else { return }
            if !gifFrames.isEmpty {
                gifFrames[gifFrames.count - 1].delaySeconds = max(0.02, activeTime - lastFrameTimestamp)
            }
            let scaled = CaptureDiffCurtainEngine.downscaleIfNeeded(composited, maxDimension: options.maxGIFDimension)
            gifFrames.append((scaled, interval))
            lastFrameTimestamp = activeTime
        case .mp4:
            guard let writer = videoWriter, let vInput = videoInput, let adaptor = pixelAdaptor else { return }
            if !sessionStartedWriting {
                guard writer.startWriting() else { return }
                writer.startSession(atSourceTime: adjustedPTS)
                sessionStartedWriting = true
                firstVideoPTS = adjustedPTS
            }
            guard vInput.isReadyForMoreMediaData,
                  let buffer = makePixelBuffer(from: composited, pool: adaptor.pixelBufferPool),
                  adaptor.append(buffer, withPresentationTime: adjustedPTS) else { return }
        }
        if firstVideoPTS == nil { firstVideoPTS = adjustedPTS }
        if previewPosterPNG == nil { previewPosterPNG = CaptureFlowImageService.encodePNG(composited) }
        if firstFrameActiveTime == nil { firstFrameActiveTime = activeTime }
        lastEncodedPTS = adjustedPTS
        lastEncodedElapsed = elapsed
        overlayWasEncoded = !activeRipples.isEmpty || latestKeystroke != nil
        frameCount += 1
        onFrameRecorded(frameCount)
    }

    private func makePixelBuffer(from image: CGImage, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var pixelBuffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer)
        } else {
            CVPixelBufferCreate(
                nil,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                nil,
                &pixelBuffer
            )
        }
        guard let buffer = pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: base,
            width: CVPixelBufferGetWidth(buffer),
            height: CVPixelBufferGetHeight(buffer),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer)))
        return buffer
    }

    private static func offsetSampleBufferTiming(_ sampleBuffer: CMSampleBuffer, by delta: CMTime) -> CMSampleBuffer? {
        var count: CMItemCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count) == noErr,
              count > 0 else {
            return nil
        }
        var timings = Array(repeating: CMSampleTimingInfo(), count: count)
        guard CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: count, arrayToFill: &timings, entriesNeededOut: &count) == noErr else {
            return nil
        }
        for i in 0..<timings.count {
            if timings[i].presentationTimeStamp.isNumeric {
                timings[i].presentationTimeStamp = CMTimeAdd(timings[i].presentationTimeStamp, delta)
            }
            if timings[i].decodeTimeStamp.isNumeric {
                timings[i].decodeTimeStamp = CMTimeAdd(timings[i].decodeTimeStamp, delta)
            }
        }
        var copy: CMSampleBuffer?
        guard CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: timings.count,
            sampleTimingArray: &timings,
            sampleBufferOut: &copy
        ) == noErr else {
            return nil
        }
        return copy
    }
}

/// Overlay lifetimes use wall elapsed time; only the displayed duration excludes pauses.
/// The encoding pipeline uses the same explicit pause boundaries for video and audio.
struct CaptureRecordingClock: Sendable {
    let startUptime: Double
    private var accumulatedPausedSeconds: Double = 0
    private var pauseStartedUptime: Double?

    init(startUptime: Double) {
        self.startUptime = startUptime
    }

    func overlayElapsed(at uptime: Double) -> Double {
        max(0, uptime - startUptime)
    }

    func pausedElapsed(at uptime: Double) -> Double {
        accumulatedPausedSeconds + (pauseStartedUptime.map { max(0, uptime - $0) } ?? 0)
    }

    func activeElapsed(at uptime: Double) -> Double {
        max(0, overlayElapsed(at: uptime) - pausedElapsed(at: uptime))
    }

    mutating func setPaused(_ paused: Bool, at uptime: Double) {
        if paused {
            if pauseStartedUptime == nil { pauseStartedUptime = uptime }
        } else if let pauseStartedUptime {
            accumulatedPausedSeconds += max(0, uptime - pauseStartedUptime)
            self.pauseStartedUptime = nil
        }
    }
}

/// Native `ScreenCaptureKit` + `AVAssetWriter` / `ImageIO` lightweight region & window recorder (`CAP-P3-04`).
/// Zero idle overhead when inactive; zero silent Accessibility prompts (keystroke global monitoring activates strictly if `AXIsProcessTrusted()` and `showsKeystrokes` is enabled).
