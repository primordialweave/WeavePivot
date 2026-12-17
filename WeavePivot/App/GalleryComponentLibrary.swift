#if DEBUG || WEAVE_DEV_UI
import SwiftUI
import WeavePluginKit
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

enum GalleryCategory: String, CaseIterable, Identifiable {
    case foundation, hints, feedback, overlays, scenes
    var id: Self { self }
    var key: String { "gallery.library.category.\(rawValue)" }
    var icon: JadeIconName {
        switch self {
        case .foundation: .sliders
        case .hints: .lightbulbHint
        case .feedback: .feedbackWave
        case .overlays: .overlayLayers
        case .scenes: .scenarioStage
        }
    }
}

struct GalleryComponentLibrary: View {
    private enum SlotKey: Hashable {
        case category(GalleryCategory)
        case form

        var orderIndex: Int {
            switch self {
            case .category(.foundation): 0
            case .category(.hints): 1
            case .category(.feedback): 2
            case .category(.overlays): 3
            case .category(.scenes): 4
            case .form: 5
            }
        }
    }

    private struct LibraryDeckToken: Equatable {
        let language: ShellLanguage
        let accent: JadeMaterial
        let colorScheme: ColorScheme
        let previewPalette: JadeSurfacePalette
        let appearance: AppearancePreferences
        let reduceMotion: Bool
        let formWidthBucket: Int
    }

