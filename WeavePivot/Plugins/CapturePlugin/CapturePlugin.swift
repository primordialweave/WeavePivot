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
import WeaveMediaUI

/// Loaded non-destructive capture studio state for editing an existing historical capture (`CAP-P0-03`, `CAP-P0-04`).

/// Thread-safe bridge connecting `WeaveKernel.WorkflowOrchestrator` to `CapturePlugin`'s offline
/// Smart Redact & Song-Porcelain Gallery Frame engines with zero cross-plugin coupling (`CAP-P3-03`).
public final class CaptureFlowOperatorBridge: CaptureFlowOperatorProviding, @unchecked Sendable {
    private weak var coordinator: CaptureCoordinator?
    private let detectCandidates: @Sendable (CGImage, [String]) async -> [CaptureRedactionCandidate]

    public init(coordinator: CaptureCoordinator?) {
        self.coordinator = coordinator
        self.detectCandidates = { image, patterns in
            await CaptureSmartRedactEngine.detectCandidates(in: image, customPatterns: patterns)
        }
    }

    init(
        coordinator: CaptureCoordinator?,
        detectCandidates: @escaping @Sendable (CGImage, [String]) async -> [CaptureRedactionCandidate]
    ) {
        self.coordinator = coordinator
        self.detectCandidates = detectCandidates
    }

    public func applySmartRedact(to image: CGImage, styleRaw: String, includeFaces: Bool) async -> CGImage? {
        let customPatterns: [String] = await MainActor.run { [weak self] in
            self?.coordinator?.sensitiveRegexPatterns ?? []
        }
        let detected = await detectCandidates(image, customPatterns)
        let candidates = includeFaces ? detected : detected.filter { $0.category != .face }
        guard !candidates.isEmpty else { return image }
        let style = CaptureRedactionStyle(rawValue: styleRaw) ?? .secureMosaic
        var doc = CaptureAnnotationDocument()
        _ = CaptureSmartRedactEngine.applyCandidates(candidates, style: style, to: &doc)
        return doc.render(onto: image) ?? image
    }

    public func applyGalleryFrame(
        to image: CGImage,
        backdropRaw: String,
        aspectRaw: String,
        chromeRaw: String,
        autoBalance: Bool,
        sealEnabled: Bool
    ) -> CGImage? {
        let config = CaptureGalleryFrameConfig(
            isEnabled: true,
            backdrop: CaptureFrameBackdrop(rawValue: backdropRaw) ?? .songCeladon,
            aspectPreset: CaptureFrameAspectPreset(rawValue: aspectRaw) ?? .auto,
            windowChrome: CaptureFrameWindowChrome(rawValue: chromeRaw) ?? .minimalMacOS,
            autoBalancePadding: autoBalance,
            showsVermilionSeal: sealEnabled
        )
        return CaptureGalleryFrameRenderer.render(image: image, config: config) ?? image
    }
}

/// Decoupled host hooks injected by `App/` so `CapturePlugin` never imports AppKit shell views
/// or sibling plugins (`BKD-03`, `ADR-016`).
public struct CapturePluginHostActions: Sendable {
    public var openCaptureStudio: @MainActor (UUID?) -> Void
    public var onCaptureRequested: @MainActor (String, Int?) -> Void
    public var localize: @Sendable (String) -> String

    public init(
        openCaptureStudio: @escaping @MainActor (UUID?) -> Void = { _ in },
        onCaptureRequested: @escaping @MainActor (String, Int?) -> Void = { _, _ in },
        localize: @escaping @Sendable (String) -> String = { $0 }
    ) {
        self.openCaptureStudio = openCaptureStudio
        self.onCaptureRequested = onCaptureRequested
        self.localize = localize
    }
}

