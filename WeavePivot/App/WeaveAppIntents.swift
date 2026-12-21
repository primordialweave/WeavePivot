import AppIntents
import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine

/// Main-actor bridge connecting macOS Shortcuts (`AppIntents`) to the live `ApplicationController`
/// without introducing global mutable non-isolated state.
@MainActor
enum WeaveAppIntentsBridge {
    weak static var controller: ApplicationController?
    static var translationServiceOverride: (any OfflineTranslationProviding)?
}

/// Runs a declared deep-link action on an enabled WeavePivot plugin via macOS Shortcuts.
/// Respects Safe Mode, plugin enablement, and Mist Shield privacy boundaries identically to `weavepivot://`.
struct RunWeavePluginActionIntent: AppIntent {
    static let title: LocalizedStringResource = "Run WeavePivot Plugin Action"
    static let description = IntentDescription("Invoke a registered action on an enabled WeavePivot plugin.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Plugin ID")
    var pluginID: String

    @Parameter(title: "Action")
    var action: String

    @Parameter(title: "Payload", default: "")
    var payload: String

    init() {}

    init(pluginID: String, action: String, payload: String = "") {
        self.pluginID = pluginID
        self.action = action
        self.payload = payload
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let controller = await MainActor.run { WeaveAppIntentsBridge.controller }
        guard let controller else {
            return .result(value: "WeavePivot is not running.")
        }
        let params: [String: String] = payload.isEmpty ? [:] : ["payload": payload]
        let response = try await controller.deepLinkRouter.routePluginAction(
            pluginID: pluginID,
            action: action,
            parameters: params
        )
        return .result(value: response.message ?? (response.succeeded ? "ok" : "failed"))
    }
}

/// Opens the WeavePivot Hub window via macOS Shortcuts.
struct OpenWeaveHubIntent: AppIntent {
    static let title: LocalizedStringResource = "Open WeavePivot Hub"
    static let description = IntentDescription("Open the main WeavePivot workspace window.")
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            WeaveAppIntentsBridge.controller?.apply(.openHub)
        }
        return .result()
    }
}

/// Toggles WeavePivot Mist Shield privacy veil via macOS Shortcuts.
struct ToggleWeaveMistIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle WeavePivot Mist Shield"
    static let description = IntentDescription("Toggle the Celadon Mist Shield privacy veil.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        let nowEnabled = await MainActor.run { () -> Bool in
            guard let controller = WeaveAppIntentsBridge.controller else { return false }
            let next = !controller.clipboardStore.mistEnabled
            controller.setMistEnabled(next)
            return next
        }
        return .result(value: nowEnabled)
    }
}

/// Dynamic entity representing a user's configured Weave Flow workflow in macOS Shortcuts (`FLOW-P1-10`).
struct WeaveFlowEntity: AppEntity, Sendable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Weave Flow")
    static let defaultQuery = WeaveFlowEntityQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct WeaveFlowEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WeaveFlowEntity] {
        let wanted = Set(identifiers)
        return await MainActor.run {
            guard let controller = WeaveAppIntentsBridge.controller,
                  !controller.isSafeModeActive,
                  controller.isPluginEnabled(BuiltInPluginID.flow),
                  !controller.clipboardStore.mistEnabled else {
                return []
            }
            return controller.workflowOrchestrator.workflows
                .filter { wanted.contains($0.id.uuidString) }
                .map { WeaveFlowEntity(id: $0.id.uuidString, name: $0.name) }
        }
    }

    func suggestedEntities() async throws -> [WeaveFlowEntity] {
        await MainActor.run {
            guard let controller = WeaveAppIntentsBridge.controller,
                  !controller.isSafeModeActive,
                  controller.isPluginEnabled(BuiltInPluginID.flow),
                  !controller.clipboardStore.mistEnabled else {
                return []
            }
            return controller.workflowOrchestrator.workflows.map {
                WeaveFlowEntity(id: $0.id.uuidString, name: $0.name)
            }
        }
    }
}

/// Runs any configured WeavePivot Flow workflow via macOS Shortcuts or Spotlight (`FLOW-P1-10`).
/// Respects Safe Mode, FlowPlugin enablement, Mist Shield privacy boundaries, and non-destructive file staging.
struct RunWeaveFlowIntent: AppIntent {
    static let title: LocalizedStringResource = "Run Weave Flow"
    static let description = IntentDescription("Execute a WeavePivot Flow workflow on provided text, files, or the latest clipboard item.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Flow")
    var workflow: WeaveFlowEntity

