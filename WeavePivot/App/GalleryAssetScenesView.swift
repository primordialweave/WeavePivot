#if DEBUG || WEAVE_DEV_UI
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

struct GalleryAssetScenesView: View {
    enum Kind { case tags, dropTarget, preview, thumbnails, annotation, imageOutput }
    let kind: Kind
    let text: (String) -> String
    @State private var tags: [String]
    @State private var dropped: [JadeAssetPreviewItem] = []
    @State private var droppedSelection = ""
    @State private var current = "sample.0"
    @State private var state = JadeAssetPreviewState.ready
    @State private var masked = false
    @State private var choosingReplacement = false
    @State private var options = ImageConversionOptions(format: .jpeg)

    init(kind: Kind, text: @escaping (String) -> String) {
        self.kind = kind
        self.text = text
        _tags = State(initialValue: [text("gallery.asset.tag.landscape"), text("gallery.asset.tag.draft")])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch kind {
            case .tags:
                JadeAssetTagEditor(tags: $tags, suggestions: ["landscape", "draft", "jade", "celadon", "cover"].map { t("tag." + $0) }, text: text)
            case .dropTarget: dropScene
            case .preview: previewScene
            case .thumbnails: thumbnailScene
            case .annotation: GalleryAnnotationCanvas(text: text)
            case .imageOutput: JadeAssetImageParameters(options: $options, text: text)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func t(_ suffix: String) -> String { text("gallery.asset." + suffix) }
    private var samples: [JadeAssetPreviewItem] {
        [
            sample(0, .image, "landscape", image: "bg-celadon-empty"),
            sample(1, .text, "poem", detail: "excerpt"),
            sample(2, .file, "document", detail: "pdf"),
            sample(3, .link, "link", detail: "domain"),
            sample(4, .image, "bamboo", image: "bg-bamboo-empty"),
            sample(5, .image, "ink", state: .noThumbnail),
            sample(6, .file, "reference", state: .missingSource),
            sample(7, .image, "sketch", state: .loading)
        ]
    }

    private func sample(_ index: Int, _ kind: AssetKind, _ name: String, detail: String? = nil,
                        image: String? = nil, state: JadeAssetPreviewState = .ready) -> JadeAssetPreviewItem {
        JadeAssetPreviewItem(id: "sample.\(index)", kind: kind, title: t("fixture." + name),
                             detail: detail.map { t("fixture." + $0) } ?? "",
                             image: image.map { Image($0) }, state: state)
    }

    private static let imageSample = UTType(exportedAs: "com.willxue.pw.weavepivot.gallery-image", conformingTo: .image)
    private static let archiveSample = UTType(exportedAs: "com.willxue.pw.weavepivot.gallery-archive", conformingTo: .archive)

    private func source(_ type: UTType) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(for: type, visibility: .ownProcess) { finish in
            finish(Data(), nil)
            return nil
        }
        return provider
    }
    private func dragSource(_ icon: JadeIconName, _ key: String, _ type: UTType) -> some View {
        HStack(spacing: 8) {
            JadeGlyph(icon, size: 31)
            Text(t(key)).font(JadeTypography.controlCompact)
        }
        .padding(.horizontal, 11).padding(.vertical, 7).jadeSurface(.card, radius: 11)
        .onDrag { source(type) }
        .accessibilityHint(t("drop.dragHint"))
    }

    private var dropScene: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                dragSource(.image, "drop.image", Self.imageSample)
                dragSource(.archive, "drop.archive", Self.archiveSample)
            }
            JadeAssetDropTarget(observedTypes: [Self.imageSample, Self.archiveSample, .fileURL].map { .init($0.identifier) },
                                accepts: { types in types.contains(.init(Self.imageSample.identifier)) }, onReceive: { providers in
                for _ in providers {
                    let index = dropped.count
                    var item = samples[index.isMultiple(of: 2) ? 0 : 4]
                    item = JadeAssetPreviewItem(id: "drop.\(index)", kind: item.kind, title: item.title,
                                                detail: item.detail, image: item.image, state: item.state)
                    dropped.append(item)
                    droppedSelection = item.id
                }
            }, keyboardSamples: {
                let sample = NSPasteboardItem()
                sample.setData(Data(), forType: .init(Self.imageSample.identifier))
                return [sample]
            }, text: text)
            if let item = dropped.first(where: { $0.id == droppedSelection }) {
                JadeAssetThumbnailStrip(items: dropped, selection: $droppedSelection, masked: false, text: text)
                JadeAssetPreview(item: item, masked: false, text: text)
            }
        }
    }

    private var previewScene: some View {
        let types = Array(samples.prefix(4))
        var item = types.first(where: { $0.id == current }) ?? types[0]
        item.state = state
        return VStack(alignment: .leading, spacing: 12) {
            JadeSegmentedControl(
                titles: types.map { t("kind." + $0.kind.rawValue) },
                jadeIcons: types.map(\.icon),
                selection: Binding(
                    get: { types.firstIndex { $0.id == current } ?? 0 },
                    set: { if types.indices.contains($0) { current = types[$0].id } }
                ),
                style: .celadon,
                height: 34,
                fontSize: 14,
                maxWidth: 420
            )
            HStack {
                JadeChoicePicker(label: t("preview.state"),
                    choices: JadeAssetPreviewState.allCases.map { JadeChoice(id: $0, title: t("preview." + $0.rawValue)) },
                    selection: Binding(get: { state }, set: { if let newState = $0 { state = newState } }),
                    placeholder: t("preview.state"))
                    .frame(maxWidth: 195)
                Spacer()
                maskControl
            }
            JadeAssetPreview(item: item, masked: masked, text: text,
                             relocate: item.kind == .file ? { choosingReplacement = true } : nil)
        }
        .jadeModal(isPresented: $choosingReplacement) {
            JadeEditSheet(title: text("component.asset.relocate"), cancelTitle: text("component.action.cancel"),
                          saveTitle: text("gallery.present.useSelection"), canSave: true,
                          cancel: { choosingReplacement = false }, save: {
                              state = .ready
                              choosingReplacement = false
                          }) {
                JadeDetailRow(title: text("gallery.library.sampleFile"), value: item.title, jadeIcon: .document)
            }
        }
    }

    private var thumbnailScene: some View {
        VStack(alignment: .leading, spacing: 12) {
            maskControl
            JadeAssetThumbnailStrip(items: samples, selection: $current, masked: masked, text: text)
            if let item = samples.first(where: { $0.id == current }) {
                JadeAssetPreview(item: item, masked: masked, text: text)
            }
        }
    }

    private var maskControl: some View {
        HStack(spacing: 7) {
            JadeIcon(name: .mistVeil, size: 17, style: .duoJade)
                .accessibilityHidden(true)
            Text(t("preview.mist")).font(JadeTypography.captionMedium).accessibilityHidden(true)
            Toggle(t("preview.mist"), isOn: $masked).toggleStyle(.jadeSwitch)
                .accessibilityLabel(t("preview.mist"))
                .accessibilityIdentifier("gallery.asset.preview.mist")
        }
    }
}