/// Built-in Screen Capture Plugin (`CAP-01`, `CAP-P0-01..05`, `CAP-P1-01..07`, `CAP-P2-01..06`, `CAP-P3-01..04`, `ADR-016`, `ADR-022`).
/// Upgraded to full microkernel contracts: executable Flow steps, QuickCommands, Shortcuts,
/// Desk image actions (Pin / Annotate / OCR), Weft transforms (OCR / Smart Redact),
/// federated search, live `PluginSettingsObserving`, `weavepivot://` deep links, and redacted diagnostics.
public final class CapturePlugin: @unchecked Sendable,
    WeavePlugin,
    IslandPanelContributing,
    FlowStepExecuting,
    QuickCommandExecuting,
    ShortcutExecuting,
    DeskContextExecuting,
    AssetTransformContributing,
    WorkspaceSearchContributing,
    SettingsContributing,
    PluginSettingsObserving,
    DeepLinkContributing,
    DiagnosticContributing
{
    public static let pluginID = BuiltInPluginID.capture

    public let manifest: PluginManifest
    public let acceptedDropTypeIdentifiers: [String] = []
    public let flowSteps: [FlowStepDescriptor] = [
        FlowStepDescriptor(
            id: "capture.flow.smartRedact",
            titleKey: "flow.step.kind.captureSmartRedact",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "mosaic",
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "redact mosaic privacy capture tuomin damai"
        ),
        FlowStepDescriptor(
            id: "capture.flow.galleryFrame",
            titleKey: "flow.step.kind.captureGalleryFrame",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "galleryFrame",
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "frame gallery song celadon zhuangbiao"
        ),
        FlowStepDescriptor(
            id: "capture.flow.stitchImages",
            titleKey: "flow.step.kind.captureStitchImages",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "imageStitch",
            category: .imageMedia,
            supportsPerItemConcurrency: false,
            keywords: "stitch combine long image pinjie"
        ),
        FlowStepDescriptor(
            id: "capture.flow.exportPDF",
            titleKey: "flow.step.kind.captureExportPDF",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["com.adobe.pdf"],
            iconName: "filePDF",
            category: .document,
            supportsPerItemConcurrency: false,
            keywords: "pdf export multi page daochu"
        )
    ]
    public lazy var flowOperatorProvider: any CaptureFlowOperatorProviding = CaptureFlowOperatorBridge(coordinator: coordinator)
    public let quickCommands = [
        QuickCommandDescriptor(
            id: "capture.region",
            titleKey: "shortcut.action.captureRegion",
            iconSystemName: "capture"
        ),
        QuickCommandDescriptor(
            id: "capture.repeatLast",
            titleKey: "shortcut.action.captureRepeatLast",
            iconSystemName: "refresh"
        ),
        QuickCommandDescriptor(
            id: "capture.fullscreen",
            titleKey: "shortcut.action.captureFullscreen",
            iconSystemName: "desktop"
        ),
        QuickCommandDescriptor(
            id: "capture.delayed",
            titleKey: "shortcut.action.captureDelayed",
            iconSystemName: "clock"
        ),
        QuickCommandDescriptor(
            id: "capture.scrolling",
            titleKey: "shortcut.action.captureScrolling",
            iconSystemName: "scrollCapture"
        ),
        QuickCommandDescriptor(
            id: "capture.quickRecord",
            titleKey: "shortcut.action.captureQuickRecord",
            iconSystemName: "screenRecord"
        ),
        QuickCommandDescriptor(
            id: "capture.reopenLastPin",
            titleKey: "plugin.capture.cmd.reopenLastPin",
            iconSystemName: "pinOnScreen"
        )
    ]
    public let shortcutDescriptors: [PluginShortcutDescriptor] = [
        GlobalShortcutAction.captureRegion.descriptor,
        GlobalShortcutAction.captureRepeatLast.descriptor,
        GlobalShortcutAction.captureFullscreen.descriptor,
        GlobalShortcutAction.captureDelayed.descriptor,
        GlobalShortcutAction.captureScrolling.descriptor,
        GlobalShortcutAction.captureQuickRecord.descriptor
    ]
    public let deskContextActions: [DeskContextActionDescriptor] = [
        DeskContextActionDescriptor(
            id: "capture.desk.pinToScreen",
            titleKey: "plugin.capture.context.pinToScreen",
            supportedTypeIdentifiers: ["public.image"],
            iconSystemName: "pinOnScreen"
        ),
        DeskContextActionDescriptor(
            id: "capture.desk.openInAnnotator",
            titleKey: "plugin.capture.context.openInAnnotator",
            supportedTypeIdentifiers: ["public.image"],
            iconSystemName: "pencil"
        ),
        DeskContextActionDescriptor(
            id: "capture.desk.extractOCR",
            titleKey: "plugin.capture.context.extractOCR",
            supportedTypeIdentifiers: ["public.image"],
            iconSystemName: "ocr"
        ),
        DeskContextActionDescriptor(
            id: "capture.desk.ocrAndTranslate",
            titleKey: "plugin.capture.context.ocrAndTranslate",
            supportedTypeIdentifiers: ["public.image"],
            iconSystemName: "translateText"
        )
    ]
    public let assetTransforms: [PluginAssetTransformDescriptor] = [
        PluginAssetTransformDescriptor(
            id: "capture.transform.ocrExtract",
            pluginID: CapturePlugin.pluginID,
            titleKey: "plugin.capture.transform.ocrExtract",
            iconName: "ocr",
            supportedKinds: [.image]
        ),
        PluginAssetTransformDescriptor(
            id: "capture.transform.ocrAndTranslate",
            pluginID: CapturePlugin.pluginID,
            titleKey: "plugin.capture.transform.ocrAndTranslate",
            iconName: "translateText",
            supportedKinds: [.image]
        ),
        PluginAssetTransformDescriptor(
            id: "capture.transform.smartRedact",
            pluginID: CapturePlugin.pluginID,
            titleKey: "plugin.capture.transform.smartRedact",
            iconName: "mosaic",
            supportedKinds: [.image]
        )
    ]
    public let supportedDeepLinkActions = ["open", "region", "fullscreen", "repeat", "delayed", "scrolling", "record", "reopenPin"]
    public let mistSafeDeepLinkActions: Set<String> = ["open"]
    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: CapturePlugin.pluginID,
        titleKey: "capture.sidebar.title",
        iconName: "capture",
        order: 20,
        presentation: .declarative(
            PluginSettingsSchema(
                schemaVersion: 5,
                sections: [
                    PluginSettingSection(
                        id: "capture.workflow",
                        titleKey: "settings.capture.workflowSection",
                        fields: [
                            PluginSettingField(
                                id: "capturePostSelectionMode",
                                titleKey: "settings.capture.postSelectionMode",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "inlineAnnotate", titleKey: "settings.capture.mode.inline"),
                                        PluginSettingOption(id: "quickAccess", titleKey: "settings.capture.mode.quickAccess"),
                                        PluginSettingOption(id: "autoHangWeft", titleKey: "settings.capture.mode.weft")
                                    ],
                                    defaultOptionID: "inlineAnnotate"
                                )
                            ),
                            PluginSettingField(
                                id: "captureQuickAccessAutoDismiss",
                                titleKey: "settings.capture.quickAccessAutoDismiss",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "0", titleKey: "settings.capture.autoDismiss.off"),
                                        PluginSettingOption(id: "10", titleKey: "settings.capture.autoDismiss.10s"),
                                        PluginSettingOption(id: "30", titleKey: "settings.capture.autoDismiss.30s")
                                    ],
                                    defaultOptionID: "0"
                                )
                            ),
                            PluginSettingField(
                                id: "captureVisualSnapEnabled",
                                titleKey: "settings.capture.visualSnap",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: "captureMagnifierEnabled",
                                titleKey: "settings.capture.magnifier",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: "captureShowsCursor",
                                titleKey: "settings.capture.showsCursor",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: "captureHideDesktopIcons",
                                titleKey: "settings.capture.hideDesktopIcons",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: "captureIncludesOwnWindows",
                                titleKey: "settings.capture.includesOwnWindows",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: "captureDelaySeconds",
                                titleKey: "settings.capture.delaySeconds",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "3", titleKey: "settings.capture.delay.3s"),
                                        PluginSettingOption(id: "5", titleKey: "settings.capture.delay.5s"),
                                        PluginSettingOption(id: "10", titleKey: "settings.capture.delay.10s")
                                    ],
                                    defaultOptionID: "3"
                                )
                            ),
                            PluginSettingField(
                                id: "captureShutterSoundEnabled",
                                titleKey: "settings.capture.shutterSound",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: "watchSystemScreenshotsEnabled",
                                titleKey: "settings.capture.watchSystemScreenshots",
                                control: .toggle(defaultValue: false),
                                requiresCapability: .externalFileBookmark
                            )
                        ]
                    ),
                    PluginSettingSection(
                        id: "capture.output",
                        titleKey: "settings.capture.outputSection",
                        fields: [
                            PluginSettingField(
                                id: "captureOutputFormat",
                                titleKey: "settings.capture.outputFormat",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "png", titleKey: "capture.format.png"),
                                        PluginSettingOption(id: "jpeg", titleKey: "capture.format.jpeg"),
                                        PluginSettingOption(id: "heic", titleKey: "capture.format.heic")
                                    ],
                                    defaultOptionID: "png"
                                )
                            ),
                            PluginSettingField(
                                id: "captureCompressionQuality",
                                titleKey: "settings.capture.quality",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "0.72", titleKey: "settings.capture.quality.compact"),
                                        PluginSettingOption(id: "0.88", titleKey: "settings.capture.quality.balanced"),
                                        PluginSettingOption(id: "0.96", titleKey: "settings.capture.quality.high")
                                    ],
                                    defaultOptionID: "0.88"
                                ),
                                visibleWhen: PluginSettingVisibilityCondition(
                                    fieldID: "captureOutputFormat",
                                    matchingValues: ["jpeg", "heic"]
                                )
                            ),
                            PluginSettingField(
                                id: "captureDownscale1x",
                                titleKey: "settings.capture.downscale1x",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: "captureConvertToSRGB",
                                titleKey: "settings.capture.convertToSRGB",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: "captureFilenameTemplate",
                                titleKey: "settings.capture.filenameTemplate",
                                control: .text(
                                    placeholderKey: "settings.capture.filenamePlaceholder",
                                    defaultValue: CaptureFilenameFormatter.defaultTemplate,
                                    monospaced: true
                                )
                            )
                        ]
                    )
                ]
            )
        )
    )

    public let coordinator: CaptureCoordinator
    public var hostActions: CapturePluginHostActions
    let stateLock = NSLock()
    var activeContext: PluginContext?
    private var eventStreamTask: Task<Void, Never>?

    deinit {
        eventStreamTask?.cancel()
    }

    public init(
        coordinator: CaptureCoordinator,
        hostActions: CapturePluginHostActions = CapturePluginHostActions()
    ) {
        self.coordinator = coordinator
        self.hostActions = hostActions
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "capture.sidebar.title",
            summaryKey: "plugin.summary.capture",
            iconName: "capture",
            category: .capture,
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.screenCapture, .assetStoreReadWrite, .pasteboardWrite],
            optionalCapabilities: [.externalFileBookmark, .accessibilityEventPost, .localTranslation],
            activationEvents: [.onCommand("capture.region"), .onStageVisible("island")],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        guard context.hasCapability(.screenCapture),
              context.hasCapability(.assetStoreReadWrite),
              context.hasCapability(.pasteboardWrite) else {
            return
        }
        stateLock.withLock { activeContext = context }
        await applyAllSettings(from: context.services?.settings)
        startEventObservation(from: context.services?.eventBus)
        await coordinator.resumeCaptureActions()
    }

    public func deactivate() async {
        let taskToCancel = stateLock.withLock { () -> Task<Void, Never>? in
            activeContext = nil
            let previous = eventStreamTask
            eventStreamTask = nil
            return previous
        }
        taskToCancel?.cancel()
        await MainActor.run {
            coordinator.shutDown()
        }
    }

    public var isActivated: Bool {
        stateLock.withLock { activeContext != nil }
    }

    private func startEventObservation(from bus: (any PluginEventSubscribing)?) {
        let nextTask: Task<Void, Never>? = bus.map { bus in
            Task { [weak self] in
                let stream = bus.events()
                for await event in stream {
                    guard !Task.isCancelled, let self else { break }
                    if case .mistShieldChanged(let enabled) = event {
                        await MainActor.run {
                            self.coordinator.setMistEnabled(enabled)
                        }
                    }
                }
            }
        }
        let previousTask = stateLock.withLock { () -> Task<Void, Never>? in
            let previous = eventStreamTask
            eventStreamTask = nextTask
            return previous
        }
        previousTask?.cancel()
    }

}