    @Parameter(title: "Text Input")
    var inputText: String?

    @Parameter(title: "Files")
    var inputFiles: [IntentFile]?

    init() {}

    init(workflow: WeaveFlowEntity, inputText: String? = nil, inputFiles: [IntentFile]? = nil) {
        self.workflow = workflow
        self.inputText = inputText
        self.inputFiles = inputFiles
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let controller = await MainActor.run { WeaveAppIntentsBridge.controller }
        guard let controller else {
            return .result(value: "WeavePivot is not running.")
        }

        let guardFailure: String? = await MainActor.run {
            if controller.isSafeModeActive { return "Safe Mode is active." }
            if !controller.isPluginEnabled(BuiltInPluginID.flow) { return "Weave Flow is disabled." }
            if controller.clipboardStore.mistEnabled { return "Blocked while Mist Shield is active." }
            return nil
        }
        if let guardFailure {
            return .result(value: guardFailure)
        }

        guard let workflowID = UUID(uuidString: workflow.id) else {
            return .result(value: "Invalid workflow identifier.")
        }

        var stagedURLs: [URL] = []
        var tempStagingDir: URL?
        if let files = inputFiles, !files.isEmpty {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("weave-intent-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            tempStagingDir = dir
            for (idx, file) in files.enumerated() {
                if let url = file.fileURL, FileManager.default.fileExists(atPath: url.path) {
                    stagedURLs.append(url)
                } else {
                    let rawName = file.filename.isEmpty ? "input_\(idx + 1).dat" : (file.filename as NSString).lastPathComponent
                    let dest = dir.appendingPathComponent(rawName)
                    if (try? file.data.write(to: dest, options: .atomic)) != nil {
                        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dest.path)
                        stagedURLs.append(dest)
                    }
                }
            }
        }
        defer {
            if let tempStagingDir {
                try? FileManager.default.removeItem(at: tempStagingDir)
            }
        }

        let cleanedText = inputText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasExplicitInput = !stagedURLs.isEmpty || (cleanedText?.isEmpty == false)
        let result = await controller.workflowOrchestrator.runWorkflowRequest(
            id: workflowID,
            fileURLs: stagedURLs,
            inlineText: stagedURLs.isEmpty ? cleanedText : nil,
            allowClipboardFallback: !hasExplicitInput
        )

        let outputValue: String = await MainActor.run {
            guard !controller.clipboardStore.mistEnabled else {
                return "Blocked while Mist Shield is active."
            }
            switch result.status {
            case .alreadyRunning:
                return "A workflow is already running."
            case .workflowUnavailable:
                return "Workflow could not be started."
            case .cancelled:
                return "Workflow was cancelled."
            case .finished:
                break
            }
            guard let record = result.record else {
                return "Workflow could not be started."
            }
            if record.state == .succeeded {
                if let textOutput = result.outputs.first(where: { $0.fullText?.isEmpty == false })?.fullText {
                    return textOutput
                }
                return "\(record.workflowName): \(record.outputAssetIDs.count) output(s)"
            }
            return record.errorSummary ?? "Workflow failed."
        }
        return .result(value: outputValue)
    }
}

// MARK: - Clipboard App Intents (`CLP-P2-01`)

/// Dynamic entity exposing user-defined Clipboard Pinboards to macOS Shortcuts (`CLP-P2-01`).
/// Strictly hidden under Safe Mode, disabled Clipboard plugin, or Mist Shield.
struct WeavePinboardEntity: AppEntity, Sendable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Clipboard Pinboard")
    static let defaultQuery = WeavePinboardEntityQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct WeavePinboardEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WeavePinboardEntity] {
        let wanted = Set(identifiers)
        return await MainActor.run {
            guard let controller = WeaveAppIntentsBridge.controller,
                  !controller.isSafeModeActive,
                  controller.isPluginEnabled(BuiltInPluginID.clipboard),
                  !controller.clipboardStore.mistEnabled else {
                return []
            }
            return controller.clipboardStore.pinboards
                .filter { wanted.contains($0.id.uuidString) }
                .map { WeavePinboardEntity(id: $0.id.uuidString, name: $0.name) }
        }
    }

    func suggestedEntities() async throws -> [WeavePinboardEntity] {
        await MainActor.run {
            guard let controller = WeaveAppIntentsBridge.controller,
                  !controller.isSafeModeActive,
                  controller.isPluginEnabled(BuiltInPluginID.clipboard),
                  !controller.clipboardStore.mistEnabled else {
                return []
            }
            return controller.clipboardStore.pinboards.map {
                WeavePinboardEntity(id: $0.id.uuidString, name: $0.name)
            }
        }
    }
}

