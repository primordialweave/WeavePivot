import AppKit
import ApplicationServices
import CryptoKit
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Loaded non-destructive capture studio state for editing an existing historical capture (`CAP-P0-03`, `CAP-P0-04`).

extension CapturePlugin {
    // MARK: - Live Settings Observer

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        await applySetting(key: key, value: value)
    }

    func applyAllSettings(from broker: (any PluginSettingsBroker)?) async {
        guard let broker else { return }
        let all = await broker.allValues()
        for (key, value) in all {
            await applySetting(key: key, value: value)
        }
    }

    func applySetting(key: String, value: PluginSettingValue?) async {
        await MainActor.run {
            switch key {
            case "capturePostSelectionMode":
                if let raw = value?.stringValue, let mode = CapturePostSelectionMode(rawValue: raw) {
                    coordinator.postSelectionMode = mode
                }
            case "captureVisualSnapEnabled":
                if let flag = value?.boolValue { coordinator.visualSnapEnabled = flag }
            case "captureMagnifierEnabled":
                if let flag = value?.boolValue { coordinator.magnifierEnabled = flag }
            case "captureDelaySeconds":
                if let raw = value?.stringValue, let secs = Int(raw) { coordinator.delaySeconds = secs }
            case "captureQuickAccessAutoDismiss":
                if let raw = value?.stringValue, let secs = Int(raw) { coordinator.quickAccessAutoDismissSeconds = secs }
            case "captureShutterSoundEnabled":
                if let flag = value?.boolValue { coordinator.shutterSoundEnabled = flag }
            case "captureFilenameTemplate":
                coordinator.filenameTemplate = CaptureFilenameFormatter.normalizedTemplate(value?.stringValue)
            case "captureOutputFormat":
                if let raw = value?.stringValue, let fmt = ImageOutputFormat(rawValue: raw) {
                    coordinator.outputOptions.format = fmt
                }
            case "captureCompressionQuality":
                if let raw = value?.stringValue, let q = Double(raw) {
                    coordinator.outputOptions.compressionQuality = q
                }
            case "captureDownscale1x":
                if let flag = value?.boolValue { coordinator.outputOptions.downscaleRetinaTo1x = flag }
            case "captureConvertToSRGB":
                if let flag = value?.boolValue { coordinator.outputOptions.convertToSRGB = flag }
            case "captureShowsCursor":
                if let flag = value?.boolValue { coordinator.outputOptions.showsCursor = flag }
            case "captureHideDesktopIcons":
                if let flag = value?.boolValue { coordinator.outputOptions.hideDesktopIcons = flag }
            case "captureIncludesOwnWindows":
                coordinator.includesOwnWindowsInScreenshots = value?.boolValue ?? false
            default:
                break
            }
        }
    }

    // MARK: - Executable Flow Steps

    public func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        let imageItems = inputs.filter { $0.kind == .image }
        guard !imageItems.isEmpty else { return inputs }

        switch stepID {
        case "capture.flow.smartRedact":
            let style = parameters["style"]?.stringValue ?? "mosaic"
            let includeFaces = parameters["includeFaces"]?.boolValue ?? false
            var results: [PluginFlowItem] = []
            for item in imageItems {
                if let payload = try? item.readPayloadData(),
                   let cg = Self.decodeCGImage(from: payload),
                   let redacted = await flowOperatorProvider.applySmartRedact(to: cg, styleRaw: style, includeFaces: includeFaces),
                   let png = CaptureFlowImageService.encodePNG(redacted) {
                    results.append(PluginFlowItem(kind: .image, data: png, stem: "\(item.stem)-redacted", fileExtension: "png", metadata: item.metadata))
                } else {
                    results.append(item)
                }
            }
            return results

        case "capture.flow.galleryFrame":
            let backdrop = parameters["backdrop"]?.stringValue ?? CaptureFrameBackdrop.songCeladon.rawValue
            let aspect = parameters["aspect"]?.stringValue ?? CaptureFrameAspectPreset.auto.rawValue
            let chrome = parameters["chrome"]?.stringValue ?? CaptureFrameWindowChrome.minimalMacOS.rawValue
            let autoBalance = parameters["autoBalance"]?.boolValue ?? true
            let seal = parameters["seal"]?.boolValue ?? false
            var results: [PluginFlowItem] = []
            for item in imageItems {
                if let payload = try? item.readPayloadData(),
                   let cg = Self.decodeCGImage(from: payload),
                   let framed = flowOperatorProvider.applyGalleryFrame(
                       to: cg,
                       backdropRaw: backdrop,
                       aspectRaw: aspect,
                       chromeRaw: chrome,
                       autoBalance: autoBalance,
                       sealEnabled: seal
                   ),
                   let png = CaptureFlowImageService.encodePNG(framed) {
                    results.append(PluginFlowItem(kind: .image, data: png, stem: "\(item.stem)-framed", fileExtension: "png", metadata: item.metadata))
                } else {
                    results.append(item)
                }
            }
            return results

        case "capture.flow.stitchImages":
            let axis: CaptureStitchAxis = (parameters["axis"]?.stringValue == "horizontal") ? .horizontal : .vertical
            let spacing = parameters["spacing"]?.intValue ?? 16
            let images = imageItems.compactMap { item in (try? item.readPayloadData()).flatMap(Self.decodeCGImage(from:)) }
            guard let stitched = CaptureFlowImageService.stitchImages(images, axis: axis, spacing: spacing),
                  let png = CaptureFlowImageService.encodePNG(stitched) else {
                return inputs
            }
            return [PluginFlowItem(kind: .image, data: png, stem: "capture-stitched", fileExtension: "png")]

        case "capture.flow.exportPDF":
            let images = imageItems.compactMap { item in (try? item.readPayloadData()).flatMap(Self.decodeCGImage(from:)) }
            guard let pdf = CaptureFlowImageService.exportMultiPagePDF(images: images) else {
                return inputs
            }
            return [PluginFlowItem(kind: .file, data: pdf, stem: "capture-export", fileExtension: "pdf")]

        default:
            return inputs
        }
    }

    // MARK: - Quick Commands & Shortcuts

    public func executeQuickCommand(commandID: String) async throws {
        switch commandID {
        case "capture.region":
            await hostActions.onCaptureRequested("region", nil)
        case "capture.repeatLast":
            await hostActions.onCaptureRequested("repeat", nil)
        case "capture.fullscreen":
            await hostActions.onCaptureRequested("fullscreen", nil)
        case "capture.delayed":
            await hostActions.onCaptureRequested("delayed", nil)
        case "capture.scrolling":
            await hostActions.onCaptureRequested("scrolling", nil)
        case "capture.quickRecord":
            await hostActions.onCaptureRequested("record", nil)
        case "capture.reopenLastPin":
            _ = await MainActor.run { coordinator.reopenLastClosedPin() }
        default:
            break
        }
    }

    public func executeShortcut(actionID: String) async throws {
        switch actionID {
        case GlobalShortcutAction.captureRegion.descriptor.id, GlobalShortcutAction.captureRegion.rawValue:
            await hostActions.onCaptureRequested("region", nil)
        case GlobalShortcutAction.captureRepeatLast.descriptor.id, GlobalShortcutAction.captureRepeatLast.rawValue:
            await hostActions.onCaptureRequested("repeat", nil)
        case GlobalShortcutAction.captureFullscreen.descriptor.id, GlobalShortcutAction.captureFullscreen.rawValue:
            await hostActions.onCaptureRequested("fullscreen", nil)
        case GlobalShortcutAction.captureDelayed.descriptor.id, GlobalShortcutAction.captureDelayed.rawValue:
            await hostActions.onCaptureRequested("delayed", nil)
        case GlobalShortcutAction.captureScrolling.descriptor.id, GlobalShortcutAction.captureScrolling.rawValue:
            await hostActions.onCaptureRequested("scrolling", nil)
        case GlobalShortcutAction.captureQuickRecord.descriptor.id, GlobalShortcutAction.captureQuickRecord.rawValue:
            await hostActions.onCaptureRequested("record", nil)
        default:
            break
        }
    }

    // MARK: - Desk Image Context Actions

    public func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
        let imageAssets = assets.filter { $0.kind == .image }
        guard let first = imageAssets.first else { return }
        switch actionID {
        case "capture.desk.pinToScreen":
            for asset in imageAssets.prefix(4) {
                await coordinator.pinAssetToScreen(asset)
            }
            await activeContext?.services?.feedback?.performHaptic(.confirmation)
        case "capture.desk.openInAnnotator":
            await hostActions.openCaptureStudio(first.id)
        case "capture.desk.extractOCR":
            _ = await coordinator.extractText(from: first)
            await activeContext?.services?.feedback?.performHaptic(.confirmation)
        case "capture.desk.ocrAndTranslate":
            _ = await coordinator.extractAndTranslateText(from: first)
            await activeContext?.services?.feedback?.performHaptic(.confirmation)
        default:
            break
        }
    }

    // MARK: - Weft Asset Transforms

    public func applyAssetTransform(transformID: String, asset: WeaveAsset) async throws -> PluginAssetTransformOutput {
        guard asset.kind == .image,
              let cgImage = await loadCGImage(for: asset) else {
            return .text("")
        }
        switch transformID {
        case "capture.transform.ocrExtract":
            let text = try await coordinator.textRecognizer.recognizeText(
                in: cgImage,
                languages: ["zh-Hans", "en-US"]
            )
            let cleaned = OCRTextCleaner.clean(text)
            return .text(cleaned.isEmpty ? text : cleaned)

        case "capture.transform.ocrAndTranslate":
            let rawText = try await coordinator.textRecognizer.recognizeText(
                in: cgImage,
                languages: ["zh-Hans", "zh-Hant", "en-US", "ja-JP"]
            )
            let cleaned = OCRTextCleaner.clean(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else {
                throw OfflineTranslationTransformError.emptyInput
            }
            let outcome = await coordinator.translationService.translateStrictlyOffline(
                cleaned,
                sourceCode: nil,
                targetCode: OfflineTranslationPreferences.preferredTargetCode,
                outputMode: .translatedOnly
            )
            switch outcome {
            case .translated(let translated, _, _):
                return .text(translated)
            case .languagePackNotInstalled(let src, let dst):
                throw OfflineTranslationTransformError.languagePackNotInstalled(sourceCode: src, targetCode: dst)
            case .unsupportedLanguagePair(let src, let dst):
                throw OfflineTranslationTransformError.unsupportedLanguagePair(sourceCode: src, targetCode: dst)
            case .failed(let message):
                throw OfflineTranslationTransformError.failed(message)
            }

        case "capture.transform.smartRedact":
            guard let redacted = await flowOperatorProvider.applySmartRedact(
                to: cgImage,
                styleRaw: "mosaic",
                includeFaces: false
            ), let png = CaptureFlowImageService.encodePNG(redacted),
                  let broker = activeContext?.services?.assets else {
                return .asset(asset)
            }
            let saved = try await broker.saveManagedBlobToDesk(
                data: png,
                fileExtension: "png",
                kind: .image,
                plainText: nil,
                alias: "\(asset.defaultDisplayTitle)-redacted",
                tags: ["capture", "redacted"],
                triggerReturnFlight: false
            )
            return .asset(saved)

        default:
            return .asset(asset)
        }
    }

    // MARK: - Federated Workspace Search

    public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lower = trimmed.lowercased()

        let localize = hostActions.localize
        let modes: [(id: String, titleKey: String, keywords: String, icon: String)] = [
            ("region", "shortcut.action.captureRegion", "capture screenshot 截图 区域 region snip", "capture"),
            ("scrolling", "shortcut.action.captureScrolling", "scroll long 长截屏 滚动 截图", "scrollCapture"),
            ("record", "shortcut.action.captureQuickRecord", "record video gif mp4 录屏 视频", "screenRecord"),
            ("reopenPin", "plugin.capture.cmd.reopenLastPin", "pin 贴屏 置顶 恢复", "pinOnScreen")
        ]
        var hits: [PluginSearchResult] = []
        for item in modes {
            let title = localize(item.titleKey)
            guard item.keywords.contains(lower) || title.lowercased().contains(lower) else { continue }
            hits.append(
                PluginSearchResult(
                    id: "capture.mode.\(item.id)",
                    pluginID: Self.pluginID,
                    title: title,
                    subtitle: nil,
                    iconName: item.icon,
                    categoryLabel: localize("capture.sidebar.title"),
                    score: 0.85
                )
            )
        }
        return hits
    }

    public func openSearchResult(_ result: PluginSearchResult) async {
        let mode = String(result.id.dropFirst("capture.mode.".count))
        if mode == "reopenPin" {
            _ = await MainActor.run { coordinator.reopenLastClosedPin() }
        } else {
            await hostActions.onCaptureRequested(mode, nil)
        }
    }

    // MARK: - Deep Links

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        switch request.action {
        case "open":
            let assetID = request.parameters["asset"].flatMap(UUID.init(uuidString:))
            await hostActions.openCaptureStudio(assetID)
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        case "region", "fullscreen", "repeat", "scrolling", "record":
            await hostActions.onCaptureRequested(request.action, nil)
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        case "delayed":
            let secs = request.parameters["seconds"].flatMap(Int.init)
            await hostActions.onCaptureRequested("delayed", secs)
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        case "reopenPin":
            let ok = await MainActor.run { coordinator.reopenLastClosedPin() }
            return PluginDeepLinkResponse(succeeded: ok, message: nil)
        default:
            throw PluginDeepLinkError.unsupportedAction(pluginID: Self.pluginID, action: request.action)
        }
    }

    // MARK: - Redacted Diagnostics

    public func diagnosticMetrics() async -> [String: String] {
        await MainActor.run {
            [
                "permissionState": coordinator.permissionState.rawValue,
                "postSelectionMode": coordinator.postSelectionMode.rawValue,
                "outputFormat": coordinator.outputOptions.format.rawValue,
                "activePinCount": "\(coordinator.activePinnedWindowCount)",
                "quickAccessCount": "\(coordinator.quickAccessCardCount)",
                "hasLastRect": coordinator.lastCapturedGlobalRect != nil ? "true" : "false"
            ]
        }
    }

    // MARK: - Helpers

    func loadCGImage(for asset: WeaveAsset) async -> CGImage? {
        let repo = await MainActor.run { coordinator.repository }
        let data: Data?
        switch asset.payloadLocation {
        case .managedBlob(let blobID, let ext):
            data = try? await repo.readManagedBlob(id: blobID, fileExtension: ext)
        case .externalReference(let bookmark, let lastPath):
            if let url = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath) {
                data = try? Data(contentsOf: url)
            } else {
                data = nil
            }
        case .inlineText:
            data = nil
        }
        guard let data else { return nil }
        return Self.decodeCGImage(from: data)
    }

    static func decodeCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
