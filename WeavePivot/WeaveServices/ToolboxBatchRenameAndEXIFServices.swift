import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Security
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - TBX-P2-05: Safe Batch File Rename Engine (Non-Destructive Export + Reversible In-Place)

public enum ToolboxRenameSequencePlacement: String, CaseIterable, Codable, Sendable, Identifiable {
    case suffix
    case prefix
    case replaceName

    public var id: String { rawValue }
}

public enum ToolboxRenameDateMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case none
    case fileModifiedYMD
    case todayYMD

    public var id: String { rawValue }
}

public enum ToolboxRenameCaseMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case keep
    case lowercase
    case uppercase
    case titleCase
    case snakeCase
    case kebabCase

    public var id: String { rawValue }
}

public struct ToolboxBatchRenameRule: Equatable, Sendable {
    public var findText: String = ""
    public var replaceText: String = ""
    public var useRegex: Bool = false
    public var caseSensitive: Bool = false
    public var prefix: String = ""
    public var suffix: String = ""
    public var sequenceEnabled: Bool = false
    public var sequenceStart: Int = 1
    public var sequenceStep: Int = 1
    public var sequencePadding: Int = 3
    public var sequencePlacement: ToolboxRenameSequencePlacement = .suffix
    public var dateMode: ToolboxRenameDateMode = .none
    public var caseMode: ToolboxRenameCaseMode = .keep
    public var preserveExtension: Bool = true

    public init() {}
}

public struct ToolboxBatchRenameItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sourceURL: URL
    public let originalName: String
    public let proposedName: String
    public let changed: Bool
    public let conflictReason: String?

    public init(
        id: UUID = UUID(),
        sourceURL: URL,
        originalName: String,
        proposedName: String,
        changed: Bool,
        conflictReason: String?
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.originalName = originalName
        self.proposedName = proposedName
        self.changed = changed
        self.conflictReason = conflictReason
    }
}

public struct ToolboxBatchRenamePreview: Equatable, Sendable {
    public let items: [ToolboxBatchRenameItem]
    public let changedCount: Int
    public let conflictCount: Int
    public let regexError: String?

    public init(
        items: [ToolboxBatchRenameItem] = [],
        changedCount: Int = 0,
        conflictCount: Int = 0,
        regexError: String? = nil
    ) {
        self.items = items
        self.changedCount = changedCount
        self.conflictCount = conflictCount
        self.regexError = regexError
    }

    public var canApply: Bool {
        regexError == nil && conflictCount == 0 && changedCount > 0
    }
}

public struct ToolboxRenameUndoEntry: Equatable, Sendable {
    public let currentURL: URL
    public let originalURL: URL
}

public struct ToolboxRenameUndoBatch: Equatable, Sendable {
    public let createdAt: Date
    public let entries: [ToolboxRenameUndoEntry]
}

public enum ToolboxBatchRenameError: LocalizedError, Equatable, Sendable {
    case unresolvedConflicts
    case destinationAlreadyExists(String)
    case missingSource(String)

    public var errorDescription: String? {
        switch self {
        case .unresolvedConflicts:
            "Resolve filename conflicts before applying rename."
        case .destinationAlreadyExists(let name):
            "Target file already exists: \(name)"
        case .missingSource(let name):
            "Source file no longer exists: \(name)"
        }
    }
}