/// Returns the latest non-sensitive clipboard text/link/OCR entry via macOS Shortcuts (`CLP-P2-01`).
/// Enforces Safe Mode, plugin enablement, Mist Shield hard-block, and `SensitiveContentFilter` redaction.
struct GetLatestClipboardIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Latest Clipboard Item"
    static let description = IntentDescription("Retrieve the latest non-sensitive text, link, or OCR entry from WeavePivot Clipboard.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Pinboard")
    var pinboard: WeavePinboardEntity?

    init() {}

    init(pinboard: WeavePinboardEntity? = nil) {
        self.pinboard = pinboard
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let controller = await MainActor.run { WeaveAppIntentsBridge.controller }
        guard let controller else {
            return .result(value: "")
        }
        let allowed: Bool = await MainActor.run {
            !controller.isSafeModeActive
                && controller.isPluginEnabled(BuiltInPluginID.clipboard)
                && !controller.clipboardStore.mistEnabled
        }
        guard allowed else {
            return .result(value: "")
        }
        let boardID = pinboard.flatMap { UUID(uuidString: $0.id) }
        let value = await controller.clipboardStore.latestSafeClipboardTextForIntent(boardID: boardID) ?? ""
        return .result(value: value)
    }
}

/// Searches WeavePivot Clipboard History (including natural-language queries) for macOS Shortcuts (`CLP-P2-01`).
/// Strips sensitive entries via `SensitiveContentFilter` and blocks completely under Mist Shield.
struct SearchClipboardHistoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Search Clipboard History"
    static let description = IntentDescription("Search local WeavePivot Clipboard history using keywords, Pinyin, or natural language.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Query")
    var query: String

    @Parameter(title: "Pinboard")
    var pinboard: WeavePinboardEntity?

    @Parameter(title: "Limit", default: 5)
    var limit: Int

    init() {}

    init(query: String, pinboard: WeavePinboardEntity? = nil, limit: Int = 5) {
        self.query = query
        self.pinboard = pinboard
        self.limit = limit
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        let controller = await MainActor.run { WeaveAppIntentsBridge.controller }
        guard let controller else {
            return .result(value: [])
        }
        let allowed: Bool = await MainActor.run {
            !controller.isSafeModeActive
                && controller.isPluginEnabled(BuiltInPluginID.clipboard)
                && !controller.clipboardStore.mistEnabled
        }
        guard allowed else {
            return .result(value: [])
        }
        let boardID = pinboard.flatMap { UUID(uuidString: $0.id) }
        let items = await controller.clipboardStore.searchSafeClipboardTextsForIntent(
            query: query,
            boardID: boardID,
            limit: limit
        )
        return .result(value: items)
    }
}

/// Saves a pinned clipboard snippet (optionally with alias & Pinboard) from macOS Shortcuts (`CLP-P2-01`).
struct SaveClipboardSnippetIntent: AppIntent {
    static let title: LocalizedStringResource = "Save Clipboard Snippet"
    static let description = IntentDescription("Save text as a pinned snippet in WeavePivot Clipboard.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Text")
    var text: String

    @Parameter(title: "Alias")
    var alias: String?

    @Parameter(title: "Pinboard")
    var pinboard: WeavePinboardEntity?

    init() {}

    init(text: String, alias: String? = nil, pinboard: WeavePinboardEntity? = nil) {
        self.text = text
        self.alias = alias
        self.pinboard = pinboard
    }

    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        let controller = await MainActor.run { WeaveAppIntentsBridge.controller }
        guard let controller else {
            return .result(value: false)
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .result(value: false)
        }
        let canWrite: Bool = await MainActor.run {
            guard !controller.isSafeModeActive,
                  controller.isPluginEnabled(BuiltInPluginID.clipboard),
                  !controller.clipboardStore.mistEnabled else {
                return false
            }
            return controller.clipboardStore.broker.sensitiveFilter.match(in: trimmed) == nil
        }
        guard canWrite else {
            return .result(value: false)
        }
        guard let created = await controller.clipboardStore.createSnippet(text: trimmed, pinned: true) else {
            return .result(value: false)
        }
        if let alias = alias?.trimmingCharacters(in: .whitespacesAndNewlines), !alias.isEmpty {
            _ = await controller.clipboardStore.updateAssetMetadata(created, customAlias: alias, tags: created.tags)
        }
        if let boardID = pinboard.flatMap({ UUID(uuidString: $0.id) }) {
            _ = await controller.clipboardStore.assignToBoard(created, boardID: boardID)
        }
        return .result(value: true)
    }
}

