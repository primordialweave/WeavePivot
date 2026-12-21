import AppKit
import ImageIO
import Observation
import QuickLookUI
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

@MainActor
@Observable
final class AssetWindowController: NSObject, NSWindowDelegate {
    struct Key: Hashable {
        let repositoryID: ObjectIdentifier
        let scope: RetentionScope
        let assetID: UUID

        init(repository: SQLiteAssetRepository, scope: RetentionScope, assetID: UUID) {
            self.repositoryID = ObjectIdentifier(repository)
            self.scope = scope
            self.assetID = assetID
        }
    }

    @ObservationIgnored private weak var lastController: ApplicationController?
    private var windows: [Key: NSWindow] = [:]
    private var opening: [Key: (id: UUID, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private var revalidation: [RetentionScope: (id: UUID, task: Task<Void, Never>)] = [:]

    isolated deinit {
        for (_, entry) in opening {
            entry.task.cancel()
        }
        opening.removeAll()
        for (_, entry) in revalidation {
            entry.task.cancel()
        }
        revalidation.removeAll()
        let activeWindows = Array(windows.values)
        windows.removeAll()
        for window in activeWindows {
            window.delegate = nil
            (window as? AssetImageWindow)?.onBundleNavigate = nil
            window.contentViewController = nil
            window.contentView = nil
            window.close()
        }
    }

    func show(
        _ asset: WeaveAsset,
        scope: RetentionScope,
        repository: SQLiteAssetRepository,
        controller: ApplicationController,
        source: WindowLaunchSource? = nil
    ) {
        lastController = controller
        controller.cancelPendingForegroundYield()
        let key = Key(repository: repository, scope: scope, assetID: asset.id)
        let launchSource = source ?? WindowLaunchSource.fallback(id: "asset.\(asset.id.uuidString)")
        let reduceMotion = controller.suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let window = windows[key] {
            if controller.windowPortalCoordinator.isFlightActive(for: window) {
                controller.windowPortalCoordinator.present(
                    window: window,
                    source: launchSource,
                    activate: !controller.automated,
                    rhythm: controller.currentUserSettings.appearance.motionRhythm,
                    reduceMotion: reduceMotion
                )
            } else {
                NSApp?.activate()
                window.makeKeyAndOrderFront(nil)
            }
            return
        }
        guard opening[key] == nil,
              controller.isCurrentAssetRepository(repository, for: scope) else { return }

        let id = UUID()
        let task = Task { @MainActor [weak self, weak controller] in
            guard let self, let controller else { return }
            defer {
                if self.opening[key]?.id == id {
                    self.opening.removeValue(forKey: key)
                }
            }
            guard let current = try? await repository.asset(id: asset.id, in: scope), !Task.isCancelled else { return }
            let (image, fileURL) = await Self.loadPreview(for: current, repository: repository)
            guard !Task.isCancelled,
                  !controller.clipboardStore.mistEnabled,
                  controller.isCurrentAssetRepository(repository, for: scope),
                  let latest = try? await repository.asset(id: asset.id, in: scope),
                  latest.payloadLocation == current.payloadLocation,
                  !Task.isCancelled,
                  !controller.clipboardStore.mistEnabled,
                  controller.isCurrentAssetRepository(repository, for: scope) else { return }

            let hub = controller.windows.hub
            let screen = hub?.screen ?? NSScreen.main
            let visible = screen?.visibleFrame
            let size = CGSize(width: min(850, visible?.width ?? 850), height: min(650, visible?.height ?? 650))
            let window = AssetImageWindow(
                contentRect: CGRect(origin: .zero, size: size),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.animationBehavior = .none
            window.backgroundColor = .clear
            window.title = latest.preferredDisplayTitle
            window.contentMinSize = CGSize(width: min(520, size.width), height: min(380, size.height))
            window.isReleasedWhenClosed = false
            window.delegate = self
            let bundle = latest.isMultiFileBundle ? AssetBundleNavigation(paths: latest.allExternalFilePaths) : nil
            window.onBundleNavigate = bundle.map { model in { step in model.move(by: step) } }
            let controllerBox = WeakApplicationControllerBox(controller)
            window.contentViewController = JadePortalHostingContainerController(
                rootView: AssetWindowContent(
                    asset: latest,
                    image: image,
                    fileURL: fileURL,
                    bundle: bundle,
                    scope: scope,
                    thumbnailService: controller.thumbnailService,
                    controllerBox: controllerBox,
                    chromeWindow: window
                )
            )
            window.applyJadeTitlebar(toolbarIdentifier: "WeavePivotAssetTitlebar")
            window.setContentSize(size)
            if let hub, hub.isVisible, let visible {
                let frame = window.frame
                window.setFrameOrigin(CGPoint(
                    x: min(max(visible.minX, hub.frame.midX - frame.width / 2), visible.maxX - frame.width),
                    y: min(max(visible.minY, hub.frame.midY - frame.height / 2), visible.maxY - frame.height)
                ))
            } else {
                window.center()
            }
            self.windows[key] = window
            controller.cancelPendingForegroundYield()
            let fallbackThumbnail: NSImage? = image.map { decoded in
                NSImage(
                    cgImage: decoded.pixels,
                    size: NSSize(width: decoded.pixels.width, height: decoded.pixels.height)
                )
            }
            let resolvedSource = launchSource.withFallbackThumbnail(fallbackThumbnail)
            let liveReduceMotion = controller.suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            controller.windowPortalCoordinator.present(
                window: window,
                source: resolvedSource,
                activate: !controller.automated,
                rhythm: controller.currentUserSettings.appearance.motionRhythm,
                reduceMotion: liveReduceMotion
            )
        }
        opening[key] = (id, task)
    }

    func closeAll(scope: RetentionScope? = nil) {
        for (key, entry) in opening where scope == nil || key.scope == scope {
            opening.removeValue(forKey: key)
            entry.task.cancel()
        }
        for (key, window) in windows where scope == nil || key.scope == scope {
            lastController?.windowPortalCoordinator.cancelImmediate(for: window, approveFinalClose: true)
            window.close()
        }
        for (currentScope, entry) in revalidation where scope == nil || currentScope == scope {
            revalidation.removeValue(forKey: currentScope)
            entry.task.cancel()
        }
    }

    func revalidate(scope: RetentionScope, repository: SQLiteAssetRepository) {
        let targetRepoID = ObjectIdentifier(repository)
        for (key, entry) in opening where key.scope == scope && key.repositoryID != targetRepoID {
            opening.removeValue(forKey: key)
            entry.task.cancel()
        }

        if let previous = revalidation.removeValue(forKey: scope) {
            previous.task.cancel()
        }

        let keys = windows.keys.filter { $0.scope == scope }
        guard !keys.isEmpty else { return }

        let id = UUID()
        let task = Task { @MainActor [weak self] in
            defer {
                if self?.revalidation[scope]?.id == id {
                    self?.revalidation.removeValue(forKey: scope)
                }
            }
            for key in keys {
                guard let self, !Task.isCancelled, let window = self.windows[key] else { continue }
                let exists = key.repositoryID == targetRepoID
                    ? (try? await repository.asset(id: key.assetID, in: scope)) != nil
                    : false
                guard !Task.isCancelled, self.windows[key] === window else { continue }
                if !exists {
                    self.lastController?.windowPortalCoordinator.cancelImmediate(for: window, approveFinalClose: true)
                    window.close()
                }
            }
        }
        revalidation[scope] = (id, task)
    }

    func isActiveWindow(_ window: NSWindow) -> Bool {
        windows.values.contains { $0 === window } && window.contentViewController != nil
    }

    func awaitPendingOpens() async {
        while let entry = opening.values.first {
            _ = await entry.task.value
        }
    }

    func activeWindow(for assetID: UUID, scope: RetentionScope, repository: SQLiteAssetRepository) -> NSWindow? {
        let key = Key(repository: repository, scope: scope, assetID: assetID)
        return windows[key]
    }

    /// Keeps source anchors for visible assets until their window has finished closing.
    func portalAssetIDs(in scope: RetentionScope, repository: SQLiteAssetRepository) -> Set<UUID> {
        let repositoryID = ObjectIdentifier(repository)
        let matchesSource: (Key) -> Bool = { $0.scope == scope && $0.repositoryID == repositoryID }
        var ids = Set(windows.keys.lazy.filter(matchesSource).map(\.assetID))
        ids.formUnion(opening.keys.lazy.filter(matchesSource).map(\.assetID))
        return ids
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let controller = lastController else { return true }
        let reduceMotion = controller.suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        return controller.windowPortalCoordinator.interceptClose(
            window: sender,
            rhythm: controller.currentUserSettings.appearance.motionRhythm,
            reduceMotion: reduceMotion
        ) { [weak sender] in
            sender?.close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let key = windows.first(where: { $0.value === window })?.key else { return }
        lastController?.windowPortalCoordinator.forget(window: window)
        windows.removeValue(forKey: key)
        (window as? AssetImageWindow)?.onBundleNavigate = nil
        window.contentViewController = nil
        window.contentView = nil
        lastController?.scheduleForegroundYieldIfNoInteractiveWindowsRemain(excluding: window)
    }

    struct EditableImage: Sendable {
        let pixels: CGImage
        let originalFile: URL?
    }

    static func loadImage(for asset: WeaveAsset, repository: SQLiteAssetRepository) async -> EditableImage? {
        await loadPreview(for: asset, repository: repository).image
    }

    private static func loadPreview(
        for asset: WeaveAsset, repository: SQLiteAssetRepository
    ) async -> (image: EditableImage?, fileURL: URL?) {
        guard !asset.isMultiFileBundle else { return (nil, nil) }
        switch asset.payloadLocation {
        case .inlineText:
            return (nil, nil)
        case let .managedBlob(blobID, fileExtension):
            guard asset.kind == .image ||
                    UTType(filenameExtension: fileExtension)?.conforms(to: .image) == true,
                  let data = try? await repository.readManagedBlob(id: blobID, fileExtension: fileExtension),
                  !Task.isCancelled else { return (nil, nil) }
            let image = await Task.detached(priority: .userInitiated) { () -> EditableImage? in
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let pixels = decodeImage(source) else { return nil }
                return EditableImage(pixels: pixels, originalFile: nil)
            }.value
            return (image, nil)
        case let .externalReference(bookmarkData, lastKnownPath):
            return await Task.detached(priority: .userInitiated) { () -> (EditableImage?, URL?) in
                let path = lastKnownPath.hasPrefix("/") ? lastKnownPath : ""
                guard let url = ExternalAssetHelpers.resolveExternalURL(bookmarkData: bookmarkData, lastKnownPath: path),
                      url.isFileURL else { return (nil, nil) }
                let image = decodeExternalImage(at: url, knownImage: asset.kind == .image)
                return (image, url)
            }.value
        }
    }

    static func loadImage(at url: URL) async -> EditableImage? {
        await Task.detached(priority: .userInitiated) {
            decodeExternalImage(at: url, knownImage: false)
        }.value
    }

    private nonisolated static func decodeExternalImage(at url: URL, knownImage: Bool) -> EditableImage? {
        guard case .success(let resolvedURL) = PathSafetyGuard.validateIncomingFileURL(url),
              (try? resolvedURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              knownImage || UTType(filenameExtension: resolvedURL.pathExtension)?.conforms(to: .image) == true,
              let source = CGImageSourceCreateWithURL(resolvedURL as CFURL, nil),
              let pixels = decodeImage(source) else { return nil }
        return EditableImage(pixels: pixels, originalFile: resolvedURL)
    }

    private nonisolated static func decodeImage(_ source: CGImageSource) -> CGImage? {
        guard let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0,
              width <= ToolboxImageStudioService.maxStitchTotalPixels / height else { return nil }
        // ImageIO applies source orientation while preserving the full pixel dimensions.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

@MainActor
final class WeakApplicationControllerBox {
    weak var value: ApplicationController?

    init(_ value: ApplicationController?) {
        self.value = value
    }
}

@MainActor
struct AssetWindowContent: View {
    let asset: WeaveAsset
    let image: AssetWindowController.EditableImage?
    let fileURL: URL?
    let bundle: AssetBundleNavigation?
    let scope: RetentionScope
    let thumbnailService: ThumbnailService
    let controllerBox: WeakApplicationControllerBox
    weak var chromeWindow: NSWindow?

    @State private var imageDocument = CaptureAnnotationDocument()
    @State private var showingTranslationSplit = false

    private var translatableText: String? {
        guard bundle == nil,
              image == nil,
              !asset.payloadLocation.isExternalUserFile,
              let readable = asset.readableText,
              !readable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return readable
    }

    var body: some View {
        if let controller = controllerBox.value {
            let appearanceState = controller.appearanceState
            let _ = appearanceState.language
            VStack(spacing: 0) {
                ZStack(alignment: .trailing) {
                    titlebar
                    if translatableText != nil, !controller.clipboardStore.mistEnabled {
                        JadeIconButton(
                            icon: .translateText,
                            title: controller.text(
                                showingTranslationSplit
                                    ? "plugin.translation.hideSplit"
                                    : "plugin.translation.showSplit"
                            ),
                            selected: showingTranslationSplit,
                            size: 28
                        ) {
                            showingTranslationSplit.toggle()
                        }
                        .padding(.trailing, 14)
                    }
                }
                workspace(controller: controller)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .jadeSurface(.shell, radius: 21)
                    .padding([.horizontal, .bottom], JadeLayout.windowInset)
            }
            .onChange(of: controller.clipboardStore.mistEnabled) { _, active in
                if active {
                    showingTranslationSplit = false
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .background { JadeWallpaper().ignoresSafeArea() }
            .foregroundStyle(JadePalette.ink)
            .environment(\.jadeAccentMaterial, appearanceState.accentMaterial)
            .environment(\.jadeAppearance, appearanceState.appearancePreferences)
            .environment(\.jadeTypography, JadeTypographyScale(preferences: appearanceState.appearancePreferences))
            .environment(\.jadeLanguage, appearanceState.language)
            .environment(\.colorScheme, appearanceState.resolvedColorScheme)
            .fontDesign(appearanceState.appearancePreferences.fontStyle.swiftUIDesign)
        }
    }

    private var titlebar: some View {
        let currentFile = bundle?.selectedURL
        let icon = currentFile.map { JadeIconName.forFileName($0.lastPathComponent) } ?? JadeIconName.forAsset(asset)
        return HStack(spacing: 8) {
            JadeGlyph(icon, size: 24)
                .accessibilityHidden(true)
            JadeAssetTitlePlaque(title: currentFile?.lastPathComponent ?? asset.preferredDisplayTitle, size: .standard)
                .accessibilityAddTraits(.isHeader)
        }
        // Symmetric inset clears the native `.unified` traffic lights (52 pt titlebar) while centering the plaque;
        // hit-testing passes through to AppKit for native traffic lights, window dragging, and double-click zoom.
        .padding(.horizontal, 90)
        .frame(maxWidth: .infinity, minHeight: 52)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func workspace(controller: ApplicationController) -> some View {
        if let bundle {
            AssetBundleWorkspace(
                navigation: bundle,
                service: thumbnailService,
                localize: { [weak controller] key in controller?.text(key) ?? key },
                imageEditor: imageEditor
            )
        } else if let image {
            imageEditor(image, asset.preferredDisplayTitle, $imageDocument)
        } else if asset.payloadLocation.isExternalUserFile {
            AssetFilePreview(url: fileURL, localize: { [weak controller] key in controller?.text(key) ?? key })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(.rect(cornerRadius: 12))
                .jadeSurface(.inset, radius: 12)
                .padding(JadeSpacing.sm)
        } else if asset.kind == .text, let code = asset.readableText, code.utf8.count <= AssetSourceDocument.byteLimit,
                  case .bambooCodeSlip(let tag) = WeftArtifactClassifier.classify(asset) {
            bilingualSplitContainer(controller: controller, sourceText: code) {
                AssetInlineSourcePreview(code: code, language: SourceCodeLanguage.infer(fromTag: tag) ?? .other)
                    .padding(JadeSpacing.sm)
            }
        } else {
            bilingualSplitContainer(controller: controller, sourceText: translatableText) {
                GeometryReader { proxy in
                    let desk = scope == .deskResident
                    JadeInspectorArtifactPreviewCard(
                        asset: asset,
                        height: max(180, proxy.size.height - 32),
                        thumbnail: desk ? controller.deskStore.thumbnails[asset.id] : controller.clipboardStore.thumbnails[asset.id],
                        bundleThumbnails: desk ? controller.deskStore.filePathThumbnails : controller.clipboardStore.filePathThumbnails,
                        isMasked: false,
                        fileFallbackIcon: JadeIconName.forAsset(asset),
                        onOpenURL: { url in
                            guard AssetContextDetector.isAllowedExternalWebURL(url) else { return }
                            NSWorkspace.shared.open(url)
                        }
                    )
                    .padding(16)
                }
            }
        }
    }

    @ViewBuilder
    private func bilingualSplitContainer<Primary: View>(
        controller: ApplicationController,
        sourceText: String?,
        @ViewBuilder primary: () -> Primary
    ) -> some View {
        if showingTranslationSplit,
           let sourceText,
           !controller.clipboardStore.mistEnabled {
            let box = controllerBox
            HStack(spacing: 0) {
                primary()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                JadeDivider(orientation: .vertical)
                JadeBilingualTextSplitPane(
                    sourceText: sourceText,
                    localize: { key in box.value?.text(key) ?? key },
                    onCopy: { translated in
                        guard let current = box.value, !current.clipboardStore.mistEnabled else { return }
                        let copied = current.writeSuppressedTextToPasteboard(translated)
                        showCopyFeedback(copied, controller: current)
                    },
                    onSaveToDesk: { translated in
                        guard let current = box.value, !current.clipboardStore.mistEnabled else { return false }
                        let saved = await current.deskStore.saveTextToDesk(
                            translated,
                            title: current.text("capture.vision.translate")
                        ) != nil
                        if saved {
                            JadeToastPresenter.shared.show(
                                current.text("island.result.collected"),
                                tone: .success,
                                in: chromeWindow
                            )
                        }
                        return saved
                    },
                    onClose: {
                        showingTranslationSplit = false
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            primary()
        }
    }

    private func imageEditor(
        _ image: AssetWindowController.EditableImage,
        _ name: String,
        _ document: Binding<CaptureAnnotationDocument>
    ) -> AssetImageEditorView {
        let box = controllerBox
        return AssetImageEditorView(
            image: image.pixels,
            suggestedName: name,
            sourceURL: image.originalFile,
            localize: { key in box.value?.text(key) ?? key },
            onCopyText: { selection in
                guard let controller = box.value, !controller.clipboardStore.mistEnabled else { return }
                let copied = controller.clipboardStore.copyRecognizedText(selection, forceCurrentHostOnly: true)
                showCopyFeedback(copied, controller: controller)
            },
            onCopyColor: { color in
                guard let controller = box.value, !controller.clipboardStore.mistEnabled else { return }
                showCopyFeedback(
                    controller.writeSuppressedTextToPasteboard(color),
                    controller: controller,
                    detail: color
                )
            },
            isMistEnabled: { box.value?.clipboardStore.mistEnabled ?? true },
            document: document
        )
    }

    private func showCopyFeedback(
        _ copied: Bool,
        controller: ApplicationController,
        detail: String? = nil
    ) {
        let base = controller.text(copied ? "clipboard.copied" : "clipboard.copyFailed")
        let message = if copied, let detail, !detail.isEmpty {
            "\(base) \(detail)"
        } else {
            base
        }
        JadeToastPresenter.shared.show(message, tone: copied ? .success : .error, in: chromeWindow)
        _ = controller.voiceOverAnnouncer.announce(message)
    }
}

@MainActor
@Observable
final class AssetBundleNavigation {
    let urls: [URL]
    private(set) var selection: Int?
    private(set) var overviewOffset = 0

    private var maxOverviewOffset: Int { max(0, urls.count - 3) }

    init(paths: [String]) {
        urls = paths.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0) }
    }

    var visibleIndices: Range<Int> {
        let first = min(max(0, overviewOffset), maxOverviewOffset)
        return first..<min(first + 3, urls.count)
    }

    var selectedURL: URL? { selection.map { urls[$0] } }
    var canMovePrevious: Bool {
        if let selection { return selection > 0 }
        return overviewOffset > 0
    }
    var canMoveNext: Bool {
        if let selection { return selection < urls.count - 1 }
        return overviewOffset < maxOverviewOffset
    }

    func select(_ index: Int) {
        guard urls.indices.contains(index) else { return }
        selection = index
        overviewOffset = min(max(0, index - 1), maxOverviewOffset)
    }

    func move(by step: Int) {
        if let selection {
            select(selection + step)
        } else {
            overviewOffset = min(max(0, overviewOffset + step), maxOverviewOffset)
        }
    }

    func showOverview() {
        selection = nil
    }

    func jumpToOverviewOffset(_ offset: Int) {
        selection = nil
        overviewOffset = min(max(0, offset), maxOverviewOffset)
    }
}

struct BoundedAnnotationDocumentCache {
    static let defaultLimit = 16
    let limit: Int
    private var entries: [URL: CaptureAnnotationDocument] = [:]
    private var accessOrder: [URL] = []

    init(limit: Int = Self.defaultLimit) {
        self.limit = max(1, limit)
    }

    var count: Int { entries.count }

    func document(for url: URL) -> CaptureAnnotationDocument? {
        entries[url]
    }

    mutating func touch(_ url: URL) {
        guard entries[url] != nil else { return }
        accessOrder.removeAll { $0 == url }
        accessOrder.append(url)
    }

    mutating func set(_ document: CaptureAnnotationDocument, for url: URL) {
        if document.isEmpty && !document.canUndo && !document.canRedo {
            entries.removeValue(forKey: url)
            accessOrder.removeAll { $0 == url }
            return
        }
        entries[url] = document
        accessOrder.removeAll { $0 == url }
        accessOrder.append(url)
        while entries.count > limit, let oldest = accessOrder.first {
            accessOrder.removeFirst()
            entries.removeValue(forKey: oldest)
        }
    }
}

private struct AssetBundleWorkspace: View {
    let navigation: AssetBundleNavigation
    let service: ThumbnailService
    let localize: (String) -> String
    let imageEditor: (AssetWindowController.EditableImage, String, Binding<CaptureAnnotationDocument>) -> AssetImageEditorView

    @State private var thumbnails: [Int: NSImage] = [:]
    @State private var imageDocuments = BoundedAnnotationDocumentCache()

    var body: some View {
        let indices = navigation.selection == nil ? navigation.visibleIndices : 0..<0
        AssetBundlePreview(
            entries: indices.map {
                AssetBundlePreviewEntry(index: $0, url: navigation.urls[$0], thumbnail: thumbnails[$0])
            },
            totalCount: navigation.urls.count,
            overviewOffset: navigation.overviewOffset,
            selectedIndex: navigation.selection,
            canMovePrevious: navigation.canMovePrevious,
            canMoveNext: navigation.canMoveNext,
            localize: localize,
            onPreview: navigation.select,
            onMovePrevious: { navigation.move(by: -1) },
            onMoveNext: { navigation.move(by: 1) },
            onJumpToOverviewOffset: navigation.jumpToOverviewOffset,
            onShowOverview: navigation.showOverview
        ) {
            if let url = navigation.selectedURL {
                AssetBundleFileContent(url: url, localize: localize) { image in
                    imageEditor(image, url.lastPathComponent, imageDocument(for: url))
                }
                .id(url)
            }
        }
        .onChange(of: navigation.selectedURL) { _, url in
            if let url {
                imageDocuments.touch(url)
            }
        }
        .task(id: indices) {
            guard !indices.isEmpty else { return }
            thumbnails = thumbnails.filter { indices.contains($0.key) }
            await withTaskGroup(of: (Int, Data?).self) { group in
                for index in indices where thumbnails[index] == nil {
                    let path = navigation.urls[index].path
                    group.addTask {
                        await (index, service.thumbnailData(forFilePath: path, maxPixelSize: 640))
                    }
                }
                for await (index, data) in group {
                    guard !Task.isCancelled, let data, let image = NSImage(data: data) else { continue }
                    thumbnails[index] = image
                }
            }
        }
    }

    private func imageDocument(for url: URL) -> Binding<CaptureAnnotationDocument> {
        Binding {
            imageDocuments.document(for: url) ?? CaptureAnnotationDocument()
        } set: { document in
            imageDocuments.set(document, for: url)
        }
    }
}

private struct AssetBundleFileContent<ImageEditor: View>: View {
    let url: URL
    let localize: (String) -> String
    @ViewBuilder let imageEditor: (AssetWindowController.EditableImage) -> ImageEditor

    @State private var image: AssetWindowController.EditableImage?
    @State private var triedImageDecode = false

    private var isImage: Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }

    var body: some View {
        ZStack {
            Color.clear
                .accessibilityHidden(true)
            if let image {
                imageEditor(image)
            } else if !isImage || triedImageDecode {
                AssetFilePreview(url: url, localize: localize)
            }
        }
        .task {
            guard isImage else { return }
            let loaded = await AssetWindowController.loadImage(at: url)
            guard !Task.isCancelled else { return }
            image = loaded
            triedImageDecode = true
        }
    }
}

private struct AssetFilePreview: View {
    private enum Content: Sendable {
        case source(AssetSourceDocument)
        case quickLook(URL)
        case unavailable
    }

    @Environment(\.jadeTypography) private var typography
    @State private var content: Content?

    let url: URL?
    let localize: (String) -> String

    var body: some View {
        ZStack {
            Color.clear.accessibilityHidden(true)
            switch content {
            case .source(let document):
                AssetBambooWorkspace(document: document)
            case .quickLook(let url):
                EmbeddedAssetFilePreview(url: url)
            case .unavailable:
                let message = localize("component.asset.missingSource")
                Text(message)
                    .font(typography.body)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .multilineTextAlignment(.center)
                    .padding(JadeSpacing.md)
                    .accessibilityLabel(message)
            case nil:
                EmptyView()
            }
        }
        .task(id: url) {
            let loaded = await Task.detached(priority: .userInitiated) { [url] in
                Self.load(url)
            }.value
            guard !Task.isCancelled else { return }
            content = loaded
        }
    }

    private nonisolated static func load(_ url: URL?) -> Content {
        guard let url, case .success(let resolvedURL) = PathSafetyGuard.validateIncomingFileURL(url),
              let values = try? resolvedURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey]),
              values.isRegularFile == true || values.isDirectory == true,
              FileManager.default.isReadableFile(atPath: resolvedURL.path) else { return .unavailable }

        if values.isRegularFile == true, ["ts", "mts"].contains(url.pathExtension.lowercased()),
           SourceFileReader.isMPEGTransportStream(at: resolvedURL) {
            return .quickLook(url)
        }
        if values.isRegularFile == true, let language = SourceCodeLanguage.infer(fromPath: url.path),
           let size = values.fileSize, size <= AssetSourceDocument.byteLimit,
           let source = SourceFileReader.readUTF8(at: resolvedURL, byteLimit: AssetSourceDocument.byteLimit) {
            return .source(AssetSourceDocument(text: source, language: language))
        }
        return .quickLook(url)
    }
}

private struct AssetSourceDocument: Sendable {
    static let byteLimit = 512 * 1024

    let id = UUID()
    let text: String
    let language: SourceCodeLanguage
    let tokens: [SourceSyntaxHighlighter.Token]

    init(text: String, language: SourceCodeLanguage) {
        self.text = text
        self.language = language
        self.tokens = SourceSyntaxHighlighter.tokens(in: text, language: language)
    }
}

private struct AssetInlineSourcePreview: View {
    let code: String
    let language: SourceCodeLanguage
    @State private var document: AssetSourceDocument?

    var body: some View {
        ZStack {
            Color.clear.accessibilityHidden(true)
            if let document {
                AssetBambooWorkspace(document: document)
            }
        }
        .task {
            let source = await Task.detached(priority: .userInitiated) { [code, language] in
                AssetSourceDocument(text: code, language: language)
            }.value
            guard !Task.isCancelled else { return }
            document = source
        }
    }
}

private struct AssetBambooWorkspace: View {
    let document: AssetSourceDocument

    @Environment(\.jadeTypography) private var typography
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @State private var renderedText: (presentation: JadeReadOnlyTextView.Presentation, attributed: JadeSendableAttributedText)?

    private var isDark: Bool { colorScheme == .dark }
    private var highContrast: Bool { contrast == .increased }
    private var useOpaqueSurface: Bool { reduceTransparency || forceOpaqueFallback || highContrast }
    private var currentPresentation: JadeReadOnlyTextView.Presentation {
        JadeReadOnlyTextView.Presentation(
            documentID: document.id,
            fontSize: typography.pointSize(base: 13, isCode: true),
            isDark: isDark,
            highContrast: highContrast
        )
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let presentation = currentPresentation
        VStack(alignment: .trailing, spacing: 5) {
            Group {
                if let renderedText {
                    JadeReadOnlyTextView(
                        presentation: renderedText.presentation,
                        attributedText: renderedText.attributed,
                        accessibilityIdentifier: "asset.source.text"
                    )
                } else {
                    Color.clear.accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                WeftBambooBacking.wellColor(isDark: isDark, opaque: useOpaqueSurface),
                in: .rect(cornerRadius: 8)
            )
            .clipShape(.rect(cornerRadius: 8))

            WeftBambooLanguageSeal(tag: document.language.tag, fontSize: 11)
        }
        .padding(.horizontal, 15)
        .padding(.top, 22)
        .padding(.bottom, 18)
        .background {
            WeftBambooBacking(reduceTransparency: useOpaqueSurface)
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(JadePalette.ink.opacity(0.14), lineWidth: 1).allowsHitTesting(false) }
        .accessibilityIdentifier("asset.source.bamboo")
        .task(id: presentation) {
            let doc = document
            let target = presentation
            let worker = Task.detached(priority: .userInitiated) {
                JadeSendableAttributedText(value: SourceSyntaxHighlighter.buildAttributedString(
                    text: doc.text,
                    tokens: doc.tokens,
                    fontSize: target.fontSize,
                    isDark: target.isDark,
                    highContrast: target.highContrast
                ))
            }
            let built = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled else { return }
            renderedText = (target, built)
        }
    }
}

private struct EmbeddedAssetFilePreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSView {
        guard let preview = QLPreviewView(frame: .zero, style: .normal) else { return NSView() }
        preview.autostarts = false
        preview.shouldCloseWithWindow = false
        preview.previewItem = url as NSURL
        return preview
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let preview = view as? QLPreviewView else { return }
        if preview.previewItem?.previewItemURL != url {
            preview.previewItem = url as NSURL
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: ()) {
        (view as? QLPreviewView)?.close()
    }
}

@MainActor
extension ApplicationController {
    func isCurrentAssetRepository(_ repository: SQLiteAssetRepository, for scope: RetentionScope) -> Bool {
        switch scope {
        case .clipboardHistory:
            return clipboardStore.repository === repository
        case .deskResident, .captureHistory:
            return deskStore.repository === repository
        }
    }

    func openDeskAssetWindow(_ asset: WeaveAsset) {
        guard !deskStore.mistEnabled else { return }
        let source = makeAssetLaunchSource(
            assetID: asset.id,
            scope: .deskResident,
            thumbnail: deskStore.thumbnails[asset.id]
        )
        assetWindows.show(
            asset,
            scope: .deskResident,
            repository: deskStore.repository,
            controller: self,
            source: source
        )
    }

    func openClipboardAssetWindow(_ asset: WeaveAsset) {
        guard !clipboardStore.mistEnabled else { return }
        let source = makeAssetLaunchSource(
            assetID: asset.id,
            scope: .clipboardHistory,
            thumbnail: clipboardStore.thumbnails[asset.id]
        )
        assetWindows.show(
            asset,
            scope: .clipboardHistory,
            repository: clipboardStore.repository,
            controller: self,
            source: source
        )
    }
}