    let text: (String) -> String
    let width: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeAppearance) private var appearance
    @Environment(\.jadeLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var railNamespace
    @State private var category = GalleryCategory.foundation
    @State private var showingForm = false
    @State private var previewPalette: JadeSurfacePalette = .celadon
    @State private var slotDirection = 1

    private var activeSlot: SlotKey {
        showingForm ? .form : .category(category)
    }

    var body: some View {
        let deckSignature = "\(colorScheme == .dark ? "d" : "l")|\(previewPalette.rawValue)|\(appearance.backdropStyle.rawValue)|\(language.rawValue)"
        let formWidth = max(320, width - 40)
        let deckToken = LibraryDeckToken(
            language: language,
            accent: accentMaterial,
            colorScheme: colorScheme,
            previewPalette: previewPalette,
            appearance: appearance,
            reduceMotion: reduceMotion,
            formWidthBucket: showingForm ? Int((formWidth / 24).rounded()) : 0
        )

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                railContents(compact: width < 820)
                Spacer(minLength: 6)
                palettePreviewSwitcher
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)

            JadeWarmTabDeck(
                activeKey: activeSlot,
                direction: slotDirection,
                evictionSignature: deckSignature,
                invalidationToken: deckToken,
                rhythm: appearance.motionRhythm,
                disableMotion: reduceMotion,
                maxCachedSlots: 6
            ) { slot in
                let isObsidian = previewPalette == .obsidianGold
                let effectiveAccent: JadeMaterial = isObsidian ? .obsidianGold : accentMaterial
                let effectiveScheme: ColorScheme = isObsidian ? .dark : colorScheme
                JadeScrollViewport {
                    slotContent(for: slot, formWidth: formWidth)
                        .padding(isObsidian ? 16 : 0)
                        .background {
                            if isObsidian {
                                Color.clear.jadeSurface(.shell, radius: 21)
                                    .allowsHitTesting(false)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .scrollClipDisabled(false)
                .clipped()
                .foregroundStyle(JadePalette.ink(for: previewPalette))
                .tint(effectiveAccent.resolvedSpec(for: effectiveScheme).body)
                .environment(\.jadeSurfacePalette, previewPalette)
                .environment(\.jadeAccentMaterial, effectiveAccent)
                .environment(\.jadeTooltipVisualStyle, isObsidian ? .obsidianGold : .celadonJade)
                .environment(\.jadeAppearance, appearance)
                .environment(\.jadeTypography, JadeTypographyScale(preferences: appearance))
                .environment(\.jadeLanguage, language)
                .environment(\.colorScheme, effectiveScheme)
                .fontDesign(appearance.fontStyle.swiftUIDesign)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var palettePreviewSwitcher: some View {
        JadeSegmentedControl(
            titles: [
                text("jade.material.celadonJade"),
                text("jade.material.obsidianGold")
            ],
            selection: Binding(
                get: { previewPalette == .obsidianGold ? 1 : 0 },
                set: { previewPalette = ($0 == 1) ? .obsidianGold : .celadon }
            ),
            style: .celadon,
            height: 28,
            fontSize: 12,
            maxWidth: 196,
            accessibilityIdentifiers: ["gallery.palette.celadon", "gallery.palette.obsidianGold"]
        )
    }

    @ViewBuilder
    private func slotContent(for slot: SlotKey, formWidth: CGFloat) -> some View {
        switch slot {
        case .form:
            DesignSystemFieldsView(text: text, width: formWidth)
        case .category(.foundation):
            GalleryFoundationView(text: text)
        case .category(.hints):
            GalleryHintsView(text: text)
        case .category(.feedback):
            GalleryFeedbackView(text: text)
        case .category(.overlays):
            GalleryOverlaysView(text: text)
        case .category(.scenes):
            GalleryScenarioPicker(text: text)
        }
    }

    private func railContents(compact: Bool) -> some View {
        HStack(spacing: compact ? 2 : 4) {
            ForEach(GalleryCategory.allCases) { entry in
                GalleryRailTab(
                    title: text(entry.key),
                    icon: entry.icon,
                    selected: !showingForm && entry == category,
                    compact: compact,
                    namespace: railNamespace
                ) {
                    select(entry)
                }
                .accessibilityIdentifier(entry.key)
            }

            JadeDivider(orientation: .vertical, style: .hairline)
                .frame(height: 18)
                .padding(.horizontal, compact ? 2 : 4)

            GalleryRailTab(
                title: text("gallery.library.formPreview"),
                icon: .formLab,
                selected: showingForm,
                compact: compact,
                namespace: railNamespace
            ) {
                let target: SlotKey = showingForm ? .category(category) : .form
                slotDirection = JadeSharedAxisSpec.direction(from: activeSlot.orderIndex, to: target.orderIndex)
                showingForm.toggle()
            }
            .accessibilityIdentifier("gallery.library.formPreview")
        }
        .padding(4)
        .jadeSurface(.inset, radius: 20)
    }

    private func select(_ entry: GalleryCategory) {
        let target: SlotKey = .category(entry)
        slotDirection = JadeSharedAxisSpec.direction(from: activeSlot.orderIndex, to: target.orderIndex)
        category = entry
        showingForm = false
    }
}

private struct GalleryRailTab: View {
    @Environment(\.jadeAccentMaterial) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let title: String
    let icon: JadeIconName
    let selected: Bool
    var compact: Bool = false
    let namespace: Namespace.ID
    let action: () -> Void

    var body: some View {
        Button {
            withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                action()
            }
        } label: {
            HStack(spacing: compact ? 4 : 6) {
                JadeIcon(
                    name: icon,
                    size: compact ? 15.5 : 17.5,
                    style: selected ? .relief : .duoJade,
                    useSemanticMaterial: true,
                    active: isHovered
                )
                Text(title)
                    .font(.system(size: compact ? 12.5 : 13.5, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(selected ? accent.softSelectionSpec.foreground : JadePalette.secondaryInk)
            .padding(.horizontal, compact ? 8 : 12)
            .frame(height: compact ? 30 : 32)
            .background {
                if selected {
                    JadeSelectionLozenge(radius: compact ? 15 : 16, hovered: isHovered)
                } else if isHovered {
                    Capsule().fill(JadePalette.celadonMist.opacity(0.62))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

enum GalleryScenario: String, CaseIterable, Identifiable {
    case validatedInput, tags, dropTarget, preview, searchablePicker, fileLocation, shortcut
    case actionNotice, numericInput, thumbnails, annotation, imageOutput

    var id: Self { self }
    var key: String { "gallery.library.scene.\(rawValue)" }

    var icon: JadeIconName {
        switch self {
        case .validatedInput: .textClean
        case .tags: .tag
        case .dropTarget: .download
        case .preview: .eye
        case .searchablePicker: .search
        case .fileLocation: .folderOpen
        case .shortcut: .command
        case .actionNotice: .feedbackWave
        case .numericInput: .numberHash
        case .thumbnails: .columns
        case .annotation: .pencil
        case .imageOutput: .convert
        }
    }
}

private struct GalleryScenarioPicker: View {
    let text: (String) -> String
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @State private var selected = GalleryScenario.validatedInput

    private var index: Int { GalleryScenario.allCases.firstIndex(of: selected) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                JadeChoicePicker(
                    label: text("gallery.library.category.scenes"),
                    choices: GalleryScenario.allCases.map { JadeChoice(id: $0, title: text($0.key)) },
                    selection: Binding(get: { selected }, set: { if let next = $0 { selected = next } }),
                    placeholder: text("gallery.library.chooseScene")
                )
                .frame(maxWidth: 260)
                .accessibilityIdentifier("gallery.library.scenePicker")

                Spacer(minLength: 6)

                Text(verbatim: "\(index + 1) / \(GalleryScenario.allCases.count)")
                    .font(JadeTypography.captionMedium.monospacedDigit())
                    .foregroundStyle(JadePalette.muted(for: surfacePalette))
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .jadeSurface(.inset, radius: 13)

                JadeIconGroup {
                    JadeIconButton(icon: .arrowLeft, title: text("gallery.library.previous"),
                                   standAlone: false) { move(-1) }
                        .disabled(index == 0)
                        .accessibilityIdentifier("gallery.library.scenePrevious")
                    JadeIconButton(icon: .arrowRight, title: text("gallery.library.next"),
                                   standAlone: false) { move(1) }
                        .disabled(index == GalleryScenario.allCases.count - 1)
                        .accessibilityIdentifier("gallery.library.sceneNext")
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(GalleryScenario.allCases) { item in
                        JadePill(
                            text(item.key),
                            icon: item.icon,
                            emphasis: item == selected ? .soft : .regular,
                            height: 30,
                            horizontalPadding: 11
                        ) {
                            selected = item
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    JadeGlyph(selected.icon, size: 32)
                    JadeSectionHeader(text(selected.key), showsRule: true)
                }
                scene
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .jadeSurface(.card, radius: 18)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(text(selected.key))
            .accessibilityIdentifier(selected.key)
            .id(selected)
        }
    }

    @ViewBuilder private var scene: some View {
        switch selected {
        case .validatedInput: GalleryFoundationSceneView(kind: .validatedInput, text: text)
        case .tags: GalleryAssetScenesView(kind: .tags, text: text)
        case .dropTarget: GalleryAssetScenesView(kind: .dropTarget, text: text)
        case .preview: GalleryAssetScenesView(kind: .preview, text: text)
        case .searchablePicker: GalleryFoundationSceneView(kind: .searchablePicker, text: text)
        case .fileLocation: GalleryFileLocationExample(text: text)
        case .shortcut: GalleryShortcutExample(text: text)
        case .actionNotice: GalleryActionNoticeExample(text: text)
        case .numericInput: GalleryFoundationSceneView(kind: .numericInput, text: text)
        case .thumbnails: GalleryAssetScenesView(kind: .thumbnails, text: text)
        case .annotation: GalleryAssetScenesView(kind: .annotation, text: text)
        case .imageOutput: GalleryAssetScenesView(kind: .imageOutput, text: text)
        }
    }

    private func move(_ offset: Int) {
        let next = index + offset
        if GalleryScenario.allCases.indices.contains(next) { selected = GalleryScenario.allCases[next] }
    }
}
#endif
