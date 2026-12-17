@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - TBX-P3-01: Lightweight AV Transcode, Audio Extract & Video-to-GIF (`AVFoundation` + `ImageIO`)

public enum ToolboxMediaOutputMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case mp4
    case gif
    case m4aAudio

    public var id: String { rawValue }
}

public enum ToolboxMP4Preset: String, CaseIterable, Codable, Sendable, Identifiable {
    case h264_1080p
    case hevc_1080p
    case h264_720p
    case medium

    public var id: String { rawValue }

    var avPresetName: String {
        switch self {
        case .h264_1080p: AVAssetExportPreset1920x1080
        case .hevc_1080p: AVAssetExportPresetHEVC1920x1080
        case .h264_720p: AVAssetExportPreset1280x720
        case .medium: AVAssetExportPresetMediumQuality
        }
    }

    public var displayLabel: String {
        switch self {
        case .h264_1080p: "MP4 · H.264 1080p"
        case .hevc_1080p: "MP4 · HEVC 1080p"
        case .h264_720p: "MP4 · H.264 720p"
        case .medium: "MP4 · Medium"
        }
    }
}

public struct ToolboxMediaInfo: Equatable, Sendable {
    public let sourceURL: URL
    public let filename: String
    public let byteCount: Int64
    public let durationSeconds: Double
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let nominalFPS: Double
    public let hasVideo: Bool
    public let hasAudio: Bool
}

public struct ToolboxMediaExportResult: Equatable, Sendable {
    public let outputURL: URL
    public let originalByteCount: Int64
    public let outputByteCount: Int64
    public let durationSeconds: Double
}

public struct ToolboxGIFExportResult: Equatable, Sendable {
    public let data: Data
    public let suggestedFilename: String
    public let frameCount: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let durationSeconds: Double
}

public enum ToolboxMediaTranscodeError: LocalizedError, Equatable, Sendable {
    case emptyOrInvalidDuration
    case invalidTrimRange
    case noVideoTrack
    case noAudioTrack
    case exportSessionUnavailable
    case gifEncodingFailed
    case noFramesCaptured

    public var errorDescription: String? {
        switch self {
        case .emptyOrInvalidDuration: "Media file has zero or unreadable duration."
        case .invalidTrimRange: "Trim end time must be greater than start time."
        case .noVideoTrack: "Source file contains no video track."
        case .noAudioTrack: "Source file contains no audio track."
        case .exportSessionUnavailable: "Unable to create AVAssetExportSession for the selected preset."
        case .gifEncodingFailed: "Failed to finalize animated GIF image."
        case .noFramesCaptured: "Could not sample video frames from the selected time range."
        }
    }
}

public enum ToolboxMediaTranscodeService {
    public static let supportedFileExtensions: Set<String> = [
        "mov", "mp4", "m4v", "m4a", "mp3", "wav", "aac", "aiff", "caf"
    ]

    public static func inspect(url: URL) async throws -> ToolboxMediaInfo {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let durationSec = max(0, CMTimeGetSeconds(duration))
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)

        var width = 0
        var height = 0
        var fps: Double = 0
        if let vTrack = videoTracks.first {
            let natural = try await vTrack.load(.naturalSize)
            let transform = try await vTrack.load(.preferredTransform)
            let transformed = natural.applying(transform)
            width = Int(abs(transformed.width).rounded())
            height = Int(abs(transformed.height).rounded())
            fps = Double(try await vTrack.load(.nominalFrameRate))
        }

