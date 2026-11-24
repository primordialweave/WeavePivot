import Foundation

/// SIG-03. In-memory filtering over synthetic items; no index process.
public enum SearchGroup: String, Sendable, CaseIterable {
    case clipboard, desk, command
}

public struct SearchItem: Sendable, Equatable, Identifiable {
    public let id: Int
    public let group: SearchGroup
    public let title: String
    public let body: String
    public let kindLabel: String
    public let timeLabel: String

    public init(id: Int, group: SearchGroup, title: String, body: String = "",
                kindLabel: String, timeLabel: String = "") {
        self.id = id
        self.group = group
        self.title = title
        self.body = body
        self.kindLabel = kindLabel
        self.timeLabel = timeLabel
    }
}

public struct SearchHit: Sendable, Equatable, Identifiable {
    public let id: Int
    public let group: SearchGroup
    public let display: String
    public let detail: String
}

public enum SearchEngine {
    public static let limitPerGroup = 5

    /// With the mist shield on, user content shows its kind and time only.
    public static func search(_ query: String, in items: [SearchItem], mist: Bool) -> [SearchHit] {
        let needle = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return [] }
        var hits: [SearchHit] = []
        for group in SearchGroup.allCases {
            let matched = items.filter { $0.group == group
                && (fold($0.title).contains(needle) || fold($0.body).contains(needle)) }
            for item in matched.prefix(limitPerGroup) {
                let redact = mist && group != .command
                hits.append(SearchHit(id: item.id, group: group,
                                      display: redact ? item.kindLabel : item.title,
                                      detail: redact ? item.timeLabel : item.kindLabel))
            }
        }
        return hits
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

public enum SearchEffect: Sendable, Equatable {
    case none
    case cleared
    case collapse
    case execute(Int)
}

public struct SearchSession: Sendable, Equatable {
    public private(set) var query = ""
    public private(set) var selection = 0

    public init() {}

    public mutating func input(_ text: String) {
        query = text
        selection = 0
    }

    public mutating func move(_ delta: Int, count: Int) {
        guard count > 0 else { selection = 0; return }
        selection = min(max(selection + delta, 0), count - 1)
    }

    /// Escape empties the field first; a second press collapses the island.
    public mutating func escape() -> SearchEffect {
        if query.isEmpty { return .collapse }
        query = ""
        selection = 0
        return .cleared
    }

    public func submit(hits: [SearchHit]) -> SearchEffect {
        hits.indices.contains(selection) ? .execute(hits[selection].id) : .none
    }
}
