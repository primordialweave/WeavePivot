import Foundation
import XCTest
import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveDesignSystem

@MainActor
final class MultiTagFilterAndCloudTests: XCTestCase {
    func testAssetQueryEffectiveTagsNormalizesMergesAndDeduplicatesCaseInsensitively() {
        let query = AssetQuery(
            scope: .deskResident,
            tag: "  Swift ",
            tags: ["swift", "UI", " ui ", "", "提示词"]
        )
        XCTAssertEqual(query.effectiveTags, ["Swift", "UI", "提示词"])
    }

    func testSQLiteDistinctTagCountsAndMultiTagIntersectionQueries() async throws {
        let repo = SQLiteAssetRepository.makeMemoryFallback()
        defer { Task { await repo.close() } }

        let now = Date()
        let both = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .inlineText("Prompt review guide"),
            contentFingerprint: "multi-tag-both",
            createdAt: now.addingTimeInterval(-30),
            updatedAt: now.addingTimeInterval(-30),
            tags: ["提示词", "代码审查", "Swift"]
        ))
        let onlyPrompt = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .inlineText("Prompt only"),
            contentFingerprint: "multi-tag-prompt",
            createdAt: now.addingTimeInterval(-20),
            updatedAt: now.addingTimeInterval(-20),
            tags: ["提示词"]
        ))
        let onlyReview = try await repo.upsert(WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "multi-tag-review",
            createdAt: now.addingTimeInterval(-10),
            updatedAt: now.addingTimeInterval(-10),
            tags: ["代码审查"]
        ))

        // Frequency counts are scoped independently (tie-breaks follow locale-aware comparison).
        let deskCounts = try await repo.distinctTagCounts(scope: .deskResident, limit: .max)
        XCTAssertEqual(deskCounts.count, 3)
        XCTAssertEqual(Set(deskCounts.prefix(2)), [AssetTagCount(tag: "代码审查", count: 2), AssetTagCount(tag: "提示词", count: 2)])
        XCTAssertEqual(deskCounts.last, AssetTagCount(tag: "Swift", count: 1))

        let clipCounts = try await repo.distinctTagCounts(scope: .clipboardHistory, limit: .max)
        XCTAssertEqual(clipCounts.count, 3)
        XCTAssertEqual(clipCounts.first, AssetTagCount(tag: "提示词", count: 2))
        XCTAssertEqual(Set(clipCounts.dropFirst()), [AssetTagCount(tag: "代码审查", count: 1), AssetTagCount(tag: "Swift", count: 1)])

        // Single tag matches all tagged rows.
        let promptHits = try await repo.query(AssetQuery(scope: .deskResident, tags: ["提示词"]))
        XCTAssertEqual(Set(promptHits.map(\.id)), [both.id, onlyPrompt.id])

        // Multi-tag intersection (AND, case-insensitive) narrows to items having ALL tags.
        let bothHits = try await repo.query(AssetQuery(scope: .deskResident, tags: ["提示词", "代码审查", "swift"]))
        XCTAssertEqual(bothHits.map(\.id), [both.id])

        // Disjoint tags produce an empty intersection.
        let emptyHits = try await repo.query(AssetQuery(scope: .deskResident, tags: ["提示词", "不存在"]))
        XCTAssertTrue(emptyHits.isEmpty)

        // Paged discovery honors multi-tag intersection alongside kind filtering.
        let pagedReviewImages = try await repo.queryPage(
            AssetQuery(scope: .deskResident, kind: .image, tags: ["代码审查"])
        )
        XCTAssertEqual(pagedReviewImages.map(\.id), [onlyReview.id])
    }

    func testJadeTagCloudWeightTierBalancesUniformAndSkewedFrequencies() {
        // Equal counts collapse to balanced mid tier `1`.
        XCTAssertEqual(JadeTagCloud.weightTier(count: 1, minCount: 1, maxCount: 1), 1)
        XCTAssertEqual(JadeTagCloud.weightTier(count: 5, minCount: 5, maxCount: 5), 1)

        // Varying counts distribute cleanly across base (0), mid (1), and high (2).
        XCTAssertEqual(JadeTagCloud.weightTier(count: 1, minCount: 1, maxCount: 10), 0)
        XCTAssertEqual(JadeTagCloud.weightTier(count: 5, minCount: 1, maxCount: 10), 1)
        XCTAssertEqual(JadeTagCloud.weightTier(count: 10, minCount: 1, maxCount: 10), 2)
    }

    func testPreviewBodyTextExcludesAliasAndTagsWhileSearchableTextPreservesThem() {
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .inlineText("你现在是一名资深全栈开发工程师"),
            contentFingerprint: "preview-body-separation",
            customAlias: "提示词",
            tags: ["代码审查", "提示词"]
        )

        XCTAssertEqual(asset.previewBodyText, "你现在是一名资深全栈开发工程师")
        XCTAssertTrue(asset.defaultSearchableText.contains("提示词"))
        XCTAssertTrue(asset.defaultSearchableText.contains("代码审查"))
        XCTAssertTrue(asset.defaultSearchableText.contains("你现在是一名资深全栈开发工程师"))

        XCTAssertEqual(JadeAssetPreviewMetadataHeader.trimmedAlias("  提示词  "), "提示词")
        XCTAssertNil(JadeAssetPreviewMetadataHeader.trimmedAlias("   "))
        XCTAssertTrue(JadeAssetPreviewMetadataHeader.hasVisibleMetadata(alias: "提示词", tags: []))
        XCTAssertTrue(JadeAssetPreviewMetadataHeader.hasVisibleMetadata(alias: nil, tags: ["代码审查"]))
        XCTAssertFalse(JadeAssetPreviewMetadataHeader.hasVisibleMetadata(alias: " ", tags: []))
    }
}
