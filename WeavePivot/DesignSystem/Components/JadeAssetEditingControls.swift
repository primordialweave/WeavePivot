import SwiftUI

struct JadeAssetAnnotationControls<Tool: Hashable>: View {
    var tools: [Tool]
    let toolTitle: (Tool) -> String
    let icon: (Tool) -> JadeIconName
    @Binding var selection: Tool
    let textTool: Tool
    @Binding var content: String
    @Binding var color: UInt32
    let canUndo: Bool
    let canRedo: Bool
    let undo: () -> Void
    let redo: () -> Void
    let text: (String) -> String

    static var palette: [(UInt32, String)] {
        [(0x67D0B1, "jade"), (0xD94F3D, "red"), (0xE6A23C, "amber"), (0xFFFFFF, "white")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { toolButtons }.fixedSize(horizontal: true, vertical: false)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) { toolButtons }
            }
            HStack(spacing: 9) {
                ForEach(Self.palette, id: \.0) { hex, name in
                    Button { color = hex } label: {
                        ZStack {
                            Circle().fill(WeaveRGBA(hex: hex).swiftUIColor)
                                .overlay { Circle().strokeBorder(JadePalette.muted.opacity(0.55)) }
                                .frame(width: 24, height: 24)
                            if hex == color {
                                Circle().strokeBorder(JadePalette.deep, lineWidth: 2).frame(width: 30, height: 30)
                            }
                        }.frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(text("gallery.asset.color.\(name)"))
                    .accessibilityAddTraits(hex == color ? .isSelected : [])
                }
                Spacer(minLength: 3)
                JadeIconButton(icon: .undo, title: text("gallery.asset.annotation.undo"), action: undo)
                    .disabled(!canUndo)
                JadeIconButton(icon: .redo, title: text("gallery.asset.annotation.redo"), action: redo)
                    .disabled(!canRedo)
            }
            if selection == textTool {
                TextField(text("gallery.asset.annotation.caption"), text: $content)
                    .textFieldStyle(.plain).padding(9).jadeSurface(.inset, radius: 9)
                    .accessibilityIdentifier("gallery.asset.annotation.caption")
            }
        }
    }

    private var toolButtons: some View {
        ForEach(tools, id: \.self) { tool in
            JadePill(toolTitle(tool), icon: icon(tool), selected: tool == selection,
                     height: 32, horizontalPadding: 8) { selection = tool }
                .accessibilityAddTraits(tool == selection ? .isSelected : [])
        }
    }
}

struct JadeAssetImageParameters: View {
    @Binding var options: ImageConversionOptions
    let text: (String) -> String

    private let formats = ImageOutputFormat.allCases
    private let sizes = [0, 2560, 1920, 1280]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text("gallery.asset.output.format")).font(JadeTypography.captionMedium)
            JadeSegmentedControl(titles: formats.map(\.displayName), selection: Binding(
                get: { formats.firstIndex(of: options.format) ?? 0 },
                set: { if formats.indices.contains($0) { options.format = formats[$0] } }
            ), style: .celadon, height: 33, fontSize: 14)
            HStack {
                Text(text("gallery.asset.output.size")).font(JadeTypography.label)
                Spacer()
                JadeChoicePicker(label: text("gallery.asset.output.size"),
                    choices: sizes.map { JadeChoice(id: $0, title: sizeTitle($0)) },
                    selection: Binding(get: { options.maxPixelDimension ?? 0 },
                                       set: { if let size = $0 { options.maxPixelDimension = size == 0 ? nil : size } }),
                    placeholder: text("gallery.asset.output.original"))
                    .frame(maxWidth: 170)

            }
            if options.format.supportsLossyQuality {
                JadePreciseNumber(label: text("gallery.asset.output.quality"), value: Binding(
                    get: { Int((options.compressionQuality * 100).rounded()) },
                    set: { options.compressionQuality = Double($0) / 100 }
                ), scale: JadeIntegerScale(20...100, step: 5), unit: "%",
                   minusLabel: text("gallery.base.decrease"), plusLabel: text("gallery.base.increase"),
                   invalidHint: text("gallery.base.numericError"))
                .accessibilityIdentifier("gallery.asset.output.quality")
            }
            Toggle(text("gallery.asset.output.strip"), isOn: $options.stripMetadata)
                .toggleStyle(.jadeCheckbox)
        }
    }

    private func sizeTitle(_ value: Int) -> String {
        value == 0 ? text("gallery.asset.output.original") : "\(value) px"
    }
}
