import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Independent Yujian Compartment (`独立玉笺舱` · State 01 静览镇纸态 ↔ State 02 推镇展卷形变态)

/// Self-framed double-gold CNC satin obsidian instrument compartment for Yujian (`Image 2`).
///
/// Mechanical Deformation Contract (`MOTION_STANDARD.md`, 0% idle CPU):
/// - **State 01 (`Quiet Ledger`)**: Left 60-tick semicircular horological gauge with brushed slate inner dome
///   and faceted cast-shadow reserve needle above a carved obsidian pen trough holding the resting brushed-gold stylus;
///   Right recessed well with 3 elevated chamfered obsidian slips (3D hexagonal gold pin on pinned slip, flush
///   creamy celadon jade cabochon on completed slip's right end).
/// - **State 02 (`Unfolded Engraving Deck`)**: Clicking/nudging the stylus dynamically expands upper headroom
///   inside the compartment (`178 → 216 pt`, zero OS clipping), exposes the milled concave finger-scoop trough void,
///   slides open a physical horizontal machined brass-lipped shelf housing the warm-gold glowing capsule engraving slot,
///   pivots the brushed-gold stylus diagonally right onto the glowing caret, and recedes existing slips smoothly downward.
struct YujianCompartmentDeckView: View {
    let model: JadeNoteDeckModel
    let style: YujianInstrumentStyle
    let items: [JadeNoteDeckItem]
    let completionFraction: Double
    @Binding var isComposerOpen: Bool
    @Binding var draftText: String
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onSubmitDraft: () -> Void
    let onToggleItem: (JadeNoteDeckItem) -> Void
    let onPinItem: (JadeNoteDeckItem) -> Void
    let onDeleteItem: (JadeNoteDeckItem) -> Void
    let onCopy: () -> Void
    let onSaveToDesk: () -> Void
    let onClearDone: () -> Void
    let onToggleShowCompleted: (Bool?) -> Void

    @State private var isHovered = false
    @State private var isPenHovered = false

    /// Dynamic height expands cleanly by +40 pt when unfolding into State 02 so the lifted diagonal stylus
    /// fits 100% inside the compartment bezel with zero window clipping.
    private var compartmentHeight: CGFloat {
        isComposerOpen ? 218 : 178
    }

    var body: some View {
        let anim = JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)

