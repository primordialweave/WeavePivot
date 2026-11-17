import ClipboardDomain
import ClipboardStorage
import Foundation
import XCTest

final class OwnedClipCacheTests: XCTestCase {
    private func fixture() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-cache-tests-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        return url
    }

    private func record(_ text: String, id: UUID = UUID(), kind: ClipKind = .text,
                        sensitive: Bool = false) -> ClipRecord {
        ClipRecord(id: id,
                   payload: ClipPayload(kind: kind, data: Data(text.utf8), contentType: "public.utf8-plain-text",
                                        provenance: .unknown, sensitive: sensitive),
                   createdAt: Date(timeIntervalSince1970: 1_700_000_000), fingerprint: "synthetic-fingerprint")
    }

    private func expectError(_ expected: OwnedClipCache.CacheError,
                             operation: () async throws -> Void,
                             file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await operation()
            XCTFail("Expected isolated cache refusal", file: file, line: line)
        } catch let error as OwnedClipCache.CacheError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("Unexpected error type", file: file, line: line)
        }
    }

    func testFreshCacheHasNoRetainedFiles() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let cache = try OwnedClipCache(root: base.appendingPathComponent("cache"))
        let records = try await cache.load()
        let count = try await cache.ownedFileCount()
        XCTAssertTrue(records.isEmpty)
        XCTAssertEqual(count, 0)
    }

    func testSynchronizeAndNewActorReloadExactTypedRecords() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let records = [record("织枢 synthetic\n🌿"), record("synthetic image bytes", kind: .image)]
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize(records)
        let restarted = try OwnedClipCache(root: root)
        let loaded = try await restarted.load()
        let count = try await restarted.ownedFileCount()
        XCTAssertEqual(loaded, records)
        XCTAssertEqual(count, 3)
    }

    func testIndexContainsMetadataWithoutRawPayload() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize([record("synthetic payload body 仅测试")])
        let text = try String(contentsOf: root.appendingPathComponent("index.json"), encoding: .utf8)
        XCTAssertFalse(text.contains("synthetic payload body"))
        XCTAssertFalse(text.contains("payloadFile"))
        XCTAssertTrue(text.contains("weavepivot-poc-clipboard-v1"))
    }

    func testSynchronizingPrunedHistoryRemovesOrphanedOwnedBlob() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let first = record("first synthetic record")
        let second = record("second synthetic record")
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize([first, second])
        try await cache.synchronize([second])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(first.id.uuidString + ".blob").path))
        let loaded = try await cache.load()
        let count = try await cache.ownedFileCount()
        XCTAssertEqual(loaded, [second])
        XCTAssertEqual(count, 2)
    }

    func testClearAndRestartPreserveExternalReferencedFile() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let external = base.appendingPathComponent("external-synthetic-source.txt")
        let sentinel = Data("source must survive synthetic clear".utf8)
        try sentinel.write(to: external)
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize([record(external.absoluteString, kind: .fileReference)])
        try await cache.clear()
        let count = try await cache.ownedFileCount()
        XCTAssertEqual(count, 0)
        XCTAssertEqual(try Data(contentsOf: external), sentinel)
        let restarted = try OwnedClipCache(root: root)
        let loaded = try await restarted.load()
        let restartedCount = try await restarted.ownedFileCount()
        XCTAssertTrue(loaded.isEmpty)
        XCTAssertEqual(restartedCount, 0)
    }

    func testCorruptedIndexRefusedWithoutReadingReference() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize([record("synthetic record")])
        try Data("not a cache index".utf8).write(to: root.appendingPathComponent("index.json"))
        await expectError(.invalidIndex) { _ = try await cache.load() }
    }

    func testPathLikeIDCannotEscapeCache() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let external = base.appendingPathComponent("sentinel")
        let sentinel = Data("synthetic outside sentinel".utf8)
        try sentinel.write(to: external)
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize([record("synthetic record")])
        let indexURL = root.appendingPathComponent("index.json")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: indexURL)) as? [String: Any])
        var records = try XCTUnwrap(object["records"] as? [[String: Any]])
        records[0]["id"] = "../sentinel"
        object["records"] = records
        try JSONSerialization.data(withJSONObject: object).write(to: indexURL)
        await expectError(.invalidIndex) { _ = try await cache.load() }
        XCTAssertEqual(try Data(contentsOf: external), sentinel)
    }

    func testExtraIndexPathFieldCannotSelectOutsidePayload() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let external = base.appendingPathComponent("sentinel")
        let sentinel = Data("synthetic outside sentinel".utf8)
        try sentinel.write(to: external)
        let input = record("synthetic stored record")
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize([input])
        let indexURL = root.appendingPathComponent("index.json")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: indexURL)) as? [String: Any])
        var records = try XCTUnwrap(object["records"] as? [[String: Any]])
        records[0]["payloadFile"] = external.path
        object["records"] = records
        try JSONSerialization.data(withJSONObject: object).write(to: indexURL)
        let loaded = try await cache.load()
        XCTAssertEqual(loaded, [input])
        XCTAssertEqual(try Data(contentsOf: external), sentinel)
    }

    func testChangedBlobDigestIsRefused() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let input = record("original synthetic bytes")
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize([input])
        try Data("changed synthetic bytes!".utf8).write(to: root.appendingPathComponent(input.id.uuidString + ".blob"))
        await expectError(.corruptBlob) { _ = try await cache.load() }
    }

    func testSymlinkRootIsNotOpened() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let external = base.appendingPathComponent("external")
        try FileManager.default.createDirectory(at: external, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let alias = base.appendingPathComponent("cache")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: external)
        await expectError(.invalidRoot) { _ = try OwnedClipCache(root: alias) }
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: external.path).isEmpty)
    }

    func testSymlinkBlobIsNotReadOrDeletedThroughTarget() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let input = record("synthetic bytes")
        let external = base.appendingPathComponent("external")
        let sentinel = Data("external synthetic bytes".utf8)
        try sentinel.write(to: external)
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize([input])
        let blob = root.appendingPathComponent(input.id.uuidString + ".blob")
        try FileManager.default.removeItem(at: blob)
        try FileManager.default.createSymbolicLink(at: blob, withDestinationURL: external)
        await expectError(.unsafeFile) { _ = try await cache.load() }
        await expectError(.unsafeFile) { try await cache.clear() }
        XCTAssertEqual(try Data(contentsOf: external), sentinel)
        XCTAssertNotNil(try? FileManager.default.destinationOfSymbolicLink(atPath: blob.path))
    }

    func testHardLinkedBlobIsNotReadAsOwnedData() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let input = record("synthetic bytes")
        let external = base.appendingPathComponent("external")
        let sentinel = Data("outside hard-link sentinel".utf8)
        try sentinel.write(to: external)
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize([input])
        let blob = root.appendingPathComponent(input.id.uuidString + ".blob")
        try FileManager.default.removeItem(at: blob)
        try FileManager.default.linkItem(at: external, to: blob)
        await expectError(.unsafeFile) { _ = try await cache.load() }
        XCTAssertEqual(try Data(contentsOf: external), sentinel)
    }

    func testUnknownEntrySurvivesClearAndPreventsFalseZeroClaim() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize([record("synthetic bytes")])
        let unknown = root.appendingPathComponent("keep.txt")
        let sentinel = Data("unknown synthetic item".utf8)
        try sentinel.write(to: unknown)
        await expectError(.unknownEntry) { try await cache.clear() }
        XCTAssertEqual(try Data(contentsOf: unknown), sentinel)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["keep.txt"])
        await expectError(.unknownEntry) { _ = try await cache.ownedFileCount() }
    }

    func testUnknownExistingDirectoryIsNotTakenOver() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let sentinel = Data("existing synthetic content".utf8)
        let unknown = root.appendingPathComponent("keep.txt")
        try sentinel.write(to: unknown)
        await expectError(.unknownEntry) { _ = try OwnedClipCache(root: root) }
        XCTAssertEqual(try Data(contentsOf: unknown), sentinel)
    }

    func testOpenDescriptorDoesNotFollowMovedRootPath() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("cache")
        let moved = base.appendingPathComponent("moved-cache")
        let external = base.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: external, withIntermediateDirectories: false)
        let sentinel = Data("directory replacement sentinel".utf8)
        let outsideFile = external.appendingPathComponent("keep.txt")
        try sentinel.write(to: outsideFile)
        let cache = try OwnedClipCache(root: root)
        try await cache.synchronize([record("synthetic owned bytes")])
        try FileManager.default.moveItem(at: root, to: moved)
        try FileManager.default.createSymbolicLink(at: root, withDestinationURL: external)
        try await cache.clear()
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: moved.path).isEmpty)
        XCTAssertEqual(try Data(contentsOf: outsideFile), sentinel)
    }

    func testDuplicateIDsAreRejectedBeforeRetainingFiles() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let cache = try OwnedClipCache(root: base.appendingPathComponent("cache"))
        let input = record("synthetic bytes")
        await expectError(.duplicateID) { try await cache.synchronize([input, input]) }
        let count = try await cache.ownedFileCount()
        XCTAssertEqual(count, 0)
    }

    func testSensitiveRecordIsRejectedBeforeRetainingFiles() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let cache = try OwnedClipCache(root: base.appendingPathComponent("cache"))
        await expectError(.sensitiveRecord) { try await cache.synchronize([self.record("synthetic sensitive marker", sensitive: true)]) }
        let count = try await cache.ownedFileCount()
        XCTAssertEqual(count, 0)
    }

    func testExperimentByteAndCountLimitsRejectBeforeWrites() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let cache = try OwnedClipCache(root: base.appendingPathComponent("cache"),
                                      maxPayloadBytes: 4, maxTotalBytes: 6, maxRecords: 2)
        await expectError(.sizeLimit) { try await cache.synchronize([self.record("12345")]) }
        await expectError(.sizeLimit) { try await cache.synchronize([self.record("1234"), self.record("1234")]) }
        await expectError(.sizeLimit) { try await cache.synchronize([self.record("1"), self.record("2"), self.record("3")]) }
        let count = try await cache.ownedFileCount()
        XCTAssertEqual(count, 0)
    }

    func testExistingIDBytesRemainImmutableForAtomicIndexCommit() async throws {
        let base = try fixture(); defer { try? FileManager.default.removeItem(at: base) }
        let cache = try OwnedClipCache(root: base.appendingPathComponent("cache"))
        let original = record("original synthetic record")
        try await cache.synchronize([original])
        let replacement = record("changed synthetic record", id: original.id)
        await expectError(.immutableRecord) { try await cache.synchronize([replacement]) }
        let loaded = try await cache.load()
        XCTAssertEqual(loaded, [original])
    }
}