public enum ToolboxBatchRenameService {
    public static func preview(
        urls: [URL],
        rule: ToolboxBatchRenameRule,
        now: Date = Date()
    ) -> ToolboxBatchRenamePreview {
        var compiledRegex: NSRegularExpression?
        if rule.useRegex && !rule.findText.isEmpty {
            if ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(rule.findText) {
                let fallback = urls.map { url in
                    ToolboxBatchRenameItem(
                        sourceURL: url,
                        originalName: url.lastPathComponent,
                        proposedName: url.lastPathComponent,
                        changed: false,
                        conflictReason: nil
                    )
                }
                return ToolboxBatchRenamePreview(
                    items: fallback,
                    changedCount: 0,
                    conflictCount: 0,
                    regexError: "Pattern rejected: potential catastrophic backtracking (ReDoS) risk."
                )
            }
            do {
                let opts: NSRegularExpression.Options = rule.caseSensitive ? [] : [.caseInsensitive]
                compiledRegex = try NSRegularExpression(pattern: rule.findText, options: opts)
            } catch {
                let fallback = urls.map { url in
                    ToolboxBatchRenameItem(
                        sourceURL: url,
                        originalName: url.lastPathComponent,
                        proposedName: url.lastPathComponent,
                        changed: false,
                        conflictReason: nil
                    )
                }
                return ToolboxBatchRenamePreview(
                    items: fallback,
                    changedCount: 0,
                    conflictCount: 0,
                    regexError: error.localizedDescription
                )
            }
        }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let todayStr = df.string(from: now)

        var drafts: [(url: URL, orig: String, proposed: String, issue: String?)] = []
        drafts.reserveCapacity(urls.count)

        for (index, url) in urls.enumerated() {
            let orig = url.lastPathComponent
            let ext = url.pathExtension
            let hasExt = rule.preserveExtension && !ext.isEmpty && orig.count > ext.count + 1
            var stem = hasExt ? String(orig.dropLast(ext.count + 1)) : orig

            // 1. Find & Replace
            if !rule.findText.isEmpty {
                if let regex = compiledRegex {
                    let full = NSRange(location: 0, length: (stem as NSString).length)
                    stem = regex.stringByReplacingMatches(in: stem, options: [], range: full, withTemplate: rule.replaceText)
                } else {
                    let compareOpts: String.CompareOptions = rule.caseSensitive ? [] : [.caseInsensitive]
                    stem = stem.replacingOccurrences(of: rule.findText, with: rule.replaceText, options: compareOpts)
                }
            }

            // 2. Case transform
            stem = applyCaseTransform(stem, mode: rule.caseMode)

            // 3. Date token
            var datePrefix = ""
            switch rule.dateMode {
            case .none:
                break
            case .todayYMD:
                datePrefix = "\(todayStr)_"
            case .fileModifiedYMD:
                let modDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now
                datePrefix = "\(df.string(from: modDate))_"
            }

            // 4. Sequence numbering
            let seqValue = rule.sequenceStart + index * max(1, rule.sequenceStep)
            let padWidth = max(1, min(6, rule.sequencePadding))
            let seqToken = String(format: "%0*d", padWidth, seqValue)

            var composed: String
            if rule.sequenceEnabled {
                switch rule.sequencePlacement {
                case .suffix:
                    composed = "\(datePrefix)\(rule.prefix)\(stem)\(rule.suffix)_\(seqToken)"
                case .prefix:
                    composed = "\(seqToken)_\(datePrefix)\(rule.prefix)\(stem)\(rule.suffix)"
                case .replaceName:
                    composed = "\(datePrefix)\(rule.prefix)\(seqToken)\(rule.suffix)"
                }
            } else {
                composed = "\(datePrefix)\(rule.prefix)\(stem)\(rule.suffix)"
            }

            let proposed = hasExt ? "\(composed).\(ext)" : composed
            var issue: String?
            if proposed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || proposed == "." || proposed == ".." {
                issue = "empty"
            } else if proposed.contains("/") || proposed.contains(":") || proposed.contains("\0") {
                issue = "illegal"
            }

            drafts.append((url, orig, proposed, issue))
        }

        // Detect case-insensitive duplicates within the same output directory / export set
        var seenByDir: [String: Int] = [:]
        for draft in drafts {
            let key = "\(draft.url.deletingLastPathComponent().path.lowercased())::\(draft.proposed.lowercased())"
            seenByDir[key, default: 0] += 1
        }
        var seenFlat: [String: Int] = [:]
        for draft in drafts {
            seenFlat[draft.proposed.lowercased(), default: 0] += 1
        }

        var items: [ToolboxBatchRenameItem] = []
        var changedCount = 0
        var conflictCount = 0
        for draft in drafts {
            let dirKey = "\(draft.url.deletingLastPathComponent().path.lowercased())::\(draft.proposed.lowercased())"
            let dup = (seenByDir[dirKey] ?? 0) > 1 || (seenFlat[draft.proposed.lowercased()] ?? 0) > 1
            let issue = draft.issue ?? (dup ? "duplicate" : nil)
            let changed = draft.proposed != draft.orig
            if changed { changedCount += 1 }
            if issue != nil { conflictCount += 1 }
            items.append(ToolboxBatchRenameItem(
                sourceURL: draft.url,
                originalName: draft.orig,
                proposedName: draft.proposed,
                changed: changed,
                conflictReason: issue
            ))
        }

        return ToolboxBatchRenamePreview(
            items: items,
            changedCount: changedCount,
            conflictCount: conflictCount,
            regexError: nil
        )
    }

