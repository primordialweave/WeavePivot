import AppKit
import NotchDomain

/// Opt-in local manual-validation diagnostics. No screenshots, payloads, key text,
/// other-app identities, pointer coordinates or user file paths are recorded.
@MainActor
enum ManualValidationLog {
    private static let started = ProcessInfo.processInfo.systemUptime
    static var enabled: Bool { CommandLine.arguments.contains("--manual-validation") }

    static func event(_ event: IslandEvent, before: IslandStateMachine, model: IslandStateMachine,
                      placement: IslandPlacement?, actualFrame: CGRect) {
        guard enabled else { return }
        // Outside clicks while already idle are not part of the test; do not turn
        // diagnostics into a log of unrelated desktop activity.
        if case .outsideClick = event, before == model { return }
        var record = snapshot(model, placement: placement)
        record["event"] = name(event)
        record["previousPresentation"] = before.presentation.rawValue
        record["actualPanelFramePoints"] = NSStringFromRect(actualFrame)
        emit(record)
    }

    static func environment(_ model: IslandStateMachine, placement: IslandPlacement?) {
        guard enabled else { return }
        var record = snapshot(model, placement: placement)
        record["event"] = "manual-validation-started"
        record["os"] = ProcessInfo.processInfo.operatingSystemVersionString
        record["screenCount"] = NSScreen.screens.count
        record["reduceMotion"] = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        record["reduceTransparency"] = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        record["voiceOverEnabled"] = NSWorkspace.shared.isVoiceOverEnabled
        emit(record)
    }

    static func workspace(_ name: String, model: IslandStateMachine, placement: IslandPlacement?) {
        guard enabled else { return }
        var record = snapshot(model, placement: placement)
        record["event"] = name
        record["screenCount"] = NSScreen.screens.count
        record["reduceMotion"] = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        record["reduceTransparency"] = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        record["voiceOverEnabled"] = NSWorkspace.shared.isVoiceOverEnabled
        emit(record)
    }

    private static func snapshot(_ model: IslandStateMachine, placement: IslandPlacement?) -> [String: Any] {
        var result: [String: Any] = ["elapsedSeconds": ProcessInfo.processInfo.systemUptime - started,
            "presentation": model.presentation.rawValue, "generation": model.generation,
            "pointerInside": model.pointerInside, "keyboardFocus": model.hasKeyboardFocus,
            "dragActive": model.dragActive, "activeTaskCount": model.activeTaskCount,
            "childPresented": model.childIsPresented]
        if let placement {
            result["placement"] = placement.mode.rawValue
            result["panelFramePoints"] = NSStringFromRect(placement.frame)
            result["placementReason"] = placement.reason
        }
        return result
    }

    private static func name(_ event: IslandEvent) -> String {
        switch event {
        case .pointerEntered: return "pointerEntered"
        case .hoverElapsed: return "hoverElapsed"
        case .pointerExited: return "pointerExited"
        case .invoke: return "invoke"
        case .expand: return "expand"
        case .escape: return "escape"
        case .outsideClick: return "outsideClick"
        case .dragEntered: return "dragEntered"
        case .dragExited: return "dragExited"
        case .dragEnded: return "dragEnded"
        case .keyboardFocus: return "keyboardFocusChanged"
        case .childPresented: return "childPresentedChanged"
        case .taskStarted: return "taskStarted"
        case .taskCompleted: return "taskCompleted"
        case .taskFailed: return "taskFailed"
        case .taskCancelled: return "taskCancelled"
        case .completionElapsed: return "completionElapsed"
        case .screenChanged: return "screenChanged"
        }
    }

    private static func emit(_ record: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return }
        print(text); fflush(stdout)
    }
}
