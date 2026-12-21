import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public struct AssetTileModel: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: AssetKind
    public let title: String
    public let summary: String
    public let metadataText: String
    public let isExternalReference: Bool
    public let isMissingSource: Bool
    public let isPinned: Bool
    public let isSelected: Bool
    public let isDragSource: Bool
    public let mistEnabled: Bool

    public init(
        id: UUID,
        kind: AssetKind,
        title: String,
        summary: String,
        metadataText: String,
        isExternalReference: Bool = false,
        isMissingSource: Bool = false,
        isPinned: Bool = false,
        isSelected: Bool = false,
        isDragSource: Bool = false,
        mistEnabled: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.summary = summary
        self.metadataText = metadataText
        self.isExternalReference = isExternalReference
        self.isMissingSource = isMissingSource
        self.isPinned = isPinned
        self.isSelected = isSelected
        self.isDragSource = isDragSource
        self.mistEnabled = mistEnabled
    }

    public func visibleTitle(isPeeking: Bool) -> String {
        (mistEnabled && !isPeeking) ? MistShieldMask.fixedPlaceholder : title
    }

    public func visibleSummary(isPeeking: Bool) -> String {
        (mistEnabled && !isPeeking) ? MistShieldMask.maskedSummary(for: summary) : summary
    }

    public func visibleMetadata(isPeeking: Bool) -> String {
        (mistEnabled && !isPeeking) ? MistShieldMask.fixedPlaceholder : metadataText
    }

    public var jadeIcon: JadeIconName {
        switch kind {
        case .text: .text
        case .image: .image
        case .file: .document
        case .link: .link
        }
    }
}