        let byteCount = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        return ToolboxMediaInfo(
            sourceURL: url,
            filename: url.lastPathComponent,
            byteCount: byteCount,
            durationSeconds: durationSec.isFinite ? durationSec : 0,
            pixelWidth: width,
            pixelHeight: height,
            nominalFPS: fps.isFinite ? fps : 0,
            hasVideo: !videoTracks.isEmpty,
            hasAudio: !audioTracks.isEmpty
        )
    }

    public static func transcodeToMP4(
        sourceURL: URL,
        outputURL: URL,
        preset: ToolboxMP4Preset = .h264_1080p,
        trimStartSeconds: Double = 0,
        trimEndSeconds: Double? = nil,
        muteAudio: Bool = false
    ) async throws -> ToolboxMediaExportResult {
        let sourceAsset = AVURLAsset(url: sourceURL)
        let duration = try await sourceAsset.load(.duration)
        let totalSec = CMTimeGetSeconds(duration)
        guard totalSec.isFinite, totalSec > 0 else {
            throw ToolboxMediaTranscodeError.emptyOrInvalidDuration
        }

        let videoTracks = try await sourceAsset.loadTracks(withMediaType: .video)
        guard !videoTracks.isEmpty else {
            throw ToolboxMediaTranscodeError.noVideoTrack
        }

        let (startSec, endSec) = try resolveTrimRange(total: totalSec, start: trimStartSeconds, end: trimEndSeconds)
        let timeRange = CMTimeRange(
            start: CMTime(seconds: startSec, preferredTimescale: 600),
            end: CMTime(seconds: endSec, preferredTimescale: 600)
        )

        let exportAsset: AVAsset
        if muteAudio {
            let composition = AVMutableComposition()
            if let vTrack = videoTracks.first,
               let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
                try compVideo.insertTimeRange(timeRange, of: vTrack, at: .zero)
                compVideo.preferredTransform = try await vTrack.load(.preferredTransform)
            }
            exportAsset = composition
        } else {
            exportAsset = sourceAsset
        }

        let chosenPreset = await resolveCompatiblePreset(preferred: preset.avPresetName, for: exportAsset, fileType: .mp4)
        guard let session = AVAssetExportSession(asset: exportAsset, presetName: chosenPreset) else {
            throw ToolboxMediaTranscodeError.exportSessionUnavailable
        }

        if !muteAudio {
            session.timeRange = timeRange
        }
        session.shouldOptimizeForNetworkUse = true

        let stagedURL = outputURL.deletingLastPathComponent()
            .appendingPathComponent(".weavepivot-export-\(UUID().uuidString).mp4")
        defer {
            try? FileManager.default.removeItem(at: stagedURL)
        }
        try await session.export(to: stagedURL, as: .mp4)

        let origBytes = Int64((try? sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        if FileManager.default.fileExists(atPath: outputURL.path) {
            _ = try FileManager.default.replaceItemAt(outputURL, withItemAt: stagedURL)
        } else {
            try FileManager.default.moveItem(at: stagedURL, to: outputURL)
        }
        let outBytes = Int64((try? outputURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        return ToolboxMediaExportResult(
            outputURL: outputURL,
            originalByteCount: origBytes,
            outputByteCount: outBytes,
            durationSeconds: endSec - startSec
        )
    }

    public static func extractM4AAudio(
        sourceURL: URL,
        outputURL: URL,
        trimStartSeconds: Double = 0,
        trimEndSeconds: Double? = nil
    ) async throws -> ToolboxMediaExportResult {
        let asset = AVURLAsset(url: sourceURL)
        let duration = try await asset.load(.duration)
        let totalSec = CMTimeGetSeconds(duration)
        guard totalSec.isFinite, totalSec > 0 else {
            throw ToolboxMediaTranscodeError.emptyOrInvalidDuration
        }
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else {
            throw ToolboxMediaTranscodeError.noAudioTrack
        }

        let (startSec, endSec) = try resolveTrimRange(total: totalSec, start: trimStartSeconds, end: trimEndSeconds)
        let timeRange = CMTimeRange(
            start: CMTime(seconds: startSec, preferredTimescale: 600),
            end: CMTime(seconds: endSec, preferredTimescale: 600)
        )

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw ToolboxMediaTranscodeError.exportSessionUnavailable
        }
        session.timeRange = timeRange
        let stagedURL = outputURL.deletingLastPathComponent()
            .appendingPathComponent(".weavepivot-export-\(UUID().uuidString).m4a")
        defer {
            try? FileManager.default.removeItem(at: stagedURL)
        }
        try await session.export(to: stagedURL, as: .m4a)

        let origBytes = Int64((try? sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        if FileManager.default.fileExists(atPath: outputURL.path) {
            _ = try FileManager.default.replaceItemAt(outputURL, withItemAt: stagedURL)
        } else {
            try FileManager.default.moveItem(at: stagedURL, to: outputURL)
        }
        let outBytes = Int64((try? outputURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        return ToolboxMediaExportResult(
            outputURL: outputURL,
            originalByteCount: origBytes,
            outputByteCount: outBytes,
            durationSeconds: endSec - startSec
        )
    }

    public static func exportGIF(
        sourceURL: URL,
        trimStartSeconds: Double = 0,
        trimEndSeconds: Double? = nil,
        fps: Int = 10,
        maxWidth: Int = 480,
        maxFrames: Int = 240
    ) async throws -> ToolboxGIFExportResult {
        let asset = AVURLAsset(url: sourceURL)
        let duration = try await asset.load(.duration)
        let totalSec = CMTimeGetSeconds(duration)
        guard totalSec.isFinite, totalSec > 0 else {
            throw ToolboxMediaTranscodeError.emptyOrInvalidDuration
        }
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard !videoTracks.isEmpty else {
            throw ToolboxMediaTranscodeError.noVideoTrack
        }

        let (startSec, endSec) = try resolveTrimRange(total: totalSec, start: trimStartSeconds, end: trimEndSeconds)
        let span = endSec - startSec
        let safeFPS = max(2, min(20, fps))
        let safeMaxW = max(160, min(960, maxWidth))
        let rawCount = max(1, Int((span * Double(safeFPS)).rounded(.up)))
        let frameCount = min(max(1, maxFrames), rawCount)
        let effectiveDelay = span / Double(frameCount)

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: safeMaxW, height: safeMaxW)
        let tol = CMTime(seconds: 0.05, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tol
        generator.requestedTimeToleranceAfter = tol

        var frames: [CGImage] = []
        frames.reserveCapacity(frameCount)
        for i in 0..<frameCount {
            let tSec = startSec + (Double(i) * effectiveDelay)
            let cmTime = CMTime(seconds: min(tSec, endSec), preferredTimescale: 600)
            if let result = try? await generator.image(at: cmTime) {
                frames.append(result.image)
            }
        }

        guard let firstFrame = frames.first else {
            throw ToolboxMediaTranscodeError.noFramesCaptured
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData as CFMutableData,
            UTType.gif.identifier as CFString,
            frames.count,
            nil
        ) else {
            throw ToolboxMediaTranscodeError.gifEncodingFailed
        }

        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ]
        ]
        CGImageDestinationSetProperties(dest, fileProps as CFDictionary)

        let frameDelay = max(0.04, effectiveDelay)
        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: frameDelay,
                kCGImagePropertyGIFUnclampedDelayTime: frameDelay
            ]
        ]
        for frame in frames {
            CGImageDestinationAddImage(dest, frame, frameProps as CFDictionary)
        }

        guard CGImageDestinationFinalize(dest) else {
            throw ToolboxMediaTranscodeError.gifEncodingFailed
        }

        let stem = sourceURL.deletingPathExtension().lastPathComponent
        return ToolboxGIFExportResult(
            data: mutableData as Data,
            suggestedFilename: "\(stem).gif",
            frameCount: frames.count,
            pixelWidth: firstFrame.width,
            pixelHeight: firstFrame.height,
            durationSeconds: span
        )
    }

    private static func resolveTrimRange(
        total: Double,
        start: Double,
        end: Double?
    ) throws -> (Double, Double) {
        let s = max(0, min(total, start))
        let e = max(0, min(total, end ?? total))
        guard e - s >= 0.05 else {
            throw ToolboxMediaTranscodeError.invalidTrimRange
        }
        return (s, e)
    }

    private static func resolveCompatiblePreset(
        preferred: String,
        for asset: AVAsset,
        fileType: AVFileType
    ) async -> String {
        let candidates = [
            preferred,
            AVAssetExportPresetHighestQuality,
            AVAssetExportPresetMediumQuality,
            AVAssetExportPresetPassthrough
        ]
        for candidate in candidates {
            if await AVAssetExportSession.compatibility(ofExportPreset: candidate, with: asset, outputFileType: fileType) {
                return candidate
            }
        }
        return AVAssetExportPresetMediumQuality
    }
}

// MARK: - TBX-P3-02: Pure-Swift App Icon (.icns), Multi-Scale (@1x/@2x/@3x) & Web Favicon (.ico) Slicer

public enum ToolboxIconPackKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case macOSIcns
    case multiScale
    case webFavicon

    public var id: String { rawValue }
}

