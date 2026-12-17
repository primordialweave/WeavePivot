import CoreGraphics
import CryptoKit
import Foundation
import Observation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveMediaUI


extension ArchiveConvertPlugin {
    // MARK: - Live Settings Observer

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        await applySetting(key: key, value: value)
    }

    static let defaultImageQuality: Double = 0.88
    private static let managedSettingKeys: [String] = [
        "toolboxPackExcludeMacJunk",
        "toolboxOCRLanguagePreset",
        "toolboxRedactStyle",
        "toolboxDefaultImageQuality"
    ]

    func applyStoredSettings(from broker: (any PluginSettingsBroker)?) async {
        let all = await broker?.allValues() ?? [:]
        for key in Self.managedSettingKeys {
            await applySetting(key: key, value: all[key])
        }
    }

    func applySetting(key: String, value: PluginSettingValue?) async {
        switch key {
        case "toolboxPackExcludeMacJunk":
            let exclude = value?.boolValue ?? true
            await MainActor.run { store.packExcludeMacJunk = exclude }
        case "toolboxOCRLanguagePreset":
            let preset = value?.stringValue.flatMap(ToolboxOCRLanguagePreset.init(rawValue:)) ?? .zhEn
            await MainActor.run { store.ocrLanguagePreset = preset }
        case "toolboxRedactStyle":
            let style = value?.stringValue.flatMap(ToolboxRedactStyle.init(rawValue:)) ?? .taggedPlaceholder
            stateLock.withLock { cachedRedactStyle = style }
            await MainActor.run { store.redactStyle = style }
        case "toolboxDefaultImageQuality":
            let quality = value?.stringValue
                .flatMap(Double.init)
                .map { min(1.0, max(0.1, $0)) }
                ?? Self.defaultImageQuality
            stateLock.withLock { cachedDefaultImageQuality = quality }
            await MainActor.run { store.conversionOptions.compressionQuality = quality }
        default:
            break
        }
    }

    // MARK: - Executable Flow Steps

    public func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        guard !inputs.isEmpty else { return [] }

        switch stepID {
        case "toolbox.jsonFormat":
            let compact = parameters["compact"]?.boolValue ?? false
            let sorted = parameters["sortedKeys"]?.boolValue ?? true
            return try inputs.map { item in
                let raw = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                let formatted = compact
                    ? try ToolboxStructuredDataService.minifyJSON(raw, sortedKeys: sorted)
                    : try ToolboxStructuredDataService.formatJSON(raw, sortedKeys: sorted)
                return PluginFlowItem(kind: .text, data: Data(formatted.utf8), text: formatted, stem: item.stem, fileExtension: "json", metadata: item.metadata)
            }

        case "toolbox.structuredConvert":
            let srcRaw = parameters["sourceFormat"]?.stringValue ?? "json"
            let dstRaw = parameters["targetFormat"]?.stringValue ?? "yaml"
            let src: ToolboxStructuredFormat = (srcRaw == "plist") ? .plistXML : (ToolboxStructuredFormat(rawValue: srcRaw) ?? .json)
            let dst: ToolboxStructuredFormat = (dstRaw == "plist") ? .plistXML : (ToolboxStructuredFormat(rawValue: dstRaw) ?? .yaml)
            let outExt: String = switch dst {
            case .json: "json"
            case .yaml: "yaml"
            case .plistXML: "plist"
            case .csv: "csv"
            }
            return try inputs.map { item in
                let raw = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                let converted = try ToolboxStructuredDataService.convert(raw, from: src, to: dst, sortedKeys: true)
                return PluginFlowItem(kind: .text, data: Data(converted.utf8), text: converted, stem: item.stem, fileExtension: outExt, metadata: item.metadata)
            }

        case "toolbox.base64Codec":
            let mode = parameters["mode"]?.stringValue ?? "encode"
            return try inputs.map { item in
                let raw = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                let out = (mode == "decode")
                    ? try ToolboxCodecService.decode(raw, kind: .base64)
                    : ToolboxCodecService.encode(raw, kind: .base64)
                return PluginFlowItem(kind: .text, data: Data(out.utf8), text: out, stem: item.stem, fileExtension: "txt", metadata: item.metadata)
            }

        case "toolbox.regexReplace":
            let pattern = parameters["pattern"]?.stringValue ?? ""
            let replacement = parameters["replacement"]?.stringValue ?? ""
            return try inputs.map { item in
                let raw = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                let res = ToolboxRegexLabService.evaluate(pattern: pattern, text: raw, replacement: replacement)
                let out = res.isValid ? res.replacedText : raw
                return PluginFlowItem(kind: .text, data: Data(out.utf8), text: out, stem: item.stem, fileExtension: item.fileExtension, metadata: item.metadata)
            }

        case "toolbox.textRedact":
            let fallbackStyle = stateLock.withLock { cachedRedactStyle }
            let style = parameters["style"]?.stringValue.flatMap(ToolboxRedactStyle.init(rawValue:)) ?? fallbackStyle
            return try inputs.map { item in
                let raw = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                let out = ToolboxTextRedactorService.redact(raw, style: style, customPatterns: []).sanitizedText
                return PluginFlowItem(kind: .text, data: Data(out.utf8), text: out, stem: "\(item.stem)-redacted", fileExtension: "txt", metadata: item.metadata)
            }

        case "toolbox.sha256Hash":
            return try inputs.map { item in
                let payload = try item.readPayloadData()
                let digest = ToolboxHashAndRandomService.hash(data: payload, sourceLabel: item.stem)
                return PluginFlowItem(kind: .text, data: Data(digest.sha256.utf8), text: digest.sha256, stem: "\(item.stem)-sha256", fileExtension: "txt", metadata: item.metadata)
            }

        case "toolbox.exifScrub":
            var outputs: [PluginFlowItem] = []
            for item in inputs where item.kind == .image {
                let ext = item.fileExtension.isEmpty ? "png" : item.fileExtension
                let payload = try item.readPayloadData()
                let inspection = ToolboxEXIFService.inspect(data: payload, filename: "\(item.stem).\(ext)")
                let scrubbed = try ToolboxEXIFService.scrub(inspection: inspection)
                let outExt = (scrubbed.outputFilename as NSString).pathExtension
                outputs.append(
                    PluginFlowItem(
                        kind: .image,
                        data: scrubbed.outputData,
                        stem: "\(item.stem)-clean",
                        fileExtension: outExt.isEmpty ? ext : outExt,
                        metadata: item.metadata
                    )
                )
            }
            return outputs

        case "toolbox.aiCutout":
            let bgKey = parameters["background"]?.stringValue ?? "transparent"
            let bgHex: UInt32? = switch bgKey {
            case "white": 0xFFFFFF
            case "xuan": 0xF7F5EF
            case "celadon": 0xDDF0E9
            case "obsidian": 0x111E1B
            default: nil
            }
            var outputs: [PluginFlowItem] = []
            for item in inputs where item.kind == .image {
                let payload = try item.readPayloadData()
                guard let cg = ToolboxImageStudioService.decodeCGImage(from: payload) else { continue }
                let cutout = try await ToolboxImageStudioService.extractForegroundCutout(from: cg, backgroundHex: bgHex)
                guard let png = ToolboxImageStudioService.encodeImage(cutout, format: .png, quality: 1.0) else { continue }
                outputs.append(
                    PluginFlowItem(kind: .image, data: png, stem: "\(item.stem)-cutout", fileExtension: "png", metadata: item.metadata)
                )
            }
            return outputs

        case "toolbox.imageTargetCompress":
            let fmt = ImageOutputFormat(rawValue: parameters["format"]?.stringValue ?? "jpeg") ?? .jpeg
            let targetKB = max(64, Int((parameters["targetKB"]?.doubleValue ?? 500).rounded()))
            let defaultQuality = stateLock.withLock { cachedDefaultImageQuality }
            let options = ImageConversionOptions(format: fmt, compressionQuality: defaultQuality, maxPixelDimension: nil, stripMetadata: true)
            let converter = store.imageConverter
            return try inputs.filter { $0.kind == .image }.map { item in
                let payload = try item.readPayloadData()
                let converted = try ToolboxImageStudioService.convert(
                    imageData: payload,
                    sourceName: "\(item.stem).\(item.fileExtension)",
                    options: options,
                    targetMaxBytes: targetKB * 1024,
                    converter: converter
                )
                return PluginFlowItem(kind: .image, data: converted.data, stem: item.stem, fileExtension: converted.format.fileExtension, metadata: item.metadata)
            }

        case "toolbox.pdfMerge":
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("weave-flow-pdf-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: tempDir) }
            var allPages: [ToolboxPDFPageItem] = []
            for (idx, item) in inputs.enumerated() where item.fileExtension.lowercased() == "pdf" || item.kind == .file {
                let payload = try item.readPayloadData()
                guard payload.starts(with: Data("%PDF".utf8)) else { continue }
                let safeStem = Self.sanitizedTempFilenameComponent(item.stem, fallback: "doc")
                let pdfURL = tempDir.appendingPathComponent("\(idx)-\(safeStem).pdf")
                try payload.write(to: pdfURL, options: .atomic)
                let pages = try ToolboxPDFService.inspectPages(from: pdfURL, thumbnailMaxDimension: 48)
                allPages.append(contentsOf: pages)
            }
            let docName = (parameters["documentName"]?.stringValue ?? "WeavePivot-Merged").trimmingCharacters(in: .whitespacesAndNewlines)
            let safeName = Self.sanitizedTempFilenameComponent(docName, fallback: "WeavePivot-Merged")
            let mergedData = try ToolboxPDFService.mergeAndOrganize(pages: allPages, title: safeName)
            return [PluginFlowItem(kind: .file, data: mergedData, stem: safeName, fileExtension: "pdf")]

        case "toolbox.pdfRenderImages":
            let fmt = ImageOutputFormat(rawValue: parameters["format"]?.stringValue ?? "png") ?? .png
            let dpi = CGFloat(parameters["dpi"]?.doubleValue ?? 144)
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("weave-flow-pdfr-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: tempDir) }
            var outputs: [PluginFlowItem] = []
            for (idx, item) in inputs.enumerated() where item.fileExtension.lowercased() == "pdf" || item.kind == .file {
                let payload = try item.readPayloadData()
                guard payload.starts(with: Data("%PDF".utf8)) else { continue }
                let safeStem = Self.sanitizedTempFilenameComponent(item.stem, fallback: "doc")
                let pdfURL = tempDir.appendingPathComponent("\(idx)-\(safeStem).pdf")
                try payload.write(to: pdfURL, options: .atomic)
                let rendered = try ToolboxPDFService.renderPagesAsImages(url: pdfURL, format: fmt, dpi: dpi)
                for page in rendered {
                    outputs.append(PluginFlowItem(
                        kind: .image,
                        data: page.data,
                        stem: "\(safeStem)-p\(page.pageNumber)",
                        fileExtension: fmt.fileExtension,
                        metadata: item.metadata
                    ))
                }
            }
            return outputs

        case "toolbox.videoToGIF":
            let fps = max(4, min(20, Int((parameters["fps"]?.doubleValue ?? 10).rounded())))
            let maxWidth = max(160, min(960, Int((parameters["maxWidth"]?.doubleValue ?? 480).rounded())))
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("weave-flow-gif-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: tempDir) }
            var outputs: [PluginFlowItem] = []
            for (idx, item) in inputs.enumerated() where item.kind == .file {
                let safeExt = ManagedBlobStore.sanitizeExtension(item.fileExtension.isEmpty ? "mp4" : item.fileExtension)
                let safeStem = Self.sanitizedTempFilenameComponent(item.stem, fallback: "video")
                let sourceURL: URL
                if let existing = item.fileURL, FileManager.default.fileExists(atPath: existing.path) {
                    sourceURL = existing
                } else {
                    let tempURL = tempDir.appendingPathComponent("\(idx)-\(safeStem).\(safeExt.isEmpty ? "mp4" : safeExt)")
                    try item.readPayloadData().write(to: tempURL, options: .atomic)
                    sourceURL = tempURL
                }
                let gif = try await ToolboxMediaTranscodeService.exportGIF(sourceURL: sourceURL, fps: fps, maxWidth: maxWidth)
                outputs.append(PluginFlowItem(
                    kind: .image,
                    data: gif.data,
                    stem: "\(safeStem)-clip",
                    fileExtension: "gif",
                    metadata: item.metadata
                ))
            }
            return outputs

        case "archive.imageConvert":
            let fmt = ImageOutputFormat(rawValue: parameters["format"]?.stringValue ?? "jpeg") ?? .jpeg
            let defaultQuality = stateLock.withLock { cachedDefaultImageQuality }
            let options = ImageConversionOptions(format: fmt, compressionQuality: defaultQuality)
            let converter = store.imageConverter
            return try inputs.filter { $0.kind == .image }.map { item in
                let converted = try converter.convert(imageData: try item.readPayloadData(), sourceName: item.stem, options: options)
                return PluginFlowItem(kind: .image, data: converted.data, stem: item.stem, fileExtension: converted.format.fileExtension, metadata: item.metadata)
            }

        default:
            return inputs
        }
    }

    /// Sanitizes untrusted stems/names before constructing temporary file paths (`P2-17`).
    static func sanitizedTempFilenameComponent(_ raw: String, fallback: String) -> String {
        let trimmed = raw
            .replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "..", with: "_")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let bounded = String(trimmed.prefix(80))
        return bounded.isEmpty ? fallback : bounded
    }

    // MARK: - Quick Commands

    public func executeQuickCommand(commandID: String) async throws {
        switch commandID {
        case "toolbox.open":
            await MainActor.run { store.returnToOverview() }
            await hostActions.openToolboxHub(nil)
        case "toolbox.open.structuredData":
            await MainActor.run { store.openTool(.structuredData) }
            await hostActions.openToolboxHub(.structuredData)
        case "toolbox.open.exifScrubber":
            await MainActor.run { store.openTool(.exifScrubber) }
            await hostActions.openToolboxHub(.exifScrubber)
        case "toolbox.open.jwtInspector":
            await MainActor.run { store.openTool(.jwtInspector) }
            await hostActions.openToolboxHub(.jwtInspector)
        default:
            break
        }
    }

    // MARK: - Desk Context & Batch Actions

    public func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
        guard let first = assets.first else { return }
        switch actionID {
        case "toolbox.desk.inspectZip":
            if case .externalReference(let bookmark, let lastPath) = first.payloadLocation,
               let url = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath) {
                await MainActor.run {
                    store.openTool(.zipTool)
                    store.inspectArchive(url: url)
                }
                await hostActions.openToolboxHub(.zipTool)
            }

        case "toolbox.desk.scrubExif":
            let images = assets.filter { $0.kind == .image }
            var publishedCount = 0
            guard let broker = activeContext?.services?.assets else { return }
            for asset in images {
                guard let data = await loadAssetBytes(asset) else { continue }
                let inspection = ToolboxEXIFService.inspect(data: data, filename: "\(asset.defaultDisplayTitle).png")
                guard let scrubbed = try? ToolboxEXIFService.scrub(inspection: inspection) else { continue }
                let outExt = (scrubbed.outputFilename as NSString).pathExtension
                let finalExt = outExt.isEmpty ? "png" : outExt
                _ = try? await broker.saveManagedBlobToDesk(
                    data: scrubbed.outputData,
                    fileExtension: finalExt,
                    kind: .image,
                    plainText: nil,
                    alias: scrubbed.outputFilename,
                    tags: ["toolbox", "exif-clean"],
                    triggerReturnFlight: false
                )
                publishedCount += 1
            }
            if publishedCount > 0 {
                await activeContext?.services?.feedback?.performHaptic(.confirmation)
            }

        case "toolbox.desk.openInStructured":
            if let text = first.readableText {
                await MainActor.run {
                    store.openTool(.structuredData)
                    store.structuredSourceFormat = .json
                    store.structuredInput = text
                    store.runFormatJSON()
                }
                await hostActions.openToolboxHub(.structuredData)
            }

        case "toolbox.desk.computeHash":
            if let data = await loadAssetBytes(first) {
                let digest = ToolboxHashAndRandomService.hash(data: data, sourceLabel: first.defaultDisplayTitle)
                await MainActor.run {
                    store.openTool(.hashRandom)
                    store.hashInputText = first.readableText ?? ""
                    store.hashExpectedInput = ""
                }
                if let pb = activeContext?.services?.pasteboard {
                    _ = await pb.writeText(digest.sha256, currentHostOnly: true)
                }
                await hostActions.openToolboxHub(.hashRandom)
            }

        default:
            break
        }
    }

    // MARK: - Weft Asset Transforms

    public func applyAssetTransform(transformID: String, asset: WeaveAsset) async throws -> PluginAssetTransformOutput {
        switch transformID {
        case "toolbox.transform.formatJSON":
            let text = asset.readableText ?? ""
            let formatted = (try? ToolboxStructuredDataService.formatJSON(text, sortedKeys: true)) ?? text
            return .text(formatted)

        case "toolbox.transform.minifyJSON":
            let text = asset.readableText ?? ""
            let minified = (try? ToolboxStructuredDataService.minifyJSON(text)) ?? text
            return .text(minified)

        case "toolbox.transform.redactSensitive":
            let text = asset.readableText ?? ""
            let style = stateLock.withLock { cachedRedactStyle }
            return .text(ToolboxTextRedactorService.redact(text, style: style).sanitizedText)

        case "toolbox.transform.base64Encode":
            let text = asset.readableText ?? ""
            return .text(ToolboxCodecService.encode(text, kind: .base64))

        case "toolbox.transform.base64Decode":
            let text = asset.readableText ?? ""
            let decoded = (try? ToolboxCodecService.decode(text, kind: .base64)) ?? text
            return .text(decoded)

        case "toolbox.transform.sha256":
            let text = asset.readableText ?? ""
            let digest = ToolboxHashAndRandomService.hash(data: Data(text.utf8), sourceLabel: asset.defaultDisplayTitle)
            return .text(digest.sha256)

        case "toolbox.transform.scrubEXIF":
            guard asset.kind == .image,
                  let data = await loadAssetBytes(asset),
                  let broker = activeContext?.services?.assets else {
                return .asset(asset)
            }
            let inspection = ToolboxEXIFService.inspect(data: data, filename: "\(asset.defaultDisplayTitle).png")
            let scrubbed = try ToolboxEXIFService.scrub(inspection: inspection)
            let outExt = (scrubbed.outputFilename as NSString).pathExtension
            let saved = try await broker.saveManagedBlobToDesk(
                data: scrubbed.outputData,
                fileExtension: outExt.isEmpty ? "png" : outExt,
                kind: .image,
                plainText: nil,
                alias: scrubbed.outputFilename,
                tags: ["toolbox", "exif-clean"],
                triggerReturnFlight: false
            )
            return .asset(saved)

        default:
            return .text(asset.readableText ?? "")
        }
    }

    // MARK: - 20-Tool Federated Workspace Search (Pinyin + Bilingual)

    public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        // Tool catalog is static metadata (zero user data), safe to search under Mist Shield too.
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lower = trimmed.lowercased()
        let localize = hostActions.localize

        var hits: [PluginSearchResult] = []
        for tool in ToolboxToolID.allCases {
            let title = localize(tool.titleKey)
            let badge = localize(tool.badgeKey)
            let haystack = "\(title) \(badge) \(tool.searchKeywords) \(tool.rawValue)"
            let direct = haystack.lowercased().contains(lower)
            let pinyin = !direct && ClipboardPinyinHelper.matchesPinyin(query: trimmed, in: haystack)
            guard direct || pinyin else { continue }
            hits.append(
                PluginSearchResult(
                    id: "toolbox.tool.\(tool.rawValue)",
                    pluginID: Self.pluginID,
                    title: title,
                    subtitle: badge,
                    iconName: Self.iconName(for: tool),
                    categoryLabel: localize("toolbox.sidebar.title"),
                    score: title.lowercased().contains(lower) ? 0.95 : 0.80
                )
            )
            if hits.count >= 8 { break }
        }
        return hits
    }

    public func openSearchResult(_ result: PluginSearchResult) async {
        let tool = ToolboxToolID(rawValue: String(result.id.dropFirst("toolbox.tool.".count)))
        await MainActor.run {
            if let tool {
                store.openTool(tool)
            } else {
                store.returnToOverview()
            }
        }
        await hostActions.openToolboxHub(tool)
    }

    // MARK: - Context Suggestions (Desk -> Toolbox handoff)

    public func evaluateContextSuggestions(for context: PluginSuggestionContext) -> [PluginContextSuggestion] {
        // Toolbox already renders its own banner; surface unified suggestions on Desk only (`ADR-009` Mist-safe).
        guard context.surface == .desk, !context.mistEnabled else { return [] }
        guard let rec = ToolboxContextRecommender.recommend(
            clipboardText: context.latestClipboardText,
            fileURL: nil,
            isImage: false,
            mistEnabled: context.mistEnabled
        ) else {
            return []
        }
        let suggestionID = "toolbox.suggest.\(rec.toolID.rawValue)"
        let capped = ToolboxClipboardSuggestion(
            toolID: rec.toolID,
            reasonKey: rec.reasonKey,
            textPayload: rec.textPayload.map { String($0.prefix(8_192)) },
            fileURL: rec.fileURL
        )
        stateLock.withLock { cachedSuggestions[suggestionID] = capped }
        let localize = hostActions.localize
        return [
            PluginContextSuggestion(
                id: suggestionID,
                pluginID: Self.pluginID,
                title: localize(rec.reasonKey),
                actionTitle: localize(rec.toolID.titleKey),
                iconName: Self.iconName(for: rec.toolID),
                confidence: 0.75
            )
        ]
    }

    public func executeContextSuggestion(_ suggestion: PluginContextSuggestion) async throws {
        guard let rec = stateLock.withLock({ cachedSuggestions[suggestion.id] }) else {
            return
        }
        await MainActor.run {
            store.applyClipboardSuggestion(rec)
        }
        await hostActions.openToolboxHub(rec.toolID)
    }

    // MARK: - Deep Links

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        switch request.action {
        case "open":
            let tool = request.parameters["tool"].flatMap(Self.resolveToolAlias)
            await MainActor.run {
                if let tool {
                    store.openTool(tool)
                } else {
                    store.returnToOverview()
                }
            }
            await hostActions.openToolboxHub(tool)
            return PluginDeepLinkResponse(succeeded: true, message: tool?.rawValue ?? "overview")
        default:
            throw PluginDeepLinkError.unsupportedAction(pluginID: Self.pluginID, action: request.action)
        }
    }

    // MARK: - Redacted Diagnostics

    public func diagnosticMetrics() async -> [String: String] {
        await MainActor.run {
            [
                "activeTool": store.activeTool?.rawValue ?? "overview",
                "favoritesCount": "\(store.favoriteTools.count)",
                "taskCount": "\(store.tasks.count)",
                "ocrLanguagePreset": store.ocrLanguagePreset.rawValue,
                "redactStyle": store.redactStyle.rawValue,
                "packExcludeMacJunk": store.packExcludeMacJunk ? "true" : "false"
            ]
        }
    }

    // MARK: - Helpers

    func loadAssetBytes(_ asset: WeaveAsset) async -> Data? {
        let repo = await MainActor.run { store.repository }
        switch asset.payloadLocation {
        case .inlineText(let text):
            return Data(text.utf8)
        case .managedBlob(let blobID, let ext):
            return try? await repo.readManagedBlob(id: blobID, fileExtension: ext)
        case .externalReference(let bookmark, let lastPath):
            guard let url = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath) else {
                return nil
            }
            return try? Data(contentsOf: url)
        }
    }

    static func resolveToolAlias(_ raw: String) -> ToolboxToolID? {
        if let exact = ToolboxToolID(rawValue: raw) { return exact }
        switch raw.lowercased() {
        case "pdf": return .pdfToolbox
        case "zip", "archive": return .zipTool
        case "ocr": return .batchOCR
        case "rename": return .batchRename
        case "image", "convert": return .imageConvert
        case "cutout": return .aiCutout
        case "stitch": return .imageStitch
        case "exif": return .exifScrubber
        case "media", "video", "gif": return .mediaTranscode
        case "json", "yaml", "csv", "plist": return .structuredData
        case "codec", "base64": return .universalCodec
        case "jwt": return .jwtInspector
        case "redact": return .textRedactor
        case "diff": return .textDiff
        case "timestamp", "cron", "time": return .timestampCron
        case "hash", "sha256", "uuid": return .hashRandom
        case "regex": return .regexLab
        case "qr", "barcode": return .qrBarcode
        case "color": return .colorWorkbench
        case "icon", "icns": return .iconSlicer
        default: return nil
        }
    }

    static func iconName(for tool: ToolboxToolID) -> String {
        switch tool {
        case .pdfToolbox: "filePDF"
        case .zipTool: "archive"
        case .batchOCR: "ocr"
        case .batchRename: "batchRename"
        case .imageConvert: "convert"
        case .aiCutout: "subjectCutout"
        case .imageStitch: "imageStitch"
        case .exifScrubber: "exifScrub"
        case .mediaTranscode: "mediaTranscode"
        case .structuredData: "jsonBraces"
        case .universalCodec: "base64"
        case .jwtInspector: "jwtToken"
        case .textRedactor: "textRedact"
        case .textDiff: "layoutSplit"
        case .timestampCron: "timestampCron"
        case .hashRandom: "hashChecksum"
        case .regexLab: "regexSparkles"
        case .qrBarcode: "qrCode"
        case .colorWorkbench: "eyedropper"
        case .iconSlicer: "iconSlicer"
        }
    }
}
