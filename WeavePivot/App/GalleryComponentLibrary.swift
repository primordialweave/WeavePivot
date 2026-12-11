#if DEBUG || WEAVE_DEV_UI
import SwiftUI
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
    let text: (String) -> String
    let width: CGFloat
    @Namespace private var railNamespace
    @State private var category = GalleryCategory.foundation
    @State private var showingForm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            categoryRail
                .padding(.horizontal, 20)
                .padding(.top, 14)

            ScrollView {
                Group {
                    if showingForm {
                        DesignSystemFieldsView(text: text, width: max(320, width - 40))
                    } else {
                        categoryContent
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollClipDisabled(false)
            .clipped()
            .id(showingForm ? "form" : category.rawValue)
            .transition(.identity)
            .animation(nil, value: category)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder private var categoryContent: some View {
        switch category {
        case .foundation: GalleryFoundationView(text: text)
        case .hints: GalleryHintsView(text: text)
        case .feedback: GalleryFeedbackView(text: text)
        case .overlays: GalleryOverlaysView(text: text)
        case .scenes: GalleryScenarioPicker(text: text)
        }
    }

    private var categoryRail: some View {
        ViewThatFits(in: .horizontal) {
            railContents(compact: false)
            railContents(compact: true)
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
                showingForm.toggle()
            }
            .accessibilityIdentifier("gallery.library.formPreview")
        }
        .padding(4)
        .jadeSurface(.inset, radius: 20)
    }

    private func select(_ entry: GalleryCategory) {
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
                        .matchedGeometryEffect(id: "gallery-rail-selection", in: namespace)
                } else if isHovered {
                    Capsule().fill(JadePalette.celadonMist.opacity(0.62))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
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
                    .foregroundStyle(JadePalette.muted)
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