public struct ToolboxIconSliceOptions: Equatable, Sendable {
    public var packKind: ToolboxIconPackKind = .macOSIcns
    public var baseName: String = "AppIcon"
    public var cropToSquare: Bool = true
    public var applyMacOSSquircle: Bool = false
    public var base1xPointSize: Int = 64

    public init(
        packKind: ToolboxIconPackKind = .macOSIcns,
        baseName: String = "AppIcon",
        cropToSquare: Bool = true,
        applyMacOSSquircle: Bool = false,
        base1xPointSize: Int = 64
    ) {
        self.packKind = packKind
        self.baseName = baseName
        self.cropToSquare = cropToSquare
        self.applyMacOSSquircle = applyMacOSSquircle
        self.base1xPointSize = base1xPointSize
    }
}

public struct ToolboxGeneratedAssetFile: Identifiable, Equatable, Sendable {
    public let id: String
    public let relativePath: String
    public let data: Data
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(relativePath: String, data: Data, pixelWidth: Int = 0, pixelHeight: Int = 0) {
        self.id = relativePath
        self.relativePath = relativePath
        self.data = data
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

public struct ToolboxIconPackResult: Equatable, Sendable {
    public let packKind: ToolboxIconPackKind
    public let baseName: String
    public let files: [ToolboxGeneratedAssetFile]
    public let previewPNG: Data
    public let htmlSnippet: String?

    public var totalBytes: Int {
        files.reduce(0) { $0 + $1.data.count }
    }
}

public enum ToolboxIconSlicerError: LocalizedError, Equatable, Sendable {
    case unreadableSourceImage
    case renderingFailed

    public var errorDescription: String? {
        switch self {
        case .unreadableSourceImage: "Unable to decode source image."
        case .renderingFailed: "Failed to rasterize resized icon asset."
        }
    }
}

public enum ToolboxIconSlicerService {
    public static func generatePack(
        from imageData: Data,
        options: ToolboxIconSliceOptions
    ) throws -> ToolboxIconPackResult {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ToolboxIconSlicerError.unreadableSourceImage
        }

        let safeBase = sanitizeBaseName(options.baseName)
        let previewCG = try renderSquareIcon(
            from: cg,
            pixelSize: 256,
            cropToSquare: options.cropToSquare,
            applySquircle: options.applyMacOSSquircle
        )
        let previewPNG = try encodePNG(previewCG)

        switch options.packKind {
        case .macOSIcns:
            return try generateMacOSIconPack(cg: cg, baseName: safeBase, options: options, previewPNG: previewPNG)
        case .multiScale:
            return try generateMultiScalePack(cg: cg, baseName: safeBase, options: options, previewPNG: previewPNG)
        case .webFavicon:
            return try generateWebFaviconPack(cg: cg, baseName: safeBase, options: options, previewPNG: previewPNG)
        }
    }

    /// Pure-Swift binary Apple `.icns` container encoder using standard PNG OSTypes (`icp4`..`ic14`).
    public static func buildICNSData(
        from cg: CGImage,
        cropToSquare: Bool = true,
        applySquircle: Bool = false
    ) throws -> Data {
        let chunksSpec: [(osType: String, size: Int)] = [
            ("icp4", 16),
            ("icp5", 32),
            ("icp6", 64),
            ("ic07", 128),
            ("ic08", 256),
            ("ic09", 512),
            ("ic10", 1024),
            ("ic11", 32),
            ("ic12", 64),
            ("ic13", 256),
            ("ic14", 512)
        ]

        var pngCache: [Int: Data] = [:]
        var body = Data()
        for spec in chunksSpec {
            let png: Data
            if let cached = pngCache[spec.size] {
                png = cached
            } else {
                let rendered = try renderSquareIcon(
                    from: cg,
                    pixelSize: spec.size,
                    cropToSquare: cropToSquare,
                    applySquircle: applySquircle
                )
                png = try encodePNG(rendered)
                pngCache[spec.size] = png
            }
            let typeBytes = Array(spec.osType.utf8)
            guard typeBytes.count == 4 else { continue }
            let chunkLen = UInt32(8 + png.count)
            body.append(contentsOf: typeBytes)
            appendBigEndianUInt32(chunkLen, to: &body)
            body.append(png)
        }

        var icns = Data()
        icns.append(contentsOf: Array("icns".utf8))
        appendBigEndianUInt32(UInt32(8 + body.count), to: &icns)
        icns.append(body)
        return icns
    }

    /// Pure-Swift multi-resolution PNG-in-ICO `favicon.ico` binary encoder (16 / 32 / 48 px).
    public static func buildICOData(
        from cg: CGImage,
        cropToSquare: Bool = true,
        applySquircle: Bool = false
    ) throws -> Data {
        let sizes = [16, 32, 48]
        var images: [(size: Int, png: Data)] = []
        for s in sizes {
            let rendered = try renderSquareIcon(
                from: cg,
                pixelSize: s,
                cropToSquare: cropToSquare,
                applySquircle: applySquircle
            )
            images.append((s, try encodePNG(rendered)))
        }

        var ico = Data()
        // ICONDIR header (6 bytes, little-endian): reserved=0, type=1 (ICO), count=N
        appendLittleEndianUInt16(0, to: &ico)
        appendLittleEndianUInt16(1, to: &ico)
        appendLittleEndianUInt16(UInt16(images.count), to: &ico)

        var currentOffset = UInt32(6 + images.count * 16)
        for item in images {
            let dimByte: UInt8 = item.size >= 256 ? 0 : UInt8(item.size)
            ico.append(dimByte) // width
            ico.append(dimByte) // height
            ico.append(0)       // color palette count
            ico.append(0)       // reserved
            appendLittleEndianUInt16(1, to: &ico)  // planes
            appendLittleEndianUInt16(32, to: &ico) // bpp
            appendLittleEndianUInt32(UInt32(item.png.count), to: &ico)
            appendLittleEndianUInt32(currentOffset, to: &ico)
            currentOffset += UInt32(item.png.count)
        }

        for item in images {
            ico.append(item.png)
        }
        return ico
    }

    public static func writePack(
        _ result: ToolboxIconPackResult,
        toFolder destinationFolder: URL
    ) throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
        var written: [URL] = []
        for file in result.files {
            let target = destinationFolder.appendingPathComponent(file.relativePath)
            let parentDirectory = target.deletingLastPathComponent()
            try fm.createDirectory(at: parentDirectory, withIntermediateDirectories: true)
            let ext = target.pathExtension
            let stem = ext.isEmpty
                ? target.lastPathComponent
                : target.deletingPathExtension().lastPathComponent
            let published = try NonOverwritingExport.publish(
                in: parentDirectory,
                stem: stem.isEmpty ? "icon" : stem,
                fileExtension: ext,
                suffixSeparator: "-"
            ) { staged in
                try file.data.write(to: staged, options: .atomic)
            }
            written.append(published)
        }
        return written
    }

