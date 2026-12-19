import Foundation

/// Sliding-window (`10 s`) same-category completion coalescer for Zhiwei Downloads & Finder Copy pulses
/// (`MOTION_STANDARD §8.4`).
///
/// Pure value type protected by `WeaveZhiweiPlugin.lock` (zero background timers):
/// - First arrival (`count == 1`): standard `.actionBanner` (`6.0 s` / `5.5 s`) with `[Open] [Finder] [Desk]`.
/// - Subsequent arrivals within `10.0 s`:
///   - While the previous action banner is still live (`now < activeBannerExpiresAt`): updates the banner **in place**
///     (zero shell resize), extends dwell to `3.5 s`, shows `"{file} 等 N 项"` / `"{file} +N more"`, and upgrades
///     `[Finder]` / `[Desk]` to batch multi-file actions.
///   - After the previous banner already dismissed (`activeBannerExpiresAt <= now < windowEnd`): does **not**
///     re-pop a 44 pt `.actionBanner`; emits a quiet compact single-line `.wingHUD` (`2.4 s`, `actions: []`)
///     reporting the batch total (`"已完成 N 项"` / `"N done"`).
public struct ZhiweiPulseCoalescer: Sendable, Equatable {
    public enum Category: String, Sendable, Hashable {
        case download = "zhiwei.download.done"
        case finderCopy = "zhiwei.finderCopy.done"

        public var initialBannerDuration: TimeInterval {
            switch self {
            case .download: 6.0
            case .finderCopy: 5.5
            }
        }
    }

    public enum PresentationMode: Equatable, Sendable {
        case singleBanner(duration: TimeInterval)
        case coalescedBanner(totalCount: Int, batchToken: String, duration: TimeInterval)
        case quietWingSummary(totalCount: Int, duration: TimeInterval)
    }

    public struct Entry: Equatable, Sendable {
        public let id: String
        public let fileName: String
        public let url: URL?

        public init(id: String, fileName: String, url: URL?) {
            self.id = id
            self.fileName = fileName
            self.url = url
        }
    }

    public struct Outcome: Equatable, Sendable {
        public let mode: PresentationMode
        public let leadEntry: Entry
        public let batchEntries: [Entry]

        public var batchURLs: [URL] {
            var seen = Set<URL>()
            var result: [URL] = []
            for entry in batchEntries {
                guard let url = entry.url?.standardizedFileURL else { continue }
                if seen.insert(url).inserted {
                    result.append(url)
                }
            }
            return result
        }
    }

    private struct WindowState: Equatable, Sendable {
        var batchToken: String
        var lastArrivalUptime: TimeInterval
        var activeBannerExpiresAt: TimeInterval
        var entries: [Entry]
    }

    public static let windowSeconds: TimeInterval = 10.0
    public static let coalescedBannerDuration: TimeInterval = 3.5
    public static let quietWingSummaryDuration: TimeInterval = 2.4
    public static let maxBatchEntries: Int = 12

    private var states: [Category: WindowState] = [:]
    private var batchesByToken: [String: [URL]] = [:]
    private var batchTokenOrder: [String] = []
    private var nextBatchSequence: UInt64 = 0

    public init() {}

    /// Records a newly completed download or Finder copy entry and returns whether to show a single banner,
    /// an in-place coalesced batch banner, or a quiet post-dismiss wing HUD summary.
    public mutating func recordCompletion(
        category: Category,
        entry: Entry,
        now: TimeInterval
    ) -> Outcome {
        if var existing = states[category],
           (now - existing.lastArrivalUptime) <= Self.windowSeconds {
            // Append newest entry while deduplicating by ID and capping memory to 12 items.
            existing.entries.removeAll { $0.id == entry.id }
            existing.entries.append(entry)
            if existing.entries.count > Self.maxBatchEntries {
                existing.entries.removeFirst(existing.entries.count - Self.maxBatchEntries)
            }
            let totalCount = existing.entries.count
            let lead = existing.entries.first ?? entry
            let bannerStillLive = now < existing.activeBannerExpiresAt
            existing.lastArrivalUptime = now

            if bannerStillLive {
                existing.activeBannerExpiresAt = now + Self.coalescedBannerDuration
                states[category] = existing
                storeBatchURLs(token: existing.batchToken, entries: existing.entries)
                return Outcome(
                    mode: .coalescedBanner(
                        totalCount: totalCount,
                        batchToken: existing.batchToken,
                        duration: Self.coalescedBannerDuration
                    ),
                    leadEntry: lead,
                    batchEntries: existing.entries
                )
            } else {
                // Banner already dismissed within the 10 s window: stay quiet on the collar wings.
                states[category] = existing
                storeBatchURLs(token: existing.batchToken, entries: existing.entries)
                return Outcome(
                    mode: .quietWingSummary(
                        totalCount: totalCount,
                        duration: Self.quietWingSummaryDuration
                    ),
                    leadEntry: lead,
                    batchEntries: existing.entries
                )
            }
        }

        // Start a fresh 10-second coalescing window.
        nextBatchSequence &+= 1
        let token = "\(category.rawValue)#\(nextBatchSequence)"
        let initialDuration = category.initialBannerDuration
        let state = WindowState(
            batchToken: token,
            lastArrivalUptime: now,
            activeBannerExpiresAt: now + initialDuration,
            entries: [entry]
        )
        states[category] = state
        storeBatchURLs(token: token, entries: state.entries)
        return Outcome(
            mode: .singleBanner(duration: initialDuration),
            leadEntry: entry,
            batchEntries: [entry]
        )
    }

    /// Marks any active banner for `category` as dismissed (e.g., user clicked an action or cleared downloads)
    /// so subsequent events don't treat the banner as still live.
    public mutating func resetCategory(_ category: Category) {
        states.removeValue(forKey: category)
    }

    /// Resolves cached file URLs for a previously emitted batch action token.
    public func batchURLs(forToken token: String) -> [URL] {
        batchesByToken[token] ?? []
    }

    private mutating func storeBatchURLs(token: String, entries: [Entry]) {
        var seen = Set<URL>()
        var urls: [URL] = []
        for entry in entries {
            guard let url = entry.url?.standardizedFileURL else { continue }
            if seen.insert(url).inserted {
                urls.append(url)
            }
        }
        batchesByToken[token] = urls
        batchTokenOrder.removeAll { $0 == token }
        batchTokenOrder.append(token)
        if batchTokenOrder.count > 24 {
            let overflow = batchTokenOrder.count - 24
            for evicted in batchTokenOrder.prefix(overflow) {
                batchesByToken.removeValue(forKey: evicted)
            }
            batchTokenOrder.removeFirst(overflow)
        }
    }
}