        ZStack(alignment: .bottomLeading) {
            YujianObsidianChassis(
                style: style,
                cornerRadius: 24,
                showsCornerScrews: false,
                doubleGoldRim: true
            )

            HStack(spacing: 18) {
                // LEFT CHAMBER: Semicircular horological gauge + milled finger-scoop stylus trough
                VStack(spacing: isComposerOpen ? 16 : 12) {
                    Spacer(minLength: 0)

                    YujianSemiArcGauge(
                        activeCount: model.activeCount,
                        completionFraction: completionFraction,
                        style: style,
                        reduceMotion: reduceMotion
                    )
                    .frame(height: 96)
                    .frame(maxWidth: .infinity)

                    Spacer(minLength: 0)

                    // Carved horizontal pen trough (cradles solid gold stylus in State 01; reveals concave finger-scoop void in State 02)
                    Button {
                        guard !model.isPreviewMode else { return }
                        withAnimation(anim) {
                            isComposerOpen.toggle()
                        }
                    } label: {
                        ZStack {
                            YujianRecessedWell(style: style, cornerRadius: 13.5, fingerScoop: isComposerOpen)

                            if !isComposerOpen {
                                YujianGoldStylusPen(style: style, knurledGrip: false, highlighted: isPenHovered)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .transition(.opacity.combined(with: .offset(x: 18, y: -16)))
                            }
                        }
                        .frame(height: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                    .jadeTooltip(resolveText(isComposerOpen ? "component.action.cancel" : "quicknote.action.add"))
                    .accessibilityLabel(resolveText("quicknote.action.add"))
                    .onHover { hovering in
                        JadeScrollActivity.shared.applyHover(hovering, to: &isPenHovered)
                    }
                }
                .frame(width: 196)
                .padding(.bottom, 2)

                // RIGHT CHAMBER: Unfolded sliding engraving shelf + lifted diagonal stylus (State 02) over chamfered slips
                ZStack(alignment: .topTrailing) {
                    VStack(spacing: 0) {
                        if isComposerOpen {
                            // Top physical sliding drawer shelf holding the warm-gold glowing capsule engraving slot
                            VStack(spacing: 7) {
                                YujianEngravingSlotComposer(
                                    text: $draftText,
                                    placeholder: resolveText(model.placeholder),
                                    fontSize: 12.2,
                                    style: style,
                                    capsuleStyle: true,
                                    showPreviewCaretGlow: model.isPreviewMode,
                                    onSubmit: onSubmitDraft,
                                    onCancel: {
                                        withAnimation(anim) {
                                            isComposerOpen = false
                                        }
                                    }
                                )
                                .frame(height: 33)

                                // Machined brass-edged sliding drawer track extending smoothly leftward toward the gauge (exact Image 2)
                                YujianInlaidGoldSilkRule(style: style, horizontalInset: 0, prominent: true)
                                    .padding(.leading, -14)
                            }
                            .padding(.top, 18)
                            .padding(.bottom, 6)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        // Deeply recessed dark slip ledger bay (gently recedes downward into depth in State 02)
                        ZStack {
                            YujianRecessedWell(style: style, cornerRadius: 14)

                            if items.isEmpty {
                                Button {
                                    guard !model.isPreviewMode else { return }
                                    withAnimation(anim) { isComposerOpen = true }
                                } label: {
                                    Text(JadeObsidianNoteDeckView.emptyStateText(for: model, resolveText: resolveText))
                                        .font(.system(size: 11.5, weight: .regular))
                                        .foregroundStyle(style.tertiaryInk)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                                .buttonStyle(.plain)
                                .jadeCursor(.pointer)
                            } else if items.count <= 3 {
                                VStack(spacing: 6) {
                                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                        YujianCompartmentSlipCard(
                                            item: item,
                                            showsTopHexPin: idx == 0 && item.isPinned && !item.isDone && !isComposerOpen,
                                            style: style,
                                            reduceMotion: reduceMotion,
                                            resolveText: resolveText,
                                            onToggle: { onToggleItem(item) },
                                            onPin: { onPinItem(item) },
                                            onDelete: { onDeleteItem(item) }
                                        )
                                        .frame(maxHeight: .infinity)
                                    }
                                    if items.count < 3 {
                                        Spacer(minLength: 0)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.top, isComposerOpen ? 7 : 10)
                                .padding(.bottom, 7)
                            } else {
                                JadeScrollViewport(reservesTrailingGutter: false) {
                                    VStack(spacing: 6) {
                                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                            YujianCompartmentSlipCard(
                                                item: item,
                                                showsTopHexPin: idx == 0 && item.isPinned && !item.isDone && !isComposerOpen,
                                                style: style,
                                                reduceMotion: reduceMotion,
                                                resolveText: resolveText,
                                                onToggle: { onToggleItem(item) },
                                                onPin: { onPinItem(item) },
                                                onDelete: { onDeleteItem(item) }
                                            )
                                            .frame(height: 39)
                                        }
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.top, isComposerOpen ? 7 : 10)
                                    .padding(.bottom, 7)
                                }
                            }
                        }
                        .opacity(isComposerOpen ? 0.80 : 1.0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    // Lifted brushed-gold stylus angled cleanly inside the upper-right bezel with luminous nib spark touching the text line
                    if isComposerOpen {
                        ZStack(alignment: .leading) {
                            // Subtle warm amber contact luminescence at the nib point
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [style.goldCream.opacity(0.85), style.goldAmberGlow.opacity(0.40), style.goldAmberGlow.opacity(0.0)],
                                        center: .center,
                                        startRadius: 0.5,
                                        endRadius: 9
                                    )
                                )
                                .frame(width: 18, height: 18)
                                .offset(x: -7, y: 0)

                            YujianGoldStylusPen(style: style, knurledGrip: false, highlighted: true)
                                .frame(width: 118, height: 12)
                                .shadow(color: Color.black.opacity(0.76), radius: 5, x: 1, y: 4)
                        }
                        .rotationEffect(.degrees(-22), anchor: .leading)
                        .offset(x: -2, y: 30.5)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .offset(x: -40, y: 28)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 19)
            .padding(.vertical, 15)

            // Hover-only whisper utility strip tucked along lower-left bezel (100% hidden at rest)
            if isHovered && !model.isPreviewMode {
                HStack(spacing: 3) {
                    YujianWhisperIconButton(
                        icon: model.showCompleted ? .eye : .eyeSlash,
                        tooltip: resolveText("quicknote.settings.showCompleted"),
                        tint: style.secondaryInk,
                        hoverTint: style.goldLight,
                        size: 9.5,
                        hitSize: 18
                    ) { onToggleShowCompleted(nil) }

                    if model.doneCount > 0 {
                        YujianWhisperIconButton(
                            icon: .broom,
                            tooltip: resolveText("quicknote.action.clearDone"),
                            tint: style.secondaryInk,
                            hoverTint: style.goldLight,
                            size: 9.5,
                            hitSize: 18,
                            action: onClearDone
                        )
                    }

                    if !items.isEmpty {
                        YujianWhisperIconButton(
                            icon: .copy,
                            tooltip: resolveText("quicknote.action.copy"),
                            tint: style.secondaryInk,
                            hoverTint: style.goldLight,
                            size: 9.5,
                            hitSize: 18,
                            action: onCopy
                        )
                        YujianWhisperIconButton(
                            icon: .desk,
                            tooltip: resolveText("quicknote.action.saveToDesk"),
                            tint: style.secondaryInk,
                            hoverTint: style.goldLight,
                            size: 9.5,
                            hitSize: 18,
                            action: onSaveToDesk
                        )
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color(red: 0.045, green: 0.050, blue: 0.060).opacity(0.94))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(style.goldMid.opacity(0.38), lineWidth: 0.7)
                        )
                )
                .padding(.leading, 19)
                .padding(.bottom, 5)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: compartmentHeight)
        .animation(anim, value: isComposerOpen)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }
}

// MARK: - Independent Compartment Chamfered Slate-Obsidian Slip Card

private struct YujianCompartmentSlipCard: View {
    let item: JadeNoteDeckItem
    let showsTopHexPin: Bool
    let style: YujianInstrumentStyle
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onToggle: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8.5, style: .continuous)

        ZStack(alignment: .top) {
            HStack(spacing: 10) {
                Button(action: onToggle) {
                    YujianGoldStrikethroughText(
                        text: item.text,
                        isDone: item.isDone,
                        font: .system(size: 12.0, weight: .regular),
                        style: style,
                        lineLimit: 1
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)

                if isHovered {
                    HStack(spacing: 2) {
                        if !item.isDone {
                            YujianWhisperIconButton(
                                icon: item.isPinned ? .pinFilled : .pin,
                                tooltip: resolveText(item.isPinned ? "quicknote.action.unpin" : "quicknote.action.pin"),
                                tint: item.isPinned ? style.goldLight : style.secondaryInk,
                                hoverTint: style.goldLight,
                                size: 9.5,
                                hitSize: 18,
                                action: onPin
                            )
                        }
                        YujianWhisperIconButton(
                            icon: .trash,
                            tooltip: resolveText("quicknote.action.delete"),
                            tint: style.secondaryInk,
                            hoverTint: JadeObsidianPalette.cinnabar,
                            size: 9.5,
                            hitSize: 18,
                            action: onDelete
                        )
                    }
                } else if item.isDone {
                    // Flush inlaid natural milky celadon jade cabochon at trailing edge (exact Image 2 detail)
                    YujianJadeCompletionControl(
                        isDone: true,
                        diameter: 12.5,
                        style: style,
                        reduceMotion: reduceMotion,
                        insetCollet: false,
                        action: onToggle
                    )
                    .shadow(color: Color.black.opacity(0.75), radius: 2, x: 0, y: 1.2)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                shape
                    .fill(
                        LinearGradient(
                            colors: item.isDone
                                ? [Color(red: 0.118, green: 0.125, blue: 0.140), Color(red: 0.086, green: 0.092, blue: 0.104)]
                                : [style.slipTop, style.slipBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isHovered ? 0.22 : 0.14),
                                    Color.black.opacity(0.45)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                    )
                    .overlay(alignment: .bottom) {
                        // Delicate silk baseline rule etched cleanly inside the lower margin of each slip
                        Canvas { context, size in
                            let y = size.height - 5.0
                            var line = Path()
                            line.move(to: CGPoint(x: 11, y: y))
                            line.addLine(to: CGPoint(x: size.width - 11, y: y))
                            context.stroke(line, with: .color(Color.white.opacity(0.08)), lineWidth: 0.65)
                        }
                        .allowsHitTesting(false)
                    }
                    .shadow(color: Color.black.opacity(0.70), radius: 2.8, x: 0, y: 2.0)
            }

            // Physical 3D faceted isometric hexagonal champagne-gold locking pin (`六角金销`) centered on top pinned slip
            if showsTopHexPin {
                Button(action: onPin) {
                    YujianHexGoldPin(style: style, size: 12.5)
                        .offset(y: -5.2)
                        .contentShape(Circle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .jadeTooltip(resolveText("quicknote.action.unpin"))
            }
        }
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }
}
