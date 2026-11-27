import Foundation

/// Global shortcut actions frozen for V0.1 CORE-02 (PRD.md section 3.3, INTERACTION_SPEC.md section 2.2)
/// and SIG-06 (`⇧⌘M`, ADR-018 2026-11-25 ruling).
public enum GlobalShortcutAction: String, CaseIterable, Codable, Sendable, Hashable, Identifiable {
    case toggleIsland
    case showClipboard
    case pasteQueueNext
    case captureRegion
    case openHub
    case toggleMist

    public var id: String { rawValue }

    public var titleKey: String {
        switch self {
        case .toggleIsland: "shortcut.action.toggleIsland"
        case .showClipboard: "shortcut.action.showClipboard"
        case .pasteQueueNext: "shortcut.action.pasteQueueNext"
        case .captureRegion: "shortcut.action.captureRegion"
        case .openHub: "shortcut.action.openHub"
        case .toggleMist: "shortcut.action.toggleMist"
        }
    }

    /// Out-of-the-box conflict-free defaults (explicitly avoiding macOS `⇧⌘3 / ⇧⌘4 / ⇧⌘5`, Finder `⇧⌘H`, and `⌥⌘H`).
    public var defaultCombination: KeyCombination {
        switch self {
        case .toggleIsland:
            KeyCombination(keyCode: KeyCode.space, modifiers: [.option])
        case .showClipboard:
            KeyCombination(keyCode: KeyCode.ansiV, modifiers: [.shift, .command])
        case .pasteQueueNext:
            KeyCombination(keyCode: KeyCode.ansiV, modifiers: [.control, .shift])
        case .captureRegion:
            KeyCombination(keyCode: KeyCode.ansi6, modifiers: [.shift, .command])
        case .openHub:
            KeyCombination(keyCode: KeyCode.ansiD, modifiers: [.shift, .command])
        case .toggleMist:
            KeyCombination(keyCode: KeyCode.ansiM, modifiers: [.shift, .command])
        }
    }

    /// Optional spec-recommended alternative when the primary default is taken by another app.
    public var suggestedAlternative: KeyCombination? {
        switch self {
        case .toggleIsland:
            KeyCombination(keyCode: KeyCode.ansiI, modifiers: [.shift, .command])
        case .showClipboard, .pasteQueueNext, .captureRegion, .openHub, .toggleMist:
            nil
        }
    }
}

/// Platform-independent modifier mask so domain models require only Foundation.
public struct ShortcutModifiers: OptionSet, Codable, Sendable, Hashable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let control = ShortcutModifiers(rawValue: 1 << 0)
    public static let option = ShortcutModifiers(rawValue: 1 << 1)
    public static let shift = ShortcutModifiers(rawValue: 1 << 2)
    public static let command = ShortcutModifiers(rawValue: 1 << 3)

    /// Global hotkeys must include at least one of Command, Option, or Control so normal typing is never hijacked.
    public var hasPrimaryModifier: Bool {
        !intersection([.command, .option, .control]).isEmpty
    }

    /// Canonical macOS modifier symbol order: Control, Option, Shift, Command (`⌃⌥⇧⌘`).
    public var displaySymbols: String {
        var result = ""
        if contains(.control) { result.append("⌃") }
        if contains(.option) { result.append("⌥") }
        if contains(.shift) { result.append("⇧") }
        if contains(.command) { result.append("⌘") }
        return result
    }
}

/// macOS virtual key codes matching `Carbon.HIToolbox` (`kVK_*`) without importing Carbon into the domain layer.
public enum KeyCode {
    public static let ansiA: UInt32 = 0x00
    public static let ansiS: UInt32 = 0x01
    public static let ansiD: UInt32 = 0x02
    public static let ansiF: UInt32 = 0x03
    public static let ansiH: UInt32 = 0x04
    public static let ansiG: UInt32 = 0x05
    public static let ansiZ: UInt32 = 0x06
    public static let ansiX: UInt32 = 0x07
    public static let ansiC: UInt32 = 0x08
    public static let ansiV: UInt32 = 0x09
    public static let ansiB: UInt32 = 0x0B
    public static let ansiQ: UInt32 = 0x0C
    public static let ansiW: UInt32 = 0x0D
    public static let ansiE: UInt32 = 0x0E
    public static let ansiR: UInt32 = 0x0F
    public static let ansiY: UInt32 = 0x10
    public static let ansiT: UInt32 = 0x11
    public static let ansi1: UInt32 = 0x12
    public static let ansi2: UInt32 = 0x13
    public static let ansi3: UInt32 = 0x14
    public static let ansi4: UInt32 = 0x15
    public static let ansi6: UInt32 = 0x16
    public static let ansi5: UInt32 = 0x17
    public static let ansi9: UInt32 = 0x19
    public static let ansi7: UInt32 = 0x1A
    public static let ansi8: UInt32 = 0x1C
    public static let ansi0: UInt32 = 0x1D
    public static let ansiO: UInt32 = 0x1F
    public static let ansiU: UInt32 = 0x20
    public static let ansiI: UInt32 = 0x22
    public static let ansiP: UInt32 = 0x23
    public static let returnKey: UInt32 = 0x24
    public static let ansiL: UInt32 = 0x25
    public static let ansiJ: UInt32 = 0x26
    public static let ansiK: UInt32 = 0x28
    public static let ansiN: UInt32 = 0x2D
    public static let ansiM: UInt32 = 0x2E
    public static let tab: UInt32 = 0x30
    public static let space: UInt32 = 0x31
    public static let delete: UInt32 = 0x33
    public static let escape: UInt32 = 0x35
    public static let f19: UInt32 = 0x50

