public enum ShellLanguage: String, CaseIterable, Sendable {
    case system, en, zhHans
}

public enum ShellAction: Equatable, Sendable {
    case openHub
    case openSettings
    case closeHub
    case closeSettings
    case hubDidClose
    case settingsDidClose
    case chooseLanguage(ShellLanguage)
    case quit
}

public enum ShellEffect: Equatable, Sendable {
    case showHub
    case showSettings
    case closeHub
    case closeSettings
    case relabel
    case terminate
}

/// Pure shell lifecycle. Window ownership, localization and application shutdown
/// belong to the adapter; this state does not import feature or platform services.
public struct ShellState: Equatable, Sendable {
    public private(set) var isRunning = true
    public private(set) var hubOpen = false
    public private(set) var settingsOpen = false
    public private(set) var language: ShellLanguage = .system

    public init() {}

    public mutating func apply(_ action: ShellAction) -> [ShellEffect] {
        guard isRunning else { return [] }

        switch action {
        case .openHub:
            hubOpen = true
            // The adapter reuses its existing window and brings it forward.
            return [.showHub]
        case .openSettings:
            settingsOpen = true
            return [.showSettings]
        case .closeHub:
            guard hubOpen else { return [] }
            hubOpen = false
            return [.closeHub]
        case .closeSettings:
            guard settingsOpen else { return [] }
            settingsOpen = false
            return [.closeSettings]
        case .hubDidClose:
            // OS notifications update state without recursively closing a window.
            hubOpen = false
            return []
        case .settingsDidClose:
            settingsOpen = false
            return []
        case .chooseLanguage(let chosen):
            guard language != chosen else { return [] }
            language = chosen
            return [.relabel]
        case .quit:
            var effects: [ShellEffect] = []
            if hubOpen { effects.append(.closeHub) }
            if settingsOpen { effects.append(.closeSettings) }
            hubOpen = false
            settingsOpen = false
            isRunning = false
            effects.append(.terminate)
            return effects
        }
    }
}
