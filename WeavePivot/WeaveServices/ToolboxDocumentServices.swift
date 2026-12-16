import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - Byte Count Formatter (Decoupled from ClipboardPlugin · BKD-03)

public enum ToolboxByteFormatter {
    public static func format(_ byteCount: Int64) -> String {
        let clamped = max(0, byteCount)
        if clamped < 1024 {
            return "\(clamped) B"
        }
        let kb = Double(clamped) / 1024.0
        if kb < 1024.0 {
            return String(format: "%.1f KB", kb)
        }
        let mb = kb / 1024.0
        if mb < 1024.0 {
            return String(format: "%.2f MB", mb)
        }
        let gb = mb / 1024.0
        return String(format: "%.2f GB", gb)
    }
}

// MARK: - PDF Toolbox Service (`TBX-P1-01`)

public struct ToolboxPDFPageItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sourceURL: URL
    public let sourceName: String
    /// Zero-based index inside `sourceURL`.
    public let pageIndex: Int
    /// Cumulative clockwise rotation in degrees (`0`, `90`, `180`, `270`).
    public var rotationDegrees: Int
    public let widthPoints: CGFloat
    public let heightPoints: CGFloat
    public let thumbnailPNG: Data?

    public init(
        id: UUID = UUID(),
        sourceURL: URL,
        sourceName: String,
        pageIndex: Int,
        rotationDegrees: Int = 0,
        widthPoints: CGFloat,
        heightPoints: CGFloat,
        thumbnailPNG: Data? = nil
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.sourceName = sourceName
        self.pageIndex = pageIndex
        self.rotationDegrees = ((rotationDegrees % 360) + 360) % 360
        self.widthPoints = widthPoints
        self.heightPoints = heightPoints
        self.thumbnailPNG = thumbnailPNG
    }

    public mutating func rotateClockwise() {
        rotationDegrees = (rotationDegrees + 90) % 360
    }
}

public enum ToolboxPDFError: Error, Equatable, LocalizedError, Sendable {
    case unreadableDocument(String)
    case emptyPageSelection
    case invalidPageRange
    case exportFailed

    public var errorDescription: String? {
        switch self {
        case .unreadableDocument(let name): "Unable to open PDF document: \(name)"
        case .emptyPageSelection: "No PDF pages selected."
        case .invalidPageRange: "Invalid page range specification."
        case .exportFailed: "Failed to build output PDF."
        }
    }
}

public struct ToolboxPDFSplitOutput: Sendable, Equatable {
    public let suggestedFilename: String
    public let pageRangeLabel: String
    public let data: Data
}

public struct ToolboxPDFRenderedPage: Sendable, Equatable {
    public let pageNumber: Int
    public let suggestedFilename: String
    public let data: Data
    public let format: ImageOutputFormat
    public let pixelWidth: Int
    public let pixelHeight: Int
}

