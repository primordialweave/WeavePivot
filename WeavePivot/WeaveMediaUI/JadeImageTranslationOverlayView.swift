import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif

/// Vector in-place offline translation overlay rendering adaptive-backdrop translated text blocks
/// pixel-aligned over an image's normalized OCR bounding boxes (`P1`, `CAP-P2-05`).
/// Shared by Capture Studio, Jade Pinning, and Asset Window via `WeaveMediaUI` (Layer 3b).
public struct JadeImageTranslationOverlayView: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public let blocks: [TranslatedImageTextBlock]
    public let showsOriginalOnHoverTooltip: Bool
    public let onCopyBlock: (@MainActor (TranslatedImageTextBlock) -> Void)?

    public init(
        blocks: [TranslatedImageTextBlock],
        showsOriginalOnHoverTooltip: Bool = true,
        onCopyBlock: (@MainActor (TranslatedImageTextBlock) -> Void)? = nil
    ) {
        self.blocks = blocks
        self.showsOriginalOnHoverTooltip = showsOriginalOnHoverTooltip
        self.onCopyBlock = onCopyBlock
    }

    public var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            ZStack(alignment: .topLeading) {
                ForEach(blocks) { block in
                    let rawRect = CGRect(
                        x: block.normalizedRect.minX * w,
                        y: block.normalizedRect.minY * h,
                        width: max(20, block.normalizedRect.width * w),
                        height: max(14, block.normalizedRect.height * h)
                    )
                    // Gentle outward pad (+3pt) covers original glyph ascenders/descenders cleanly without exceeding bounds.
                    let padX: CGFloat = min(4, rawRect.width * 0.04 + 2)
                    let padY: CGFloat = min(3, rawRect.height * 0.08 + 1.5)
                    let x = max(2, rawRect.minX - padX)
                    let y = max(2, rawRect.minY - padY)
                    let boxW = min(w - x - 2, rawRect.width + padX * 2)
                    let boxH = min(h - y - 2, rawRect.height + padY * 2)

                    JadeTranslatedBlockChip(
                        block: block,
                        size: CGSize(width: max(20, boxW), height: max(14, boxH)),
                        solidBackdrop: reduceTransparency,
                        showsOriginalTooltip: showsOriginalOnHoverTooltip,
                        onCopy: onCopyBlock.map { handler in { @MainActor in handler(block) } }
                    )
                    .position(x: x + max(20, boxW) * 0.5, y: y + max(14, boxH) * 0.5)
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("capture.translation.inPlaceOverlay")
    }
}

private struct JadeTranslatedBlockChip: View {
    let block: TranslatedImageTextBlock
    let size: CGSize
    let solidBackdrop: Bool
    let showsOriginalTooltip: Bool
    let onCopy: (@MainActor () -> Void)?

    @State private var isHovered = false

    private var backdropColor: Color {
        let opacity: Double = solidBackdrop ? 1.0 : 0.94
        if let rgba = block.backgroundRGBA {
            return Color(
                .sRGB,
                red: Double(rgba.red) / 255.0,
                green: Double(rgba.green) / 255.0,
                blue: Double(rgba.blue) / 255.0,
                opacity: opacity
            )
        }
        return block.isDarkBackground
            ? Color(red: 0.11, green: 0.13, blue: 0.14, opacity: opacity)
            : Color(red: 0.96, green: 0.97, blue: 0.96, opacity: opacity)
    }

    private var inkColor: Color {
        block.isDarkBackground
            ? Color(red: 0.95, green: 0.97, blue: 0.96)
            : Color(red: 0.09, green: 0.13, blue: 0.12)
    }

    private var estimatedFontSize: CGFloat {
        // Estimate line count heuristically from box aspect ratio & character count so text fills cleanly.
        let estimatedLines = max(1.0, ceil(CGFloat(max(1, block.translatedText.count)) / max(6.0, size.width / 9.5)))
        let lineHeight = size.height / min(estimatedLines, 5.0)
        return min(22, max(9, lineHeight * 0.68))
    }

    var body: some View {
        let cornerRadius = min(8, max(4, size.height * 0.18))
        let content = Text(block.translatedText)
            .font(.system(size: estimatedFontSize, weight: .medium))
            .foregroundStyle(inkColor)
            .multilineTextAlignment(.leading)
            .lineSpacing(1.5)
            .minimumScaleFactor(0.45)
            .frame(width: max(12, size.width - 6), height: max(10, size.height - 2), alignment: .leading)
            .padding(.horizontal, 3)
            .padding(.vertical, 1)
            .frame(width: size.width, height: size.height, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(backdropColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isHovered ? JadePalette.jade.opacity(0.85) : JadePalette.jade.opacity(0.24),
                        lineWidth: isHovered ? 1.2 : 0.65
                    )
            )
            .onHover { isHovered = $0 }

        if let onCopy {
            Button(action: onCopy) {
                content
            }
            .buttonStyle(.plain)
            .jadeTooltip(showsOriginalTooltip ? block.sourceText : block.translatedText)
            .accessibilityLabel(block.translatedText)
        } else {
            content
                .jadeTooltip(showsOriginalTooltip ? block.sourceText : block.translatedText)
                .accessibilityLabel(block.translatedText)
        }
    }
}