    /// 100% Non-destructive: copies files with their new names into a user-selected destination folder.
    public static func exportRenamedCopies(
        items: [ToolboxBatchRenameItem],
        to destinationFolder: URL
    ) throws -> [URL] {
        guard items.allSatisfy({ $0.conflictReason == nil }) else {
            throw ToolboxBatchRenameError.unresolvedConflicts
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destinationFolder, withIntermediateDirectories: true)

        for item in items {
            guard fm.fileExists(atPath: item.sourceURL.path) else {
                throw ToolboxBatchRenameError.missingSource(item.originalName)
            }
            let target = destinationFolder.appendingPathComponent(item.proposedName)
            if fm.fileExists(atPath: target.path) {
                throw ToolboxBatchRenameError.destinationAlreadyExists(item.proposedName)
            }
        }

        var exported: [URL] = []
        exported.reserveCapacity(items.count)
        for item in items {
            let target = destinationFolder.appendingPathComponent(item.proposedName)
            try fm.copyItem(at: item.sourceURL, to: target)
            exported.append(target)
        }
        return exported
    }

    /// Reversible two-phase in-place rename (only invoked when user explicitly chooses in-place rename).
    public static func applyInPlaceRename(
        items: [ToolboxBatchRenameItem]
    ) throws -> ToolboxRenameUndoBatch {
        guard items.allSatisfy({ $0.conflictReason == nil }) else {
            throw ToolboxBatchRenameError.unresolvedConflicts
        }
        let actionable = items.filter(\.changed)
        guard !actionable.isEmpty else {
            return ToolboxRenameUndoBatch(createdAt: Date(), entries: [])
        }

        let pairs = actionable.map { item in
            (
                from: item.sourceURL,
                to: item.sourceURL.deletingLastPathComponent().appendingPathComponent(item.proposedName)
            )
        }
        try performTwoPhaseMove(pairs: pairs)
        let undoEntries = pairs.map { ToolboxRenameUndoEntry(currentURL: $0.to, originalURL: $0.from) }
        return ToolboxRenameUndoBatch(createdAt: Date(), entries: undoEntries)
    }

    public static func undoInPlaceRename(_ batch: ToolboxRenameUndoBatch) throws -> Int {
        guard !batch.entries.isEmpty else { return 0 }
        let pairs = batch.entries.map { (from: $0.currentURL, to: $0.originalURL) }
        try performTwoPhaseMove(pairs: pairs)
        return pairs.count
    }

