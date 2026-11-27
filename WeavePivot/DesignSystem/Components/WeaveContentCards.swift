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

/// Layer 2 unified asset card (`PROTO-DESK-01`):
/// Spacious visual-first card layouts by content kind with crisp solid surfaces,
/// vibrant `#67D0B1` selection checkmark, 1px neutral image hairlines, and hover quick actions.
public struct AssetTile: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let model: AssetTileModel
    private let thumbnailImage: NSImage?
    private let fileIcon: NSImage?
    private let fileExtensionBadge: String?
    private let missingBadgeText: String
    private let relocateTitle: String
    private let removeTitle: String
    private let onSelect: @MainActor () -> Void
    private let onTogglePin: @MainActor () -> Void
    private let onRelocateMissing: @MainActor () -> Void
    private let onRemove: @MainActor () -> Void
    private let onCopy: (@MainActor () -> Void)?
    private let onQuickLook: (@MainActor () -> Void)?

    @State private var isHovering = false
    @State private var showCopiedCheck = false

    public init(
        model: AssetTileModel,
        thumbnailImage: NSImage? = nil,
        fileIcon: NSImage? = nil,
        fileExtensionBadge: String? = nil,
        missingBadgeText: String = "",
        relocateTitle: String = "",
        removeTitle: String = "",
        onSelect: @escaping @MainActor () -> Void = {},
        onTogglePin: @escaping @MainActor () -> Void = {},
        onRelocateMissing: @escaping @MainActor () -> Void = {},
        onRemove: @escaping @MainActor () -> Void = {},
        onCopy: (@MainActor () -> Void)? = nil,
        onQuickLook: (@MainActor () -> Void)? = nil
    ) {
        self.model = model
        self.thumbnailImage = thumbnailImage
        self.fileIcon = fileIcon
        self.fileExtensionBadge = fileExtensionBadge
        self.missingBadgeText = missingBadgeText
        self.relocateTitle = relocateTitle
        self.removeTitle = removeTitle
        self.onSelect = onSelect
        self.onTogglePin = onTogglePin
        self.onRelocateMissing = onRelocateMissing
        self.onRemove = onRemove
        self.onCopy = onCopy
        self.onQuickLook = onQuickLook
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            if model.isMissingSource {
                missingSourceBody
            } else if let thumbnailImage {
                imageCardBody(thumbnailImage)
            } else {
                structuredCardBody
            }
        }
        .padding(14)
        .weaveSolidCard(radius: .md, selected: model.isSelected, isHovered: isHovering)
        .overlay {
            if model.isMissingSource {
                RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.md.value), style: .continuous)
                    .strokeBorder(
                        WeaveColorToken.stateWarning.color,
                        style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                    )
            }
        }
        .offset(y: (isHovering && !reduceMotion) ? -2 : 0)
        .opacity(model.isDragSource ? 0.65 : (model.isMissingSource ? 0.94 : 1.0))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovering)
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2) {
            if let onQuickLook {
                onQuickLook()
            } else {
                onSelect()
            }
        }
        .onTapGesture(perform: onSelect)
        .contextMenu {
            if let onCopy {
                Button(action: triggerCopyFeedback(onCopy)) {
                    Label("Copy", systemImage: WeaveSystemIcon.clipboardCopy.preferredSymbolName)
                }
            }
            if let onQuickLook {
                Button(action: onQuickLook) {
                    Label("Quick Look", systemImage: WeaveSystemIcon.capturePreview.preferredSymbolName)
                }
            }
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

    // MARK: - Image Hero Card (`PROTO-DESK-01`)

    private func imageCardBody(_ image: NSImage) -> some View {
        let imageOutline = colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.10)
        return VStack(alignment: .leading, spacing: 10) {
            ZStack {
                if model.mistEnabled && !isHovering {
                    RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
                        .fill(WeaveColorToken.surfacePanelSubtle.color)
                        .overlay(
                            WeaveIcons.system(.archiveEncrypted)
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(Color.secondary)
                        )
                } else {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 150)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
                                .inset(by: 0.5)
                                .strokeBorder(imageOutline, lineWidth: 1)
                        )
                }
            }
            .frame(height: 150)
            .overlay(alignment: .topLeading) {
                Text(model.isExternalReference ? "0B" : "IMG")
                    .font(WeaveTypography.compactLabel.monospacedDigitFont.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.95))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.54), in: Capsule())
                    .padding(8)
            }
            .overlay(alignment: .topTrailing) {
                selectionCircle
                    .padding(8)
            }
            .overlay(alignment: .bottomTrailing) {
                if isHovering {
                    hoverQuickActions
                        .padding(8)
                }
            }

            HStack(spacing: 6) {
                Text(model.title)
                    .font(WeaveTypography.body.font.weight(.medium))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if model.isPinned {
                    WeaveIcons.system(.clipboardPin)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.secondary)
                }
            }

            Text(model.metadataText)
                .font(WeaveTypography.caption.monospacedDigitFont)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
        }
    }

    // MARK: - Text / File / Link Card

    private var structuredCardBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                kindBadgePill
                Spacer(minLength: 4)
                if model.isPinned {
                    WeaveIcons.system(.clipboardPin)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.secondary)
                }
                selectionCircle
            }

            ZStack(alignment: .bottomTrailing) {
                if model.kind == .file {
                    fileWell
                } else if model.kind == .link {
                    linkWell
                } else {
                    textWell
                }

                if isHovering {
                    hoverQuickActions
                        .padding(8)
                }
            }

            HStack {
                Text(model.metadataText)
                    .font(WeaveTypography.caption.monospacedDigitFont)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                Spacer()
            }
        }
    }

    private var fileWell: some View {
        HStack(spacing: 12) {
            if let fileIcon {
                Image(nsImage: fileIcon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 40, height: 40)
            } else {
                Text(resolvedExtensionBadge ?? "FILE")
                    .font(WeaveTypography.compactLabel.monospacedDigitFont.weight(.semibold))
                    .foregroundStyle(Color.secondary)
                    .frame(width: 42, height: 42)
                    .background(Color.primary.opacity(0.06), in: BegoniaWindowShape())
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(model.title)
                    .font(WeaveTypography.body.font.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Text(model.visibleSummary(isPeeking: isHovering))
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
        .background(WeaveColorToken.surfacePanelSubtle.color.opacity(0.65), in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
    }

    private var linkWell: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.title)
                .font(WeaveTypography.body.font.weight(.semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(2)
            Text(model.visibleSummary(isPeeking: isHovering))
                .font(WeaveTypography.caption.font)
                .foregroundStyle(Color.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
        .background(WeaveColorToken.surfacePanelSubtle.color.opacity(0.65), in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
    }

    private var textWell: some View {
        HStack(alignment: .top, spacing: 10) {
            if let swatch = detectedColorSwatch {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(swatch)
                    .frame(width: 24, height: 76)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.12), lineWidth: 1)
                    )
            }
            Text(model.visibleSummary(isPeeking: isHovering))
                .font(WeaveTypography.codeSnippet.font)
                .foregroundStyle(Color.primary)
                .lineLimit(5)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
        .background(WeaveColorToken.surfacePanelSubtle.color.opacity(0.65), in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
    }

    private var missingSourceBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if !missingBadgeText.isEmpty {
                    StatusBadge(kind: .missingSource, text: missingBadgeText)
                }
                Spacer()
                selectionCircle
            }

            Text(model.title)
                .font(WeaveTypography.cardTitle.font.weight(.semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(2)

            Text(model.metadataText)
                .font(WeaveTypography.caption.monospacedDigitFont)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)

            Spacer(minLength: 8)

            if !relocateTitle.isEmpty {
                HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    JadeButton(relocateTitle, systemIcon: .fileFolder, variant: .secondary, action: onRelocateMissing)
                    if !removeTitle.isEmpty {
                        JadeButton(removeTitle, systemIcon: .clipboardClear, variant: .quiet, action: onRemove)
                    }
                }
            }
        }
        .frame(minHeight: 162, alignment: .topLeading)
    }

    private var kindBadgePill: some View {
        let labelText: String = switch model.kind {
        case .text: "Text"
        case .file: resolvedExtensionBadge ?? "File"
        case .link: "Link"
        case .image: "Image"
        }
        return HStack(spacing: 4) {
            WeaveIcons.system(model.systemIcon)
                .font(.system(size: 10.5, weight: .medium))
            Text(labelText)
                .font(WeaveTypography.compactLabel.monospacedDigitFont)
        }
        .foregroundStyle(Color.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(0.05), in: Capsule())
    }

    @ViewBuilder
    private var selectionCircle: some View {
        if model.isSelected {
            Image(systemName: "checkmark")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(Color(red: 11.0 / 255.0, green: 34.0 / 255.0, blue: 28.0 / 255.0))
                .frame(width: 22, height: 22)
                .background(WeaveColorToken.jadePrimary.color, in: Circle())
        } else if isHovering {
            Circle()
                .fill(WeaveColorToken.surfaceCard.color.opacity(0.85))
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(WeaveColorToken.borderSoft.color, lineWidth: 1.5))
        }
    }

    @ViewBuilder
    private var hoverQuickActions: some View {
        if onCopy != nil || onQuickLook != nil {
            HStack(spacing: 4) {
                if let onQuickLook {
                    Button(action: onQuickLook) {
                        WeaveIcons.system(.capturePreview)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .frame(width: 26, height: 26)
                            .background(WeaveColorToken.surfaceCard.color.opacity(0.94), in: Circle())
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                }
                if let onCopy {
                    Button(action: triggerCopyFeedback(onCopy)) {
                        WeaveIcons.system(showCopiedCheck ? .flowSuccess : .clipboardCopy)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(showCopiedCheck ? WeaveColorToken.stateSuccess.color : Color.primary)
                            .frame(width: 26, height: 26)
                            .background(WeaveColorToken.surfaceCard.color.opacity(0.94), in: Circle())
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                }
            }
            .shadow(color: Color.black.opacity(0.16), radius: 5, y: 2)
        }
    }

    private var resolvedExtensionBadge: String? {
        if let fileExtensionBadge, !fileExtensionBadge.isEmpty {
            return fileExtensionBadge.uppercased()
        }
        let ext = (model.title as NSString).pathExtension
        return ext.isEmpty ? nil : ext.uppercased()
    }

    private var detectedColorSwatch: Color? {
        guard model.kind == .text, !model.mistEnabled || isHovering,
              case .hexColor(_, let rgba) = AssetContextDetector.detect(in: model.summary) else {
            return nil
        }
        return rgba.swiftUIColor
    }

    private func triggerCopyFeedback(_ action: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        {
            action()
            showCopiedCheck = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.9))
                showCopiedCheck = false
            }
        }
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

/// Layer 2 high-readability clipboard row (`PROTO-CLIP-01`).
public struct ClipRow: View {
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isFocused: Bool

    private let model: ClipRowModel
    private let thumbnailImage: NSImage?
    private let isSelected: Bool
    private let shortcutHint: String?
    private let contextActionTitle: String?
    private let contextColorHex: UInt32?
    private let onContextAction: (@MainActor () -> Void)?
    private let onSelect: (@MainActor () -> Void)?
    private let onCopy: @MainActor () -> Void
    private let onTogglePin: @MainActor () -> Void
    private let onSendToDesk: @MainActor () -> Void
    private let onDelete: @MainActor () -> Void
    private let localize: (String) -> String

    @State private var isHovering = false

    public init(
        model: ClipRowModel,
        thumbnailImage: NSImage? = nil,
        isSelected: Bool = false,
        shortcutHint: String? = nil,
        contextActionTitle: String? = nil,
        contextColorHex: UInt32? = nil,
        onContextAction: (@MainActor () -> Void)? = nil,
        onSelect: (@MainActor () -> Void)? = nil,
        onCopy: @escaping @MainActor () -> Void = {},
        onTogglePin: @escaping @MainActor () -> Void = {},
        onSendToDesk: @escaping @MainActor () -> Void = {},
        onDelete: @escaping @MainActor () -> Void = {},
        localize: @escaping (String) -> String = {
            Bundle.main.localizedString(forKey: $0, value: nil, table: nil)
        }
    ) {
        self.model = model
        self.thumbnailImage = thumbnailImage
        self.isSelected = isSelected
        self.shortcutHint = shortcutHint
        self.contextActionTitle = contextActionTitle
        self.contextColorHex = contextColorHex
        self.onContextAction = onContextAction
        self.onSelect = onSelect
        self.onCopy = onCopy
        self.onTogglePin = onTogglePin
        self.onSendToDesk = onSendToDesk
        self.onDelete = onDelete
        self.localize = localize
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
        Button {
            if let onSelect {
                onSelect()
            } else {
                onCopy()
            }
        } label: {
            rowContent
                .background {
                    if isSelected {
                        shape.fill(WeaveColorToken.jadePrimary.color.opacity(colorScheme == .dark ? 0.18 : 0.13))
                    } else if isHovering {
                        shape.fill(Color.primary.opacity(0.045))
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .overlay {
            if isFocused {
                shape.strokeBorder(WeaveColorToken.borderJadeFocus.color, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { isHovering = $0 }
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            if onSelect != nil { onCopy() }
        })
        .contextMenu {
            Button(action: onCopy) {
                Label(localize("capture.action.copy"), systemImage: WeaveSystemIcon.clipboardCopy.preferredSymbolName)
            }
            Button(action: onTogglePin) {
                Label(
                    localize(model.isPinned ? "component.asset.unpin" : "component.asset.pin"),
                    systemImage: WeaveSystemIcon.clipboardPin.preferredSymbolName
                )
            }
            Button(action: onSendToDesk) {
                Label(localize("capture.action.collect"), systemImage: WeaveFeatureIcon.quickCollect.fallbackSystemName)
            }
            if let contextActionTitle, let onContextAction, !model.mistEnabled || isHovering {
                Button(contextActionTitle, action: onContextAction)
            }
            Button(role: .destructive, action: onDelete) {
                Label(localize("clipboard.action.delete"), systemImage: WeaveSystemIcon.clipboardClear.preferredSymbolName)
            }
        }
    }

    private var rowContent: some View {
        let imageOutline = colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.10)
        let thumbnailSize: CGFloat = 36
        let thumbnailShape = RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.xs.value), style: .continuous)
        return HStack(spacing: 10) {
            if let thumbnailImage {
                Group {
                    if model.mistEnabled && !isHovering {
                        thumbnailShape
                            .fill(WeaveColorToken.surfacePanelSubtle.color)
                            .overlay(
                                WeaveIcons.system(.archiveEncrypted)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color.secondary)
                            )
                    } else {
                        Image(nsImage: thumbnailImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: thumbnailSize, height: thumbnailSize)
                            .clipped()
                    }
                }
                .frame(width: thumbnailSize, height: thumbnailSize)
                .clipShape(thumbnailShape)
                .overlay(thumbnailShape.strokeBorder(imageOutline, lineWidth: 1))
            } else if let contextColorHex, !(model.mistEnabled && !isHovering) {
                Circle()
                    .fill(Color(
                        red: Double((contextColorHex >> 16) & 0xFF) / 255.0,
                        green: Double((contextColorHex >> 8) & 0xFF) / 255.0,
                        blue: Double(contextColorHex & 0xFF) / 255.0
                    ))
                    .frame(width: 20, height: 20)
                    .overlay(Circle().strokeBorder(imageOutline, lineWidth: 1))
                    .frame(width: 28, height: 28)
            } else {
                WeaveIcons.system(iconForKind)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.secondary)
                    .frame(width: 30, height: 30)
                    .background(Color.primary.opacity(0.05), in: BegoniaWindowShape())
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(model.visibleSummary(isPeeking: isHovering))
                    .font(WeaveTypography.body.font)
                    .foregroundStyle(Color.primary)
                    .lineLimit(2)

                HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    Text(model.relativeTimeText)
                    if model.kind != .text {
                        Text("·")
                        Text(model.sizeText)
                    }
                    if model.isPinned {
                        WeaveIcons.system(.clipboardPin)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.secondary)
                            .accessibilityLabel(localize("clipboard.filter.pinned"))
                    }
                }
                .font(WeaveTypography.caption.monospacedDigitFont)
                .foregroundStyle(Color.secondary)
            }

            Spacer(minLength: 4)
            if let shortcutHint {
                WeaveKeycapBadge(shortcutHint)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var iconForKind: WeaveSystemIcon {
        switch model.kind {
        case .text: .clipboardPaste
        case .image: .capturePreview
        case .file: .fileOpen
        case .link: .fileLink
        }
    }

}
