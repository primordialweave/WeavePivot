import SwiftUI

enum GalleryCategory: String, CaseIterable, Identifiable {
    case foundation, hints, feedback, overlays, scenes
    var id: Self { self }
    var key: String { "gallery.library.category.\(rawValue)" }
    var icon: JadeIconName {
        switch self {
        case .foundation: .sliders
        case .hints: .help
        case .feedback: .bell
        case .overlays: .layoutSplit
        case .scenes: .desk
        }
    }
}

struct GalleryComponentLibrary: View {
    let text: (String) -> String
    let width: CGFloat
    @State private var category = GalleryCategory.foundation
    @State private var showingForm = false

    var body: some View {
        let wide = width >= 815 && !showingForm
        let layout = wide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 14))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        layout {
            navigation(wide: wide)
                .frame(width: wide ? 143 : nil, alignment: .leading)
            ScrollView {
                Group {
                    if showingForm {
                        DesignSystemFieldsView(text: text, width: width - (wide ? 200 : 50))
                    } else {
                        categoryContent
                    }
                }
                .padding(.horizontal, 3)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .id(showingForm ? "form" : category.rawValue)
            .transition(.identity)
            .animation(nil, value: category)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(15)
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

    @ViewBuilder private func navigation(wide: Bool) -> some View {
        if wide {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(GalleryCategory.allCases) { entry in
                    JadeSelectableRow(text(entry.key), selected: !showingForm && entry == category,
                                      height: 36, fontSize: 14, horizontalPadding: 8, spacing: 7, titleLineLimit: 2) {
                        select(entry)
                    } leading: {
                        JadeIcon(name: entry.icon, size: 19, style: .relief, useSemanticMaterial: true)
                    }
                    .accessibilityIdentifier(entry.key)
                }
                Divider().padding(.vertical, 4)
                formPreviewButton(wide: true)
            }
            .padding(6)
            .jadeSurface(.card, radius: 14)
        } else {
            HStack(spacing: 6) {
                JadeSegmentedControl(
                    titles: GalleryCategory.allCases.map { text($0.key) },
                    selection: Binding(
                        get: { showingForm ? -1 : GalleryCategory.allCases.firstIndex(of: category) ?? 0 },
                        set: { if GalleryCategory.allCases.indices.contains($0) { select(GalleryCategory.allCases[$0]) } }
                    ),
                    style: .celadon, height: 30, fontSize: 12.5,
                    accessibilityIdentifiers: GalleryCategory.allCases.map(\.key)
                )
                formPreviewButton(wide: false)
            }
        }
    }

    private func select(_ entry: GalleryCategory) {
        category = entry
        showingForm = false
    }

    @ViewBuilder private func formPreviewButton(wide: Bool) -> some View {
        let key = "gallery.library.formPreview"
        if wide {
            JadeSelectableRow(text(key), selected: showingForm, height: 36, fontSize: 13.5,
                              horizontalPadding: 8, spacing: 7, titleLineLimit: 2) {
                showingForm.toggle()
            } leading: { JadeIcon(name: .eye, size: 18, style: .relief) }
            .accessibilityIdentifier(key)
        } else {
            JadeIconButton(icon: .eye, title: text(key), selected: showingForm, size: 32) { showingForm.toggle() }
                .accessibilityIdentifier(key)
        }
    }
}

enum GalleryScenario: String, CaseIterable, Identifiable {
    case validatedInput, tags, dropTarget, preview, searchablePicker, fileLocation, shortcut
    case actionNotice, numericInput, thumbnails, annotation, imageOutput

    var id: Self { self }
    var key: String { "gallery.library.scene.\(rawValue)" }
}

private struct GalleryScenarioPicker: View {
    let text: (String) -> String
    @State private var selected = GalleryScenario.validatedInput

    private var index: Int { GalleryScenario.allCases.firstIndex(of: selected) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 8) {
                JadeChoicePicker(
                    label: text("gallery.library.category.scenes"),
                    choices: GalleryScenario.allCases.map { JadeChoice(id: $0, title: text($0.key)) },
                    selection: Binding(get: { selected }, set: { if let next = $0 { selected = next } }),
                    placeholder: text("gallery.library.chooseScene")
                )
                .accessibilityIdentifier("gallery.library.scenePicker")
                Spacer(minLength: 2)
                Text(verbatim: "\(index + 1) / \(GalleryScenario.allCases.count)")
                    .font(JadeTypography.captionMedium.monospacedDigit())
                    .foregroundStyle(JadePalette.muted)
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
            scene
                .padding(15)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .jadeSurface(.card, radius: 16)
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
