import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveServices

/// App-owned preview of session data without staging a file for Quick Look.
public struct JadeMemoryPreviewView: View {
    private let request: ClipboardMemoryPreviewRequest
    private let closeTitle: String
    private let onClose: @MainActor () -> Void

    public init(
        request: ClipboardMemoryPreviewRequest,
        closeTitle: String,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.request = request
        self.closeTitle = closeTitle
        self.onClose = onClose
    }

    public var body: some View {
        let runtime = JadeAppearanceRuntime.shared
        let isFloatingStage = request.origin == .floatingStage
        JadeUtilityWindowContent(title: request.title, closeTitle: closeTitle, onClose: onClose) {
            switch request.content {
            case .text(let string):
                JadeScrollViewport {
                    Text(string)
                        .font(JadeTypography.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(14)
                }
            case .image(let image):
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(12)
                    .accessibilityLabel(request.title)
            }
        }
        .environment(\.jadeSurfacePalette, isFloatingStage ? .obsidianGold : .celadon)
        .environment(\.jadeAccentMaterial, isFloatingStage ? .obsidianGold : .celadonJade)
        .environment(\.jadeTooltipVisualStyle, isFloatingStage ? .obsidianGold : .celadonJade)
        .environment(\.jadeAppearance, runtime.preferences)
        .environment(\.colorScheme, isFloatingStage ? .dark : runtime.resolvedColorScheme)
        .fontDesign(runtime.preferences.fontStyle.swiftUIDesign)
        .accessibilityIdentifier("clipboard.memoryPreview")
    }
}
