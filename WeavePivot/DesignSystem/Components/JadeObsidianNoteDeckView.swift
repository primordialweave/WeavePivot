import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Protocol implemented by non-activating host panels (such as `IslandPanel`) that gate key-window
/// eligibility behind an explicit `holdsKey` flag and need coordinated acquire/release around inline inputs.
@MainActor
public protocol JadeKeyAcquiringPanel: AnyObject {
    func acquireKeyForInlineInput()
    func releaseKeyForInlineInput()
}

/// Native Obsidian Gold (`鎏金墨玉`) & Liquid Celadon Jade renderer for `JadeDeclarativeNode.noteDeck` (`玉笺`).
/// Tailored across all five Island footprints (`1×1`, `2×1`, `1×2`, `2×2`, and dedicated compartment) with
/// tactile completion rings, pinned gold ink accents, inline `#tag` chips, hover quick actions, and Mist shielding.
public struct JadeObsidianNoteDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeNoteDeckModel
    public let crownColor: Color
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var draftText: String = ""
    @State private var isComposerOpen: Bool = false

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeNoteDeckModel,
        crownColor: Color = Color(red: 0.902, green: 0.812, blue: 0.627),
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.model = model
        self.crownColor = crownColor
        self.resolveText = resolveText
        self.onAction = onAction
    }

    // MARK: - Obsidian Gold Palette

    private var champagne: Color { Color(red: 0.902, green: 0.812, blue: 0.627) }
    private var champagneBright: Color { Color(red: 0.965, green: 0.902, blue: 0.761) }
    private var primaryInk: Color { Color(red: 0.968, green: 0.953, blue: 0.918) }
    private var secondaryInk: Color { Color(red: 0.720, green: 0.694, blue: 0.646) }
    private var tertiaryInk: Color { Color(red: 0.545, green: 0.518, blue: 0.470) }
    private var obsidianGlyph: Color { Color(red: 0.055, green: 0.051, blue: 0.047) }

    public static func emptyStateText(
        for model: JadeNoteDeckModel,
        resolveText: (String) -> String
    ) -> String {
        if !model.showCompleted && model.doneCount > 0 {
            return String(format: resolveText("quicknote.empty.completedHidden"), Int64(model.doneCount))
        }
        return resolveText("quicknote.empty.title")
    }

    private var completionFraction: Double {
        guard model.totalCount > 0 else { return 0 }
        return max(0, min(1, Double(model.doneCount) / Double(model.totalCount)))
    }

    private var trimmedDraft: String {
        draftText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var body: some View {
        deckBody
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onAppear {
                if draftText.isEmpty && !model.draft.isEmpty {
                    draftText = model.draft
                }
            }
            .onChange(of: model.draft) { _, next in
                if next != draftText {
                    draftText = next
                }
            }
    }

    // MARK: - Layout Dispatch

    @ViewBuilder
    private var deckBody: some View {
        if model.status == .mistRedacted {
            mistRedactedView
        } else {
            switch model.layout {
            case .compact1x1:
                compact1x1Layout
            case .wide2x1:
                wide2x1Layout
            case .tall1x2:
                tall1x2Layout
            case .canvas2x2:
                canvas2x2Layout
            case .compartment:
                compartmentLayout
            }
        }
    }

    // MARK: - 1×1 Compact Tile

    private var compact1x1Layout: some View {
        bentoTileLayout(
            maxItems: 2,
            compact: true,
            showTags: false,
            showTime: false,
            showHoverActions: false,
            showTopUtilityBar: false,
            showBottomTrailingUtilities: false
        )
    }

    // MARK: - 2×1 Wide Tile (Default Bento)

    private var wide2x1Layout: some View {
        bentoTileLayout(
            maxItems: 2,
            compact: true,
            showTags: true,
            showTime: true,
            showHoverActions: !model.isPreviewMode,
            showTopUtilityBar: false,
            showBottomTrailingUtilities: true
        )
    }

    // MARK: - 1×2 Tall Tile

    private var tall1x2Layout: some View {
        bentoTileLayout(
            maxItems: 5,
            compact: true,
            showTags: false,
            showTime: true,
            showHoverActions: !model.isPreviewMode,
            showTopUtilityBar: true,
            showBottomTrailingUtilities: false
        )
    }

    // MARK: - 2×2 Canvas Tile

    private var canvas2x2Layout: some View {
        bentoTileLayout(
            maxItems: 4,
            compact: false,
            showTags: true,
            showTime: true,
            showHoverActions: !model.isPreviewMode,
            showTopUtilityBar: true,
            showBottomTrailingUtilities: false
        )
    }

    // MARK: - Shared Chromeless Bento Tile (4 Sizes)

    private func bentoTileLayout(
        maxItems: Int,
        compact: Bool,
        showTags: Bool,
        showTime: Bool,
        showHoverActions: Bool,
        showTopUtilityBar: Bool,
        showBottomTrailingUtilities: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 5) {
            if showTopUtilityBar && model.totalCount > 0 {
                progressAndUtilitiesBar(compact: compact)
            }

            if model.items.isEmpty {
                Spacer(minLength: 0)
                Text(Self.emptyStateText(for: model, resolveText: resolveText))
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .medium))
                    .foregroundStyle(tertiaryInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(compact ? 2 : 1)
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else {
                let visibleItems = Array(model.items.prefix(maxItems))
                VStack(alignment: .leading, spacing: compact ? 2 : 1.5) {
                    ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                        NoteDeckRowView(
                            item: item,
                            compact: compact,
                            showTags: showTags,
                            showTime: showTime,
                            showHoverActions: showHoverActions,
                            crownColor: crownColor,
                            primaryInk: primaryInk,
                            secondaryInk: secondaryInk,
                            tertiaryInk: tertiaryInk,
                            obsidianGlyph: obsidianGlyph,
                            reduceMotion: reduceMotion,
                            resolveText: resolveText,
                            onToggle: { emitToggle(item) },
                            onPin: { emitPin(item) },
                            onDelete: { emitDelete(item) }
                        )
                        if !compact && index < visibleItems.count - 1 {
                            rowHairline
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            bottomComposerSlot(
                compact: compact,
                showTrailingUtilities: showBottomTrailingUtilities && model.totalCount > 0
            )
        }
    }

    private func bottomComposerSlot(compact: Bool, showTrailingUtilities: Bool) -> some View {
        let isSmall1x1 = model.layout == .compact1x1
        let slotHeight: CGFloat = isSmall1x1 ? 22 : (compact ? 24 : 26)
        return Group {
            if isComposerOpen && !model.isPreviewMode {
                inlineFloatingComposer(compact: compact, height: slotHeight)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .scale(scale: 0.94, anchor: .bottom))
                    )
            } else {
                ZStack {
                    floatingAddTriggerButton(compact: compact, small1x1: isSmall1x1)
                    if showTrailingUtilities {
                        HStack {
                            Spacer(minLength: 0)
                            utilityActionsCluster(compact: true, grouped: true)
                        }
                        .padding(.trailing, 2)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: slotHeight)
        .padding(.top, 1)
        .padding(.bottom, isSmall1x1 ? 1 : (compact ? 1 : 2))
        .animation(reduceMotion ? nil : JadeMotion.tactile, value: isComposerOpen)
    }

    private func floatingAddTriggerButton(compact: Bool, small1x1: Bool) -> some View {
        NoteDeckAddTriggerButton(
            isActive: isComposerOpen,
            compact: compact,
            small1x1: small1x1,
            crownColor: crownColor,
            champagneBright: champagneBright,
            obsidianGlyph: obsidianGlyph,
            tooltip: resolveText("quicknote.action.add")
        ) {
            guard !model.isPreviewMode else { return }
            isComposerOpen = true
        }
    }

    private func inlineFloatingComposer(compact: Bool, height: CGFloat) -> some View {
        let canSubmit = !trimmedDraft.isEmpty
        return HStack(spacing: 5) {
            NoteDeckAutoFocusTextField(
                text: $draftText,
                placeholder: resolveText(model.placeholder),
                fontSize: compact ? 11 : 11.5,
                onSubmit: {
                    if !trimmedDraft.isEmpty {
                        submitDraft(dismissInline: true)
                    } else {
                        isComposerOpen = false
                    }
                },
                onCancel: {
                    isComposerOpen = false
                }
            )
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 16 : 18)

            Button {
                if canSubmit {
                    submitDraft(dismissInline: true)
                } else {
                    isComposerOpen = false
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            canSubmit
                                ? LinearGradient(
                                    colors: [champagneBright, crownColor],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                : LinearGradient(
                                    colors: [Color.white.opacity(0.09), Color.white.opacity(0.06)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                        )
                    JadeIcon(
                        name: canSubmit ? .check : .xmark,
                        size: compact ? 8.5 : 9.5,
                        style: .engraved,
                        monochromeColor: canSubmit ? obsidianGlyph : secondaryInk
                    )
                }
                .frame(width: compact ? 17 : 19, height: compact ? 17 : 19)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .jadeTooltip(resolveText(canSubmit ? "quicknote.action.add" : "component.action.cancel"))
        }
        .padding(.leading, compact ? 8 : 10)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .jadeSurface(.inset, radius: compact ? 10 : 11, selected: true)
    }

    // MARK: - Dedicated Compartment

    private var compartmentLayout: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.totalCount > 0 {
                progressAndUtilitiesBar(compact: false)
            }

            if model.items.isEmpty {
                Spacer(minLength: 0)
                Text(Self.emptyStateText(for: model, resolveText: resolveText))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(tertiaryInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else {
                JadeScrollViewport {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                            NoteDeckRowView(
                                item: item,
                                compact: false,
                                showTags: true,
                                showTime: true,
                                showHoverActions: !model.isPreviewMode,
                                crownColor: crownColor,
                                primaryInk: primaryInk,
                                secondaryInk: secondaryInk,
                                tertiaryInk: tertiaryInk,
                                obsidianGlyph: obsidianGlyph,
                                reduceMotion: reduceMotion,
                                resolveText: resolveText,
                                onToggle: { emitToggle(item) },
                                onPin: { emitPin(item) },
                                onDelete: { emitDelete(item) }
                            )
                            if index < model.items.count - 1 {
                                rowHairline
                            }
                        }
                    }
                    .padding(.bottom, 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            bottomComposerSlot(compact: false, showTrailingUtilities: false)
        }
    }

    private var rowHairline: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.0),
                        Color.white.opacity(0.055),
                        Color.white.opacity(0.025)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 0.5)
            .padding(.leading, 28)
            .padding(.trailing, 8)
    }

    // MARK: - Progress & Utilities Bar (No Icon / No Title)

    @ViewBuilder
    private func progressAndUtilitiesBar(compact: Bool) -> some View {
        if compact {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    fractionPill
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .jadeSurface(.inset, radius: 9)
                    Spacer(minLength: 4)
                    utilityActionsCluster(compact: true, grouped: true)
                }
                progressBar(height: 2)
            }
            .padding(.horizontal, 5)
            .padding(.top, 1)
        } else {
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    progressBar(height: 3)
                        .frame(maxWidth: 84)
                    fractionPill
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .jadeSurface(.inset, radius: 10)

                Spacer(minLength: 4)

                utilityActionsCluster(compact: false, grouped: true)
            }
            .padding(.horizontal, 7)
            .padding(.top, 2)
        }
    }

    private func progressBar(height: CGFloat) -> some View {
        GeometryReader { proxy in
            let filledWidth = max(
                completionFraction > 0 ? height : 0,
                proxy.size.width * completionFraction
            )
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.10))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [crownColor.opacity(0.78), champagneBright],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: filledWidth)
                    .animation(reduceMotion ? nil : JadeMotion.micro, value: completionFraction)
            }
        }
        .frame(height: height)
    }

    private var fractionPill: some View {
        Text("\(model.doneCount)/\(model.totalCount)")
            .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
            .foregroundStyle(
                model.doneCount == model.totalCount && model.totalCount > 0
                    ? champagneBright
                    : secondaryInk.opacity(0.88)
            )
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Utility Actions

    private func utilityActionsCluster(compact: Bool, grouped: Bool = false) -> some View {
        HStack(spacing: compact ? 3 : 4) {
            NoteDeckIconAction(
                icon: .copy,
                tooltip: resolveText("quicknote.action.copy"),
                tint: secondaryInk,
                hoverTint: champagneBright,
                size: compact ? 11 : 12,
                hitSize: compact ? 19 : 21
            ) {
                emitSimpleAction(model.copyActionID)
            }

            NoteDeckIconAction(
                icon: .saveToDesk,
                tooltip: resolveText("quicknote.action.saveToDesk"),
                tint: crownColor.opacity(0.92),
                hoverTint: champagneBright,
                size: compact ? 11 : 12,
                hitSize: compact ? 19 : 21
            ) {
                emitSimpleAction(model.saveToDeskActionID)
            }

            if model.doneCount > 0 {
                NoteDeckIconAction(
                    icon: .broom,
                    tooltip: resolveText("quicknote.action.clearDone"),
                    tint: secondaryInk.opacity(0.85),
                    hoverTint: champagneBright,
                    size: compact ? 11 : 12,
                    hitSize: compact ? 19 : 21
                ) {
                    emitSimpleAction(model.clearDoneActionID)
                }
            }
        }
        .padding(.horizontal, grouped ? 4 : 0)
        .padding(.vertical, grouped ? 1.5 : 0)
        .modifier(OptionalInsetSurfaceModifier(enabled: grouped, radius: 10))
    }

    // MARK: - Mist State

    private var mistRedactedView: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            JadeIcon(
                name: .mistVeil,
                size: 18,
                style: .engraved,
                monochromeColor: crownColor.opacity(0.75)
            )
            HStack(spacing: 6) {
                Text(resolveText("island.action.mist"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(secondaryInk)
                if model.totalCount > 0 {
                    Text("\(model.totalCount)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(champagneBright)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Action Dispatch

    private func submitDraft(dismissInline: Bool = false) {
        guard !model.isPreviewMode, !trimmedDraft.isEmpty else { return }
        let value = draftText
        draftText = ""
        if dismissInline {
            isComposerOpen = false
        }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: model.addActionID,
                fieldValues: ["draft": .string(value)]
            )
        )
    }

    private func emitToggle(_ item: JadeNoteDeckItem) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: "\(model.toggleActionPrefix)\(item.id)",
                fieldValues: ["draft": .string(draftText)]
            )
        )
    }

    private func emitPin(_ item: JadeNoteDeckItem) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: "\(model.pinActionPrefix)\(item.id)",
                fieldValues: ["draft": .string(draftText)]
            )
        )
    }

    private func emitDelete(_ item: JadeNoteDeckItem) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: "\(model.deleteActionPrefix)\(item.id)",
                fieldValues: ["draft": .string(draftText)]
            )
        )
    }

    private func emitSimpleAction(_ actionID: String) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID,
                fieldValues: ["draft": .string(draftText)]
            )
        )
    }
}