private struct GalleryAnnotationCanvas: View {
    let text: (String) -> String
    @State private var tool: CaptureAnnotationTool = .rectangle
    @State private var color: UInt32 = 0x67D0B1
    @State private var caption = ""
    @State private var document = CaptureAnnotationDocument()
    @State private var rendered: CGImage?
    @State private var dragRect: CGRect?

    private static let base: CGImage? = {
        let width = 512, height = 192
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let target = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(CGColor(red: 0.84, green: 0.94, blue: 0.90, alpha: 1))
        ctx.fill(target)
        if let image = NSImage(named: "bg-celadon-empty")?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            ctx.draw(image, in: target)
        }
        return ctx.makeImage()
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            JadeAssetAnnotationControls(tools: CaptureAnnotationTool.allCases,
                toolTitle: { text("gallery.asset.annotation." + $0.rawValue) }, icon: icon,
                selection: $tool, textTool: .text, content: $caption, color: $color,
                canUndo: document.canUndo, canRedo: document.canRedo,
                undo: { document.undo() }, redo: { document.redo() }, text: text)
            if let image = rendered ?? Self.base {
                GeometryReader { geo in
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .overlay {
                            if let dragRect {
                                Rectangle().strokeBorder(JadePalette.deep, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                                    .frame(width: dragRect.width, height: dragRect.height)
                                    .position(x: dragRect.midX, y: dragRect.midY)
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 2).onChanged { drag in
                            dragRect = CGRect(x: min(drag.startLocation.x, drag.location.x), y: min(drag.startLocation.y, drag.location.y),
                                              width: abs(drag.translation.width), height: abs(drag.translation.height))
                        }.onEnded { drag in
                            dragRect = nil
                            let size = geo.size
                            guard size.width > 0, size.height > 0 else { return }
                            add(from: CGPoint(x: drag.startLocation.x / size.width, y: drag.startLocation.y / size.height),
                                to: CGPoint(x: drag.location.x / size.width, y: drag.location.y / size.height))
                        })
                }
                .aspectRatio(8.0 / 3.0, contentMode: .fit).clipShape(.rect(cornerRadius: 12))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(format: text("gallery.asset.annotation.count"), document.items.count))
            }
            JadePill(text("gallery.asset.annotation.add"), icon: JadeIconName.plus, emphasis: .soft, height: 32) {
                let offset = CGFloat(document.items.count % 3) * 0.12
                add(from: CGPoint(x: 0.15 + offset, y: 0.21), to: CGPoint(x: 0.53 + offset, y: 0.71))
            }
            .disabled(tool == .text && caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .onChange(of: document) { _, newValue in
            if let base = Self.base { rendered = newValue.render(onto: base) }
        }
    }

    private func add(from start: CGPoint, to end: CGPoint) {
        guard tool != .text || !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        document.append(CaptureAnnotationItem(tool: tool, startNormalized: start, endNormalized: end, text: caption, strokeHex: color))
    }

    private func icon(_ tool: CaptureAnnotationTool) -> JadeIconName {
        tool.jadeIcon
    }
}
#endif