    public static func label(for keyCode: UInt32) -> String {
        switch keyCode {
        case ansiA: "A"
        case ansiB: "B"
        case ansiC: "C"
        case ansiD: "D"
        case ansiE: "E"
        case ansiF: "F"
        case ansiG: "G"
        case ansiH: "H"
        case ansiI: "I"
        case ansiJ: "J"
        case ansiK: "K"
        case ansiL: "L"
        case ansiM: "M"
        case ansiN: "N"
        case ansiO: "O"
        case ansiP: "P"
        case ansiQ: "Q"
        case ansiR: "R"
        case ansiS: "S"
        case ansiT: "T"
        case ansiU: "U"
        case ansiV: "V"
        case ansiW: "W"
        case ansiX: "X"
        case ansiY: "Y"
        case ansiZ: "Z"
        case ansi0: "0"
        case ansi1: "1"
        case ansi2: "2"
        case ansi3: "3"
        case ansi4: "4"
        case ansi5: "5"
        case ansi6: "6"
        case ansi7: "7"
        case ansi8: "8"
        case ansi9: "9"
        case space: "Space"
        case returnKey: "↩"
        case tab: "⇥"
        case delete: "⌫"
        case escape: "⎋"
        case f19: "F19"
        default: "Key(\(keyCode))"
        }
    }
}

public struct KeyCombination: Codable, Sendable, Hashable, CustomStringConvertible {
    public let keyCode: UInt32
    public let modifiers: ShortcutModifiers

    public init(keyCode: UInt32, modifiers: ShortcutModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var displayString: String {
        "\(modifiers.displaySymbols)\(KeyCode.label(for: keyCode))"
    }

    public var description: String { displayString }
}

public enum KnownSystemConflictReason: String, Codable, Sendable, Equatable {
    case macOSScreenshotFullScreen
    case macOSScreenshotSelection
    case macOSScreenshotPanel
    case spotlightSearch
    case applicationSwitcher
    case forceQuit
    case quitApplication
    case hideApplication
    case hideOthers

    public var localizationKey: String {
        switch self {
        case .macOSScreenshotFullScreen, .macOSScreenshotSelection, .macOSScreenshotPanel:
            "shortcut.conflict.systemScreenshot"
        case .spotlightSearch:
            "shortcut.conflict.spotlight"
        case .applicationSwitcher:
            "shortcut.conflict.appSwitcher"
        case .forceQuit:
            "shortcut.conflict.forceQuit"
        case .quitApplication, .hideApplication, .hideOthers:
            "shortcut.conflict.systemAppCommand"
        }
    }
}

public enum ShortcutConflict: Equatable, Sendable {
    case invalidNoPrimaryModifier
    case knownSystemReserved(KnownSystemConflictReason)
    case duplicateWithinApp(conflictingAction: GlobalShortcutAction)
    case systemRegistrationRejected(osStatus: Int32)

    public var localizationKey: String {
        switch self {
        case .invalidNoPrimaryModifier:
            "shortcut.conflict.noPrimaryModifier"
        case .knownSystemReserved(let reason):
            reason.localizationKey
        case .duplicateWithinApp:
            "shortcut.conflict.duplicate"
        case .systemRegistrationRejected:
            "shortcut.conflict.osRejected"
        }
    }
}

public enum ShortcutBindingStatus: Equatable, Sendable {
    case unassigned
    case registered(KeyCombination)
    case conflicted(combination: KeyCombination, conflict: ShortcutConflict)

    public var registeredCombination: KeyCombination? {
        if case .registered(let combo) = self { return combo }
        return nil
    }

    public var conflict: ShortcutConflict? {
        if case .conflicted(_, let conflict) = self { return conflict }
        return nil
    }
}

/// Static conflict guard for well-known macOS reserved system shortcuts (CORE-02 / TC-CORE-02).
public enum SystemShortcutConflictCatalog {
    public static func conflict(for combination: KeyCombination) -> KnownSystemConflictReason? {
        switch (combination.keyCode, combination.modifiers) {
        case (KeyCode.ansi3, [.shift, .command]): .macOSScreenshotFullScreen
        case (KeyCode.ansi4, [.shift, .command]): .macOSScreenshotSelection
        case (KeyCode.ansi5, [.shift, .command]): .macOSScreenshotPanel
        case (KeyCode.space, [.command]): .spotlightSearch
        case (KeyCode.tab, [.command]): .applicationSwitcher
        case (KeyCode.escape, [.option, .command]): .forceQuit
        case (KeyCode.ansiQ, [.command]): .quitApplication
        case (KeyCode.ansiH, [.command]): .hideApplication
        case (KeyCode.ansiH, [.option, .command]): .hideOthers
        default: nil
        }
    }
}