/// 100% offline PDF merge, page reorder/rotate/delete, split, raster compression, and PDF <-> Image engine (`TBX-P1-01`).
public enum ToolboxPDFService {
    /// Reads only the PDF page count metadata without rendering any page thumbnails.
    public static func pageCount(of url: URL) -> Int? {
        guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url),
              let doc = PDFDocument(url: safeURL),
              doc.pageCount > 0 else {
            return nil
        }
        return doc.pageCount
    }

    public static func inspectPages(
        from url: URL,
        thumbnailMaxDimension: CGFloat = 200
    ) throws -> [ToolboxPDFPageItem] {
        guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url),
              let doc = PDFDocument(url: safeURL),
              doc.pageCount > 0 else {
            throw ToolboxPDFError.unreadableDocument(url.lastPathComponent)
        }
        var items: [ToolboxPDFPageItem] = []
        items.reserveCapacity(doc.pageCount)
        for index in 0..<doc.pageCount {
            try Task.checkCancellation()
            guard let page = doc.page(at: index) else { continue }
            let box = page.bounds(for: .mediaBox)
            let thumb = renderThumbnailPNG(for: page, maxDimension: thumbnailMaxDimension)
            items.append(
                ToolboxPDFPageItem(
                    sourceURL: safeURL,
                    sourceName: safeURL.lastPathComponent,
                    pageIndex: index,
                    rotationDegrees: page.rotation,
                    widthPoints: max(1, box.width),
                    heightPoints: max(1, box.height),
                    thumbnailPNG: thumb
                )
            )
        }
        return items
    }

    /// Parses 1-based page range specs such as `"1-3, 5, 7-9"` into validated ranges within `1...pageCount`.
    public static func parsePageRanges(_ rawSpec: String, pageCount: Int) -> [ClosedRange<Int>] {
        guard pageCount > 0 else { return [] }
        let normalized = rawSpec
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "；", with: ",")
            .replacingOccurrences(of: ";", with: ",")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "–", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }

        var ranges: [ClosedRange<Int>] = []
        for token in normalized.split(separator: ",") {
            let piece = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !piece.isEmpty else { continue }
            if piece.contains("-") {
                let bounds = piece.split(separator: "-", maxSplits: 1).map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                guard bounds.count == 2,
                      let start = Int(bounds[0]),
                      let end = Int(bounds[1]),
                      start >= 1, end >= start else {
                    return []
                }
                let clampedStart = min(pageCount, start)
                let clampedEnd = min(pageCount, end)
                if clampedStart <= clampedEnd {
                    ranges.append(clampedStart...clampedEnd)
                }
            } else if let single = Int(piece), single >= 1, single <= pageCount {
                ranges.append(single...single)
            } else {
                return []
            }
        }
        return ranges
    }

    /// Merges & organizes pages (preserving order and rotations). When `compressDPI` is specified,
    /// rasterizes pages to JPEG-backed PDF pages to shrink bloated scanned documents.
    public static func mergeAndOrganize(
        pages: [ToolboxPDFPageItem],
        compressDPI: CGFloat? = nil,
        jpegQuality: Double = 0.72,
        title: String = "WeavePivot-Merged"
    ) throws -> Data {
        guard !pages.isEmpty else { throw ToolboxPDFError.emptyPageSelection }
        var loadedDocs: [URL: PDFDocument] = [:]
        for page in pages where loadedDocs[page.sourceURL] == nil {
            guard let doc = PDFDocument(url: page.sourceURL) else {
                throw ToolboxPDFError.unreadableDocument(page.sourceName)
            }
            loadedDocs[page.sourceURL] = doc
        }

        if let dpi = compressDPI {
            return try buildRasterCompressedPDF(
                pages: pages,
                loadedDocs: loadedDocs,
                dpi: max(72, min(216, dpi)),
                jpegQuality: min(0.95, max(0.35, jpegQuality)),
                title: title
            )
        }

        let output = PDFDocument()
        for (insertIdx, item) in pages.enumerated() {
            try Task.checkCancellation()
            guard let sourceDoc = loadedDocs[item.sourceURL],
                  let originalPage = sourceDoc.page(at: item.pageIndex),
                  let copied = originalPage.copy() as? PDFPage else {
                continue
            }
            copied.rotation = item.rotationDegrees
            output.insert(copied, at: insertIdx)
        }
        guard output.pageCount > 0, let data = output.dataRepresentation() else {
            throw ToolboxPDFError.exportFailed
        }
        return data
    }

    /// Splits a PDF into one output document per 1-based page range.
    public static func split(
        url: URL,
        ranges: [ClosedRange<Int>]
    ) throws -> [ToolboxPDFSplitOutput] {
        guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url),
              let doc = PDFDocument(url: safeURL),
              doc.pageCount > 0 else {
            throw ToolboxPDFError.unreadableDocument(url.lastPathComponent)
        }
        guard !ranges.isEmpty else { throw ToolboxPDFError.invalidPageRange }
        let stem = safeURL.deletingPathExtension().lastPathComponent
        var outputs: [ToolboxPDFSplitOutput] = []

        for range in ranges {
            try Task.checkCancellation()
            let lower = max(1, range.lowerBound)
            let upper = min(doc.pageCount, range.upperBound)
            guard lower <= upper else { continue }
            let part = PDFDocument()
            var insertIdx = 0
            for oneBased in lower...upper {
                if let page = doc.page(at: oneBased - 1)?.copy() as? PDFPage {
                    part.insert(page, at: insertIdx)
                    insertIdx += 1
                }
            }
            guard part.pageCount > 0, let data = part.dataRepresentation() else {
                throw ToolboxPDFError.exportFailed
            }
            let label = lower == upper ? "p\(lower)" : "p\(lower)-\(upper)"
            outputs.append(
                ToolboxPDFSplitOutput(
                    suggestedFilename: "\(stem)_\(label).pdf",
                    pageRangeLabel: label,
                    data: data
                )
            )
        }
        guard !outputs.isEmpty else { throw ToolboxPDFError.invalidPageRange }
        return outputs
    }

    /// Renders selected (or all) PDF pages to crisp PNG/JPEG/HEIC/TIFF images.
    public static func renderPagesAsImages(
        url: URL,
        zeroBasedPageIndices: [Int]? = nil,
        format: ImageOutputFormat = .png,
        dpi: CGFloat = 144,
        quality: Double = 0.88
    ) throws -> [ToolboxPDFRenderedPage] {
        guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(url),
              let doc = PDFDocument(url: safeURL),
              doc.pageCount > 0 else {
            throw ToolboxPDFError.unreadableDocument(url.lastPathComponent)
        }
        let targetIndices = (zeroBasedPageIndices ?? Array(0..<doc.pageCount))
            .filter { $0 >= 0 && $0 < doc.pageCount }
        guard !targetIndices.isEmpty else { throw ToolboxPDFError.emptyPageSelection }

        let stem = safeURL.deletingPathExtension().lastPathComponent
        let scale = max(1.0, min(4.0, dpi / 72.0))
        let maxTotalRenderedBytes = 160 * 1024 * 1024
        var totalRenderedBytes = 0
        var results: [ToolboxPDFRenderedPage] = []

        for idx in targetIndices {
            try Task.checkCancellation()
            let renderedPage: ToolboxPDFRenderedPage? = try autoreleasepool {
                guard let page = doc.page(at: idx),
                      let cgImage = renderPageToCGImage(page, scale: scale, maxEdgePixels: 4096) else {
                    return nil
                }
                guard let encoded = ToolboxImageStudioService.encodeImage(cgImage, format: format, quality: quality) else {
                    throw ToolboxPDFError.exportFailed
                }
                let num = idx + 1
                return ToolboxPDFRenderedPage(
                    pageNumber: num,
                    suggestedFilename: String(format: "%@_p%02d.%@", stem, num, format.fileExtension),
                    data: encoded,
                    format: format,
                    pixelWidth: cgImage.width,
                    pixelHeight: cgImage.height
                )
            }
            if let renderedPage {
                totalRenderedBytes += renderedPage.data.count
                guard totalRenderedBytes <= maxTotalRenderedBytes else {
                    throw ToolboxPDFError.exportFailed
                }
                results.append(renderedPage)
            }
        }
        return results
    }

    /// Combines images into a crisp multi-page PDF via shared `CaptureFlowImageService`.
    public static func imagesToPDF(images: [CGImage], title: String = "WeavePivot-Images") -> Data? {
        CaptureFlowImageService.exportMultiPagePDF(images: images, title: title)
    }

    public static func renderPageToCGImage(
        _ page: PDFPage,
        scale: CGFloat,
        maxEdgePixels: Int = 3600
    ) -> CGImage? {
        let box = page.bounds(for: .mediaBox)
        let rot = ((page.rotation % 360) + 360) % 360
        let rotated = (rot == 90 || rot == 270)
        let logicalW = max(1.0, rotated ? box.height : box.width)
        let logicalH = max(1.0, rotated ? box.width : box.height)
        var effectiveScale = scale
        let longest = max(logicalW, logicalH) * effectiveScale
        if longest > CGFloat(maxEdgePixels) {
            effectiveScale = CGFloat(maxEdgePixels) / max(logicalW, logicalH)
        }
        let pxW = max(1, Int((logicalW * effectiveScale).rounded()))
        let pxH = max(1, Int((logicalH * effectiveScale).rounded()))

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: pxW, height: pxH))
        ctx.interpolationQuality = .high
        ctx.saveGState()
        ctx.scaleBy(x: effectiveScale, y: effectiveScale)
        let transform = page.transform(for: .mediaBox)
        ctx.concatenate(transform)
        page.draw(with: .mediaBox, to: ctx)
        ctx.restoreGState()
        return ctx.makeImage()
    }

    private static func renderThumbnailPNG(for page: PDFPage, maxDimension: CGFloat) -> Data? {
        let box = page.bounds(for: .mediaBox)
        let longest = max(1.0, max(box.width, box.height))
        let scale = max(0.1, min(2.0, maxDimension / longest))
        guard let cg = renderPageToCGImage(page, scale: scale, maxEdgePixels: Int(maxDimension)) else { return nil }
        return CaptureFlowImageService.encodePNG(cg)
    }

    private static func buildRasterCompressedPDF(
        pages: [ToolboxPDFPageItem],
        loadedDocs: [URL: PDFDocument],
        dpi: CGFloat,
        jpegQuality: Double,
        title: String
    ) throws -> Data {
        let scale = dpi / 72.0
        let mutableData = NSMutableData()
        guard let consumer = CGDataConsumer(data: mutableData as CFMutableData) else {
            throw ToolboxPDFError.exportFailed
        }
        let info: [CFString: Any] = [
            kCGPDFContextTitle: title,
            kCGPDFContextCreator: "WeavePivot"
        ]
        var initialBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let pdfContext = CGContext(consumer: consumer, mediaBox: &initialBox, info as CFDictionary) else {
            throw ToolboxPDFError.exportFailed
        }

        var writtenPages = 0
        for item in pages {
            try Task.checkCancellation()
            autoreleasepool {
                guard let sourceDoc = loadedDocs[item.sourceURL],
                      let original = sourceDoc.page(at: item.pageIndex),
                      let copy = original.copy() as? PDFPage else { return }
                copy.rotation = item.rotationDegrees
                guard let rendered = renderPageToCGImage(copy, scale: scale, maxEdgePixels: 2800),
                      let jpegData = ToolboxImageStudioService.encodeImage(rendered, format: .jpeg, quality: jpegQuality),
                      let jpegSrc = CGImageSourceCreateWithData(jpegData as CFData, nil),
                      let jpegCG = CGImageSourceCreateImageAtIndex(jpegSrc, 0, nil) else {
                    return
                }
                let rot = ((item.rotationDegrees % 360) + 360) % 360
                let swapped = (rot == 90 || rot == 270)
                let boxW = max(16.0, swapped ? item.heightPoints : item.widthPoints)
                let boxH = max(16.0, swapped ? item.widthPoints : item.heightPoints)
                var pageBox = CGRect(x: 0, y: 0, width: boxW, height: boxH)
                let pageInfo: [CFString: Any] = [
                    kCGPDFContextMediaBox: NSData(bytes: &pageBox, length: MemoryLayout<CGRect>.size)
                ]
                pdfContext.beginPDFPage(pageInfo as CFDictionary)
                pdfContext.draw(jpegCG, in: pageBox)
                pdfContext.endPDFPage()
                writtenPages += 1
            }
        }
        pdfContext.closePDF()
        guard writtenPages > 0 else { throw ToolboxPDFError.exportFailed }
        return mutableData as Data
    }
}

