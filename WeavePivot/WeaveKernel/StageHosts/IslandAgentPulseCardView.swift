import SwiftUI
import WeaveDesignSystem
import WeavePluginKit

/// Studio-grade Obsidian Gold AI Coding Agent approval / completion / error card rendered below the notch (`ADR-038`).
///
/// Layout principles (minimal, zero secondary filler):
/// - Top row: Status dot + Project Name + Agent pill + Risk/Phase badge + compact dismiss button
/// - Middle row: Single-line monospaced command / file / completion preview (Mist Shield redacted when sensitive)
/// - Bottom row: Clear primary & secondary action pills (`Approve` / `Deny` / `Jump to Terminal` / `Close`)
///   with `20 pt` bottom clearance above the bottom Ruyi Jingu Bang gold rim.
struct IslandAgentPulseCardView: View {
    let host: IslandStageHost
    let pulse: IslandTransientPulse
    let card: IslandTransientPulseAgentCard
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    private static var champagneGold: Color { JadeObsidianPalette.champagneBright }
    private static var emeraldAccent: Color { JadeObsidianPalette.emeraldGlow }
    private static var amberAccent: Color { JadeObsidianPalette.amberGlow }
    private static var skyAccent: Color { JadeObsidianPalette.blueWater }
    private static var cinnabarAccent: Color { JadeObsidianPalette.cinnabar }

