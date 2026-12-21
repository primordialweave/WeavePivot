import AppKit
import SwiftUI
import VisionKit
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

struct JadePinnedContentView: View {
    let model: JadePinnedViewModel
    let localize: (String) -> String
    let onToggleLiveText: @MainActor () -> Void
    let onToggleTranslate: @MainActor () -> Void
    let onSelectTranslationEngine: @MainActor (TranslationEngineID) -> Void
    let onCopyTranslatedBlock: @MainActor (String) -> Void
    let onToggleFold: @MainActor () -> Void
    let onToggleClickThrough: @MainActor () -> Void
    let onClose: @MainActor () -> Void

    @State private var isHovering = false
    @State private var copied = false
    @State private var isExportingDiffGIF = false

    private var showsControls: Bool {
        isHovering || model.isClickThrough || model.isPointerOverControlStrip
            || model.isLiveTextEnabled || model.isTranslationEnabled || model.isTranslating
    }

    var body: some View {
        if model.foldedEdge != nil {
            // Unobtrusive 8-10pt Celadon Jade screen-edge micro-tab (`CAP-P2-04`, `F-04`)
            Button(action: onToggleFold) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [JadePalette.gemTop, JadePalette.gemBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(.white.opacity(0.65), lineWidth: 0.8)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(localize("capture.pin.a11y.unfold"))
        } else {
            ZStack(alignment: .topTrailing) {
                Group {
                    switch model.payload {
                    case .image(let image):
                        ZStack {
                            JadePinLiveTextImageView(image: image, liveTextEnabled: model.isLiveTextEnabled)
                            if model.isTranslationEnabled && !model.translatedBlocks.isEmpty {
                                JadeImageTranslationOverlayView(blocks: model.translatedBlocks) { block in
                                    onCopyTranslatedBlock(block.translatedText)
                                }
                            }
                            if model.isTranslating {
                                HStack(spacing: 6) {
                                    JadeSpinner(size: 13)
                                    Text(localize("capture.vision.translating"))
                                        .font(JadeTypography.caption)
                                        .foregroundStyle(.white)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Color.black.opacity(0.72)))
                                .allowsHitTesting(false)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(JadePalette.milky)

                    case .diffComparison(let beforeImage, let afterImage, _):
                        diffComparisonCanvas(before: beforeImage, after: afterImage)

                    case .text(let title, let bodyText, _):
                        let displayedText = (model.isTranslationEnabled ? model.translatedBodyText : nil) ?? bodyText
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Text(title)
                                    .font(JadeTypography.cardTitleProminent)
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(1)
                                if model.isTranslationEnabled, let pair = model.translationPairLabel {
                                    JadeTagPill(title: pair, material: .celadonJade, emphasis: .soft)
                                }
                            }
                            .padding(.trailing, model.isTranslationEnabled ? 168 : 138)
                            JadeDivider(opacity: 0.16)
                            JadeScrollViewport {
                                if model.isTranslating {
                                    HStack(spacing: 6) {
                                        JadeSpinner(size: 13)
                                        Text(localize("capture.vision.translating"))
                                            .font(JadeTypography.caption)
                                            .foregroundStyle(JadePalette.secondaryInk)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                } else {
                                    Text(displayedText)
                                        .font(JadeTypography.code)
                                        .foregroundStyle(JadePalette.ink)
                                        .textSelection(.enabled)
                                        .lineSpacing(4)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(JadePalette.milky.opacity(0.96))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: JadeRadius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: JadeRadius.md, style: .continuous)
                        .strokeBorder(
                            JadePalette.jade.opacity(model.isClickThrough ? 0.42 : 0.68),
                            style: model.isClickThrough
                                ? StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                                : StrokeStyle(lineWidth: 1.5)
                        )
                )

                if let colorToast = model.pickedColorToast {
                    VStack {
                        Spacer()
                        Text(colorToast)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.black.opacity(0.78)))
                            .padding(.bottom, 10)
                    }
                    .frame(maxWidth: .infinity)
                    .allowsHitTesting(false)
                }

                if showsControls {
                    HStack(spacing: 6) {
                        if case .text(_, let bodyText, let onCopy) = model.payload {
                            let activeCopyText = (model.isTranslationEnabled ? model.translatedBodyText : nil) ?? bodyText
                            controlButton(
                                icon: copied ? .check : .copy,
                                active: copied,
                                tooltip: copied ? localize("capture.pin.a11y.copied") : localize("capture.pin.a11y.copy")
                            ) {
                                onCopy(activeCopyText)
                                copied = true
                            }
                            controlButton(
                                icon: .translateText,
                                active: model.isTranslationEnabled,
                                tooltip: localize(model.isTranslationEnabled ? "capture.pin.a11y.showOriginal" : "capture.pin.a11y.translate")
                            ) {
                                onToggleTranslate()
                            }
                            if model.isTranslationEnabled {
                                pinEngineMenuButton
                            }
                        } else if case .diffComparison(_, _, let onExportGIF) = model.payload {
                            controlButton(
                                icon: model.diffMode == .curtainSplit ? .overlayLayers : .layoutSplit,
                                active: model.diffMode == .opacityBlend,
                                tooltip: model.diffMode == .curtainSplit
                                    ? localize("capture.pin.a11y.blendOverlay")
                                    : localize("capture.pin.a11y.diffCurtain")
                            ) {
                                model.diffMode = model.diffMode == .curtainSplit ? .opacityBlend : .curtainSplit
                            }
                            controlButton(
                                icon: .export,
                                active: isExportingDiffGIF,
                                tooltip: localize("capture.pin.a11y.exportDiffGIF")
                            ) {
                                guard !isExportingDiffGIF else { return }
                                isExportingDiffGIF = true
                                Task { @MainActor in
                                    let succeeded = await onExportGIF(.curtainWipe)
                                    isExportingDiffGIF = false
                                    guard succeeded else { return }
                                    model.pickedColorToast = "GIF"
                                    try? await Task.sleep(for: .seconds(1.2))
                                    if model.pickedColorToast == "GIF" {
                                        model.pickedColorToast = nil
                                    }
                                }
                            }
                        } else {
                            if ImageAnalyzer.isSupported {
                                controlButton(
                                    icon: .ocr,
                                    active: model.isLiveTextEnabled,
                                    tooltip: localize("capture.pin.a11y.liveText")
                                ) {
                                    onToggleLiveText()
                                }
                            }
                            controlButton(
                                icon: .translateText,
                                active: model.isTranslationEnabled,
                                tooltip: localize(model.isTranslationEnabled ? "capture.pin.a11y.showOriginal" : "capture.pin.a11y.translate")
                            ) {
                                onToggleTranslate()
                            }
                            if model.isTranslationEnabled {
                                pinEngineMenuButton
                            }
                        }

                        controlButton(
                            icon: .dockToEdge,
                            active: false,
                            tooltip: localize("capture.pin.a11y.foldToEdge")
                        ) {
                            onToggleFold()
                        }

                        controlButton(
                            icon: .clickThrough,
                            active: model.isClickThrough,
                            tooltip: model.isClickThrough
                                ? localize("capture.pin.a11y.unlockClickThrough")
                                : localize("capture.pin.a11y.lockClickThrough")
                        ) {
                            onToggleClickThrough()
                        }

                        controlButton(
                            icon: .xmark,
                            active: false,
                            tooltip: localize("capture.pin.a11y.close")
                        ) {
                            onClose()
                        }
                    }
                    .padding(8)
                    .opacity(model.isClickThrough && !model.isPointerOverControlStrip ? 0.52 : 1.0)
                }
            }
            .onHover { isHovering = $0 }
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(0.9))
                copied = false
            }
        }
    }