// MARK: - Tactile Note Row

private struct NoteDeckRowView: View {
    let item: JadeNoteDeckItem
    let compact: Bool
    let showTags: Bool
    let showTime: Bool
    let showHoverActions: Bool
    let crownColor: Color
    let primaryInk: Color
    let secondaryInk: Color
    let tertiaryInk: Color
    let obsidianGlyph: Color
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onToggle: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private var rowBackgroundOpacity: Double {
        if isHovered {
            return item.isPinned ? 0.11 : 0.075
        }
        return item.isPinned && !item.isDone ? 0.055 : 0.0
    }

    var body: some View {
        HStack(spacing: compact ? 6 : 7) {
            if item.isPinned && !item.isDone {
                Capsule()
                    .fill(crownColor.opacity(0.88))
                    .frame(width: 2, height: compact ? 12 : 14)
            }

            Button(action: onToggle) {
                HStack(spacing: compact ? 6 : 7) {
                    checkRing
                    Text(item.text)
                        .font(.system(size: compact ? 11 : 11.5, weight: item.isPinned && !item.isDone ? .medium : .regular))
                        .foregroundStyle(item.isDone ? tertiaryInk : primaryInk)
                        .strikethrough(item.isDone, color: tertiaryInk.opacity(0.85))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showTags && !item.tags.isEmpty && !(showHoverActions && isHovered) {
                HStack(spacing: 4) {
                    ForEach(item.tags.prefix(compact ? 1 : 2), id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(item.isDone ? tertiaryInk : crownColor.opacity(0.92))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                crownColor.opacity(item.isDone ? 0.06 : 0.14),
                                in: Capsule()
                            )
                            .lineLimit(1)
                    }
                }
            }

            if showHoverActions && isHovered {
                HStack(spacing: 3) {
                    if !item.isDone {
                        NoteDeckIconAction(
                            icon: item.isPinned ? .pinFilled : .pin,
                            tooltip: resolveText(item.isPinned ? "quicknote.action.unpin" : "quicknote.action.pin"),
                            tint: item.isPinned ? crownColor : secondaryInk,
                            hoverTint: crownColor,
                            size: 10,
                            hitSize: compact ? 18 : 20,
                            action: onPin
                        )
                    }
                    NoteDeckIconAction(
                        icon: .trash,
                        tooltip: resolveText("quicknote.action.delete"),
                        tint: secondaryInk.opacity(0.8),
                        hoverTint: Color(red: 0.94, green: 0.44, blue: 0.42),
                        size: 10,
                        hitSize: compact ? 18 : 20,
                        action: onDelete
                    )
                }
            } else if showTime, let relativeTime = item.relativeTime {
                Text(resolveText(relativeTime))
                    .font(.system(size: 9.5, weight: .regular, design: .rounded).monospacedDigit())
                    .foregroundStyle(tertiaryInk.opacity(0.85))
                    .lineLimit(1)
            } else if item.isPinned && !item.isDone && !compact {
                JadeIcon(
                    name: .pinFilled,
                    size: 9.5,
                    style: .engraved,
                    monochromeColor: crownColor.opacity(0.72)
                )
            }
        }
        .frame(height: compact ? 18 : 21)
        .padding(.horizontal, compact ? 5 : 7)
        .padding(.vertical, compact ? 1.5 : 2)
        .background(
            RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous)
                .fill(
                    (item.isPinned && !item.isDone ? crownColor : Color.white)
                        .opacity(rowBackgroundOpacity)
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous))
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }

    private var checkRing: some View {
        let ringSize: CGFloat = compact ? 13 : 14.5
        return ZStack {
            if item.isDone {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [crownColor.opacity(0.96), crownColor.opacity(0.76)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(crownColor.opacity(0.32), lineWidth: 1)
                            .padding(-1.5)
                    )
            } else {
                Circle()
                    .fill(isHovered ? crownColor.opacity(0.10) : Color.clear)
                Circle()
                    .strokeBorder(
                        isHovered
                            ? crownColor.opacity(0.82)
                            : (item.isPinned ? crownColor.opacity(0.72) : secondaryInk.opacity(0.52)),
                        lineWidth: 1.25
                    )
            }
            if item.isDone {
                JadeIcon(
                    name: .check,
                    size: compact ? 8 : 8.5,
                    style: .engraved,
                    monochromeColor: obsidianGlyph
                )
            }
        }
        .frame(width: ringSize, height: ringSize)
        .animation(reduceMotion ? nil : JadeMotion.micro, value: item.isDone)
    }
}

// MARK: - Centered Bottom '+' Trigger

private struct NoteDeckAddTriggerButton: View {
    let isActive: Bool
    let compact: Bool
    let small1x1: Bool
    let crownColor: Color
    let champagneBright: Color
    let obsidianGlyph: Color
    let tooltip: String
    let action: () -> Void