// MARK: - Safe ZIP Packer (`TBX-P1-02`)

public struct ToolboxArchivePackResult: Sendable, Equatable {
    public let data: Data
    public let includedCount: Int
    public let skippedJunkCount: Int
    public let totalSourceBytes: Int64
    public let suggestedFilename: String
}

/// Safe non-destructive ZIP packer with automatic macOS junk stripping (`.DS_Store`, `__MACOSX`, `._*`).
public enum ToolboxArchivePacker {
    public static func isMacJunkName(_ name: String) -> Bool {
        if name == ".DS_Store" || name == "__MACOSX" || name == "Thumbs.db" {
            return true
        }
        return name.hasPrefix("._")
    }

    public static func pack(
        urls: [URL],
        archiveBaseName: String = "WeavePivot-Archive",
        excludeMacJunk: Bool = true,
        policy: ZipSecurityPolicy = .init()
    ) throws -> ToolboxArchivePackResult {
        guard !urls.isEmpty else {
            throw SafeZipError.invalidArchive("empty_pack_input")
        }
        var entries: [ArchiveInputEntry] = []
        var skippedJunk = 0
        var totalSourceBytes: Int64 = 0
        let fm = FileManager.default

        var budget = ZipInputBudget(policy: policy)
        func appendFile(_ url: URL, path: String) throws {
            try budget.checkEntryCount(entries.count + 1)
            let data = try SafeZipArchiveService.readArchiveInput(at: url, budget: budget)
            try budget.add(UInt64(data.count))
            totalSourceBytes += Int64(data.count)
            entries.append(ArchiveInputEntry(relativePath: path, data: data))
        }

        for rawURL in urls {
            try Task.checkCancellation()
            guard case .success(let safeURL) = PathSafetyGuard.validateIncomingFileURL(rawURL, rejectSymlinks: true) else {
                throw SafeZipError.invalidArchive("invalid_pack_input")
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: safeURL.path, isDirectory: &isDir) else {
                throw SafeZipError.invalidArchive("missing_pack_input")
            }
            if excludeMacJunk && isMacJunkName(safeURL.lastPathComponent) {
                skippedJunk += 1
                continue
            }
            if isDir.boolValue {
                let rootName = safeURL.lastPathComponent
                var enumerationFailed = false
                guard let enumerator = fm.enumerator(
                    at: safeURL,
                    includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey],
                    options: [],
                    errorHandler: { _, _ in enumerationFailed = true; return false }
                ) else { throw SafeZipError.invalidArchive("unreadable_pack_directory") }
                let rootPath = safeURL.standardizedFileURL.path
                while let child = enumerator.nextObject() as? URL {
                    try Task.checkCancellation()
                    let name = child.lastPathComponent
                    if excludeMacJunk && isMacJunkName(name) {
                        skippedJunk += 1
                        if (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                            enumerator.skipDescendants()
                        }
                        continue
                    }
                    let vals = try child.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    if vals.isSymbolicLink == true { continue }
                    guard vals.isRegularFile == true else { continue }
                    let childPath = child.standardizedFileURL.path
                    guard childPath.hasPrefix(rootPath + "/") else { continue }
                    let relSuffix = String(childPath.dropFirst(rootPath.count + 1))
                    let relPath = "\(rootName)/\(relSuffix)"
                    try appendFile(child, path: relPath)
                }
                if enumerationFailed { throw SafeZipError.invalidArchive("unreadable_pack_directory") }
            } else {
                try appendFile(safeURL, path: safeURL.lastPathComponent)
            }
        }