/// Offline tracking-URL cleaner exposed to macOS Shortcuts (`CLP-P2-01`, `CLP-P1-04`).
/// Strips `utm_*`, `fbclid`, `gclid`, `spm_id_from`, `vd_source`, `si`, etc. 100% locally.
struct CleanTrackingURLIntent: AppIntent {
    static let title: LocalizedStringResource = "Clean Tracking URL"
    static let description = IntentDescription("Strip tracking parameters from a URL offline without any network requests.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "URL")
    var urlText: String

    init() {}

    init(urlText: String) {
        self.urlText = urlText
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let cleaned = AssetContextDetector.cleanTrackingURL(urlText) ?? urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        return .result(value: cleaned)
    }
}

/// Strictly offline text translation exposed to macOS Shortcuts (`builtin.translate`, `ADR-006`).
/// Never triggers network calls or system download prompts; returns empty string when blocked by Safe Mode / Mist Shield / disabled plugin.
struct TranslateTextOfflineIntent: AppIntent {
    static let title: LocalizedStringResource = "Translate Text Offline"
    static let description = IntentDescription("Translate text strictly offline using installed Apple Translation language packs.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Text")
    var text: String

    @Parameter(title: "Target Language Code", default: "auto")
    var targetLanguage: String?

    @Parameter(title: "Bilingual Output", default: false)
    var bilingual: Bool?

    init() {}

    init(text: String, targetLanguage: String? = "auto", bilingual: Bool? = false) {
        self.text = text
        self.targetLanguage = targetLanguage
        self.bilingual = bilingual
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .result(value: "")
        }
        let (allowed, service): (Bool, any OfflineTranslationProviding) = await MainActor.run {
            let svc = WeaveAppIntentsBridge.translationServiceOverride ?? TranslationServiceRegistry.shared.current
            guard let controller = WeaveAppIntentsBridge.controller else {
                return (true, svc)
            }
            let permitted = !controller.isSafeModeActive
                && controller.isPluginEnabled(BuiltInPluginID.translate)
                && !controller.clipboardStore.mistEnabled
            return (permitted, svc)
        }
        guard allowed else {
            return .result(value: "")
        }
        let normalizedTarget = OfflineTranslationFormatter.normalizedCode(targetLanguage)
        let mode: OfflineTranslationOutputMode = (bilingual == true) ? .bilingual : .translatedOnly
        let outcome = await service.translateStrictlyOffline(
            trimmed,
            sourceCode: nil,
            targetCode: normalizedTarget,
            outputMode: mode
        )
        return .result(value: outcome.translatedText ?? "")
    }
}

/// Strictly offline clipboard translation exposed to macOS Shortcuts (`builtin.translate`, `ADR-006`).
/// Respects Safe Mode, plugin enablement, Mist Shield, and `SensitiveContentFilter` before reading or writing clipboard text.
struct TranslateClipboardOfflineIntent: AppIntent {
    static let title: LocalizedStringResource = "Translate Clipboard Offline"
    static let description = IntentDescription("Translate the latest non-sensitive clipboard text strictly offline and copy the result.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Target Language Code", default: "auto")
    var targetLanguage: String?

    @Parameter(title: "Bilingual Output", default: false)
    var bilingual: Bool?

    init() {}

    init(targetLanguage: String? = "auto", bilingual: Bool? = false) {
        self.targetLanguage = targetLanguage
        self.bilingual = bilingual
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let context: (controller: ApplicationController, text: String, service: any OfflineTranslationProviding)? = await MainActor.run {
            guard let controller = WeaveAppIntentsBridge.controller,
                  !controller.isSafeModeActive,
                  controller.isPluginEnabled(BuiltInPluginID.translate),
                  !controller.clipboardStore.mistEnabled else {
                return nil
            }
            let rawText = controller.clipboardStore.items.first?.readableText
                ?? (controller.automated ? nil : controller.clipboardStore.broker.board.string(forType: .string))
            guard let trimmed = rawText?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty,
                  controller.clipboardStore.broker.sensitiveFilter.match(in: trimmed) == nil else {
                return nil
            }
            let svc = WeaveAppIntentsBridge.translationServiceOverride ?? TranslationServiceRegistry.shared.current
            return (controller, trimmed, svc)
        }
        guard let context else {
            return .result(value: "")
        }
        let normalizedTarget = OfflineTranslationFormatter.normalizedCode(targetLanguage)
        let mode: OfflineTranslationOutputMode = (bilingual == true) ? .bilingual : .translatedOnly
        let outcome = await context.service.translateStrictlyOffline(
            context.text,
            sourceCode: nil,
            targetCode: normalizedTarget,
            outputMode: mode
        )
        guard let translated = outcome.translatedText, !translated.isEmpty else {
            return .result(value: "")
        }
        await MainActor.run {
            guard !context.controller.clipboardStore.mistEnabled else { return }
            context.controller.writeSuppressedTextToPasteboard(translated)
        }
        return .result(value: translated)
    }
}

