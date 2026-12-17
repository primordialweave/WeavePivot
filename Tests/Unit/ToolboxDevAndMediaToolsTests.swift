import AppKit
@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import VideoToolbox
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveArchiveConvertPlugin

final class ToolboxDevAndMediaToolsTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs.removeAll()
        super.tearDown()
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-toolbox-p23-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        return dir
    }

    private func makeSolidPNGData(width: Int, height: Int, r: CGFloat = 0.22, g: CGFloat = 0.68, b: CGFloat = 0.52) throws -> Data {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(red: r, green: g, blue: b, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Paint a bright contrast corner to verify orientation transforms
        ctx.setFillColor(red: 0.95, green: 0.25, blue: 0.20, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: max(4, width / 4), height: max(4, height / 4)))
        let cg = try XCTUnwrap(ctx.makeImage())
        let out = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }

    // MARK: - TBX-P2-01: Text Diff & JSON Pre-format

    func testTextDiffLineInlineJSONPreformatAndUnifiedPatch() {
        let left = "alpha\nbeta one\ngamma"
        let right = "alpha\nbeta two\ngamma\ndelta"
        let result = ToolboxTextDiffService.diff(left: left, right: right)

        XCTAssertEqual(result.unchangedCount, 2)
        XCTAssertEqual(result.modifiedCount, 1)
        XCTAssertEqual(result.addedCount, 1)
        XCTAssertEqual(result.removedCount, 0)
        XCTAssertTrue(result.unifiedPatch.contains("-beta one"))
        XCTAssertTrue(result.unifiedPatch.contains("+beta two"))
        XCTAssertTrue(result.unifiedPatch.contains("+delta"))

        let modRow = result.rows.first { $0.kind == .modified }
        XCTAssertNotNil(modRow)
        XCTAssertTrue(modRow?.leftSegments.contains(where: { $0.isEmphasized && $0.text.contains("one") }) == true)
        XCTAssertTrue(modRow?.rightSegments.contains(where: { $0.isEmphasized && $0.text.contains("two") }) == true)

        // JSON pre-formatting normalizes key order so semantically identical JSON shows zero diff
        let jsonA = #"{"b":2,"a":1}"#
        let jsonB = #"{"a": 1, "b": 2}"#
        let jsonDiff = ToolboxTextDiffService.diff(
            left: jsonA,
            right: jsonB,
            options: ToolboxDiffOptions(formatJSONFirst: true)
        )
        XCTAssertTrue(jsonDiff.jsonFormatApplied)
        XCTAssertFalse(jsonDiff.hasChanges)
    }

    // MARK: - TBX-P2-02: Timestamp & Cron

    func testTimestampMultiUnitParsingAndCronFiveRunsEvaluation() throws {
        let ref = Date(timeIntervalSince1970: 1_700_000_000)

        let secSnap = try XCTUnwrap(ToolboxTimestampCronService.parseTimestamp("1700000000", referenceNow: ref))
        XCTAssertEqual(secSnap.detectedUnit, "s")
        XCTAssertEqual(secSnap.unixSeconds, "1700000000")
        XCTAssertEqual(secSnap.unixMilliseconds, "1700000000000")
        XCTAssertEqual(secSnap.iso8601UTC, "2023-11-14T22:13:20Z")
        XCTAssertGreaterThanOrEqual(secSnap.timezones.count, 6)

        let msSnap = try XCTUnwrap(ToolboxTimestampCronService.parseTimestamp("1700000000000", referenceNow: ref))
        XCTAssertEqual(msSnap.detectedUnit, "ms")
        XCTAssertEqual(msSnap.unixSeconds, "1700000000")

        let isoSnap = try XCTUnwrap(ToolboxTimestampCronService.parseTimestamp("2023-11-14T22:13:20Z", referenceNow: ref))
        XCTAssertEqual(isoSnap.unixSeconds, "1700000000")

        // Cron 5-field evaluation in UTC
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let res = ToolboxTimestampCronService.evaluateCron("*/15 * * * *", count: 5, after: ref, timeZone: utc)
        guard case .success(let eval) = res else {
            XCTFail("Expected valid Cron evaluation")
            return
        }
        XCTAssertEqual(eval.nextRuns.count, 5)
        XCTAssertTrue(eval.descriptionZH.contains("15"))
        XCTAssertTrue(eval.descriptionEN.contains("15"))
        for idx in 1..<eval.nextRuns.count {
            let delta = eval.nextRuns[idx].date.timeIntervalSince(eval.nextRuns[idx - 1].date)
            XCTAssertEqual(delta, 900, accuracy: 0.5)
        }

        // Weekday Cron & macro
        if case .success(let weekdayEval) = ToolboxTimestampCronService.evaluateCron("30 9 * * 1-5", count: 5, after: ref, timeZone: utc) {
            XCTAssertEqual(weekdayEval.nextRuns.count, 5)
        } else {
            XCTFail("Expected weekday Cron to succeed")
        }

        if case .failure(.invalidFieldCount) = ToolboxTimestampCronService.evaluateCron("* * *") {
            // expected
        } else {
            XCTFail("Expected invalidFieldCount for 3-field Cron")
        }
    }

    // MARK: - TBX-P2-03: Streaming Checksums & CSPRNG (UUID v7 / Password / Tokens)

    func testStreamingFileHashChecksumsAndCSPRNGUUIDv7Password() throws {
        let dir = try makeTempDir()
        let payload = Data(repeating: 0x57, count: 65_536) + Data("WeavePivot-Checksum-Test".utf8)
        let fileURL = dir.appendingPathComponent("sample.bin")
        try payload.write(to: fileURL)

        let memDigests = ToolboxHashAndRandomService.hash(data: payload, sourceLabel: "mem")
        let fileDigests = try ToolboxHashAndRandomService.hash(fileURL: fileURL)

        XCTAssertEqual(fileDigests.byteCount, Int64(payload.count))
        XCTAssertEqual(fileDigests.sha256, memDigests.sha256)
        XCTAssertEqual(fileDigests.sha512, memDigests.sha512)
        XCTAssertEqual(fileDigests.sha384, memDigests.sha384)
        XCTAssertEqual(fileDigests.sha1, memDigests.sha1)
        XCTAssertEqual(fileDigests.md5, memDigests.md5)

        XCTAssertEqual(
            ToolboxHashAndRandomService.match(expected: fileDigests.sha256.uppercased(), against: fileDigests),
            .sha256
        )
        XCTAssertNil(ToolboxHashAndRandomService.match(expected: "deadbeef", against: fileDigests))

        // UUID v7 RFC 9562 layout checks
        let u7a = ToolboxHashAndRandomService.generateUUIDv7(date: Date(timeIntervalSince1970: 1_700_000_000))
        let u7b = ToolboxHashAndRandomService.generateUUIDv7(date: Date(timeIntervalSince1970: 1_700_000_100))
        XCTAssertEqual(u7a.count, 36)
        let parts = u7a.split(separator: "-")
        XCTAssertEqual(parts.count, 5)
        XCTAssertTrue(parts[2].hasPrefix("7"))
        XCTAssertTrue(["8", "9", "a", "b"].contains(String(parts[3].prefix(1))))
        XCTAssertLessThan(u7a, u7b)

        // Password generator options
        let opts = ToolboxPasswordOptions(
            length: 24,
            includeUppercase: true,
            includeLowercase: true,
            includeDigits: true,
            includeSymbols: true,
            excludeAmbiguous: true
        )
        let pw = ToolboxHashAndRandomService.generatePassword(options: opts)
        XCTAssertEqual(pw.value.count, 24)
        XCTAssertGreaterThan(pw.entropyBits, 120)
        XCTAssertFalse(pw.value.contains("0"))
        XCTAssertFalse(pw.value.contains("O"))
        XCTAssertFalse(pw.value.contains("l"))

        let hexTok = ToolboxHashAndRandomService.generateToken(byteCount: 32, base64URL: false)
        XCTAssertEqual(hexTok.count, 64)
        let b64Tok = ToolboxHashAndRandomService.generateToken(byteCount: 32, base64URL: true)
        XCTAssertFalse(b64Tok.contains("+"))
        XCTAssertFalse(b64Tok.contains("/"))
        XCTAssertFalse(b64Tok.contains("="))
    }

    // MARK: - TBX-P2-04: Regex Lab

    func testRegexLabCaptureGroupsReplacementAndInvalidError() {
        let res = ToolboxRegexLabService.evaluate(
            pattern: #"([a-z]+)@([a-z]+\.[a-z]+)"#,
            text: "a: alice@example.com, b: bob@weave.org",
            replacement: "$1@[MASKED]"
        )
        XCTAssertTrue(res.isValid)
        XCTAssertEqual(res.totalMatchCount, 2)
        XCTAssertEqual(res.matches[0].groups.count, 2)
        XCTAssertEqual(res.matches[0].groups[0].value, "alice")
        XCTAssertEqual(res.matches[0].groups[1].value, "example.com")
        XCTAssertEqual(res.replacedText, "a: alice@[MASKED], b: bob@[MASKED]")

        let invalid = ToolboxRegexLabService.evaluate(pattern: "[unclosed", text: "abc")
        XCTAssertFalse(invalid.isValid)
        XCTAssertNotNil(invalid.errorMessage)
    }

    // MARK: - TBX-P2-05: Safe Batch File Rename & Reversible Undo

    func testBatchRenamePreviewConflictDetectionSafeExportAndTwoPhaseUndo() throws {
        let dir = try makeTempDir()
        let srcDir = dir.appendingPathComponent("src", isDirectory: true)
        let exportDir = dir.appendingPathComponent("export", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)

        let f1 = srcDir.appendingPathComponent("Draft Photo A.txt")
        let f2 = srcDir.appendingPathComponent("Draft Photo B.txt")
        try Data("one".utf8).write(to: f1)
        try Data("two".utf8).write(to: f2)

        // 1. Conflict detection when replacing all names to identical stem
        var conflictRule = ToolboxBatchRenameRule()
        conflictRule.findText = ".*"
        conflictRule.replaceText = "same"
        conflictRule.useRegex = true
        let conflictPreview = ToolboxBatchRenameService.preview(urls: [f1, f2], rule: conflictRule)
        XCTAssertEqual(conflictPreview.conflictCount, 2)
        XCTAssertFalse(conflictPreview.canApply)

        // 2. Clean sequenced snake_case rename preview + non-destructive copy export
        var rule = ToolboxBatchRenameRule()
        rule.findText = "Draft "
        rule.replaceText = ""
        rule.caseMode = .snakeCase
        rule.sequenceEnabled = true
        rule.sequenceStart = 1
        rule.sequencePadding = 2
        let preview = ToolboxBatchRenameService.preview(urls: [f1, f2], rule: rule)
        XCTAssertTrue(preview.canApply)
        XCTAssertEqual(preview.items.map(\.proposedName), ["photo_a_01.txt", "photo_b_02.txt"])

        let exported = try ToolboxBatchRenameService.exportRenamedCopies(items: preview.items, to: exportDir)
        XCTAssertEqual(exported.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f1.path)) // original untouched!
        XCTAssertTrue(FileManager.default.fileExists(atPath: exportDir.appendingPathComponent("photo_a_01.txt").path))

        // 3. Explicit reversible in-place rename + one-click undo
        let undoBatch = try ToolboxBatchRenameService.applyInPlaceRename(items: preview.items)
        XCTAssertEqual(undoBatch.entries.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f1.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: srcDir.appendingPathComponent("photo_a_01.txt").path))

        let restoredCount = try ToolboxBatchRenameService.undoInPlaceRename(undoBatch)
        XCTAssertEqual(restoredCount, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f1.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: f2.path))
    }

    // MARK: - TBX-P2-06: EXIF / GPS Inspector & Scrubber (Orientation 6 Normalization)

    func testEXIFInspectorDetectsGPSAndScrubberStripsGPSWhileNormalizingOrientation6() throws {
        // Synthesize a 40x20 JPEG carrying GPS + TIFF + EXIF + Orientation = 6 (90 deg CW portrait)
        let png = try makeSolidPNGData(width: 40, height: 20)
        let src = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let cg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))

        let jpegWithMeta = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(
            jpegWithMeta as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ))
        let meta: [CFString: Any] = [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 31.2304,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 121.4737,
                kCGImagePropertyGPSLongitudeRef: "E",
                kCGImagePropertyGPSAltitude: 12.0
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Apple",
                kCGImagePropertyTIFFModel: "iPhone Test",
                kCGImagePropertyTIFFSoftware: "WeavePivotFixture"
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:12:02 09:30:00"
            ]
        ]
        CGImageDestinationAddImage(dest, cg, meta as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let inspected = ToolboxEXIFService.inspect(data: jpegWithMeta as Data, filename: "vacation.jpg")
        XCTAssertTrue(inspected.hasGPS)
        XCTAssertNotNil(inspected.gpsCoordinateText)
        XCTAssertTrue(inspected.cameraSummary?.contains("iPhone Test") == true)
        XCTAssertGreaterThan(inspected.sensitiveEntryCount, 3)

        let scrubbed = try ToolboxEXIFService.scrub(inspection: inspected)
        XCTAssertTrue(scrubbed.gpsRemoved)
        XCTAssertGreaterThan(scrubbed.removedEntryCount, 3)
        // Orientation 6 swaps 40x20 -> 20x40 upright pixels!
        XCTAssertEqual(scrubbed.pixelWidth, 20)
        XCTAssertEqual(scrubbed.pixelHeight, 40)

        let rechecked = ToolboxEXIFService.inspect(data: scrubbed.outputData, filename: scrubbed.outputFilename)
        XCTAssertFalse(rechecked.hasGPS)
        XCTAssertNil(rechecked.gpsCoordinateText)
        XCTAssertNil(rechecked.cameraSummary)

        // Confirm normalized upright image is NOT all-black (proves Orientation-6 CG transform matrix landed in bounds)
        let outCG = try XCTUnwrap(ToolboxImageStudioService.decodeCGImage(from: scrubbed.outputData))
        let probeCtx = try XCTUnwrap(CGContext(
            data: nil,
            width: outCG.width,
            height: outCG.height,
            bitsPerComponent: 8,
            bytesPerRow: outCG.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        probeCtx.draw(outCG, in: CGRect(x: 0, y: 0, width: outCG.width, height: outCG.height))
        let buf = try XCTUnwrap(probeCtx.data).assumingMemoryBound(to: UInt8.self)
        var nonBlackPixels = 0
        for p in 0..<(outCG.width * outCG.height) {
            if buf[p * 4] > 20 || buf[p * 4 + 1] > 20 || buf[p * 4 + 2] > 20 {
                nonBlackPixels += 1
            }
        }
        XCTAssertEqual(nonBlackPixels, outCG.width * outCG.height)
    }

    // MARK: - TBX-P3-01: AVFoundation Media Transcode (MP4 / GIF / M4A)

    func testMediaTranscodeSynthesizedVideoToMP4GIFAndM4AAudio() async throws {
        let dir = try makeTempDir()
        let movURL = dir.appendingPathComponent("fixture.mov")
        try await writeSyntheticVideoWithAudio(to: movURL, width: 160, height: 120, frameCount: 12, fps: 12)

        let info = try await ToolboxMediaTranscodeService.inspect(url: movURL)
        XCTAssertTrue(info.hasVideo)
        XCTAssertTrue(info.hasAudio)
        XCTAssertEqual(info.pixelWidth, 160)
        XCTAssertEqual(info.pixelHeight, 120)
        XCTAssertGreaterThanOrEqual(info.durationSeconds, 0.7)

        // 1. MP4 transcode with mute audio + trim
        let mp4URL = dir.appendingPathComponent("out-muted.mp4")
        let mp4Res = try await ToolboxMediaTranscodeService.transcodeToMP4(
            sourceURL: movURL,
            outputURL: mp4URL,
            preset: .medium,
            trimStartSeconds: 0.0,
            trimEndSeconds: 0.6,
            muteAudio: true
        )
        XCTAssertGreaterThan(mp4Res.outputByteCount, 0)
        let mp4Info = try await ToolboxMediaTranscodeService.inspect(url: mp4URL)
        XCTAssertTrue(mp4Info.hasVideo)
        XCTAssertFalse(mp4Info.hasAudio)

        // 2. Video to animated GIF
        let gifRes = try await ToolboxMediaTranscodeService.exportGIF(
            sourceURL: movURL,
            trimStartSeconds: 0.0,
            trimEndSeconds: 0.7,
            fps: 6,
            maxWidth: 160
        )
        XCTAssertGreaterThanOrEqual(gifRes.frameCount, 2)
        let gifHeader = String(decoding: gifRes.data.prefix(6), as: UTF8.self)
        XCTAssertTrue(gifHeader == "GIF89a" || gifHeader == "GIF87a", "Unexpected GIF header: \(gifHeader)")
        let gifSrc = try XCTUnwrap(CGImageSourceCreateWithData(gifRes.data as CFData, nil))
        XCTAssertGreaterThanOrEqual(CGImageSourceGetCount(gifSrc), 2)
        let gifProps = (CGImageSourceCopyProperties(gifSrc, nil) as? [String: Any])?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
        XCTAssertEqual((gifProps?[kCGImagePropertyGIFLoopCount as String] as? NSNumber)?.intValue, 0)

        // 3. Extract M4A audio track
        let m4aURL = dir.appendingPathComponent("audio.m4a")
        let m4aRes = try await ToolboxMediaTranscodeService.extractM4AAudio(
            sourceURL: movURL,
            outputURL: m4aURL,
            trimStartSeconds: 0.0,
            trimEndSeconds: 0.6
        )
        XCTAssertGreaterThan(m4aRes.outputByteCount, 0)
        let m4aInfo = try await ToolboxMediaTranscodeService.inspect(url: m4aURL)
        XCTAssertTrue(m4aInfo.hasAudio)
        XCTAssertFalse(m4aInfo.hasVideo)
    }

    private enum MediaFixtureError: Error {
        case writerFailed(operation: String, underlying: (any Error)?)
        case writerInputTimedOut(mediaType: String)
    }

    private func waitForFixtureInput(
        _ input: AVAssetWriterInput,
        writer: AVAssetWriter,
        deadline: ContinuousClock.Instant
    ) async throws {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else {
                throw MediaFixtureError.writerFailed(operation: "prepare \(input.mediaType.rawValue) input", underlying: writer.error)
            }
            guard ContinuousClock.now < deadline else {
                throw MediaFixtureError.writerInputTimedOut(mediaType: input.mediaType.rawValue)
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func writeSyntheticVideoWithAudio(
        to url: URL,
        width: Int,
        height: Int,
        frameCount: Int,
        fps: Int32
    ) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoEncoderSpecificationKey: [
                kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder as String: false
            ]
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        writer.add(videoInput)

        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000
        ]
        let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        audioInput.expectsMediaDataInRealTime = false
        writer.add(audioInput)

        guard writer.startWriting() else {
            throw MediaFixtureError.writerFailed(operation: "start", underlying: writer.error)
        }
        defer {
            if writer.status == .writing { writer.cancelWriting() }
        }
        writer.startSession(atSourceTime: .zero)
        let inputDeadline = ContinuousClock.now.advanced(by: .seconds(10))

        for i in 0..<frameCount {
            try await waitForFixtureInput(videoInput, writer: writer, deadline: inputDeadline)
            var pixelBuffer: CVPixelBuffer?
            CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary,
                &pixelBuffer
            )
            let pb = try XCTUnwrap(pixelBuffer)
            CVPixelBufferLockBaseAddress(pb, [])
            if let base = CVPixelBufferGetBaseAddress(pb),
               let ctx = CGContext(
                   data: base,
                   width: width,
                   height: height,
                   bitsPerComponent: 8,
                   bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                   space: CGColorSpaceCreateDeviceRGB(),
                   bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
               ) {
                let t = CGFloat(i) / CGFloat(max(1, frameCount - 1))
                ctx.setFillColor(red: 0.1 + 0.7 * t, green: 0.65, blue: 0.55 - 0.3 * t, alpha: 1.0)
                ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            let pts = CMTime(value: CMTimeValue(i), timescale: fps)
            guard adaptor.append(pb, withPresentationTime: pts) else {
                throw MediaFixtureError.writerFailed(operation: "append video frame \(i)", underlying: writer.error)
            }
        }
        videoInput.markAsFinished()

        // Append 1.0 second of 440Hz PCM audio so AVAssetWriter encodes a valid AAC track
        let sampleRate = 44_100
        let totalSamples = sampleRate
        var asbd = AudioStreamBasicDescription(
            mSampleRate: Double(sampleRate),
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2,
            mFramesPerPacket: 1,
            mBytesPerFrame: 2,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 16,
            mReserved: 0
        )
        var formatDesc: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDesc
        )
        let audioFormat = try XCTUnwrap(formatDesc)
        var pcm = [Int16](repeating: 0, count: totalSamples)
        for i in 0..<totalSamples {
            let sample = sin(2.0 * .pi * 440.0 * Double(i) / Double(sampleRate))
            pcm[i] = Int16(sample * 8000.0)
        }
        let dataSize = pcm.count * MemoryLayout<Int16>.size
        var blockBuffer: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: dataSize,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: dataSize,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        let bb = try XCTUnwrap(blockBuffer)
        pcm.withUnsafeBytes { rawBuf in
            if let ptr = rawBuf.baseAddress {
                CMBlockBufferReplaceDataBytes(with: ptr, blockBuffer: bb, offsetIntoDestination: 0, dataLength: dataSize)
            }
        }
        var sampleBuffer: CMSampleBuffer?
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(sampleRate)),
            presentationTimeStamp: .zero,
            decodeTimeStamp: .invalid
        )
        CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: bb,
            formatDescription: audioFormat,
            sampleCount: totalSamples,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 0,
            sampleSizeArray: nil,
            sampleBufferOut: &sampleBuffer
        )
        let sb = try XCTUnwrap(sampleBuffer)
        try await waitForFixtureInput(audioInput, writer: writer, deadline: inputDeadline)
        guard audioInput.append(sb) else {
            throw MediaFixtureError.writerFailed(operation: "append audio", underlying: writer.error)
        }
        audioInput.markAsFinished()

        await writer.finishWriting()
        guard writer.status == .completed else {
            throw MediaFixtureError.writerFailed(operation: "finish", underlying: writer.error)
        }
    }

    // MARK: - TBX-P3-02: Pure-Swift Binary .icns / .ico / @1x-@3x Slicer

    func testIconSlicerBuildsValidBinaryICNSICOWebFaviconMultiScaleAndZip() throws {
        let dir = try makeTempDir()
        let srcPNG = try makeSolidPNGData(width: 512, height: 512)

        // 1. macOS .icns + .appiconset
        let macPack = try ToolboxIconSlicerService.generatePack(
            from: srcPNG,
            options: ToolboxIconSliceOptions(packKind: .macOSIcns, baseName: "CeladonApp", applyMacOSSquircle: true)
        )
        let icnsFile = try XCTUnwrap(macPack.files.first { $0.relativePath == "CeladonApp.icns" })
        XCTAssertEqual(String(decoding: icnsFile.data.prefix(4), as: UTF8.self), "icns")
        let icnsLen = icnsFile.data[4..<8].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        XCTAssertEqual(Int(icnsLen), icnsFile.data.count)
        let icnsSource = try XCTUnwrap(CGImageSourceCreateWithData(icnsFile.data as CFData, nil))
        XCTAssertGreaterThanOrEqual(CGImageSourceGetCount(icnsSource), 4)
        XCTAssertTrue(macPack.files.contains { $0.relativePath == "CeladonApp.appiconset/Contents.json" })

        // 2. Multi-scale @1x/@2x/@3x
        let scalePack = try ToolboxIconSlicerService.generatePack(
            from: srcPNG,
            options: ToolboxIconSliceOptions(packKind: .multiScale, baseName: "ToolbarBadge", base1xPointSize: 32)
        )
        XCTAssertEqual(scalePack.files.first(where: { $0.relativePath.hasSuffix("ToolbarBadge.png") })?.pixelWidth, 32)
        XCTAssertEqual(scalePack.files.first(where: { $0.relativePath.hasSuffix("ToolbarBadge@2x.png") })?.pixelWidth, 64)
        XCTAssertEqual(scalePack.files.first(where: { $0.relativePath.hasSuffix("ToolbarBadge@3x.png") })?.pixelWidth, 96)

        // 3. Web Favicon + binary .ico + ZIP export
        let webPack = try ToolboxIconSlicerService.generatePack(
            from: srcPNG,
            options: ToolboxIconSliceOptions(packKind: .webFavicon, baseName: "WeaveSite")
        )
        let icoFile = try XCTUnwrap(webPack.files.first { $0.relativePath == "favicon.ico" })
        XCTAssertEqual(Array(icoFile.data.prefix(6)), [0, 0, 1, 0, 3, 0])
        let icoSource = try XCTUnwrap(CGImageSourceCreateWithData(icoFile.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(icoSource), 3)
        XCTAssertNotNil(webPack.htmlSnippet)

        let zipURL = dir.appendingPathComponent("favicon-pack.zip")
        try ToolboxIconSlicerService.exportPackAsZip(webPack, to: zipURL)
        let report = try SafeZipArchiveService().inspect(fileURL: zipURL)
        XCTAssertEqual(report.entries.count, webPack.files.count)

        // 4. Folder writePack must never overwrite an existing user file.
        let packDir = dir.appendingPathComponent("pack-non-overwrite", isDirectory: true)
        try FileManager.default.createDirectory(at: packDir, withIntermediateDirectories: true)
        let existingSentinel = packDir.appendingPathComponent("ToolbarBadge.png")
        let sentinelBytes = Data("user-original-file".utf8)
        try sentinelBytes.write(to: existingSentinel, options: .atomic)
        let writtenURLs = try ToolboxIconSlicerService.writePack(scalePack, toFolder: packDir)
        XCTAssertEqual(writtenURLs.count, scalePack.files.count)
        XCTAssertEqual(try Data(contentsOf: existingSentinel), sentinelBytes)
        XCTAssertTrue(writtenURLs.contains { $0.lastPathComponent != "ToolbarBadge.png" && $0.lastPathComponent.hasPrefix("ToolbarBadge") })
    }

    // MARK: - Smart Clipboard Recommendations + Mist Mode Guard

    func testPhase23ClipboardRecommendationsAndMistZeroLeak() {
        let tsRec = ToolboxContextRecommender.recommend(clipboardText: "1733123456", mistEnabled: false)
        XCTAssertEqual(tsRec?.toolID, .timestampCron)

        let cronRec = ToolboxContextRecommender.recommend(clipboardText: "*/10 * * * *", mistEnabled: false)
        XCTAssertEqual(cronRec?.toolID, .timestampCron)

        let shaRec = ToolboxContextRecommender.recommend(
            clipboardText: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            mistEnabled: false
        )
        XCTAssertEqual(shaRec?.toolID, .hashRandom)

        let mediaRec = ToolboxContextRecommender.recommend(
            clipboardText: nil,
            fileURL: URL(fileURLWithPath: "/tmp/demo.mov"),
            mistEnabled: false
        )
        XCTAssertEqual(mediaRec?.toolID, .mediaTranscode)

        // Mist Shield strictly suppresses all recommendations
        XCTAssertNil(ToolboxContextRecommender.recommend(clipboardText: "1733123456", mistEnabled: true))
        XCTAssertNil(ToolboxContextRecommender.recommend(clipboardText: "*/10 * * * *", mistEnabled: true))
    }

    // MARK: - Offscreen UI Rendering Proofs (20-Tool Overview + All 8 Phase 2 & 3 Workbenches)

    @MainActor
    func testPhase23OverviewAndAllEightNewWorkbenchesRenderLightDarkAndOpaque() async throws {
        _ = NSApplication.shared
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let engine = TaskEngine()
        let store = ArchiveConvertStore(repository: repo, taskEngine: engine, persistsFavorites: false)

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let zhTable = try TestResourceCatalogLoader.loadLanguageTable("zh-Hans", repoRoot: repoRoot)
        let localize: (String) -> String = { key in zhTable[key] ?? key }

        // Seed realistic states so screenshots verify real content density
        store.diffLeftText = "name: WeavePivot\nversion: 1.0\ntools: 12"
        store.diffRightText = "name: WeavePivot\nversion: 2.0\ntools: 20\noffline: true"
        store.setTimestampNow(isChinese: true)
        store.evaluateCron(isChinese: true)
        store.hashInputText = "WeavePivot Offline Toolbox"
        store.computeTextHashes()
        store.regenerateRandomSecrets()
        store.regexTestText = "owner: dev@weavepivot.local, ops: alerts@example.com"
        let samplePNG = try makeSolidPNGData(width: 256, height: 256)
        store.iconSourceEntry = ToolboxImageEntry(name: "CeladonIcon.png", data: samplePNG, pixelWidth: 256, pixelHeight: 256)
        await store.regenerateIconPack()

        let bridge = ToolboxHostBridge(
            clipboardSuggestion: {
                ToolboxClipboardSuggestion(toolID: .timestampCron, reasonKey: "toolbox.suggest.timestamp", textPayload: "1733123456")
            }
        )

        func renderProof<V: View>(_ content: V, scheme: ColorScheme, opaque: Bool, filename: String?) throws -> CGImage {
            let root = ZStack {
                JadeWallpaper()
                content.padding(10)
            }
            .frame(width: 1220, height: 820)
            .environment(\.colorScheme, scheme)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.jadeForceOpaqueFallback, opaque)

            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(x: 0, y: 0, width: 1220, height: 820)
            hosting.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            hosting.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            let cg = try XCTUnwrap(rep.cgImage)
            if let filename,
               let proofDir = ProcessInfo.processInfo.environment["TOOLBOX_P23_PROOF_DIR"],
               !proofDir.isEmpty {
                let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                let data = try XCTUnwrap(CaptureFlowImageService.encodePNG(cg))
                try data.write(to: dirURL.appendingPathComponent(filename), options: .atomic)
            }
            return cg
        }

        // 1. 20-Tool Overview in Light / Dark / Dark Opaque
        for (label, scheme, opaque) in [("p23-overview-light", ColorScheme.light, false),
                                         ("p23-overview-dark", .dark, false),
                                         ("p23-overview-opaque", .dark, true)] {
            let cg = try renderProof(
                ToolboxHubView(store: store, bridge: bridge, localize: localize),
                scheme: scheme,
                opaque: opaque,
                filename: "\(label).png"
            )
            XCTAssertGreaterThanOrEqual(cg.width, 1220)
            XCTAssertGreaterThanOrEqual(cg.height, 820)
        }

        // 2. All 8 new Phase 2 & Phase 3 Focused Workbenches
        let newTools: [ToolboxToolID] = [
            .textDiff, .timestampCron, .hashRandom, .regexLab,
            .batchRename, .exifScrubber, .mediaTranscode, .iconSlicer
        ]
        for tool in newTools {
            store.openTool(tool)
            let cg = try renderProof(
                ToolboxHubView(store: store, bridge: bridge, localize: localize),
                scheme: .light,
                opaque: false,
                filename: "p23-wb-\(tool.rawValue).png"
            )
            XCTAssertGreaterThanOrEqual(cg.width, 1220)
            XCTAssertGreaterThanOrEqual(cg.height, 820)
        }

        store.returnToOverview()
        XCTAssertNil(store.activeTool)
    }
}
