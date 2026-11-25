import Foundation
import SwiftUI

/// SIG-06 ("Celadon Mist Shield"): fixed-length privacy mask that never leaks character counts.
public enum MistShieldMask {
    public static let fixedPlaceholder = "••••  ••••  ••••"
    public static let fixedSlotCount = 12

    /// Always returns the exact same placeholder string regardless of `rawText` length or contents.
    public static func maskedSummary(for rawText: String) -> String {
        _ = rawText
        return fixedPlaceholder
    }
}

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

    public func visibleSummary(isPeeking: Bool) -> String {
        (mistEnabled && !isPeeking) ? MistShieldMask.maskedSummary(for: summary) : summary
    }

    public var systemIcon: WeaveSystemIcon {
        switch kind {
        case .text: .clipboardPaste
        case .image: .capturePreview
        case .file: .fileOpen
        case .link: .fileLink
        }
    }
}

/// Layer 2 unified asset card (`AssetTile`, DESIGN_SYSTEM.md section 8, item 4).
/// Strictly solid surface (`color.surface.card`), never glass-on-glass.
public struct AssetTile: View {
    private let model: AssetTileModel
    private let thumbnailImage: NSImage?
    private let missingBadgeText: String
    private let relocateTitle: String
    private let removeTitle: String
    private let onSelect: @MainActor () -> Void
    private let onTogglePin: @MainActor () -> Void
    private let onRelocateMissing: @MainActor () -> Void
    private let onRemove: @MainActor () -> Void

    @State private var isHovering = false

    public init(
        model: AssetTileModel,
        thumbnailImage: NSImage? = nil,
        missingBadgeText: String = "",
        relocateTitle: String = "",
        removeTitle: String = "",
        onSelect: @escaping @MainActor () -> Void = {},
        onTogglePin: @escaping @MainActor () -> Void = {},
        onRelocateMissing: @escaping @MainActor () -> Void = {},
        onRemove: @escaping @MainActor () -> Void = {}
    ) {
        self.model = model
        self.thumbnailImage = thumbnailImage
        self.missingBadgeText = missingBadgeText
        self.relocateTitle = relocateTitle
        self.removeTitle = removeTitle
        self.onSelect = onSelect
        self.onTogglePin = onTogglePin
        self.onRelocateMissing = onRelocateMissing
        self.onRemove = onRemove
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                WeaveIcons.system(model.systemIcon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)

                Text(model.title)
                    .font(WeaveTypography.cardTitle.font)
                    .foregroundStyle(WeaveColorToken.textPrimary.color)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if model.isPinned {
                    WeaveIcons.system(.clipboardPin)
                        .font(.system(size: 12))
                        .foregroundStyle(WeaveColorToken.jadeDeep.color)
                }

                if model.isSelected || isHovering {
                    Image(systemName: model.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15))
                        .foregroundStyle(
                            model.isSelected
                                ? WeaveColorToken.jadeDeep.color
                                : WeaveColorToken.textSecondary.color
                        )
                }
            }

            if let thumbnailImage {
                ZStack {
                    if model.mistEnabled && !isHovering {
                        RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
                            .fill(WeaveColorToken.surfacePanelSubtle.color)
                            .overlay(
                                WeaveIcons.system(.archiveEncrypted)
                                    .font(.system(size: 20, weight: .medium))
                                    .foregroundStyle(WeaveColorToken.jadeDeep.color.opacity(0.75))
                            )
                    } else {
                        Image(nsImage: thumbnailImage)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity, minHeight: 112, maxHeight: 112)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
                    }
                }
                .frame(height: 112)
            } else {
                Text(model.visibleSummary(isPeeking: isHovering))
                    .font(model.kind == .text ? WeaveTypography.codeSnippet.font : WeaveTypography.body.font)
                    .foregroundStyle(WeaveColorToken.textPrimary.color)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Text(model.metadataText)
                    .font(WeaveTypography.caption.monospacedDigitFont)
                    .foregroundStyle(WeaveColorToken.textSecondary.color)
                    .lineLimit(1)
                Spacer()
                if model.isMissingSource && !missingBadgeText.isEmpty {
                    StatusBadge(kind: .missingSource, text: missingBadgeText)
                }
            }

            if model.isMissingSource && !relocateTitle.isEmpty {
                HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    JadeButton(relocateTitle, systemIcon: .fileFolder, variant: .secondary, action: onRelocateMissing)
                    if !removeTitle.isEmpty {
                        JadeButton(removeTitle, systemIcon: .clipboardClear, variant: .quiet, action: onRemove)
                    }
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .weaveSolidCard(radius: .md, selected: model.isSelected)
        .overlay {
            if model.isMissingSource {
                RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.md.value), style: .continuous)
                    .strokeBorder(
                        WeaveColorToken.stateWarning.color,
                        style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                    )
            }
        }
        .opacity(model.isDragSource ? 0.65 : (model.isMissingSource ? 0.92 : 1.0))
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button(action: onTogglePin) {
                Label("Pin", systemImage: WeaveSystemIcon.clipboardPin.preferredSymbolName)
            }
            if model.isMissingSource && !relocateTitle.isEmpty {
                Button(relocateTitle, action: onRelocateMissing)
            }
            if !removeTitle.isEmpty {
                Button(role: .destructive, action: onRemove) {
                    Label(removeTitle, systemImage: WeaveSystemIcon.clipboardClear.preferredSymbolName)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(model.isSelected ? .isSelected : [])
    }
}