    private var pinEngineMenuButton: some View {
        JadeTranslationEngineMenu(
            selection: model.selectedEngineID,
            height: 24,
            iconOnly: true,
            localize: localize
        ) { picked in
            onSelectTranslationEngine(picked)
        }
        .background(
            JadePalette.milky.opacity(0.92),
            in: Circle()
        )
        .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 0.7))
    }

    @ViewBuilder
    private func diffComparisonCanvas(before: NSImage, after: NSImage) -> some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let splitX = w * CaptureDiffCurtainEngine.clampedSplit(model.diffSplitFraction)

            ZStack(alignment: .bottom) {
                ZStack {
                    Image(nsImage: before)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: w, height: h)

                    switch model.diffMode {
                    case .curtainSplit:
                        Image(nsImage: after)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: w, height: h)
                            .mask(
                                HStack(spacing: 0) {
                                    Color.clear.frame(width: splitX)
                                    Color.white.frame(maxWidth: .infinity)
                                }
                            )

                        // Celadon Jade vertical divider & interactive grip capsule
                        ZStack {
                            Rectangle()
                                .fill(.white.opacity(0.76))
                                .frame(width: 4, height: h)
                            Rectangle()
                                .fill(JadePalette.jade)
                                .frame(width: 2, height: h)
                            Capsule()
                                .fill(JadePalette.deep.opacity(0.92))
                                .overlay(Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1))
                                .frame(width: 14, height: 36)
                        }
                        .position(x: splitX, y: h * 0.5)
                        .allowsHitTesting(false)

                    case .opacityBlend:
                        Image(nsImage: after)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: w, height: h)
                            .opacity(model.diffBlendOpacity)
                    }
                }
                .contentShape(Rectangle())
                .jadeCursor(.resizeHorizontal, isActive: model.diffMode == .curtainSplit && !model.isClickThrough)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard model.diffMode == .curtainSplit else { return }
                            model.diffSplitFraction = min(0.96, max(0.04, value.location.x / w))
                        }
                )

                if model.diffMode == .opacityBlend {
                    JadeSlider(
                        label: localize("capture.pin.opacity"),
                        value: Binding(
                            get: { model.diffBlendOpacity * 100.0 },
                            set: { model.diffBlendOpacity = $0 / 100.0 }
                        ),
                        range: 0...100,
                        step: 5,
                        display: "\(Int((model.diffBlendOpacity * 100).rounded()))%",
                        readoutWidth: 42
                    )
                    .frame(width: min(210, max(130, w - 32)))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.black.opacity(0.62)))
                    .padding(.bottom, 10)
                }
            }
            .frame(width: w, height: h)
            .background(JadePalette.milky)
        }
    }

    private func controlButton(
        icon: JadeIconName,
        active: Bool,
        tooltip: String,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: 12.5,
                style: .engraved,
                monochromeColor: .white
            )
            .frame(width: 24, height: 24)
            .background(
                (active ? JadePalette.jade : JadePalette.deep).opacity(0.84),
                in: Circle()
            )
            .overlay(Circle().strokeBorder(.white.opacity(0.30), lineWidth: 0.7))
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .accessibilityLabel(tooltip)
        .jadeTooltip(tooltip, icon: icon)
    }
}