    var body: some View {
        let isRedacted = host.mistEnabled && pulse.isSensitive
        let displayProject = isRedacted ? MistShieldMask.fixedPlaceholder : card.projectName
        let displayPreview: String? = isRedacted
            ? host.text("zhiwei.agent.mistRedactedDetail")
            : resolvedPreviewText

        VStack(alignment: .leading, spacing: 8) {
            headerRow(project: displayProject, isRedacted: isRedacted)

            if let preview = displayPreview, !preview.isEmpty {
                previewRow(text: preview, isRedacted: isRedacted)
            }

            if !pulse.actions.isEmpty {
                actionRow(isRedacted: isRedacted)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        // Reserve clear space above the bottom Ruyi Jingu Bang gold rim so action pills never collide.
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .onTapGesture {}
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("island.transientPulse.agentCard")
    }

    @ViewBuilder
    private func headerRow(project: String, isRedacted: Bool) -> some View {
        let isLivePhase = card.phase == .thinking || card.phase == .tool || card.phase == .waitingApproval
        HStack(spacing: 7) {
            JadeBead(
                color: phaseAccentColor,
                size: 7,
                motion: isLivePhase ? .breathing : .static
            )

            Text(project)
                .font(.system(size: 13.5, weight: .semibold))
                .tracking(-0.15)
                .foregroundStyle(JadeObsidianPalette.primaryInk)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(minWidth: 0, alignment: .leading)

            if !isRedacted {
                Text(card.agentName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Self.champagneGold.opacity(0.76))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            statusBadge(isRedacted: isRedacted)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)

            Spacer(minLength: 4)

            JadeIconButton(
                icon: .xmark,
                title: host.text("zhiwei.agent.close"),
                selected: false,
                size: 22,
                standAlone: true
            ) {
                host.dismissTransientPulse(id: pulse.id)
            }
            .accessibilityIdentifier("island.transientPulse.agentCard.close")
        }
        .frame(height: 24)
    }

    @ViewBuilder
    private func statusBadge(isRedacted: Bool) -> some View {
        let badgeInfo = resolvedBadge(isRedacted: isRedacted)
        JadeTagPill(
            title: badgeInfo.label,
            material: badgeInfo.material,
            emphasis: .soft
        )
    }

    @ViewBuilder
    private func previewRow(text: String, isRedacted: Bool) -> some View {
        HStack(spacing: 6) {
            if !isRedacted, let tool = card.toolName, !tool.isEmpty, !text.hasPrefix(tool) {
                Text(tool)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(riskColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Text(text)
                .font(.system(size: 11.5, weight: .regular, design: isRedacted ? .default : .monospaced))
                .foregroundStyle(isRedacted ? JadeObsidianPalette.tertiaryInk : JadeObsidianPalette.secondaryInk)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5.5)
        .jadeObsidianWell(radius: 8)
    }

    @ViewBuilder
    private func actionRow(isRedacted: Bool) -> some View {
        HStack(spacing: 7) {
            ForEach(Array(pulse.actions.prefix(3).enumerated()), id: \.element.id) { index, action in
                if isRedacted && action.id == "focus" {
                    EmptyView()
                } else {
                    let isBlindApprovalBlocked = Self.isActionDisabledUnderMist(actionID: action.id, isRedacted: isRedacted)
                    actionPill(action: action, isFirst: index == 0, isDisabled: isBlindApprovalBlocked)
                }
            }
            Spacer(minLength: 0)
            if card.activeSessionCount > 1 {
                JadeBadge(count: card.activeSessionCount, style: .subtle, compact: true)
            }
        }
    }

    @ViewBuilder
    private func actionPill(action: IslandTransientPulseAction, isFirst: Bool, isDisabled: Bool) -> some View {
        let icon = JadeIconName.resolve(action.iconName, fallback: .agentBot)
        let config = buttonConfig(for: action, isFirst: isFirst)
        JadeButton(
            action.title,
            jadeIcon: icon,
            variant: config.variant,
            size: .compact,
            tint: config.tint
        ) {
            guard !isDisabled else { return }
            host.triggerTransientPulseAction(action)
        }
        .disabled(isDisabled)
        .accessibilityIdentifier("island.transientPulse.agentCard.action.\(action.id)")
    }

    static func isActionDisabledUnderMist(actionID: String, isRedacted: Bool) -> Bool {
        isRedacted && !IslandStageHost.mistSafeSensitivePulseActionIDs.contains(actionID)
    }

    static func resolvedWorkingBadgeLabel(toolName: String?, workingShort: String, isRedacted: Bool) -> String {
        guard !isRedacted,
              let trimmed = toolName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return workingShort
        }
        return trimmed
    }

    private var resolvedPreviewText: String? {
        if let preview = card.detailPreview, !preview.isEmpty {
            return preview
        }
        if let tool = card.toolName, !tool.isEmpty {
            return tool
        }
        return nil
    }

    private var phaseAccentColor: Color {
        switch card.phase {
        case .waitingApproval: Self.amberAccent
        case .done: Self.emeraldAccent
        case .error: Self.cinnabarAccent
        case .thinking, .tool: Self.skyAccent
        case .idle: JadeObsidianPalette.tertiaryInk
        }
    }

    private var riskColor: Color {
        switch card.riskLevel {
        case .readOnly: Self.emeraldAccent
        case .edit: Self.skyAccent
        case .command: Self.amberAccent
        case .unknown: Self.champagneGold
        }
    }

    private func resolvedBadge(isRedacted: Bool) -> (label: String, material: JadeMaterial) {
        switch card.phase {
        case .waitingApproval:
            switch card.riskLevel {
            case .readOnly:
                return (host.text("zhiwei.agent.risk.readOnly"), .imperialEmerald)
            case .edit:
                return (host.text("zhiwei.agent.risk.edit"), .blueWater)
            case .command:
                return (host.text("zhiwei.agent.risk.command"), .amberHoney)
            case .unknown:
                return (host.text("zhiwei.agent.waitingShort"), .amberHoney)
            }
        case .done:
            if let dur = card.durationLabel, !dur.isEmpty {
                return ("\(host.text("zhiwei.agent.doneShort")) · \(dur)", .imperialEmerald)
            }
            return (host.text("zhiwei.agent.doneShort"), .imperialEmerald)
        case .error:
            return (host.text("zhiwei.agent.errorShort"), .cinnabarRed)
        case .thinking, .tool, .idle:
            return (
                Self.resolvedWorkingBadgeLabel(
                    toolName: card.toolName,
                    workingShort: host.text("zhiwei.agent.workingShort"),
                    isRedacted: isRedacted
                ),
                .blueWater
            )
        }
    }

    private func buttonConfig(for action: IslandTransientPulseAction, isFirst: Bool) -> (variant: JadeButton.Variant, tint: JadeMaterial?) {
        switch action.id {
        case "approve":
            return (.primary, .imperialEmerald)
        case "deny":
            return (.destructive, .cinnabarRed)
        default:
            return (isFirst ? .primary : .secondary, .obsidianGold)
        }
    }
}