/// Native macOS System Focus Filter (`SetFocusFilterIntent`, `ADR-034` Phase 3).
/// Allows users in System Settings → Focus → Focus Filters → WeavePivot to silence non-urgent
/// Island pulses or auto-enable Mist Shield whenever a macOS Focus Mode activates — 100% public AppIntents.
struct ZhiweiFocusFilterIntent: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "WeavePivot Focus Filter"
    static let description: IntentDescription? = IntentDescription(
        "Silence non-urgent Weave Island pulses or enable Mist Shield automatically during this macOS Focus."
    )

    @Parameter(title: "Silence Non-Urgent Pulses", default: true)
    var quietPulses: Bool?

    @Parameter(title: "Enable Mist Shield", default: false)
    var enableMistShield: Bool?

    var displayRepresentation: DisplayRepresentation {
        let quiet = quietPulses ?? true
        let mist = enableMistShield ?? false
        let subtitle: LocalizedStringResource = if quiet && mist {
            "Quiet Island Pulses · Mist Shield On"
        } else if quiet {
            "Quiet Non-Urgent Island Pulses"
        } else if mist {
            "Mist Shield On"
        } else {
            "Default Behavior"
        }
        return DisplayRepresentation(
            title: "WeavePivot Focus Filter",
            subtitle: subtitle
        )
    }

    init() {}

    init(quietPulses: Bool? = true, enableMistShield: Bool? = false) {
        self.quietPulses = quietPulses
        self.enableMistShield = enableMistShield
    }

    func perform() async throws -> some IntentResult {
        let quiet = quietPulses ?? true
        let mist = enableMistShield ?? false
        await MainActor.run {
            WeaveAppIntentsBridge.controller?.applySystemFocusFilter(
                isActive: quiet || mist,
                quietPulses: quiet,
                enableMistShield: mist
            )
        }
        return .result()
    }
}

struct WeavePivotShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenWeaveHubIntent(),
            phrases: [
                "Open \(.applicationName)",
                "Show \(.applicationName) Hub"
            ],
            shortTitle: "Open Hub",
            systemImageName: "square.grid.2x2"
        )
        AppShortcut(
            intent: ToggleWeaveMistIntent(),
            phrases: [
                "Toggle Mist Shield in \(.applicationName)"
            ],
            shortTitle: "Toggle Mist Shield",
            systemImageName: "eye.slash"
        )
        AppShortcut(
            intent: RunWeaveFlowIntent(),
            phrases: [
                "Run \(\.$workflow) in \(.applicationName)",
                "Run \(.applicationName) Flow \(\.$workflow)"
            ],
            shortTitle: "Run Weave Flow",
            systemImageName: "arrow.triangle.branch"
        )
        AppShortcut(
            intent: GetLatestClipboardIntent(),
            phrases: [
                "Get latest clipboard in \(.applicationName)"
            ],
            shortTitle: "Latest Clipboard",
            systemImageName: "doc.on.clipboard"
        )
        AppShortcut(
            intent: SearchClipboardHistoryIntent(),
            phrases: [
                "Search clipboard in \(.applicationName)"
            ],
            shortTitle: "Search Clipboard",
            systemImageName: "magnifyingglass"
        )
        AppShortcut(
            intent: CleanTrackingURLIntent(),
            phrases: [
                "Clean tracking URL with \(.applicationName)"
            ],
            shortTitle: "Clean URL",
            systemImageName: "link"
        )
        AppShortcut(
            intent: TranslateClipboardOfflineIntent(),
            phrases: [
                "Translate clipboard offline in \(.applicationName)"
            ],
            shortTitle: "Translate Clipboard",
            systemImageName: "translate"
        )
    }
}
