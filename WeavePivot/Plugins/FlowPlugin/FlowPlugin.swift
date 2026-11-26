import Foundation

/// V0.2–V0.3 Built-in Weave Flow Plugin (`FLOW-01`, `FLOW-02`, ADR-016).
/// Depends strictly on `WeavePluginKit` + `WeaveKernel/FlowEngine`; zero direct dependency on sibling plugins.
public final class FlowPlugin: @unchecked Sendable,
    WeavePlugin,
    HubSidebarContributing,
    FlowStepContributing,
    QuickCommandContributing
{
    public static let pluginID = "builtin.flow"

    public let manifest: PluginManifest
    public let sidebarItem = HubSidebarDescriptor(
        id: "flow",
        titleKey: "flow.sidebar.title",
        iconName: WeaveFeatureIcon.weaveFlow.assetName,
        order: 8
    )
    public let flowSteps: [FlowStepDescriptor] = [
        FlowStepDescriptor(
            id: FlowPresetID.captureExtractClean.rawValue,
            titleKey: "flow.preset.captureOCR.title",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.utf8-plain-text"]
        ),
        FlowStepDescriptor(
            id: FlowPresetID.batchConvertImages.rawValue,
            titleKey: "flow.preset.batchConvert.title",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"]
        ),
        FlowStepDescriptor(
            id: FlowPresetID.bundleArchiveZip.rawValue,
            titleKey: "flow.preset.bundleZip.title",
            inputTypeIdentifiers: ["public.item"],
            outputTypeIdentifiers: ["public.zip-archive"]
        )
    ]
    public let quickCommands: [QuickCommandDescriptor] = [
        QuickCommandDescriptor(
            id: "flow.runCaptureOCR",
            titleKey: "flow.preset.captureOCR.title",
            iconSystemName: WeaveSystemIcon.flowStart.preferredSymbolName
        )
    ]

    public let runner: FlowPresetRunner
    public let orchestrator: WorkflowOrchestrator
    private var activeContext: PluginContext?

    public init(runner: FlowPresetRunner, orchestrator: WorkflowOrchestrator) {
        self.runner = runner
        self.orchestrator = orchestrator
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "flow.sidebar.title",
            version: "0.3.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.assetStoreReadWrite, .localVision, .pasteboardWrite],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        guard context.hasCapability(.assetStoreReadWrite),
              context.hasCapability(.localVision) else {
            return
        }
        activeContext = context
        await MainActor.run {
            runner.observeTasks()
        }
    }

    public func deactivate() async {
        activeContext = nil
        await MainActor.run {
            runner.stopObservingTasks()
        }
    }

    public var isActivated: Bool { activeContext != nil }
}