        guard !entries.isEmpty else {
            throw SafeZipError.invalidArchive("no_eligible_files")
        }

        let zipped = try SafeZipArchiveService().createArchive(entries: entries, policy: policy)
        let cleanBase = archiveBaseName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let stem = cleanBase.isEmpty ? "WeavePivot-Archive" : cleanBase
        let filename = stem.lowercased().hasSuffix(".zip") ? stem : "\(stem).zip"
        return ToolboxArchivePackResult(
            data: zipped,
            includedCount: entries.count,
            skippedJunkCount: skippedJunk,
            totalSourceBytes: totalSourceBytes,
            suggestedFilename: filename
        )
    }
}

// MARK: - Image Studio Service: Target-Size Compression, Grid Stitch & AI Cutout (`TBX-P1-04`, `TBX-P1-05`, `TBX-P1-06`)

public struct ToolboxImageConvertSummary: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sourceName: String
    public let outputFilename: String
    public let originalBytes: Int64
    public let outputBytes: Int64
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let format: ImageOutputFormat

    public init(
        id: UUID = UUID(),
        sourceName: String,
        outputFilename: String,
        originalBytes: Int64,
        outputBytes: Int64,
        pixelWidth: Int,
        pixelHeight: Int,
        format: ImageOutputFormat
    ) {
        self.id = id
        self.sourceName = sourceName
        self.outputFilename = outputFilename
        self.originalBytes = originalBytes
        self.outputBytes = outputBytes
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.format = format
    }

    /// Negative means file shrank (e.g. `-0.72` = `-72%`).
    public var deltaRatio: Double {
        guard originalBytes > 0 else { return 0 }
        return Double(outputBytes - originalBytes) / Double(originalBytes)
    }
}

