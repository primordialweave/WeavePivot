import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Native Horological Jacquard Loom & Song Celadon Liquid Glass deck for **织流 (Zhiliu / FlowPlugin)**.
///
/// Built 100% on `WeavePivot/DesignSystem/Horology/` (`JadeInstrumentPalette`, `JadeInstrumentObsidianShell`,
/// `JadeInstrumentCeladonShell`, `JadeInstrumentRecessedWell`, `JadeInstrumentScrew`, `JadeInstrumentJewel`,
/// `JadeInstrumentKnurledWheel`, `JadeInstrumentVernierSwitch`):
/// - **Island Bento (`1×1 · 2×1 · 1×2 · 2×2`)**: Full-bleed Obsidian Gold Jacquard loom instruments.
/// - **Notch-Fused Compartment (`State 01 ↔ State 02`)**: Quiet Loom Rack ↔ Live Shuttle Transit + Cinnabar STOP Latch.
/// - **Control Center (`ADR-039` `2×2` / `4×2`)**: Thick-rimmed Song Celadon Liquid Glass loom deck & mechanical Mist Shutter.
public struct JadeObsidianFlowDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeFlowDeckModel
    public let crownColor: Color
    public let compactControlCenterCard: Bool
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.jadeSurfacePalette) var surfacePalette
    @Environment(\.islandSurfaceStyle) var islandSurfaceStyle
    @Environment(\.colorScheme) var colorScheme

    @State var hoveredItemID: String?
    @State var filterMode: ZhiliuDeckFilterMode = .all

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeFlowDeckModel,
        crownColor: Color = JadeObsidianPalette.champagne,
        compactControlCenterCard: Bool = false,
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
    }

    var obsidianPalette: JadeInstrumentPalette {
        .obsidianGold(islandSurfaceStyle: islandSurfaceStyle, reduceTransparency: reduceTransparency)
    }

    var celadonPalette: JadeInstrumentPalette {
        .celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
    }

    private var isControlCenterPresentation: Bool {
        compactControlCenterCard || surfacePalette == .celadon || model.controlCenterTileSize != nil
    }

    public var body: some View {
        deckContent
            .frame(
                maxWidth: .infinity,
                maxHeight: model.layout == .compartment ? nil : .infinity,
                alignment: .topLeading
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel(resolveText(model.title))
    }

    @ViewBuilder
    private var deckContent: some View {
        if model.status == .mistRedacted {
            let palette = isControlCenterPresentation ? celadonPalette : obsidianPalette
            ZhiliuMistShutterView(
                palette: palette,
                cornerRadius: model.layout == .compartment ? 24 : 20,
                caption: resolveText("island.action.mist")
            )
            .frame(minHeight: model.layout == .compartment ? 156 : nil)
        } else if isControlCenterPresentation && model.layout != .compartment {
            ZhiliuControlCenterDeckView(
                model: model,
                palette: celadonPalette,
                reduceMotion: reduceMotion,
                resolveText: resolveText,
                onEmit: emit
            )
        } else if model.layout == .compartment {
            ZhiliuCompartmentDeckView(
                model: model,
                palette: obsidianPalette,
                filterMode: $filterMode,
                hoveredItemID: $hoveredItemID,
                reduceMotion: reduceMotion,
                resolveText: resolveText,
                onEmit: emit
            )
        } else if model.status == .empty || model.items.isEmpty {
            bentoEmptyStateView
        } else {
            switch model.layout {
            case .compact1x1:
                pocketLoom1x1View
            case .wide2x1:
                dualWeftTrack2x1View
            case .tall1x2:
                verticalJacquardRack1x2View
            case .canvas2x2:
                masterJacquardConsole2x2View
            case .compartment:
                ZhiliuCompartmentDeckView(
                    model: model,
                    palette: obsidianPalette,
                    filterMode: $filterMode,
                    hoveredItemID: $hoveredItemID,
                    reduceMotion: reduceMotion,
                    resolveText: resolveText,
                    onEmit: emit
                )
            }
        }
    }

    // MARK: - Helpers Shared with Extensions

    func emit(_ actionID: String) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID
            )
        )
    }

    func updateHover(_ id: String, hovering: Bool) {
        let next = hovering ? id : (hoveredItemID == id ? nil : hoveredItemID)
        if reduceMotion {
            hoveredItemID = next
        } else {
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                hoveredItemID = next
            }
        }
    }

    var filteredItems: [JadeFlowDeckItem] {
        switch filterMode {
        case .all:
            return model.items
        case .pinned:
            let pinned = model.items.filter { $0.isPinned || $0.isPinnedToIslandDrop }
            return pinned
        }
    }

    func jewelTone(for state: JadeFlowRunState?) -> JadeInstrumentJewelTone? {
        switch state {
        case .running, .succeeded: return .emerald
        case .failed: return .cinnabar
        case .cancelled: return .amber
        case nil: return nil
        }
    }
}
