import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Protocol implemented by non-activating host panels (such as `IslandPanel`) that gate key-window
/// eligibility behind an explicit `holdsKey` flag and need coordinated acquire/release around inline inputs.
@MainActor
public protocol JadeKeyAcquiringPanel: AnyObject {
    func acquireKeyForInlineInput()
    func releaseKeyForInlineInput()
}

/// Native Obsidian Black-Gold (`玄曜黑金`) & Song Celadon Liquid Glass (`宋瓷青玉`) instrument renderer
/// for `JadeDeclarativeNode.noteDeck` (`玉笺 · Yujian`).
///
/// Design philosophy: **"Object is Control, Deformation is State."**
/// - Island 4-size Bento Matrix (`JadeObsidianNoteDeckView+BentoMatrix.swift`):
///   `1×1` Folded Monolith Slip, `2×1` Vernier Aperture & Dual Slips,
///   `1×2` Vertical Bamboo-Slip Stack, `2×2` Silk-Ruled Engraving Plate.
/// - Dedicated Compartment (`YujianCompartmentDeckView.swift`):
///   Double-gold obsidian ledger with physical pen-trough deformation (`State 01 Quiet Ledger ↔ State 02 Unfolded Engraving Deck`).
/// - Menu Bar Control Center (`YujianControlCenterDeckView.swift`):
///   Song Celadon `2×2` Folded Card, `4×2` Horizontal Engraving Bar, and Mechanical Louver Mist Privacy Shutter (`ADR-039`).
public struct JadeObsidianNoteDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeNoteDeckModel
    public let crownColor: Color
    public let compactControlCenterCard: Bool
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.jadeSurfacePalette) var surfacePalette
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.jadeAccentMaterial) var accentMaterial
    @Environment(\.islandSurfaceStyle) var islandSurfaceStyle

    @State var draftText: String = ""
    @State var pendingDraft: (id: String, text: String)?
    @State var isComposerOpen: Bool = false
    @State var apertureIndex: Int = 0
    @State var isApertureHovered: Bool = false
    @State var isDeckHovered: Bool = false
    @State var wheelController = YujianSlipWheelController()

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeNoteDeckModel,
        crownColor: Color = JadeObsidianPalette.champagne,
        compactControlCenterCard: Bool = false,
        initialComposerOpen: Bool = false,
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.model = model
        self.crownColor = crownColor
        self.compactControlCenterCard = compactControlCenterCard
        self.resolveText = resolveText
        self.onAction = onAction
        _isComposerOpen = State(initialValue: initialComposerOpen)
        _draftText = State(initialValue: model.draft)
    }

    // MARK: - Dual Optical System & Presentation Routing

    var deckPalette: JadeDeckPalette {
        JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency,
            islandSurfaceStyle: islandSurfaceStyle
        )
    }

    var isControlCenterPresentation: Bool {
        compactControlCenterCard || model.controlCenterTileSize != nil
    }

    var resolvedControlCenterSize: ControlCenterTileSize {
        if let explicit = model.controlCenterTileSize {
            return explicit
        }
        return model.layout == .compact1x1 ? .card2x2 : .wide4x2
    }

    var instrumentStyle: YujianInstrumentStyle {
        YujianInstrumentStyle.resolve(
            deckPalette: deckPalette,
            islandSurfaceStyle: islandSurfaceStyle,
            forceCeladon: isControlCenterPresentation,
            reduceTransparency: reduceTransparency
        )
    }

    // MARK: - Pure Testable Helpers

    public static func emptyStateText(
        for model: JadeNoteDeckModel,
        resolveText: (String) -> String
    ) -> String {
        if !model.showCompleted && model.doneCount > 0 {
            return String(format: resolveText("quicknote.empty.completedHidden"), Int64(model.doneCount))
        }
        return resolveText("quicknote.empty.title")
    }

    /// Prioritizes uncompleted movable-type notes ahead of settled (done) notes while preserving relative order.
    public static func prioritizedDisplayItems(from items: [JadeNoteDeckItem]) -> [JadeNoteDeckItem] {
        items.filter { !$0.isDone } + items.filter(\.isDone)
    }

    /// Safely steps the `1×1` rotary aperture cursor across `[0, itemCount)` with cyclic wraparound.
    public static func resolvedApertureIndex(current: Int, itemCount: Int, step: Int = 0) -> Int {
        guard itemCount > 0 else { return 0 }
        let normalized = ((current % itemCount) + itemCount) % itemCount
        return ((normalized + step) % itemCount + itemCount) % itemCount
    }

    /// Formats mechanical counter readouts (`00`–`99`, or exact digits above 99).
    public static func formattedCounter(_ value: Int) -> String {
        let clamped = max(0, value)
        return clamped < 10 ? "0\(clamped)" : "\(clamped)"
    }

    var prioritizedItems: [JadeNoteDeckItem] {
        Self.prioritizedDisplayItems(from: model.items)
    }

    var completionFraction: Double {
        guard model.totalCount > 0 else { return 0 }
        return max(0, min(1, Double(model.doneCount) / Double(model.totalCount)))
    }

    var trimmedDraft: String {
        draftText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var resolvedCurrentIndex: Int {
        Self.resolvedApertureIndex(current: apertureIndex, itemCount: prioritizedItems.count)
    }

    public var body: some View {
        deckBody
            .frame(
                minWidth: 0,
                maxWidth: .infinity,
                minHeight: 0,
                maxHeight: model.layout == .compartment ? nil : .infinity,
                alignment: .topLeading
            )
            .onHover { hovering in
                JadeScrollActivity.shared.applyHover(hovering, to: &isDeckHovered)
            }
            .onAppear {
                if draftText.isEmpty && !model.draft.isEmpty {
                    draftText = model.draft
                }
                apertureIndex = Self.resolvedApertureIndex(current: apertureIndex, itemCount: prioritizedItems.count)
            }
            .onDisappear {
                wheelController.stop()
            }
            .onChange(of: model.acceptedDraftID) { _, accepted in
                guard let pending = pendingDraft, pending.id == accepted else { return }
                pendingDraft = nil
                if draftText == pending.text {
                    draftText = ""
                }
                withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                    isComposerOpen = false
                }
            }
            .onChange(of: model.items.count) { _, newCount in
                apertureIndex = Self.resolvedApertureIndex(current: apertureIndex, itemCount: newCount)
            }
            .onChange(of: model.status) { _, nextStatus in
                if nextStatus == .mistRedacted {
                    isComposerOpen = false
                    wheelController.stop()
                }
            }
    }

    @ViewBuilder
    private var deckBody: some View {
        if isControlCenterPresentation {
            YujianControlCenterDeckView(
                model: model,
                tileSize: resolvedControlCenterSize,
                style: instrumentStyle,
                items: prioritizedItems,
                completionFraction: completionFraction,
                isComposerOpen: $isComposerOpen,
                draftText: $draftText,
                reduceMotion: reduceMotion,
                resolveText: resolveText,
                onSubmitDraft: submitDraft,
                onToggleItem: emitToggle,
                onPinItem: emitPin,
                onToggleShowCompleted: emitToggleShowCompleted
            )
        } else if model.status == .mistRedacted {
            obsidianMistShutter
        } else {
            switch model.layout {
            case .compact1x1:
                bentoFoldedMonolith1x1
            case .wide2x1:
                bentoVernierDualSlips2x1
            case .tall1x2:
                bentoBambooSlipStack1x2
            case .canvas2x2:
                bentoSilkRuledPlate2x2
            case .compartment:
                YujianCompartmentDeckView(
                    model: model,
                    style: instrumentStyle,
                    items: prioritizedItems,
                    completionFraction: completionFraction,
                    isComposerOpen: $isComposerOpen,
                    draftText: $draftText,
                    reduceMotion: reduceMotion,
                    resolveText: resolveText,
                    onSubmitDraft: submitDraft,
                    onToggleItem: emitToggle,
                    onPinItem: emitPin,
                    onDeleteItem: emitDelete,
                    onCopy: { emitSimpleAction(model.copyActionID) },
                    onSaveToDesk: { emitSimpleAction(model.saveToDeskActionID) },
                    onClearDone: { emitSimpleAction(model.clearDoneActionID) },
                    onToggleShowCompleted: emitToggleShowCompleted
                )
            }
        }
    }

    private var obsidianMistShutter: some View {
        let slats: Int = switch model.layout {
        case .compact1x1: 5
        case .wide2x1: 4
        case .tall1x2: 7
        case .canvas2x2: 6
        case .compartment: 5
        }
        return Color.clear
            .frame(
                minWidth: 0,
                maxWidth: .infinity,
                minHeight: model.layout == .compartment ? 168 : 0,
                maxHeight: model.layout == .compartment ? 168 : .infinity
            )
            .overlay {
                YujianMistLouverShutter(
                    style: instrumentStyle,
                    cornerRadius: model.layout == .compartment ? 24 : 20,
                    slatCount: slats,
                    showsCornerScrews: model.layout != .compartment
                )
            }
    }

    // MARK: - Action Dispatch

    func stepAperture(by delta: Int) {
        let count = prioritizedItems.count
        guard count > 1 else { return }
        withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
            apertureIndex = Self.resolvedApertureIndex(current: apertureIndex, itemCount: count, step: delta)
        }
    }

    func openComposer() {
        guard !model.isPreviewMode else { return }
        withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
            isComposerOpen = true
        }
    }

    func closeComposer() {
        withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
            isComposerOpen = false
        }
    }

    func submitDraft() {
        guard !model.isPreviewMode else { return }
        guard !trimmedDraft.isEmpty else {
            closeComposer()
            return
        }
        let value = draftText
        let token = UUID().uuidString
        pendingDraft = (token, value)
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: model.addActionID,
                fieldValues: ["draft": .string(value), "draftID": .string(token)]
            )
        )
    }

    func emitToggle(_ item: JadeNoteDeckItem) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: "\(model.toggleActionPrefix)\(item.id)",
                fieldValues: ["draft": .string(draftText)]
            )
        )
    }

    func emitPin(_ item: JadeNoteDeckItem) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: "\(model.pinActionPrefix)\(item.id)",
                fieldValues: ["draft": .string(draftText)]
            )
        )
    }

    func emitDelete(_ item: JadeNoteDeckItem) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: "\(model.deleteActionPrefix)\(item.id)",
                fieldValues: ["draft": .string(draftText)]
            )
        )
    }

    func emitToggleShowCompleted(_ target: Bool? = nil) {
        guard !model.isPreviewMode else { return }
        var fields: [String: PluginSettingValue] = ["draft": .string(draftText)]
        if let target {
            fields["showCompleted"] = .bool(target)
        }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: model.toggleShowCompletedActionID,
                fieldValues: fields
            )
        )
    }

    func emitSimpleAction(_ actionID: String) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID,
                fieldValues: ["draft": .string(draftText)]
            )
        )
    }
}
