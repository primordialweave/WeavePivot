import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Native Horological Twin-Hemisphere Rosetta Seal & Song Celadon Liquid Glass deck for **译枢 (Yishu / Translate)**.
///
/// Built 100% on `WeavePivot/DesignSystem/Horology/` (`JadeInstrumentPalette`, `JadeInstrumentObsidianShell`,
/// `JadeInstrumentCeladonShell`, `JadeInstrumentRecessedWell`, `JadeInstrumentScrew`, `JadeInstrumentJewel`,
/// `JadeInstrumentKnurledWheel`, `JadeInstrumentVernierSwitch`):
/// - **Island Bento (`1×1 · 2×1 · 1×2 · 2×2`)**: Full-bleed Obsidian Gold Rosetta instruments.
/// - **Notch-Fused Compartment (`State 01 ↔ State 02`)**: Quiet Rosetta Deck ↔ Engraved Bilingual Folio / Missing Pack Alert.
/// - **Control Center (`ADR-039` `2×2` / `4×2`)**: Thick-rimmed Song Celadon Liquid Glass dual-language transcriber & Mist Shutter.
public struct JadeObsidianTranslateDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeTranslateDeckModel
    public let crownColor: Color
    public let compactControlCenterCard: Bool
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.jadeSurfacePalette) var surfacePalette
    @Environment(\.islandSurfaceStyle) var islandSurfaceStyle
    @Environment(\.colorScheme) var colorScheme

    @State var draftText: String

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeTranslateDeckModel,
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
        self._draftText = State(initialValue: model.draftText)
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
            .onChange(of: model.draftText) { _, next in
                if draftText != next {
                    draftText = next
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(resolveText(model.title))
    }

    @ViewBuilder
    private var deckContent: some View {
        if model.status == .mistRedacted {
            let palette = isControlCenterPresentation ? celadonPalette : obsidianPalette
            YishuMistShutterView(
                palette: palette,
                cornerRadius: model.layout == .compartment ? 24 : 20,
                caption: resolveText("island.action.mist")
            )
            .frame(minHeight: model.layout == .compartment ? 156 : nil)
        } else if isControlCenterPresentation && model.layout != .compartment {
            YishuControlCenterDeckView(
                model: model,
                draftText: $draftText,
                palette: celadonPalette,
                reduceMotion: reduceMotion,
                resolveText: resolveText,
                onEmit: emit,
                onSubmitDraft: submitDraft
            )
        } else if model.layout == .compartment {
            YishuCompartmentDeckView(
                model: model,
                draftText: $draftText,
                palette: obsidianPalette,
                reduceMotion: reduceMotion,
                resolveText: resolveText,
                onEmit: emit,
                onSubmitDraft: submitDraft
            )
        } else {
            switch model.layout {
            case .compact1x1:
                pocketRosetta1x1View
            case .wide2x1:
                quickTranscriber2x1View
            case .tall1x2:
                verticalRosettaSlip1x2View
            case .canvas2x2:
                masterRosettaConsole2x2View
            case .compartment:
                YishuCompartmentDeckView(
                    model: model,
                    draftText: $draftText,
                    palette: obsidianPalette,
                    reduceMotion: reduceMotion,
                    resolveText: resolveText,
                    onEmit: emit,
                    onSubmitDraft: submitDraft
                )
            }
        }
    }

    // MARK: - Helpers Shared Across Extensions

    func emit(_ actionID: String) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID,
                fieldValues: draftText.isEmpty ? [:] : ["draft": .string(draftText)]
            )
        )
    }

    func submitDraft() {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: model.submitDraftActionID,
                fieldValues: ["draft": .string(draftText)]
            )
        )
    }

    var primaryLanguageActionID: String {
        model.status == .translated ? model.swapLanguagesActionID : model.cycleTargetActionID
    }

    var dialCoronaTone: JadeInstrumentJewelTone? {
        switch model.status {
        case .translated: return .emerald
        case .missingLanguagePack, .error: return .amber
        case .ready, .mistRedacted: return nil
        }
    }
}
