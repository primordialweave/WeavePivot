import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit

struct DeskWorksetsDialog: View {
    let store: DeskStore
    let selection: [UUID]
    let localize: (String) -> String
    let close: () -> Void

    @State private var sets: [DeskWorkset] = []
    @State private var selected: DeskWorkset?
    @State private var members: [WeaveAsset] = []
    @State private var draftName = ""
    @State private var confirmingDissolve = false
    @State private var failed = false
    @State private var pending: Task<Void, Never>?

    var body: some View {
        Group {
            if store.mistEnabled {
                Color.clear
            } else {
                JadeSheetContainer(title: selected?.name ?? localize("desk.worksets.title"), icon: .workBag, minWidth: 470) {
                    VStack(alignment: .leading, spacing: 9) {
                        if selected != nil {
                            memberList
                        } else {
                            collectionList
                        }
                        if failed {
                            Text(localize("desk.worksets.error"))
                                .font(JadeTypography.caption)
                            JadePill(localize("desk.worksets.retry"), icon: .refresh) { run(.show(selected?.id)) }
                        }
                    }
                    .disabled(pending != nil)
                } footer: {
                    if selected != nil {
                        JadePill(localize("desk.worksets.back"), icon: .arrowLeft) { run(.show(nil)) }
                            .disabled(pending != nil)
                    }
                    Spacer()
                    JadePill(localize("component.action.close")) { close() }
                    if selected != nil && !confirmingDissolve {
                        JadePill(localize("desk.worksets.use"), icon: .desk, emphasis: .prominent) { run(.use) }
                            .disabled(members.isEmpty || pending != nil)
                            .accessibilityIdentifier("desk.worksets.use")
                    }
                }
                .frame(width: 510)
            }
        }
        .onAppear { run(.show(nil)) }
        .onDisappear { pending?.cancel() }
    }

    private var collectionList: some View {
        VStack(spacing: 8) {
            HStack {
                JadeTextField(placeholder: localize("desk.worksets.name"), text: $draftName, onSubmit: create)
                    .accessibilityIdentifier("desk.worksets.name")
                JadePill(localize("desk.worksets.create"), icon: .plus, emphasis: .prominent) { create() }
                    .disabled(!canCreate)
                    .accessibilityIdentifier("desk.worksets.create")
            }
            JadeScrollViewport {
                VStack(alignment: .leading, spacing: 4) {
                    if sets.isEmpty {
                        Text(localize("desk.worksets.empty"))
                            .font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk)
                    }
                    ForEach(sets) { workset in
                        JadeSelectableRow(workset.name, selected: false, action: { run(.show(workset.id)) }, leading: {
                            JadeGlyph(.workBag, size: 18)
                        })
                        .accessibilityLabel(workset.name)
                        .accessibilityIdentifier("desk.worksets.row.\(workset.id)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
            }
            .frame(height: 200)
        }
    }

    private var memberList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                JadePill(localize("desk.worksets.append"), icon: .plus) { run(.edit(.append(selection))) }
                    .disabled(Set(selection).subtracting(members.map(\.id)).isEmpty || confirmingDissolve)
                Spacer()
                if confirmingDissolve {
                    JadePill(localize("component.action.cancel")) { confirmingDissolve = false }
                }
                JadePill(
                    localize(confirmingDissolve ? "desk.worksets.confirmDissolve" : "desk.worksets.dissolve"),
                    icon: .trash,
                    emphasis: confirmingDissolve ? .destructive : .destructiveSoft
                ) {
                    if confirmingDissolve { run(.edit(.dissolve)) } else { confirmingDissolve = true }
                }
            }
            if confirmingDissolve {
                Text(localize("desk.worksets.keepAssets")).font(JadeTypography.caption)
            }
            JadeScrollViewport {
                VStack(alignment: .leading, spacing: 5) {
                    if members.isEmpty {
                        Text(localize("desk.worksets.noMembers")).font(JadeTypography.caption)
                    }
                    ForEach(members) { asset in
                        HStack {
                            JadeGlyph(JadeIconName.forAsset(asset), size: 20)
                            Text(asset.preferredDisplayTitle).lineLimit(1)
                            Spacer()
                            JadeIconButton(icon: .arrowUp, title: localize("desk.worksets.earlier"), size: 29) {
                                run(.edit(.move(asset.id, .earlier)))
                            }.disabled(asset.id == members.first?.id)
                            JadeIconButton(icon: .arrowDown, title: localize("desk.worksets.later"), size: 29) {
                                run(.edit(.move(asset.id, .later)))
                            }.disabled(asset.id == members.last?.id)
                            JadeIconButton(icon: .minus, title: localize("desk.worksets.remove"), size: 29) {
                                run(.edit(.remove(asset.id)))
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                }
                .accessibilityElement(children: .contain)
            }
            .disabled(confirmingDissolve)
            .frame(height: 208)
        }
    }

    private var canCreate: Bool {
        !selection.isEmpty && !draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func create() {
        guard canCreate else { return }
        run(.create)
    }

    private enum Action { case show(UUID?), create, edit(DeskWorksetChange), use }

    private func run(_ action: Action) {
        guard pending == nil, !store.mistEnabled else { return }
        failed = false
        pending = Task { @MainActor in
            defer { pending = nil }
            do {
                let ready = await store.prepareWorksetStorage?() ?? true
                guard ready else { throw SQLiteRepositoryError.closed }
                guard !Task.isCancelled, !store.mistEnabled else { return }
                let repository = store.repository
                var destination = selected?.id
                switch action {
                case .show(let id):
                    destination = id
                case .create:
                    destination = try await repository.createDeskWorkset(name: draftName, assetIDs: selection).id
                    draftName = ""
                case .edit(let change):
                    guard let destination else { return }
                    try await repository.editDeskWorkset(destination, change: change)
                case .use:
                    guard let destination else { return }
                    if try await store.useWorkset(destination, in: repository) {
                        close()
                        return
                    }
                }
                let refreshed = try await repository.deskWorksets()
                let current = refreshed.first { $0.id == destination }
                let assets: [WeaveAsset]
                if let current { assets = try await repository.deskWorksetMembers(current.id) }
                else { assets = [] }
                guard !Task.isCancelled, !store.mistEnabled, store.repository === repository else { return }
                sets = refreshed
                selected = current
                members = assets
                confirmingDissolve = false
            } catch {
                if !Task.isCancelled && !store.mistEnabled { failed = true }
            }
        }
    }
}

extension DeskStore {
    /// Another app instance may remove the last member while this sheet is open.
    /// An empty workset must clear the previous selection before offering any bulk action.
    func useWorkset(_ id: UUID, in source: SQLiteAssetRepository) async throws -> Bool {
        let members = try await source.deskWorksetMembers(id)
        guard !Task.isCancelled, !mistEnabled, source === repository else { return false }
        let ordered = members.map(\.id)
        await revealAssets(ids: ordered)
        return !mistEnabled && source === repository && revealedAssetIDs == ordered && !selection.selectedIDs.isEmpty
    }
}