    private static func performTwoPhaseMove(pairs: [(from: URL, to: URL)]) throws {
        let fm = FileManager.default
        let sourcePathsLower = Set(pairs.map { $0.from.standardizedFileURL.path.lowercased() })

        for pair in pairs {
            guard fm.fileExists(atPath: pair.from.path) else {
                throw ToolboxBatchRenameError.missingSource(pair.from.lastPathComponent)
            }
            let targetLower = pair.to.standardizedFileURL.path.lowercased()
            if !sourcePathsLower.contains(targetLower), fm.fileExists(atPath: pair.to.path) {
                throw ToolboxBatchRenameError.destinationAlreadyExists(pair.to.lastPathComponent)
            }
        }

        // Phase 1: move each source to a unique temporary sibling name
        var staged: [(temp: URL, original: URL, target: URL)] = []
        do {
            for pair in pairs {
                let tempURL = pair.from.deletingLastPathComponent()
                    .appendingPathComponent(".weave-rename-\(UUID().uuidString)")
                try fm.moveItem(at: pair.from, to: tempURL)
                staged.append((temp: tempURL, original: pair.from, target: pair.to))
            }

            // Phase 2: move each staged temp file to final target
            var completed: [(temp: URL, original: URL, target: URL)] = []
            do {
                for entry in staged {
                    try fm.moveItem(at: entry.temp, to: entry.target)
                    completed.append(entry)
                }
            } catch {
                // Two-phase rollback: return completed targets to their unique temp paths first
                // so overlapping/cyclic renames (e.g. A->B, C->A) never collide during recovery.
                for done in completed {
                    try? fm.moveItem(at: done.target, to: done.temp)
                }
                for entry in staged {
                    if fm.fileExists(atPath: entry.temp.path) {
                        try? fm.moveItem(at: entry.temp, to: entry.original)
                    }
                }
                throw error
            }
        } catch {
            for entry in staged {
                if fm.fileExists(atPath: entry.temp.path) {
                    try? fm.moveItem(at: entry.temp, to: entry.original)
                }
            }
            throw error
        }
    }

    private static func applyCaseTransform(_ stem: String, mode: ToolboxRenameCaseMode) -> String {
        switch mode {
        case .keep:
            return stem
        case .lowercase:
            return stem.lowercased()
        case .uppercase:
            return stem.uppercased()
        case .titleCase:
            return stem.localizedCapitalized
        case .snakeCase:
            return splitWords(stem).map { $0.lowercased() }.joined(separator: "_")
        case .kebabCase:
            return splitWords(stem).map { $0.lowercased() }.joined(separator: "-")
        }
    }

    private static func splitWords(_ text: String) -> [String] {
        let spaced = text.replacingOccurrences(
            of: #"([a-z0-9])([A-Z])"#,
            with: "$1 $2",
            options: .regularExpression
        )
        return spaced
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}

// MARK: - TBX-P2-06: Image EXIF / GPS Inspector & Privacy Scrubber

public struct ToolboxMetadataEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let group: String
    public let key: String
    public let value: String
    public let isPrivacySensitive: Bool
}

public struct ToolboxEXIFInspection: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let filename: String
    public let sourceURL: URL?
    public let sourceData: Data
    public let byteCount: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let colorModel: String
    public let hasGPS: Bool
    public let gpsCoordinateText: String?
    public let cameraSummary: String?
    public let capturedAt: String?
    public let software: String?
    public let entries: [ToolboxMetadataEntry]

    public var sensitiveEntryCount: Int {
        entries.filter(\.isPrivacySensitive).count
    }
}

public struct ToolboxEXIFScrubResult: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sourceFilename: String
    public let outputFilename: String
    public let outputData: Data
    public let originalByteCount: Int
    public let outputByteCount: Int
    public let removedEntryCount: Int
    public let gpsRemoved: Bool
    public let pixelWidth: Int
    public let pixelHeight: Int
}

public enum ToolboxEXIFError: LocalizedError, Equatable, Sendable {
    case unreadableImage
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .unreadableImage: "Unable to decode image file."
        case .encodingFailed: "Failed to encode scrubbed image."
        }
    }
}

public enum ToolboxEXIFService {
    public static func inspect(fileURL: URL) throws -> ToolboxEXIFInspection {
        let data = try Data(contentsOf: fileURL)
        return inspect(data: data, filename: fileURL.lastPathComponent, sourceURL: fileURL)
    }

