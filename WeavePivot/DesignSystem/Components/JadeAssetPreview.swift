#if DEBUG || WEAVE_DEV_UI
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public enum JadeAssetPreviewState: String, CaseIterable, Sendable {
    case ready, loading, noThumbnail, missingSource
}

public struct JadeAssetPreviewItem: Identifiable {
    public let id: String
    public var kind: AssetKind
    public var title: String
    public var detail: String
    public var image: Image?
    public var state: JadeAssetPreviewState

    public init(
        id: String,
        kind: AssetKind,
        title: String,
        detail: String,
        image: Image? = nil,
        state: JadeAssetPreviewState
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.image = image
        self.state = state
    }

    public func accessibilityName(masked: Bool, text: (String) -> String) -> String {
        if masked { return text("gallery.asset.preview.masked") }
        let description = state == .ready ? detail : text("gallery.asset.preview.\(state.rawValue)")
        return [title, description].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    public var icon: JadeIconName {
        switch kind {
        case .image: .image
        case .text: .text
        case .file: JadeIconName.forFileName(title)
        case .link: .link
        }
    }
}

private struct AssetPreviewFace: View {
    var item: JadeAssetPreviewItem
    var masked: Bool
    var compact: Bool
    let text: (String) -> String

    var body: some View {
        let radius: CGFloat = compact ? 8 : 13
        Group {
            if masked {
                VStack(spacing: 6) {
                    JadeGlyph(.mistVeil, size: compact ? 29 : 40, material: .celadonJade)
                    if !compact {
                        Text(verbatim: MistShieldMask.fixedPlaceholder)
                            .font(JadeTypography.code)
                            .foregroundStyle(JadePalette.secondaryInk)
                    }
                }
            } else if item.state == .ready, item.kind == .image, let image = item.image {
                GeometryReader { geometry in
                    image.resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .accessibilityHidden(true)
                }
            } else {
                VStack(spacing: 6) {
                    JadeGlyph(
                        statusIcon,
                        size: compact ? 30 : 40,
                        material: item.state == .missingSource ? .amberHoney : nil
                    )
                    if !compact {
                        Text(item.title)
                            .font(JadeTypography.control)
                            .foregroundStyle(JadePalette.ink)
                        Text(item.state == .ready ? item.detail : text("gallery.asset.preview.\(item.state.rawValue)"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }
                }
                .padding(compact ? 3 : 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            LinearGradient(
                colors: [JadePalette.pearl.opacity(0.95), JadePalette.celadonMist.opacity(0.88)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay {
            if !compact {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(JadePalette.deep.opacity(0.14), lineWidth: 0.9)
                    .allowsHitTesting(false)
            }
        }
        .contentShape([.interaction, .accessibility], Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.accessibilityName(masked: masked, text: text))
    }
    private var statusIcon: JadeIconName {
        switch item.state {
        case .loading: .clock
        case .missingSource: .missingFile
        case .ready, .noThumbnail: item.icon
        }
    }
}

public struct JadeAssetPreview: View {
    public var item: JadeAssetPreviewItem
    public var masked: Bool
    public let text: (String) -> String
    public var relocate: (() -> Void)? = nil
    @State private var hoveredID: String?
    @State private var peekID: String?
    private var hidden: Bool { masked && hoveredID != item.id && peekID != item.id }

    public init(
        item: JadeAssetPreviewItem,
        masked: Bool,
        text: @escaping (String) -> String,
        relocate: (() -> Void)? = nil
    ) {
        self.item = item
        self.masked = masked
        self.text = text
        self.relocate = relocate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AssetPreviewFace(item: item, masked: hidden, compact: false, text: text)
                .frame(height: 142)
                .onHover { hovering in hoveredID = hovering && masked ? item.id : nil }
                .accessibilityIdentifier("gallery.asset.preview.content")
            if item.state == .missingSource, !masked, let relocate {
                JadePill(text("component.asset.relocate"), icon: JadeIconName.locateFile, emphasis: .soft,
                         height: 30, action: relocate)
                    .accessibilityIdentifier("gallery.asset.preview.relocate")
            }
            if masked {
                JadePill(text("gallery.asset.preview.peek"), icon: JadeIconName.eye, height: 29) {
                    peekID = item.id
                }
                .accessibilityIdentifier("gallery.asset.preview.peek")
            }
        }
        .onChange(of: item.id) { clearPeek() }
        .onChange(of: masked) { clearPeek() }
        .onDisappear { clearPeek() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in clearPeek() }
        .task(id: peekID) {
            guard let id = peekID else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            if peekID == id { peekID = nil }
        }
    }

    private func clearPeek() { hoveredID = nil; peekID = nil }
}

public struct JadeAssetThumbnailStrip: View {
    public let items: [JadeAssetPreviewItem]
    @Binding public var selection: String
    public var masked: Bool
    public var onNeedPreview: (String) -> Void = { _ in }
    public let text: (String) -> String
    @FocusState private var focused: Bool

    public init(
        items: [JadeAssetPreviewItem],
        selection: Binding<String>,
        masked: Bool,
        onNeedPreview: @escaping (String) -> Void = { _ in },
        text: @escaping (String) -> String
    ) {
        self.items = items
        self._selection = selection
        self.masked = masked
        self.onNeedPreview = onNeedPreview
        self.text = text
    }

    public static func adjacent(to id: String, offset: Int, ids: [String]) -> String? {
        guard let current = ids.firstIndex(of: id) else { return ids.first }
        let next = current + offset
        return ids.indices.contains(next) ? ids[next] : nil
    }

    public var body: some View {
        let isStripFocused = focused
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(items) { item in
                        Button {
                            selection = item.id
                            focused = true
                        } label: {
                            AssetPreviewFace(item: item, masked: masked, compact: true, text: text)
                                .frame(width: 76, height: 53)
                                .overlay(alignment: .topTrailing) {
                                    if item.id == selection { JadeCheckBadge(selected: true, size: 16).padding(3) }
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(item.id == selection ? JadePalette.deep : JadePalette.divider.opacity(0.22),
                                                      lineWidth: item.id == selection ? 2 : 1)
                                }
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .accessibilityLabel(item.accessibilityName(masked: masked, text: text))
                        .accessibilityAddTraits(item.id == selection ? .isSelected : [])
                        .onAppear { if !masked { onNeedPreview(item.id) } }
                        .onChange(of: masked) { _, isMasked in if !isMasked { onNeedPreview(item.id) } }
                        .id(item.id)
                    }
                }
                .padding(4)
            }
            .focusable().focused($focused)
            .jadeFocusRing(isStripFocused, in: RoundedRectangle(cornerRadius: 10, style: .continuous), outset: 1)
            .onKeyPress(.leftArrow) { move(-1) }
            .onKeyPress(.rightArrow) { move(1) }
            .onChange(of: selection) { _, id in reader.scrollTo(id, anchor: .center) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(text("gallery.asset.scene.thumbnails"))
            .accessibilityIdentifier("gallery.asset.thumbnails.strip")
        }
        .frame(height: 64)
    }

    private func move(_ offset: Int) -> KeyPress.Result {
        if let next = Self.adjacent(to: selection, offset: offset, ids: items.map(\.id)) { selection = next }
        return .handled
    }
}
#endif