public struct ClipRowModel: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: AssetKind
    public let summary: String
    public let relativeTimeText: String
    public let sizeText: String
    public let isPinned: Bool
    public let mistEnabled: Bool

    public init(
        id: UUID,
        kind: AssetKind,
        summary: String,
        relativeTimeText: String,
        sizeText: String,
        isPinned: Bool = false,
        mistEnabled: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.summary = summary
        self.relativeTimeText = relativeTimeText
        self.sizeText = sizeText
        self.isPinned = isPinned
        self.mistEnabled = mistEnabled
    }

    public func visibleSummary(isPeeking: Bool) -> String {
        (mistEnabled && !isPeeking) ? MistShieldMask.maskedSummary(for: summary) : summary
    }
}

/// Layer 2 high-readability clipboard row (`ClipRow`, DESIGN_SYSTEM.md section 8, item 5).
public struct ClipRow: View {
    private let model: ClipRowModel
    private let thumbnailImage: NSImage?
    private let isSelected: Bool
    private let shortcutHint: String?
    private let contextActionTitle: String?
    private let contextColorHex: UInt32?
    private let onContextAction: (@MainActor () -> Void)?
    private let onCopy: @MainActor () -> Void
    private let onTogglePin: @MainActor () -> Void
    private let onSendToDesk: @MainActor () -> Void
    private let onDelete: @MainActor () -> Void

    @State private var isHovering = false

    public init(
        model: ClipRowModel,
        thumbnailImage: NSImage? = nil,
        isSelected: Bool = false,
        shortcutHint: String? = nil,
        contextActionTitle: String? = nil,
        contextColorHex: UInt32? = nil,
        onContextAction: (@MainActor () -> Void)? = nil,
        onCopy: @escaping @MainActor () -> Void = {},
        onTogglePin: @escaping @MainActor () -> Void = {},
        onSendToDesk: @escaping @MainActor () -> Void = {},
        onDelete: @escaping @MainActor () -> Void = {}
    ) {
        self.model = model
        self.thumbnailImage = thumbnailImage
        self.isSelected = isSelected
        self.shortcutHint = shortcutHint
        self.contextActionTitle = contextActionTitle
        self.contextColorHex = contextColorHex
        self.onContextAction = onContextAction
        self.onCopy = onCopy
        self.onTogglePin = onTogglePin
        self.onSendToDesk = onSendToDesk
        self.onDelete = onDelete
    }