    @State private var isHovered = false

    private var isLit: Bool { isActive || isHovered }

    var body: some View {
        let diameter: CGFloat = small1x1 ? 18 : (compact ? 21 : 23)
        let iconSize: CGFloat = small1x1 ? 8.5 : (compact ? 9.5 : 10.5)
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        isLit
                            ? LinearGradient(
                                colors: [champagneBright, crownColor],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            : LinearGradient(
                                colors: [crownColor.opacity(0.19), crownColor.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                    )
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: isLit
                                ? [champagneBright, crownColor.opacity(0.8)]
                                : [champagneBright.opacity(0.42), crownColor.opacity(0.18)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
                JadeIcon(
                    name: .plus,
                    size: iconSize,
                    style: .engraved,
                    monochromeColor: isLit ? obsidianGlyph : champagneBright
                )
            }
            .frame(width: diameter, height: diameter)
            .shadow(color: crownColor.opacity(isLit ? 0.30 : 0.10), radius: isLit ? 6 : 3, y: 1.5)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .jadeTooltip(tooltip)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }
}

private struct OptionalInsetSurfaceModifier: ViewModifier {
    let enabled: Bool
    let radius: CGFloat

    func body(content: Content) -> some View {
        if enabled {
            content.jadeSurface(.inset, radius: radius)
        } else {
            content
        }
    }
}

// MARK: - Subtle Icon Button

private struct NoteDeckIconAction: View {
    let icon: JadeIconName
    let tooltip: String
    let tint: Color
    let hoverTint: Color
    let size: CGFloat
    var hitSize: CGFloat? = nil
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let box = hitSize ?? (size + 9)
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: size,
                style: .engraved,
                monochromeColor: isHovered ? hoverTint : tint
            )
            .frame(width: box, height: box)
            .background(
                Color.white.opacity(isHovered ? 0.09 : 0.0),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .jadeTooltip(tooltip)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }
}

// MARK: - Auto-Focusing Inline NSTextField (Stays Inside IslandPanel)

private struct NoteDeckAutoFocusTextField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let fontSize: CGFloat
    let onSubmit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> AutoFocusObsidianTextField {
        let field = AutoFocusObsidianTextField()
        field.delegate = context.coordinator
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingHead
        field.cell?.isScrollable = true
        field.font = .systemFont(ofSize: fontSize, weight: .regular)
        field.textColor = NSColor(srgbRed: 0.968, green: 0.953, blue: 0.918, alpha: 1.0)
        field.stringValue = text
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: NSColor(srgbRed: 0.545, green: 0.518, blue: 0.470, alpha: 1.0),
                .font: NSFont.systemFont(ofSize: fontSize, weight: .regular)
            ]
        )
        return field
    }

    func updateNSView(_ nsView: AutoFocusObsidianTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        nsView.requestInitialFocusIfNeeded()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NoteDeckAutoFocusTextField

        init(_ parent: NoteDeckAutoFocusTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                parent.onSubmit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancel()
                return true
            }
            return false
        }
    }
}

