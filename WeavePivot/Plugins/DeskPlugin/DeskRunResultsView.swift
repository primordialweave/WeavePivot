import SwiftUI
import WeaveDesignSystem
import WeaveFlowEngine
import WeavePluginKit

public extension EnvironmentValues {
    @Entry var deskRunResultsPresentation: DeskRunResultsPresentation? = nil
}

public extension View {
    func deskRunResults(store: DeskStore, localize: @escaping (String) -> String) -> some View {
        modifier(DeskRunResultsModifier(store: store, localize: localize))
    }
}

private struct DeskRunResultsModifier: ViewModifier {
    @Environment(\.deskRunResultsPresentation) var presentation
    let store: DeskStore
    let localize: (String) -> String

    func body(content: Content) -> some View {
        content.jadeModal(item: Binding(
            get: { store.mistEnabled ? nil : presentation?.record },
            set: { presentation?.record = $0 }
        )) { record in
            DeskRunResultsView(record: record, store: store, presentation: presentation, localize: localize)
        }
    }
}

private struct DeskRunResultsView: View {
    let record: WorkflowRunRecord
    let store: DeskStore
    let presentation: DeskRunResultsPresentation?
    let localize: (String) -> String
    @State private var assets: DeskRunAssets?
    @State private var loadFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !store.mistEnabled, presentation?.record?.id == record.id {
                HStack {
                    Text(record.workflowName).font(JadeTypography.cardTitle)
                    Spacer()
                    Text(localize(statusKey)).font(JadeTypography.captionMedium)
                }
                if let index = record.failedStepIndex {
                    countLabel("desk.run.failedStep", index + 1)
                }
                if record.skippedItemCount > 0 { countLabel("desk.run.skipped", record.skippedItemCount) }
                if let assets {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            section(title: localize("desk.run.outputs"), items: assets.outputs, removed: assets.removedOutputCount)
                            if record.outputAssetIDs.isEmpty { Text(localize("desk.run.noOutputs")) }
                            JadeDivider()
                            section(title: localize("desk.run.originals"), items: assets.originals, removed: assets.removedOriginalCount)
                            if assets.otherSourceCount > 0 { countLabel("desk.run.otherSource", assets.otherSourceCount) }
                            if record.inputAssetIDs.isEmpty { Text(localize("desk.run.noOriginals")) }
                        }
                        .font(JadeTypography.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    Text(localize(loadFailed ? "desk.run.unavailable" : "desk.task.status.running"))
                        .font(JadeTypography.caption)
                    Spacer()
                }
            }
            HStack {
                Spacer()
                JadePill(localize("component.window.close"), height: 29) { presentation?.record = nil }
            }
        }
        .padding(20)
        .frame(width: 430, height: 325)
        .task(id: store.totalDeskCount) {
            guard !store.mistEnabled else { return }
            let repository = store.repository
            do {
                let resolved = try await DeskRunAssets.resolve(record, in: repository)
                guard !Task.isCancelled, !store.mistEnabled, presentation?.record?.id == record.id,
                      repository === store.repository else { return }
                assets = resolved
                loadFailed = false
            } catch {
                guard !Task.isCancelled else { return }
                assets = nil
                loadFailed = true
            }
        }
    }

    var statusKey: String {
        switch record.state {
        case .succeeded: "desk.task.status.succeeded"
        case .failed: "desk.task.status.failed"
        case .cancelled: "desk.task.status.cancelled"
        case .queued, .running: "desk.task.status.running"
        }
    }

    func countLabel(_ key: String, _ count: Int) -> Text {
        Text(String(format: localize(key), count))
    }

    @ViewBuilder
    func section(title: String, items: [WeaveAsset], removed: Int) -> some View {
        HStack {
            JadeSectionHeader(title)
            Spacer()
            if !items.isEmpty {
                JadePill(localize("desk.run.select"), height: 26) {
                    show(items.map(\.id))
                }
            }
        }
        ForEach(items) { asset in
            Button {
                show([asset.id])
            } label: {
                HStack(spacing: 7) {
                    JadeGlyph(JadeIconName.forAsset(asset), size: 16)
                    Text(asset.preferredDisplayTitle).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        if removed > 0 { countLabel("desk.run.removed", removed) }
    }

    private func show(_ ids: [UUID]) {
        guard !store.mistEnabled, presentation?.record?.id == record.id else { return }
        presentation?.record = nil
        Task { await store.revealAssets(ids: ids) }
    }
}
