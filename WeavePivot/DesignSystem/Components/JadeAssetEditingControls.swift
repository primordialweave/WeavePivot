#if DEBUG || WEAVE_DEV_UI
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public struct JadeAssetAnnotationControls<Tool: Hashable>: View {
    public var tools: [Tool]
    public let toolTitle: (Tool) -> String
    public let icon: (Tool) -> JadeIconName
    @Binding public var selection: Tool
    public let textTool: Tool
    @Binding public var content: String
    @Binding public var color: UInt32
    public let canUndo: Bool
    public let canRedo: Bool
    public let undo: () -> Void
    public let redo: () -> Void
    public let text: (String) -> String

    public init(
        tools: [Tool],
        toolTitle: @escaping (Tool) -> String,
        icon: @escaping (Tool) -> JadeIconName,
        selection: Binding<Tool>,
        textTool: Tool,
        content: Binding<String>,
        color: Binding<UInt32>,
        canUndo: Bool,
        canRedo: Bool,
        undo: @escaping () -> Void,
        redo: @escaping () -> Void,
        text: @escaping (String) -> String
    ) {
        self.tools = tools
        self.toolTitle = toolTitle
        self.icon = icon
        self._selection = selection
        self.textTool = textTool
        self._content = content
        self._color = color
        self.canUndo = canUndo
        self.canRedo = canRedo
        self.undo = undo
        self.redo = redo
        self.text = text
    }

    public static var palette: [(UInt32, String)] {
        [(0x67D0B1, "jade"), (0xD94F3D, "red"), (0xE6A23C, "amber"), (0xFFFFFF, "white")]
    }

    @State private var hoveredHex: UInt32?
    @FocusState private var isCaptionFocused: Bool
    @State private var isCaptionAppKitFocused: Bool = false

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { toolButtons }.fixedSize(horizontal: true, vertical: false)
                JadeUniformGridLayout(.fixed(2), columnSpacing: 6, rowSpacing: 6) { toolButtons }
            }
            HStack(spacing: 8) {
                ForEach(Self.palette, id: \.0) { hex, name in
                    let isSelected = hex == color
                    let isHovered = hoveredHex == hex
                    Button { color = hex } label: {
                        ZStack {
                            JadeStoneSurface(
                                shape: Circle(),
                                material: swatchMaterial(for: hex),
                                hovered: isHovered,
                                elevation: isSelected ? 1.05 : 0.72
                            )
                            .frame(width: 24, height: 24)
                            if isSelected {
                                Circle()
                                    .strokeBorder(JadePalette.deep, lineWidth: 2)
                                    .frame(width: 31, height: 31)
                            }
                        }
                        .frame(width: 32, height: 32)
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.94))
                    .onHover { hovering in
                        hoveredHex = hovering ? hex : (hoveredHex == hex ? nil : hoveredHex)
                    }
                    .jadeTooltip(text("gallery.asset.color.\(name)"))
                    .accessibilityLabel(text("gallery.asset.color.\(name)"))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
                Spacer(minLength: 4)
                JadeIconGroup {
                    JadeIconButton(icon: .undo, title: text("gallery.asset.annotation.undo"), size: 28, standAlone: false, action: undo)
                        .disabled(!canUndo)
                    JadeIconButton(icon: .redo, title: text("gallery.asset.annotation.redo"), size: 28, standAlone: false, action: redo)
                        .disabled(!canRedo)
                }
            }
            if selection == textTool {
                let captionFocused = isCaptionFocused || isCaptionAppKitFocused
                let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                TextField(text("gallery.asset.annotation.caption"), text: $content)
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .focused($isCaptionFocused)
                    .font(JadeTypography.controlCompact)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(JadeTextFocusTracker(isFocused: $isCaptionAppKitFocused))
                    .jadeSurface(.inset, radius: 11, selected: captionFocused)
                    .jadeFocusRing(captionFocused, in: shape, outset: 0)
                    .contentShape(shape)
                    .onTapGesture { isCaptionFocused = true }
                    .jadeCursor(.text)
                    .accessibilityIdentifier("gallery.asset.annotation.caption")
            }
        }
    }

    private func swatchMaterial(for hex: UInt32) -> JadeMaterial {
        switch hex {
        case 0x67D0B1: .imperialEmerald
        case 0xD94F3D: .cinnabarRed
        case 0xE6A23C: .amberHoney
        default: .muttonFatWhite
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

public struct JadeAssetImageParameters: View {
    @Binding public var options: ImageConversionOptions
    public let text: (String) -> String

    public init(options: Binding<ImageConversionOptions>, text: @escaping (String) -> String) {
        self._options = options
        self.text = text
    }

    private let formats = ImageOutputFormat.allCases
    private let sizes = [0, 2560, 1920, 1280]

    public var body: some View {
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
#endif