    public static func exportPackAsZip(
        _ result: ToolboxIconPackResult,
        to zipURL: URL
    ) throws {
        let entries = result.files.map { ArchiveInputEntry(relativePath: $0.relativePath, data: $0.data) }
        let zipData = try SafeZipArchiveService().createArchive(entries: entries)
        try zipData.write(to: zipURL, options: .atomic)
    }

    // MARK: - Pack Builders

    private static func generateMacOSIconPack(
        cg: CGImage,
        baseName: String,
        options: ToolboxIconSliceOptions,
        previewPNG: Data
    ) throws -> ToolboxIconPackResult {
        var files: [ToolboxGeneratedAssetFile] = []

        // 1. Binary .icns
        let icnsData = try buildICNSData(
            from: cg,
            cropToSquare: options.cropToSquare,
            applySquircle: options.applyMacOSSquircle
        )
        files.append(ToolboxGeneratedAssetFile(
            relativePath: "\(baseName).icns",
            data: icnsData,
            pixelWidth: 1024,
            pixelHeight: 1024
        ))

        // 2. .iconset + .appiconset PNG slices
        let specs: [(name: String, pointSize: Int, scale: Int, px: Int)] = [
            ("icon_16x16.png", 16, 1, 16),
            ("icon_16x16@2x.png", 16, 2, 32),
            ("icon_32x32.png", 32, 1, 32),
            ("icon_32x32@2x.png", 32, 2, 64),
            ("icon_128x128.png", 128, 1, 128),
            ("icon_128x128@2x.png", 128, 2, 256),
            ("icon_256x256.png", 256, 1, 256),
            ("icon_256x256@2x.png", 256, 2, 512),
            ("icon_512x512.png", 512, 1, 512),
            ("icon_512x512@2x.png", 512, 2, 1024)
        ]

        var pngCache: [Int: Data] = [:]
        var contentsImages: [[String: String]] = []

        for spec in specs {
            let png: Data
            if let cached = pngCache[spec.px] {
                png = cached
            } else {
                let rendered = try renderSquareIcon(
                    from: cg,
                    pixelSize: spec.px,
                    cropToSquare: options.cropToSquare,
                    applySquircle: options.applyMacOSSquircle
                )
                png = try encodePNG(rendered)
                pngCache[spec.px] = png
            }
            files.append(ToolboxGeneratedAssetFile(
                relativePath: "\(baseName).appiconset/\(spec.name)",
                data: png,
                pixelWidth: spec.px,
                pixelHeight: spec.px
            ))
            contentsImages.append([
                "filename": spec.name,
                "idiom": "mac",
                "scale": "\(spec.scale)x",
                "size": "\(spec.pointSize)x\(spec.pointSize)"
            ])
        }

        let contentsObj: [String: Any] = [
            "images": contentsImages,
            "info": ["author": "WeavePivot", "version": 1]
        ]
        if let jsonData = try? JSONSerialization.data(withJSONObject: contentsObj, options: [.prettyPrinted, .sortedKeys]) {
            files.append(ToolboxGeneratedAssetFile(
                relativePath: "\(baseName).appiconset/Contents.json",
                data: jsonData
            ))
        }

        return ToolboxIconPackResult(
            packKind: .macOSIcns,
            baseName: baseName,
            files: files,
            previewPNG: previewPNG,
            htmlSnippet: nil
        )
    }

