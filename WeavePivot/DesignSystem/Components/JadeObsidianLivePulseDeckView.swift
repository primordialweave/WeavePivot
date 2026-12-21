import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Horological System Telemetry, Chronograph & AI Agent Instrument
/// (`司辰精密码表 × 黄铜机械拨闸 × 滚花配重滑槽 × 宝石状态轴承`) for **知微 (Zhiwei / LivePulse)** across:
/// - **Island 4-Size Bento Matrix** (`1×1`, `2×1`, `1×2`, `2×2` · Obsidian Gold CNC Lacquer)
/// - **Independent Notch-Fused Compartment** (`State 01` Quiet Telemetry Cockpit ↔ `State 02` Deployed Approval Gate + on-demand drawers)
/// - **Menu Bar Control Center** (`2×2` Celadon Chronograph & Pulse Card · `4×2` Wide Celadon Telemetry Bar · Mist Shutter)
///
/// Strictly `0%` idle CPU (`0` `.repeatForever`, `0` `TimelineView`, `0` `.shadow(.inner)`).
public struct JadeObsidianLivePulseDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeLivePulseDeckModel
    public let crownColor: Color
    public let compactControlCenterCard: Bool
    public let initialApprovalGate: Bool
    public let initialChronoDrawerOpen: Bool
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.jadeSurfacePalette) var surfacePalette
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.jadeAccentMaterial) var accentMaterial
    @Environment(\.islandSurfaceStyle) var islandSurfaceStyle

    @State var isChronoDrawerOpen: Bool
    @State var isPeripheralsExpanded: Bool = false

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeLivePulseDeckModel,
        crownColor: Color = JadeObsidianPalette.champagne,
        compactControlCenterCard: Bool = false,
        initialApprovalGate: Bool = false,
        initialChronoDrawerOpen: Bool = false,
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.model = model
        self.crownColor = crownColor
        self.compactControlCenterCard = compactControlCenterCard
        self.initialApprovalGate = initialApprovalGate
        self.initialChronoDrawerOpen = initialChronoDrawerOpen
        self.resolveText = resolveText
        self.onAction = onAction
        self._isChronoDrawerOpen = State(initialValue: initialChronoDrawerOpen)
    }

    // MARK: - Derived Horological Instrument State

    var deckPalette: JadeDeckPalette {
        JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency,
            islandSurfaceStyle: islandSurfaceStyle
        )
    }

    var instrumentStyle: ZhiweiInstrumentStyle {
        ZhiweiInstrumentStyle.resolve(
            deckPalette: deckPalette,
            islandSurfaceStyle: islandSurfaceStyle,
            forceCeladon: compactControlCenterCard,
            reduceTransparency: reduceTransparency
        )
    }

    var effectiveVolume: Double {
        model.audio.isOutputMuted ? 0.0 : min(1.0, max(0.0, model.audio.outputVolume))
    }

    var canControlBrightness: Bool {
        model.canControlDisplayBrightness ?? false
    }

    var effectiveBrightness: Double {
        min(1.0, max(0.0, model.displayBrightness ?? 0.85))
    }

    var pendingApprovalSession: JadeLivePulseAgentSession? {
        guard model.agentHooksEnabled else { return nil }
        return model.agentSessions.first(where: { $0.phase == .waitingApproval })
    }

    var isApprovalGateActive: Bool {
        if initialApprovalGate { return true }
        return model.status != .mistRedacted && pendingApprovalSession != nil
    }

    var primaryJewelTone: ZhiweiJewelTone {
        if pendingApprovalSession != nil || initialApprovalGate {
            return .amber
        }
        if model.audio.isMicrophoneMuted || model.power.isLowBattery || model.agentSessions.contains(where: { $0.phase == .error }) {
            return .cinnabar
        }
        if model.timer.isRunning || model.audio.isCameraInUse || model.agentSessions.contains(where: { $0.phase == .thinking || $0.phase == .tool }) || model.isFocusQuietActive {
            return .emerald
        }
        return .emerald
    }

    var cycleWindowBadgeText: String {
        if model.timer.presetMinutes > 0 {
            return "\(model.timer.presetMinutes)"
        }
        return "25"
    }

    // MARK: - Body Dispatch

    public var body: some View {
        Group {
            if compactControlCenterCard {
                ZhiweiControlCenterDeckView(
                    model: model,
                    tileSize: model.controlCenterTileSize ?? (model.layout == .wide2x1 ? .wide4x2 : .card2x2),
                    style: instrumentStyle,
                    effectiveVolume: effectiveVolume,
                    hasPendingApproval: pendingApprovalSession != nil,
                    primaryTone: primaryJewelTone,
                    reduceMotion: reduceMotion,
                    resolveText: resolveText,
                    onToggleTimer: { fire(model.timerToggleActionID) },
                    onToggleMic: { fire(model.micToggleMuteActionID) },
                    onToggleQuiet: { fire(model.focusQuietToggleActionID) },
                    onSetVolume: { setVolume($0) }
                )
            } else if model.layout == .compartment {
                ZhiweiCompartmentDeckView(
                    model: model,
                    style: instrumentStyle,
                    effectiveVolume: effectiveVolume,
                    effectiveBrightness: effectiveBrightness,
                    canControlBrightness: canControlBrightness,
                    pendingApproval: pendingApprovalSession,
                    isApprovalGateActive: isApprovalGateActive,
                    isChronoDrawerOpen: $isChronoDrawerOpen,
                    isPeripheralsExpanded: $isPeripheralsExpanded,
                    reduceMotion: reduceMotion,
                    resolveText: resolveText,
                    onActionID: { fire($0) },
                    onSetVolume: { setVolume($0) },
                    onSetBrightness: { setBrightness($0) }
                )
            } else {
                bentoBody
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(resolveText(model.title))
    }

    // MARK: - Action Dispatchers

    func setVolume(_ fraction: Double) {
        let clamped = min(1.0, max(0.0, fraction))
        fire("\(model.volumeSetActionPrefix)\(String(format: "%.3f", clamped))")
    }

    func setBrightness(_ fraction: Double) {
        guard canControlBrightness else { return }
        let clamped = min(1.0, max(0.0, fraction))
        let prefix = model.brightnessSetActionPrefix ?? "zhiwei.brightness.set:"
        fire("\(prefix)\(String(format: "%.3f", clamped))")
    }

    func fire(_ actionID: String) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID
            )
        )
    }
}