    public static func inspect(
        data: Data,
        filename: String,
        sourceURL: URL? = nil
    ) -> ToolboxEXIFInspection {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let rawProps = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else {
            return ToolboxEXIFInspection(
                id: UUID(),
                filename: filename,
                sourceURL: sourceURL,
                sourceData: data,
                byteCount: data.count,
                pixelWidth: 0,
                pixelHeight: 0,
                colorModel: "Unknown",
                hasGPS: false,
                gpsCoordinateText: nil,
                cameraSummary: nil,
                capturedAt: nil,
                software: nil,
                entries: []
            )
        }

        let width = (rawProps[kCGImagePropertyPixelWidth as String] as? Int) ?? 0
        let height = (rawProps[kCGImagePropertyPixelHeight as String] as? Int) ?? 0
        let colorModel = (rawProps[kCGImagePropertyColorModel as String] as? String) ?? "RGB"

        let gpsDict = rawProps[kCGImagePropertyGPSDictionary as String] as? [String: Any]
        let exifDict = rawProps[kCGImagePropertyExifDictionary as String] as? [String: Any]
        let tiffDict = rawProps[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let iptcDict = rawProps[kCGImagePropertyIPTCDictionary as String] as? [String: Any]
        let pngDict = rawProps[kCGImagePropertyPNGDictionary as String] as? [String: Any]

        var gpsText: String?
        if let gpsDict,
           let lat = (gpsDict[kCGImagePropertyGPSLatitude as String] as? NSNumber)?.doubleValue,
           let lon = (gpsDict[kCGImagePropertyGPSLongitude as String] as? NSNumber)?.doubleValue {
            let latRef = (gpsDict[kCGImagePropertyGPSLatitudeRef as String] as? String) ?? "N"
            let lonRef = (gpsDict[kCGImagePropertyGPSLongitudeRef as String] as? String) ?? "E"
            let signedLat = latRef.uppercased() == "S" ? -abs(lat) : abs(lat)
            let signedLon = lonRef.uppercased() == "W" ? -abs(lon) : abs(lon)
            if let alt = (gpsDict[kCGImagePropertyGPSAltitude as String] as? NSNumber)?.doubleValue {
                gpsText = String(format: "%.5f, %.5f (%.0fm)", signedLat, signedLon, alt)
            } else {
                gpsText = String(format: "%.5f, %.5f", signedLat, signedLon)
            }
        }
        let hasGPS = (gpsDict != nil && !(gpsDict?.isEmpty ?? true))

        let make = (tiffDict?[kCGImagePropertyTIFFMake as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = (tiffDict?[kCGImagePropertyTIFFModel as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let lens = (exifDict?[kCGImagePropertyExifLensModel as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cameraParts = [make, model, lens].compactMap { part -> String? in
            guard let part, !part.isEmpty else { return nil }
            return part
        }
        let cameraSummary = cameraParts.isEmpty ? nil : cameraParts.joined(separator: " · ")

        let capturedAt = (exifDict?[kCGImagePropertyExifDateTimeOriginal as String] as? String)
            ?? (tiffDict?[kCGImagePropertyTIFFDateTime as String] as? String)
        let software = tiffDict?[kCGImagePropertyTIFFSoftware as String] as? String

        var entries: [ToolboxMetadataEntry] = []
        let appendDict: (String, [String: Any]?, Bool) -> Void = { group, dict, sensitive in
            guard let dict else { return }
            for key in dict.keys.sorted() {
                guard let val = dict[key] else { continue }
                let formatted = formatMetadataValue(val)
                guard !formatted.isEmpty else { continue }
                entries.append(ToolboxMetadataEntry(
                    id: "\(group).\(key)",
                    group: group,
                    key: key,
                    value: formatted,
                    isPrivacySensitive: sensitive
                ))
            }
        }

        appendDict("GPS", gpsDict, true)
        appendDict("EXIF", exifDict, true)
        appendDict("TIFF", tiffDict, true)
        appendDict("IPTC", iptcDict, true)
        appendDict("PNG", pngDict, false)

        return ToolboxEXIFInspection(
            id: UUID(),
            filename: filename,
            sourceURL: sourceURL,
            sourceData: data,
            byteCount: data.count,
            pixelWidth: width,
            pixelHeight: height,
            colorModel: colorModel,
            hasGPS: hasGPS,
            gpsCoordinateText: gpsText,
            cameraSummary: cameraSummary,
            capturedAt: capturedAt,
            software: software,
            entries: entries
        )
    }

    /// Re-encodes pixel bitmap with all EXIF / GPS / TIFF / IPTC / MakerNote metadata stripped
    /// while normalizing EXIF orientation so rotated photos remain upright.
    public static func scrub(
        inspection: ToolboxEXIFInspection,
        preferredFormat: ImageOutputFormat? = nil
    ) throws -> ToolboxEXIFScrubResult {
        guard let source = CGImageSourceCreateWithData(inspection.sourceData as CFData, nil) else {
            throw ToolboxEXIFError.unreadableImage
        }

        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]) ?? [:]
        let orientationRaw = (props[kCGImagePropertyOrientation as String] as? UInt32) ?? 1

        guard let rawCG = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ToolboxEXIFError.unreadableImage
        }
        let uprightCG = normalizeOrientation(rawCG, exifOrientation: orientationRaw)

        let ext = (inspection.filename as NSString).pathExtension.lowercased()
        let format: ImageOutputFormat = preferredFormat ?? {
            switch ext {
            case "jpg", "jpeg": .jpeg
            case "heic", "heif": .heic
            case "tif", "tiff": .tiff
            default: .png
            }
        }()

        let outData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            outData as CFMutableData,
            format.utType.identifier as CFString,
            1,
            nil
        ) else {
            throw ToolboxEXIFError.encodingFailed
        }

        var encodeOptions: [CFString: Any] = [
            kCGImagePropertyOrientation: 1
        ]
        if format.supportsLossyQuality {
            encodeOptions[kCGImageDestinationLossyCompressionQuality] = 0.92
        }

        CGImageDestinationAddImage(destination, uprightCG, encodeOptions as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ToolboxEXIFError.encodingFailed
        }

        let cleanData = outData as Data
        let afterInspection = inspect(data: cleanData, filename: inspection.filename)
        let removedCount = max(0, inspection.sensitiveEntryCount - afterInspection.sensitiveEntryCount)
        let stem = (inspection.filename as NSString).deletingPathExtension
        let outName = "\(stem)-clean.\(format.fileExtension)"

        return ToolboxEXIFScrubResult(
            id: UUID(),
            sourceFilename: inspection.filename,
            outputFilename: outName,
            outputData: cleanData,
            originalByteCount: inspection.byteCount,
            outputByteCount: cleanData.count,
            removedEntryCount: removedCount,
            gpsRemoved: inspection.hasGPS && !afterInspection.hasGPS,
            pixelWidth: uprightCG.width,
            pixelHeight: uprightCG.height
        )
    }

    private static func normalizeOrientation(_ image: CGImage, exifOrientation: UInt32) -> CGImage {
        guard exifOrientation != 1, (2...8).contains(exifOrientation) else { return image }
        let w = image.width
        let h = image.height
        let swapDims = [5, 6, 7, 8].contains(exifOrientation)
        let dstW = swapDims ? h : w
        let dstH = swapDims ? w : h

        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }

        let wF = CGFloat(w)
        let hF = CGFloat(h)
        let transform: CGAffineTransform
        switch exifOrientation {
        case 2:
            transform = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: wF, ty: 0)
        case 3:
            transform = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: wF, ty: hF)
        case 4:
            transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: hF)
        case 5:
            transform = CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: hF, ty: wF)
        case 6:
            transform = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: wF)
        case 7:
            transform = CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        case 8:
            transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: hF, ty: 0)
        default:
            transform = .identity
        }

        ctx.concatenate(transform)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    private static func formatMetadataValue(_ raw: Any) -> String {
        if let str = raw as? String {
            return str.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let num = raw as? NSNumber {
            return num.stringValue
        }
        if let arr = raw as? [Any] {
            return arr.prefix(8).map { formatMetadataValue($0) }.joined(separator: ", ")
        }
        return String(describing: raw)
    }
}