    public var body: some View {
        HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            if let thumbnailImage {
                Group {
                    if model.mistEnabled && !isHovering {
                        RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.xs.value), style: .continuous)
                            .fill(WeaveColorToken.surfacePanelSubtle.color)
                            .overlay(
                                WeaveIcons.system(.archiveEncrypted)
                                    .font(.system(size: 12))
                                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                            )
                    } else {
                        Image(nsImage: thumbnailImage)
                            .resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.xs.value), style: .continuous))
                    }
                }
                .frame(width: 34, height: 34)
            } else if let contextColorHex, !(model.mistEnabled && !isHovering) {
                Circle()
                    .fill(Color(
                        red: Double((contextColorHex >> 16) & 0xFF) / 255.0,
                        green: Double((contextColorHex >> 8) & 0xFF) / 255.0,
                        blue: Double(contextColorHex & 0xFF) / 255.0
                    ))
                    .frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(WeaveColorToken.borderSoft.color, lineWidth: 1))
                    .frame(width: 24, height: 24)
            } else {
                WeaveIcons.system(iconForKind)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                    .frame(width: 24, height: 24)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(model.visibleSummary(isPeeking: isHovering))
                    .font(WeaveTypography.body.font)
                    .foregroundStyle(WeaveColorToken.textPrimary.color)
                    .lineLimit(2)

                HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    Text(model.relativeTimeText)
                    Text("·")
                    Text(model.sizeText)
                    if let shortcutHint {
                        Text("·")
                        Text(shortcutHint)
                            .foregroundStyle(WeaveColorToken.jadeDeep.color)
                    }
                }
                .font(WeaveTypography.caption.monospacedDigitFont)
                .foregroundStyle(WeaveColorToken.textSecondary.color)
            }

            Spacer(minLength: 8)

            if let contextActionTitle, let onContextAction, !(model.mistEnabled && !isHovering) {
                JadeButton(contextActionTitle, variant: .quiet, action: onContextAction)
            }

            if isHovering || model.isPinned {
                HStack(spacing: CGFloat(WeaveSpacing.xxs.rawValue)) {
                    if isHovering {
                        iconAction(.clipboardCopy, action: onCopy)
                        iconAction(.fileImport, action: onSendToDesk)
                    }
                    if model.isPinned || isHovering {
                        iconAction(.clipboardPin, action: onTogglePin)
                    }
                    if isHovering {
                        iconAction(.clipboardClear, action: onDelete)
                    }
                }
            }
        }
        .padding(.horizontal, CGFloat(WeaveSpacing.sm.rawValue))
        .padding(.vertical, CGFloat(WeaveSpacing.xs.rawValue))
        .weaveSolidCard(radius: .sm, selected: isSelected)
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onCopy)
        .contextMenu {
            Button(action: onCopy) {
                Label("Copy", systemImage: WeaveSystemIcon.clipboardCopy.preferredSymbolName)
            }
            Button(action: onTogglePin) {
                Label("Pin", systemImage: WeaveSystemIcon.clipboardPin.preferredSymbolName)
            }
            Button(action: onSendToDesk) {
                Label("Send to Desk", systemImage: WeaveFeatureIcon.quickCollect.fallbackSystemName)
            }
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: WeaveSystemIcon.clipboardClear.preferredSymbolName)
            }
        }
    }

    private var iconForKind: WeaveSystemIcon {
        switch model.kind {
        case .text: .clipboardPaste
        case .image: .capturePreview
        case .file: .fileOpen
        case .link: .fileLink
        }
    }

    private func iconAction(_ icon: WeaveSystemIcon, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            WeaveIcons.system(icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(WeaveColorToken.jadeDeep.color)
                .frame(minWidth: 28, minHeight: 28)
        }
        .buttonStyle(.plain)
    }
}
