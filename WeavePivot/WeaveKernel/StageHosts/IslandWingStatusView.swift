import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit

/// The collar reserves its leading wing for the companion. Status text and icons
/// share the trailing wing without moving either the companion or the camera gap.
struct IslandWingStatusView: View {
    let host: IslandStageHost
    let optics: IslandAccentOptics
    var compact = false

    struct Indicator: Identifiable, Equatable {
        let id: String
        let icon: JadeIconName
        let title: String
        var detail: String?
        var value: String?
        var sparks = 0
    }

    @MainActor
    static func indicators(for host: IslandStageHost) -> [Indicator] {
        var result: [Indicator] = []
        if host.mistEnabled {
            result.append(Indicator(id: "mist", icon: .mistVeil, title: host.text("island.action.mist")))
        }
        let tasks = host.context.activeTasks
        if tasks > 0 {
            let usesClones = host.islandPreferences.companionMode.showsWukongCharacter && host.context.state != .dormant
            result.append(Indicator(id: "tasks", icon: .activityPulse, title: host.text("island.status.tasksRunning"),
                                    value: String(tasks), sparks: usesClones ? min(tasks, WukongStateProjector.maxVisibleHairClones) : 1))
        }
        if host.pasteQueueActive && host.pasteQueueCount > 0 {
            result.append(Indicator(id: "queue", icon: .queue, title: host.text("clipboard.queue.title"), value: String(host.pasteQueueCount)))
        }
        // Widget labels and plugin claims may contain user content.
        guard !host.mistEnabled else { return result }
        if tasks == 0, !host.pasteQueueActive, let wing = host.activeWidgetLiveWing {
            let icon = JadeIconName.resolve(wing.iconName, fallback: .plugins)
            let detail = wing.leftLabel.flatMap { $0.isEmpty ? nil : $0 }
            let value = wing.rightLabel.flatMap { $0.isEmpty ? nil : $0 }
            let title = detail ?? host.text("island.compartment.activity")
            result.append(Indicator(id: "widget", icon: icon, title: title, detail: detail, value: value))
        }
        if host.context.state == .awake && !host.context.isDragMagnetActive {
            for claim in [host.wingResult.activeRight, host.wingResult.activeLeft].compactMap({ $0 }) {
                result.append(Indicator(id: "claim.\(claim.id)", icon: JadeIconName.resolve(claim.symbolName, fallback: .plugins),
                                        title: claim.label, detail: claim.label))
            }
        }
        return result
    }

    var body: some View {
        let items = Self.indicators(for: host)
        if let first = items.first {
            ViewThatFits(in: .horizontal) {
                if !compact { row(items, detail: true, values: true) }
                row(items, detail: false, values: true)
                row(items, detail: false, values: false)
                row([first], detail: false, values: false)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(items.map { [$0.title, $0.value].compactMap { $0 }.joined(separator: " ") }.joined(separator: ", "))
            .accessibilityIdentifier("island.collar.status")
        }
    }

    private func row(_ items: [Indicator], detail: Bool, values: Bool) -> some View {
        HStack(spacing: 5) {
            ForEach(items) { item in
                HStack(spacing: 3) {
                    if item.sparks > 0 {
                        HStack(spacing: 2) {
                            ForEach(0..<item.sparks, id: \.self) { _ in
                                Circle().fill(optics.crown).frame(width: 4, height: 4)
                            }
                        }
                    } else {
                        JadeIcon(name: item.icon, size: compact ? 15 : 17, style: .duoJade, material: .obsidianGold)
                    }
                    if detail, let text = item.detail { Text(text) }
                    if values, let value = item.value {
                        Text(value).monospacedDigit().contentTransition(.numericText())
                    }
                }
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(optics.crown)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }
}