    private static func generateMultiScalePack(
        cg: CGImage,
        baseName: String,
        options: ToolboxIconSliceOptions,
        previewPNG: Data
    ) throws -> ToolboxIconPackResult {
        let basePt = max(12, min(512, options.base1xPointSize))
        let scales: [(suffix: String, scale: Int)] = [
            ("", 1),
            ("@2x", 2),
            ("@3x", 3)
        ]

        var files: [ToolboxGeneratedAssetFile] = []
        var imagesArray: [[String: String]] = []

        for s in scales {
            let px = basePt * s.scale
            let rendered = try renderSquareIcon(
                from: cg,
                pixelSize: px,
                cropToSquare: options.cropToSquare,
                applySquircle: options.applyMacOSSquircle
            )
            let png = try encodePNG(rendered)
            let fname = "\(baseName)\(s.suffix).png"
            files.append(ToolboxGeneratedAssetFile(
                relativePath: "\(baseName).imageset/\(fname)",
                data: png,
                pixelWidth: px,
                pixelHeight: px
            ))
            imagesArray.append([
                "filename": fname,
                "idiom": "universal",
                "scale": "\(s.scale)x"
            ])
        }

        let contentsObj: [String: Any] = [
            "images": imagesArray,
            "info": ["author": "WeavePivot", "version": 1]
        ]
        if let jsonData = try? JSONSerialization.data(withJSONObject: contentsObj, options: [.prettyPrinted, .sortedKeys]) {
            files.append(ToolboxGeneratedAssetFile(
                relativePath: "\(baseName).imageset/Contents.json",
                data: jsonData
            ))
        }

        return ToolboxIconPackResult(
            packKind: .multiScale,
            baseName: baseName,
            files: files,
            previewPNG: previewPNG,
            htmlSnippet: nil
        )
    }

