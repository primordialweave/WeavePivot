import Foundation

/// Semantic text style for declarative Liquid Celadon Jade plugin views (`ADR-016`, `ADR-022`).
public enum JadeDeclarativeTextStyle: String, Codable, Sendable, Equatable {
    case title
    case sectionHeader
    case body
    case caption
    case code
}

/// Semantic tone for declarative Jade badges, pills, and toast feedback.
public enum JadeDeclarativeTone: String, Codable, Sendable, Equatable {
    case jade
    case emerald
    case amber
    case blue
    case muted
    case destructive
}

/// Emphasis style for declarative Jade action buttons.
public enum JadeDeclarativeButtonEmphasis: String, Codable, Sendable, Equatable {
    case primary
    case soft
    case subtle
}

/// Declarative Liquid Celadon Jade UI tree node rendered natively by the host (`ADR-016`, `ADR-022`).
/// Guarantees visual consistency, WCAG contrast, bilingual support, Reduce Motion, and Reduce Transparency
/// across both native Swift plugins and sandboxed `JavaScriptCore` / `ExtensionKit` extensions.
public indirect enum JadeDeclarativeNode: Codable, Sendable, Equatable, Identifiable {
    case vstack(id: String, spacing: Double = 10, children: [JadeDeclarativeNode])
    case hstack(id: String, spacing: Double = 8, children: [JadeDeclarativeNode])
    case section(id: String, title: String, children: [JadeDeclarativeNode])
    case card(id: String, title: String?, subtitle: String?, iconName: String?, children: [JadeDeclarativeNode])
    case text(id: String, content: String, style: JadeDeclarativeTextStyle = .body)
    case keyValue(id: String, label: String, value: String, monospaced: Bool = false)
    case badge(id: String, title: String, iconName: String? = nil, tone: JadeDeclarativeTone = .jade)
    case progress(id: String, label: String?, fraction: Double)
    case actionButton(
        id: String,
        title: String,
        iconName: String? = nil,
        actionID: String,
        emphasis: JadeDeclarativeButtonEmphasis = .soft
    )
    case textInput(
        id: String,
        fieldID: String,
        label: String?,
        placeholder: String,
        value: String,
        monospaced: Bool = false
    )
    case toggleInput(id: String, fieldID: String, title: String, isOn: Bool)
    case divider(id: String)
    case emptyState(id: String, iconName: String?, title: String, subtitle: String?)

    public var id: String {
        switch self {
        case .vstack(let id, _, _),
             .hstack(let id, _, _),
             .section(let id, _, _),
             .card(let id, _, _, _, _),
             .text(let id, _, _),
             .keyValue(let id, _, _, _),
             .badge(let id, _, _, _),
             .progress(let id, _, _),
             .actionButton(let id, _, _, _, _),
             .textInput(let id, _, _, _, _, _),
             .toggleInput(let id, _, _, _),
             .divider(let id),
             .emptyState(let id, _, _, _):
            return id
        }
    }
}

/// Complete declarative view snapshot returned by a plugin for a Hub page, Toolbox workbench, or Island panel.
public struct JadeDeclarativeViewSnapshot: Codable, Sendable, Equatable {
    public let title: String
    public let subtitle: String?
    public let iconName: String
    public let nodes: [JadeDeclarativeNode]
    public let revision: UInt64

    public init(
        title: String,
        subtitle: String? = nil,
        iconName: String = "plugins",
        nodes: [JadeDeclarativeNode],
        revision: UInt64 = 1
    ) {
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.nodes = nodes
        self.revision = revision
    }
}

/// User interaction payload dispatched from host declarative Jade controls back to the owning plugin.
public struct JadeDeclarativeActionEvent: Codable, Sendable, Equatable {
    public let pluginID: String
    public let surfaceID: String
    public let actionID: String
    public let fieldValues: [String: PluginSettingValue]

    public init(
        pluginID: String,
        surfaceID: String,
        actionID: String,
        fieldValues: [String: PluginSettingValue] = [:]
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.actionID = actionID
        self.fieldValues = fieldValues
    }
}