private final class AutoFocusObsidianTextField: NSTextField {
    private var didRequestInitialFocus = false
    private var didAcquirePanelKey = false
    private weak var acquiredPanel: (any JadeKeyAcquiringPanel)?

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            releaseAcquiredPanelKeyIfNeeded()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            requestInitialFocusIfNeeded()
        } else {
            didRequestInitialFocus = false
            releaseAcquiredPanelKeyIfNeeded()
        }
    }

    func requestInitialFocusIfNeeded() {
        guard !didRequestInitialFocus, window != nil else { return }
        didRequestInitialFocus = true
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            if let acquiring = window as? any JadeKeyAcquiringPanel {
                if !window.isKeyWindow {
                    acquiring.acquireKeyForInlineInput()
                    self.didAcquirePanelKey = true
                    self.acquiredPanel = acquiring
                }
            } else if let panel = window as? NSPanel, panel.canBecomeKey, !panel.isKeyWindow {
                panel.makeKey()
            }
            window.makeFirstResponder(self)
            if let editor = self.currentEditor() as? NSTextView {
                editor.insertionPointColor = NSColor(srgbRed: 0.965, green: 0.902, blue: 0.761, alpha: 1.0)
                editor.selectedRange = NSRange(location: editor.string.count, length: 0)
            }
        }
    }

    private func releaseAcquiredPanelKeyIfNeeded() {
        guard didAcquirePanelKey else { return }
        didAcquirePanelKey = false
        let panel = acquiredPanel
        acquiredPanel = nil
        panel?.releaseKeyForInlineInput()
    }
}