    private static func generateWebFaviconPack(
        cg: CGImage,
        baseName: String,
        options: ToolboxIconSliceOptions,
        previewPNG: Data
    ) throws -> ToolboxIconPackResult {
        var files: [ToolboxGeneratedAssetFile] = []

        let icoData = try buildICOData(
            from: cg,
            cropToSquare: options.cropToSquare,
            applySquircle: options.applyMacOSSquircle
        )
        files.append(ToolboxGeneratedAssetFile(
            relativePath: "favicon.ico",
            data: icoData,
            pixelWidth: 48,
            pixelHeight: 48
        ))

        let webPNGs: [(name: String, size: Int)] = [
            ("favicon-16x16.png", 16),
            ("favicon-32x32.png", 32),
            ("favicon-48x48.png", 48),
            ("apple-touch-icon.png", 180),
            ("android-chrome-192x192.png", 192),
            ("android-chrome-512x512.png", 512)
        ]

        for spec in webPNGs {
            let rendered = try renderSquareIcon(
                from: cg,
                pixelSize: spec.size,
                cropToSquare: options.cropToSquare,
                applySquircle: options.applyMacOSSquircle
            )
            let png = try encodePNG(rendered)
            files.append(ToolboxGeneratedAssetFile(
                relativePath: spec.name,
                data: png,
                pixelWidth: spec.size,
                pixelHeight: spec.size
            ))
        }

        let manifestObj: [String: Any] = [
            "name": baseName,
            "short_name": baseName,
            "icons": [
                ["src": "/android-chrome-192x192.png", "sizes": "192x192", "type": "image/png"],
                ["src": "/android-chrome-512x512.png", "sizes": "512x512", "type": "image/png"]
            ],
            "theme_color": "#0F3D31",
            "background_color": "#F2F7F5",
            "display": "standalone"
        ]
        if let manifestData = try? JSONSerialization.data(withJSONObject: manifestObj, options: [.prettyPrinted, .sortedKeys]) {
            files.append(ToolboxGeneratedAssetFile(relativePath: "site.webmanifest", data: manifestData))
        }

        let snippet = """
        <link rel="icon" href="/favicon.ico" sizes="any">
        <link rel="icon" type="image/png" sizes="32x32" href="/favicon-32x32.png">
        <link rel="icon" type="image/png" sizes="16x16" href="/favicon-16x16.png">
        <link rel="apple-touch-icon" sizes="180x180" href="/apple-touch-icon.png">
        <link rel="manifest" href="/site.webmanifest">
        """

        return ToolboxIconPackResult(
            packKind: .webFavicon,
            baseName: baseName,
            files: files,
            previewPNG: previewPNG,
            htmlSnippet: snippet
        )
    }

