import Foundation
import WeavePluginKit

// MARK: - Menu Bar Control Center Contribution (`ADR-039`)

extension WeaveMenuBarPlugin: ControlCenterContributing {
    public var controlCenterControls: [ControlCenterControlDescriptor] {
        [
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.menuBarReveal,
                pluginID: Self.pluginID,
                titleKey: "controlCenter.menubar.reveal",
                iconName: "menuBarStars",
                kind: .toggle,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: true,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .emerald,
                order: 30
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.menuBarScan,
                pluginID: Self.pluginID,
                titleKey: "plugin.menubar.cmd.scan",
                iconName: "refresh",
                kind: .action,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .jade,
                order: 32
            ),
            ControlCenterControlDescriptor(
                id: ControlCenterBuiltInID.menuBarDrawer,
                pluginID: Self.pluginID,
                titleKey: "plugin.menubar.title",
                iconName: "menuBarStars",
                kind: .widgetCard,
                supportedSizes: [.wide4x2, .card2x2],
                defaultSize: .wide4x2,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: true,
                accentTone: .jade,
                linkedIslandWidgetID: Self.widgetID,
                order: 34
            ),
        ]
    }

    public func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        switch controlID {
        case ControlCenterBuiltInID.menuBarReveal:
            let (revealed, subtitle) = await MainActor.run {
                let isRev = self.isTemporarilyRevealed
                let hiddenCount = self.persistedState.hiddenBundleIDs.count
                let text: String = isRev
                    ? self.hostActions.localize("controlCenter.menubar.revealed", "Revealed")
                    : (hiddenCount > 0
                        ? String(format: self.hostActions.localize("controlCenter.menubar.hiddenCount", "%lld hidden"), Int64(hiddenCount))
                        : self.hostActions.localize("controlCenter.state.ready", "Ready"))
                return (isRev, text)
            }
            return ControlCenterControlState(
                controlID: controlID,
                subtitle: subtitle,
                isActive: revealed,
                isEnabled: true
            )

        case ControlCenterBuiltInID.menuBarScan:
            let scanSubtitle = await MainActor.run {
                self.hostActions.localize("plugin.menubar.label.scanActive", "SCAN · ACTIVE")
            }
            return ControlCenterControlState(
                controlID: controlID,
                subtitle: scanSubtitle,
                isActive: false,
                isEnabled: true
            )

        case ControlCenterBuiltInID.menuBarDrawer:
            if mistEnabled {
                let mistModel = JadeMenuBarDeckModel(
                    status: .mistRedacted,
                    titleKey: "plugin.menubar.widget.title",
                    layout: size == .card2x2 ? .compact1x1 : .wide2x1,
                    controlCenterTileSize: size
                )
                return ControlCenterControlState(
                    controlID: controlID,
                    isActive: false,
                    isEnabled: true,
                    cardSnapshot: JadeDeclarativeViewSnapshot(
                        title: "plugin.menubar.widget.title",
                        iconName: "menuBarStars",
                        nodes: [.menuBarDeck(id: "menubar.deck", model: mistModel)],
                        revision: 0
                    ),
                    isMistRedacted: true
                )
            }
            let snapshot = await renderMenuBarDeckSnapshot(
                widgetID: Self.widgetID,
                size: size.correspondingIslandWidgetSize,
                mode: .live,
                isCompartment: false,
                controlCenterTileSize: size,
                fieldValues: [:]
            )
            return ControlCenterControlState(
                controlID: controlID,
                isActive: true,
                isEnabled: true,
                cardSnapshot: snapshot
            )

        default:
            return ControlCenterControlState(controlID: controlID, isEnabled: false)
        }
    }

    public func performControlCenterAction(
        _ action: ControlCenterControlAction,
        controlID: String,
        size: ControlCenterTileSize
    ) async throws -> ControlCenterControlState? {
        switch controlID {
        case ControlCenterBuiltInID.menuBarReveal:
            switch action {
            case .trigger:
                await toggleTemporaryReveal()
            case .setBool(let desired):
                let current = await MainActor.run { self.isTemporarilyRevealed }
                if current != desired {
                    await toggleTemporaryReveal()
                }
            default:
                break
            }
        case ControlCenterBuiltInID.menuBarScan:
            try await executeQuickCommand(commandID: ActionID.scan)
        case ControlCenterBuiltInID.menuBarDrawer:
            if case .declarativeEvent(let event) = action {
                if await handleIslandWidgetAction(
                    event,
                    widgetID: Self.widgetID,
                    size: size.correspondingIslandWidgetSize,
                    isCompartment: false
                ) != nil {
                    let mist = await MainActor.run { self.hostActions.isMistEnabled() }
                    return await controlCenterState(for: controlID, size: size, mistEnabled: mist)
                }
            }
        default:
            break
        }
        let mist = await MainActor.run { self.hostActions.isMistEnabled() }
        return await controlCenterState(for: controlID, size: size, mistEnabled: mist)
    }
}
