#if DEBUG || WEAVE_DEV_UI
import AppKit
import SwiftUI
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

enum JadeAssetDropState: Equatable {
    case idle, accepting(Int), rejected, received(Int)

    static func inspecting(offered: Int, supported: Int) -> Self {
        offered > 0 && supported == offered ? .accepting(supported) : .rejected
    }
}

/// Hover inspects offered type identifiers only. The host consumes the items after the drop.
public struct JadeAssetDropTarget: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public let observedTypes: [NSPasteboard.PasteboardType]
    public let accepts: ([NSPasteboard.PasteboardType]) -> Bool
    public let onReceive: ([NSPasteboardItem]) -> Void
    public let keyboardSamples: () -> [NSPasteboardItem]
    public let text: (String) -> String
    @State private var state = JadeAssetDropState.idle

    public init(
        observedTypes: [NSPasteboard.PasteboardType],
        accepts: @escaping ([NSPasteboard.PasteboardType]) -> Bool,
        onReceive: @escaping ([NSPasteboardItem]) -> Void,
        keyboardSamples: @escaping () -> [NSPasteboardItem],
        text: @escaping (String) -> String
    ) {
        self.observedTypes = observedTypes
        self.accepts = accepts
        self.onReceive = onReceive
        self.keyboardSamples = keyboardSamples
        self.text = text
    }

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    private var toneMaterial: JadeMaterial {
        switch state {
        case .rejected: .cinnabarRed
        case .accepting, .received: .imperialEmerald
        case .idle: .celadonJade
        }
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let softSpec = toneMaterial.softSelectionSpec

        VStack(spacing: 10) {
            ZStack {
                NativeDropArea(types: observedTypes, update: { state = $0 }, inspect: inspect, receive: process)
                VStack(spacing: 9) {
                    JadeGlyph(icon, size: 42, material: toneMaterial)
                    Text(message)
                        .font(JadeTypography.label)
                        .foregroundStyle(state == .idle ? JadePalette.ink : softSpec.foreground)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("gallery.asset.drop.status")
                }
                .padding(14)
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, minHeight: 112)
            .background {
                if state == .idle {
                    Color.clear.jadeSurface(.inset, radius: 16)
                } else {
                    shape.fill(
                        LinearGradient(
                            colors: [
                                softSpec.crown.opacity(flat ? 1.0 : 0.72),
                                softSpec.body.opacity(flat ? 0.34 : 0.24)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay {
                shape.strokeBorder(
                    state == .idle
                        ? JadePalette.deep.opacity(0.32)
                        : toneMaterial.spec.deepEdge.opacity(0.75),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])
                )
                .allowsHitTesting(false)
            }
            JadePill(text("gallery.asset.drop.choose"), icon: JadeIconName.folderOpen, emphasis: .soft, height: 32) {
                process(keyboardSamples())
            }
            .accessibilityIdentifier("gallery.asset.drop.choose")
        }
    }

    private var icon: JadeIconName {
        switch state {
        case .rejected: .errorCircle
        case .received: .checkCircle
        case .idle, .accepting: .download
        }
    }
    private var message: String {
        switch state {
        case .idle: text("gallery.asset.drop.idle")
        case .rejected: text("gallery.asset.drop.rejected")
        case .accepting(let n): String(format: text("gallery.asset.drop.accepting"), n)
        case .received(let n): String(format: text("gallery.asset.drop.received"), n)
        }
    }
    private func inspect(_ items: [NSPasteboardItem]) -> JadeAssetDropState {
        .inspecting(offered: items.count, supported: items.filter { accepts($0.types) }.count)
    }
    @discardableResult private func process(_ items: [NSPasteboardItem]) -> Bool {
        guard case .accepting(let count) = inspect(items) else { state = .rejected; return false }
        onReceive(items)
        state = .received(count)
        return true
    }

    private struct NativeDropArea: NSViewRepresentable {
        let types: [NSPasteboard.PasteboardType]
        let update: (JadeAssetDropState) -> Void
        let inspect: ([NSPasteboardItem]) -> JadeAssetDropState
        let receive: ([NSPasteboardItem]) -> Bool

        func makeNSView(context: Context) -> Destination { Destination() }
        func updateNSView(_ view: Destination, context: Context) {
            if view.registeredDraggedTypes != types { view.registerForDraggedTypes(types) }
            view.configuration = self
        }
        final class Destination: NSView {
            var configuration: NativeDropArea?
            override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }
            override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }
            override func draggingExited(_ sender: NSDraggingInfo?) { configuration?.update(.idle) }
            override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { update(sender) == .copy }
            override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
                configuration?.receive(sender.draggingPasteboard.pasteboardItems ?? []) ?? false
            }
            private func update(_ sender: NSDraggingInfo) -> NSDragOperation {
                guard let configuration else { return [] }
                let state = configuration.inspect(sender.draggingPasteboard.pasteboardItems ?? [])
                configuration.update(state)
                if case .accepting = state { return .copy }
                return []
            }
        }
    }
}
#endif
