import ClipboardDomain
import ClipboardStorage
import Foundation

@MainActor
enum SyntheticCacheRestart {
    static let phases = ["--fixture-cache-write", "--fixture-cache-clear", "--fixture-cache-empty"]

    static func run(phase: String, root: URL) async -> Bool {
        do {
            let cache = try OwnedClipCache(root: root)
            var history = ClipHistory(maxCount: 10, maxPayloadBytes: 1024, maxHistoryBytes: 4096,
                                      dedup: .keepAll, unknownSourcePolicy: .allowWithLimitations)
            let fixtures = [ClipPayload(kind: .text, data: Data("synthetic restart 织枢".utf8), contentType: "public.utf8-plain-text"),
                            ClipPayload(kind: .url, data: Data("https://example.invalid/restart".utf8), contentType: "public.url")]
            var ok = false
            switch phase {
            case "--fixture-cache-write":
                // Do not overwrite a preexisting history with fixture data.
                let existing = try await cache.load()
                guard existing.isEmpty else { throw FixtureError.notEmpty }
                fixtures.forEach { _ = history.insert($0) }
                try await cache.synchronize(history.entries)
                ok = try await cache.ownedFileCount() == 3
            case "--fixture-cache-clear":
                let records = try await cache.load()
                try history.restoreEntries(records)
                // Clear only the exact synthetic fixture created by the write phase.
                guard records.count == 2, fixtures.allSatisfy({ fixture in records.contains { $0.payload == fixture } }) else {
                    throw FixtureError.notSynthetic
                }
                try await cache.clear()
                ok = try await cache.ownedFileCount() == 0
            case "--fixture-cache-empty":
                let records = try await cache.load()
                let count = try await cache.ownedFileCount()
                ok = records.isEmpty && count == 0
            default: throw FixtureError.invalidPhase
            }
            ClipboardExperiment.emit(["phase": phase, "total": 1, "passed": ok ? 1 : 0, "failed": ok ? 0 : 1, "skipped": 0])
            return ok
        } catch {
            ClipboardExperiment.emit(["phase": phase, "errorType": String(reflecting: type(of: error)),
                                      "total": 1, "passed": 0, "failed": 1, "skipped": 0])
            return false
        }
    }

    private enum FixtureError: Error { case notEmpty, notSynthetic, invalidPhase }
}