    // MARK: - Resampling & Binary Helpers

    private static func renderSquareIcon(
        from cg: CGImage,
        pixelSize: Int,
        cropToSquare: Bool,
        applySquircle: Bool
    ) throws -> CGImage {
        let dim = max(16, pixelSize)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: dim,
            height: dim,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ToolboxIconSlicerError.renderingFailed
        }

        ctx.interpolationQuality = .high
        let bounds = CGRect(x: 0, y: 0, width: dim, height: dim)
        ctx.clear(bounds)

        if applySquircle {
            let cornerRadius = CGFloat(dim) * 0.2237
            let clipPath = CGPath(
                roundedRect: bounds,
                cornerWidth: cornerRadius,
                cornerHeight: cornerRadius,
                transform: nil
            )
            ctx.addPath(clipPath)
            ctx.clip()
        }

        let srcW = CGFloat(cg.width)
        let srcH = CGFloat(cg.height)
        let drawRect: CGRect
        if cropToSquare {
            let scale = max(CGFloat(dim) / srcW, CGFloat(dim) / srcH)
            let w = srcW * scale
            let h = srcH * scale
            drawRect = CGRect(x: (CGFloat(dim) - w) / 2, y: (CGFloat(dim) - h) / 2, width: w, height: h)
        } else {
            let scale = min(CGFloat(dim) / srcW, CGFloat(dim) / srcH)
            let w = srcW * scale
            let h = srcH * scale
            drawRect = CGRect(x: (CGFloat(dim) - w) / 2, y: (CGFloat(dim) - h) / 2, width: w, height: h)
        }

        ctx.draw(cg, in: drawRect)
        guard let out = ctx.makeImage() else {
            throw ToolboxIconSlicerError.renderingFailed
        }
        return out
    }

    private static func encodePNG(_ image: CGImage) throws -> Data {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            throw ToolboxIconSlicerError.renderingFailed
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw ToolboxIconSlicerError.renderingFailed
        }
        return out as Data
    }

    private static func sanitizeBaseName(_ raw: String) -> String {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"[/\\:?*"<>|]"#, with: "-", options: .regularExpression)
        return cleaned.isEmpty ? "AppIcon" : cleaned
    }

    private static func appendBigEndianUInt32(_ value: UInt32, to data: inout Data) {
        var be = value.bigEndian
        withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
    }

    private static func appendLittleEndianUInt16(_ value: UInt16, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendLittleEndianUInt32(_ value: UInt32, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
}