public enum ToolboxStitchLayout: String, CaseIterable, Codable, Sendable, Identifiable {
    case vertical
    case horizontal
    case grid2x2
    case grid3x3

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .vertical: "toolbox.stitch.layout.vertical"
        case .horizontal: "toolbox.stitch.layout.horizontal"
        case .grid2x2: "toolbox.stitch.layout.grid2"
        case .grid3x3: "toolbox.stitch.layout.grid3"
        }
    }
}

public enum ToolboxCutoutError: Error, Equatable, LocalizedError, Sendable {
    case noForegroundDetected
    case renderFailed

    public var errorDescription: String? {
        switch self {
        case .noForegroundDetected: "No foreground subject was detected in this image."
        case .renderFailed: "Failed to render cutout image."
        }
    }
}

public enum ToolboxImageStudioService {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])
    public static let maxStitchEdgePixels = 10_000
    public static let maxStitchTotalPixels = 48_000_000

    public static func decodeCGImage(from data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    public static func encodeImage(
        _ image: CGImage,
        format: ImageOutputFormat,
        quality: Double = 0.88
    ) -> Data? {
        let mutable = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutable,
            format.utType.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        var props: [CFString: Any] = [:]
        if format.supportsLossyQuality {
            props[kCGImageDestinationLossyCompressionQuality] = min(1.0, max(0.1, quality))
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutable as Data
    }

    /// Converts an image and optionally iterates quality / scale to stay under `targetMaxBytes`.
    public static func convert(
        imageData: Data,
        sourceName: String,
        options: ImageConversionOptions,
        targetMaxBytes: Int? = nil,
        converter: ImageConversionService = ImageConversionService()
    ) throws -> ConvertedImageOutput {
        var best = try converter.convert(imageData: imageData, sourceName: sourceName, options: options)
        guard let budget = targetMaxBytes, budget > 0, best.data.count > budget else {
            return best
        }

        // Phase 1: Binary search lossy quality when supported by the target format.
        if options.format.supportsLossyQuality {
            var low = 0.15
            var high = options.compressionQuality
            var bestFitting: ConvertedImageOutput?
            for _ in 0..<5 {
                try Task.checkCancellation()
                let mid = (low + high) * 0.5
                var probeOpts = options
                probeOpts.compressionQuality = mid
                let candidate = try converter.convert(imageData: imageData, sourceName: sourceName, options: probeOpts)
                if candidate.data.count <= budget {
                    bestFitting = candidate
                    low = mid
                } else {
                    if candidate.data.count < best.data.count { best = candidate }
                    high = mid
                }
            }
            if let bestFitting {
                return bestFitting
            }
            var floorOpts = options
            floorOpts.compressionQuality = 0.15
            let floorCandidate = try converter.convert(imageData: imageData, sourceName: sourceName, options: floorOpts)
            if floorCandidate.data.count < best.data.count {
                best = floorCandidate
            }
            if best.data.count <= budget {
                return best
            }
        }

        // Phase 2: Progressive dimension downscale when quality alone cannot meet the size cap.
        var currentMaxEdge = max(best.pixelWidth, best.pixelHeight)
        var stepOpts = options
        if options.format.supportsLossyQuality {
            stepOpts.compressionQuality = min(options.compressionQuality, 0.35)
        }
        for _ in 0..<8 {
            try Task.checkCancellation()
            guard best.data.count > budget, currentMaxEdge > 96 else { break }
            let ratio = sqrt(Double(budget) / Double(max(1, best.data.count)))
            let nextEdge = max(96, Int((Double(currentMaxEdge) * min(0.82, max(0.45, ratio))).rounded()))
            guard nextEdge < currentMaxEdge else { break }
            currentMaxEdge = nextEdge
            stepOpts.maxPixelDimension = nextEdge
            let candidate = try converter.convert(imageData: imageData, sourceName: sourceName, options: stepOpts)
            if candidate.data.count < best.data.count {
                best = candidate
            }
        }
        return best
    }

    /// Stitches multiple images vertically, horizontally, or into a 2×2 / 3×3 grid with spacing, corner radius, and optional background.
    public static func stitch(
        images: [CGImage],
        layout: ToolboxStitchLayout,
        spacing: Int = 16,
        cornerRadius: CGFloat = 0,
        backgroundHex: UInt32? = 0xF4F7F6
    ) -> CGImage? {
        guard !images.isEmpty else { return nil }
        if images.count == 1 && cornerRadius <= 0 && backgroundHex == nil {
            return images[0]
        }

        let safeSpacing = max(0, min(160, spacing))
        let safeRadius = max(0, min(80, cornerRadius))

        // Build target cell rects in top-left logical coordinates before applying memory-safety scale.
        var rects: [CGRect] = []
        var rawW: CGFloat = 0
        var rawH: CGFloat = 0

        switch layout {
        case .vertical:
            let targetW = CGFloat(images.map(\.width).max() ?? 1)
            var y: CGFloat = CGFloat(safeSpacing)
            for img in images {
                let w = CGFloat(img.width)
                let h = CGFloat(img.height)
                let x = CGFloat(safeSpacing) + ((targetW - w) * 0.5).rounded()
                rects.append(CGRect(x: x, y: y, width: w, height: h))
                y += h + CGFloat(safeSpacing)
            }
            rawW = targetW + CGFloat(safeSpacing * 2)
            rawH = y

        case .horizontal:
            let targetH = CGFloat(images.map(\.height).max() ?? 1)
            var x: CGFloat = CGFloat(safeSpacing)
            for img in images {
                let w = CGFloat(img.width)
                let h = CGFloat(img.height)
                let y = CGFloat(safeSpacing) + ((targetH - h) * 0.5).rounded()
                rects.append(CGRect(x: x, y: y, width: w, height: h))
                x += w + CGFloat(safeSpacing)
            }
            rawW = x
            rawH = targetH + CGFloat(safeSpacing * 2)

        case .grid2x2, .grid3x3:
            let cols = layout == .grid2x2 ? 2 : 3
            let rows = (images.count + cols - 1) / cols
            let cellW = CGFloat(images.map(\.width).max() ?? 1)
            let cellH = CGFloat(images.map(\.height).max() ?? 1)
            for (idx, img) in images.enumerated() {
                let r = idx / cols
                let c = idx % cols
                let cellX = CGFloat(safeSpacing) + CGFloat(c) * (cellW + CGFloat(safeSpacing))
                let cellY = CGFloat(safeSpacing) + CGFloat(r) * (cellH + CGFloat(safeSpacing))
                // Aspect-fit inside uniform cell so every grid tile stays crisp and undistorted.
                let fitScale = min(cellW / CGFloat(max(1, img.width)), cellH / CGFloat(max(1, img.height)))
                let drawW = (CGFloat(img.width) * fitScale).rounded()
                let drawH = (CGFloat(img.height) * fitScale).rounded()
                let dx = cellX + ((cellW - drawW) * 0.5).rounded()
                let dy = cellY + ((cellH - drawH) * 0.5).rounded()
                rects.append(CGRect(x: dx, y: dy, width: drawW, height: drawH))
            }
            rawW = CGFloat(cols) * cellW + CGFloat(cols + 1) * CGFloat(safeSpacing)
            rawH = CGFloat(rows) * cellH + CGFloat(rows + 1) * CGFloat(safeSpacing)
        }

        guard rawW >= 2, rawH >= 2 else { return nil }

        var scale: CGFloat = 1.0
        if rawW > CGFloat(maxStitchEdgePixels) {
            scale = min(scale, CGFloat(maxStitchEdgePixels) / rawW)
        }
        if rawH > CGFloat(maxStitchEdgePixels) {
            scale = min(scale, CGFloat(maxStitchEdgePixels) / rawH)
        }
        let projectedPixels = Double(rawW * scale) * Double(rawH * scale)
        if projectedPixels > Double(maxStitchTotalPixels) {
            scale *= CGFloat(sqrt(Double(maxStitchTotalPixels) / projectedPixels))
        }

        let outW = max(2, Int((rawW * scale).rounded()))
        let outH = max(2, Int((rawH * scale).rounded()))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        if let hex = backgroundHex {
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
        } else {
            ctx.clear(CGRect(x: 0, y: 0, width: outW, height: outH))
        }

        let scaledRadius = safeRadius * scale
        for (img, topLeftRect) in zip(images, rects) {
            let drawRect = CGRect(
                x: (topLeftRect.minX * scale).rounded(),
                y: (CGFloat(outH) - topLeftRect.maxY * scale).rounded(),
                width: max(1, (topLeftRect.width * scale).rounded()),
                height: max(1, (topLeftRect.height * scale).rounded())
            )
            ctx.saveGState()
            if scaledRadius > 0.5 {
                let r = min(scaledRadius, min(drawRect.width, drawRect.height) * 0.45)
                let clip = CGPath(roundedRect: drawRect, cornerWidth: r, cornerHeight: r, transform: nil)
                ctx.addPath(clip)
                ctx.clip()
            }
            ctx.draw(img, in: drawRect)
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    /// Extracts foreground subject 100% offline via Vision Neural Engine, optionally compositing over a solid color.
    public static func extractForegroundCutout(
        from image: CGImage,
        backgroundHex: UInt32? = nil
    ) async throws -> CGImage {
        try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
                throw ToolboxCutoutError.noForegroundDetected
            }
            let maskBuffer = try observation.generateScaledMaskForImage(
                forInstances: observation.allInstances,
                from: handler
            )
            let sourceCI = CIImage(cgImage: image)
            let maskCI = CIImage(cvPixelBuffer: maskBuffer)
            let bgCI: CIImage
            if let hex = backgroundHex {
                let r = CGFloat((hex >> 16) & 0xFF) / 255.0
                let g = CGFloat((hex >> 8) & 0xFF) / 255.0
                let b = CGFloat(hex & 0xFF) / 255.0
                bgCI = CIImage(color: CIColor(red: r, green: g, blue: b, alpha: 1.0)).cropped(to: sourceCI.extent)
            } else {
                bgCI = CIImage(color: .clear).cropped(to: sourceCI.extent)
            }
            guard let blend = CIFilter(name: "CIBlendWithMask") else {
                throw ToolboxCutoutError.renderFailed
            }
            blend.setValue(sourceCI, forKey: kCIInputImageKey)
            blend.setValue(bgCI, forKey: kCIInputBackgroundImageKey)
            blend.setValue(maskCI, forKey: kCIInputMaskImageKey)

            guard let outputCI = blend.outputImage,
                  let rendered = sharedCIContext.createCGImage(outputCI, from: sourceCI.extent) else {
                throw ToolboxCutoutError.renderFailed
            }
            return rendered
        }.value
    }
}

// MARK: - Batch Offline OCR & Table Extractor (`TBX-P1-03`)

public struct ToolboxOCRBlock: Equatable, Sendable {
    public let text: String
    /// Normalized top-left rect (`0...1`).
    public let normalizedRect: CGRect

    public init(text: String, normalizedRect: CGRect) {
        self.text = text
        self.normalizedRect = normalizedRect
    }
}

public struct ToolboxOCRBatchResult: Equatable, Sendable {
    public let cleanedText: String
    public let rawText: String
    public let tableTSV: String?
    public let tableMarkdown: String?
    public let sourceCount: Int
    public let blockCount: Int

    public init(
        cleanedText: String,
        rawText: String,
        tableTSV: String?,
        tableMarkdown: String?,
        sourceCount: Int,
        blockCount: Int
    ) {
        self.cleanedText = cleanedText
        self.rawText = rawText
        self.tableTSV = tableTSV
        self.tableMarkdown = tableMarkdown
        self.sourceCount = sourceCount
        self.blockCount = blockCount
    }
}

public enum ToolboxOCRService {
    public static func recognize(
        images: [CGImage],
        languages: [String] = ["zh-Hans", "zh-Hant", "en-US"],
        cleanLineWraps: Bool = true
    ) async throws -> ToolboxOCRBatchResult {
        guard !images.isEmpty else {
            return ToolboxOCRBatchResult(
                cleanedText: "", rawText: "", tableTSV: nil, tableMarkdown: nil, sourceCount: 0, blockCount: 0
            )
        }
        return try await Task.detached(priority: .userInitiated) {
            var rawSections: [String] = []
            var cleanedSections: [String] = []
            var tsvSections: [String] = []
            var mdSections: [String] = []
            var totalBlocks = 0

            for image in images {
                try Task.checkCancellation()
                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                let req = VNRecognizeTextRequest()
                req.revision = VNRecognizeTextRequestRevision3
                req.recognitionLevel = .accurate
                req.recognitionLanguages = languages
                req.usesLanguageCorrection = true
                try handler.perform([req])

                var blocks: [ToolboxOCRBlock] = []
                for obs in req.results ?? [] {
                    guard let top = obs.topCandidates(1).first else { continue }
                    let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { continue }
                    let b = obs.boundingBox
                    blocks.append(ToolboxOCRBlock(
                        text: trimmed,
                        normalizedRect: CGRect(x: b.minX, y: 1.0 - b.maxY, width: b.width, height: b.height)
                    ))
                }
                blocks.sort { a, b in
                    if abs(a.normalizedRect.midY - b.normalizedRect.midY) > 0.016 {
                        return a.normalizedRect.minY < b.normalizedRect.minY
                    }
                    return a.normalizedRect.minX < b.normalizedRect.minX
                }
                totalBlocks += blocks.count
                let raw = blocks.map(\.text).joined(separator: "\n")
                if !raw.isEmpty {
                    rawSections.append(raw)
                    cleanedSections.append(cleanLineWraps ? OCRTextCleaner.clean(raw) : raw)
                }
                if let tables = extractTableTSVAndMarkdown(from: blocks) {
                    tsvSections.append(tables.tsv)
                    mdSections.append(tables.markdown)
                }
            }

            return ToolboxOCRBatchResult(
                cleanedText: cleanedSections.joined(separator: "\n\n---\n\n"),
                rawText: rawSections.joined(separator: "\n\n---\n\n"),
                tableTSV: tsvSections.isEmpty ? nil : tsvSections.joined(separator: "\n\n"),
                tableMarkdown: mdSections.isEmpty ? nil : mdSections.joined(separator: "\n\n"),
                sourceCount: images.count,
                blockCount: totalBlocks
            )
        }.value
    }

    public static func recognizeFiles(
        urls: [URL],
        languages: [String] = ["zh-Hans", "zh-Hant", "en-US"],
        cleanLineWraps: Bool = true,
        maxPDFPages: Int = 25
    ) async throws -> ToolboxOCRBatchResult {
        var collected: [CGImage] = []
        for rawURL in urls {
            try Task.checkCancellation()
            guard case .success(let url) = PathSafetyGuard.validateIncomingFileURL(rawURL) else { continue }
            if url.pathExtension.lowercased() == "pdf" {
                if let doc = PDFDocument(url: url) {
                    let count = min(doc.pageCount, max(1, maxPDFPages))
                    for i in 0..<count {
                        try Task.checkCancellation()
                        if let page = doc.page(at: i),
                           let rendered = ToolboxPDFService.renderPageToCGImage(page, scale: 2.0, maxEdgePixels: 2400) {
                            collected.append(rendered)
                        }
                    }
                }
            } else if let data = try? Data(contentsOf: url),
                      let cg = ToolboxImageStudioService.decodeCGImage(from: data) {
                collected.append(cg)
            }
        }
        return try await recognize(images: collected, languages: languages, cleanLineWraps: cleanLineWraps)
    }

    public static func extractTableTSVAndMarkdown(from blocks: [ToolboxOCRBlock]) -> (tsv: String, markdown: String)? {
        guard blocks.count >= 4 else { return nil }
        let sorted = blocks.sorted { $0.normalizedRect.midY < $1.normalizedRect.midY }
        var rows: [[ToolboxOCRBlock]] = []
        let tolerance: CGFloat = 0.022

        for block in sorted {
            if let lastIdx = rows.indices.last,
               let anchor = rows[lastIdx].first?.normalizedRect.midY,
               abs(block.normalizedRect.midY - anchor) <= tolerance {
                rows[lastIdx].append(block)
            } else {
                rows.append([block])
            }
        }
        let multiColRows = rows.filter { $0.count >= 2 }
        guard multiColRows.count >= 2 else { return nil }

        let matrix: [[String]] = rows.map { row in
            row.sorted { $0.normalizedRect.minX < $1.normalizedRect.minX }
                .map { OCRTextCleaner.clean($0.text).replacingOccurrences(of: "\t", with: " ") }
        }
        let colCount = matrix.map(\.count).max() ?? 2
        let tsv = matrix.map { $0.joined(separator: "\t") }.joined(separator: "\n")

        var mdLines: [String] = []
        for (idx, row) in matrix.enumerated() {
            var padded = row.map { $0.replacingOccurrences(of: "|", with: "\\|") }
            while padded.count < colCount { padded.append("") }
            mdLines.append("| " + padded.joined(separator: " | ") + " |")
            if idx == 0 {
                mdLines.append("| " + Array(repeating: "---", count: colCount).joined(separator: " | ") + " |")
            }
        }
        return (tsv, mdLines.joined(separator: "\n"))
    }
}
