import Foundation

/// Wing presence priority per PLUGIN_ARCHITECTURE section 8:
/// error > result > task progress > ambient status.
public enum IslandWingPriority: Int, Comparable, Sendable, Equatable {
    case ambient = 1
    case task = 2
    case result = 3
    case error = 4

    public static func < (lhs: IslandWingPriority, rhs: IslandWingPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum IslandWingSide: String, CaseIterable, Sendable, Equatable {
    case left
    case right
}

public struct IslandWingClaim: Sendable, Equatable, Identifiable {
    public let id: String
    public let pluginID: String
    public let side: IslandWingSide
    public let priority: IslandWingPriority
    public let label: String
    public let symbolName: String
    public let progress: Double?
    public let submittedAt: TimeInterval
    public let expiresAt: TimeInterval?

    public init(
        id: String,
        pluginID: String,
        side: IslandWingSide,
        priority: IslandWingPriority,
        label: String,
        symbolName: String,
        progress: Double? = nil,
        submittedAt: TimeInterval,
        expiresAt: TimeInterval? = nil
    ) {
        self.id = id
        self.pluginID = pluginID
        self.side = side
        self.priority = priority
        self.label = label
        self.symbolName = symbolName
        self.progress = progress.map { min(1.0, max(0.0, $0)) }
        self.submittedAt = submittedAt
        self.expiresAt = expiresAt
    }

    public func isExpired(at time: TimeInterval) -> Bool {
        guard let expiresAt else { return false }
        return time >= expiresAt
    }
}

public struct IslandWingArbitrationResult: Sendable, Equatable {
    public let activeLeft: IslandWingClaim?
    public let activeRight: IslandWingClaim?
    public let overflow: [IslandWingClaim]

    public init(
        activeLeft: IslandWingClaim? = nil,
        activeRight: IslandWingClaim? = nil,
        overflow: [IslandWingClaim] = []
    ) {
        self.activeLeft = activeLeft
        self.activeRight = activeRight
        self.overflow = overflow
    }
}

/// Deterministic zero-UI wing arbitrator preventing left/right wing flicker across concurrent plugins.
public struct IslandWingArbitrator: Sendable, Equatable {
    private struct ActiveSlot: Sendable, Equatable {
        let claimID: String
        let shownSince: TimeInterval
    }

    public static let minimumDwellSeconds: TimeInterval = 0.6

    private var claimsByID: [String: IslandWingClaim] = [:]
    private var activeSlotBySide: [IslandWingSide: ActiveSlot] = [:]

    public init() {}

    public mutating func submit(_ claim: IslandWingClaim) {
        claimsByID[claim.id] = claim
    }

    public mutating func withdraw(id: String) {
        claimsByID.removeValue(forKey: id)
        for side in IslandWingSide.allCases where activeSlotBySide[side]?.claimID == id {
            activeSlotBySide.removeValue(forKey: side)
        }
    }

    public mutating func withdrawAll(forPluginID pluginID: String) {
        let removedIDs = Set(claimsByID.values.filter { $0.pluginID == pluginID }.map(\.id))
        for id in removedIDs {
            withdraw(id: id)
        }
    }

    public mutating func resolve(at now: TimeInterval) -> IslandWingArbitrationResult {
        let expiredIDs = claimsByID.values.filter { $0.isExpired(at: now) }.map(\.id)
        for id in expiredIDs {
            claimsByID.removeValue(forKey: id)
        }

        let sortedAll = claimsByID.values.sorted { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }
            if lhs.submittedAt != rhs.submittedAt {
                return lhs.submittedAt < rhs.submittedAt
            }
            return lhs.id < rhs.id
        }

        let leftWinner = resolveSide(.left, candidates: sortedAll.filter { $0.side == .left }, at: now)
        let rightWinner = resolveSide(.right, candidates: sortedAll.filter { $0.side == .right }, at: now)

        let activeIDs = Set([leftWinner?.id, rightWinner?.id].compactMap { $0 })
        let overflow = sortedAll.filter { !activeIDs.contains($0.id) }

        return IslandWingArbitrationResult(
            activeLeft: leftWinner,
            activeRight: rightWinner,
            overflow: overflow
        )
    }

    private mutating func resolveSide(
        _ side: IslandWingSide,
        candidates: [IslandWingClaim],
        at now: TimeInterval
    ) -> IslandWingClaim? {
        guard let highest = candidates.first else {
            activeSlotBySide.removeValue(forKey: side)
            return nil
        }

        if let slot = activeSlotBySide[side],
           let current = claimsByID[slot.claimID] {
            if current.id == highest.id {
                return highest
            }
            let elapsed = now - slot.shownSince
            // Minimum 600 ms dwell prevents equal/lower-priority oscillation; strictly higher priority preempts at once.
            if elapsed < Self.minimumDwellSeconds && highest.priority <= current.priority {
                return current
            }
        }

        activeSlotBySide[side] = ActiveSlot(claimID: highest.id, shownSince: now)
        return highest
    }
}
