import AppKit
import SwiftUI

public enum ClipboardFilterChip: Hashable, Sendable {
    case all
    case kind(AssetKind)
    case pinned
}

/// Searches and previews clipboard records with unified 3-column Jade layout (`15.6% / .infinity / 26.4%`).
public struct ClipboardHubView: View {
    @Bindable var store: ClipboardStore
    let localize: (String) -> String
    private let onToggleMist: @MainActor (Bool) -> Void

    @State private var showingClearConfirm = false
    @State private var selectedAssetID: UUID?
    @State private var isInspectorPeeking = false
    @State private var copiedAssetID: UUID?
    @State private var isGrid = false
    @State private var isReversed = false
    @State private var previewSheetAsset: WeaveAsset?
    @FocusState private var isHistoryFocused: Bool

    public init(
        store: ClipboardStore,
        onToggleMist: (@MainActor (Bool) -> Void)? = nil,
        localize: @escaping (String) -> String
    ) {
        self.store = store
        self.onToggleMist = onToggleMist ?? { store.setMistEnabled($0) }
        self.localize = localize
    }

    private var displayedItems: [WeaveAsset] {
        isReversed ? Array(store.items.reversed()) : store.items
    }

    private var selectedAsset: WeaveAsset? {
        displayedItems.first { $0.id == selectedAssetID } ?? displayedItems.first
    }

    private var hasActiveFilter: Bool {
        store.pinnedOnly || store.selectedKind != nil ||
            !store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var kindRows: [(kind: AssetKind, icon: JadeIconName, title: String)] {
        [
            (.text, .text, localize("clipboard.filter.text")),
            (.image, .image, localize("clipboard.filter.image")),
            (.file, .files, localize("clipboard.filter.file")),
            (.link, .link, localize("clipboard.filter.link"))
        ]
    }

    private var dropdownFilterTitle: String {
        if store.pinnedOnly { return localize("clipboard.filter.pinned") }
        if let kind = store.selectedKind { return filterTitle(for: kind) }
        return localize("clipboard.filter.all")
    }

    public var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                libraryColumn
                    .frame(width: geometry.size.width * JadeLayout.leadingColumnRatio)
                    .frame(maxHeight: .infinity)
                historyColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                inspectorColumn
                    .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                    .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(JadePalette.ink)
        .onKeyPress(characters: CharacterSet(charactersIn: "123456789")) { press in
            guard press.modifiers.contains(.command),
                  let firstChar = press.characters.first,
                  let num = Int(String(firstChar)),
                  (1...9).contains(num) else {
                return .ignored
            }
            let idx = num - 1
            guard idx < displayedItems.count else { return .ignored }
            copy(displayedItems[idx])
            return .handled
        }
        .onChange(of: selectedAsset?.id, initial: true) { _, id in
            selectedAssetID = id
            isInspectorPeeking = false
            if let selectedAsset { store.ensureThumbnail(for: selectedAsset) }
        }
        .task(id: copiedAssetID) {
            guard copiedAssetID != nil else { return }
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled else { return }
            copiedAssetID = nil
        }
        .sheet(isPresented: $showingClearConfirm) {
            ConfirmSheet(
                model: ConfirmSheetModel(
                    title: localize("clipboard.clear.confirmTitle"),
                    scopeSummary: localize("clipboard.clear.confirmScope"),
                    externalFilesNotice: localize("component.confirm.externalSafe"),
                    confirmTitle: localize("clipboard.clear"),
                    cancelTitle: localize("component.action.cancel")
                ),
                onCancel: { showingClearConfirm = false },
                onConfirm: {
                    showingClearConfirm = false
                    Task { await store.clearClipboardHistory() }
                }
            )
            .padding(16)
        }
        .sheet(item: $previewSheetAsset) { asset in
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    JadeGlyph(icon(for: asset.kind), size: 32)
                    Text(filterTitle(for: asset.kind))
                        .font(JadeTypography.panelTitle)
                    Spacer()
                    JadePill(localize("component.action.confirm"), selected: true, height: 34) {
                        previewSheetAsset = nil
                    }
                    .keyboardShortcut(.defaultAction)
                }
                inspectorPreview(for: asset, height: 240, isMasked: store.mistEnabled)
            }
            .padding(22)
            .frame(width: 530)
            .foregroundStyle(JadePalette.ink)
        }
    }

    // MARK: - Leading Column (`15.6%`)

    private var libraryColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSegmentedControl(
                titles: [
                    "\(localize("clipboard.filter.all")) (\(store.totalClipboardCount))",
                    "\(localize("clipboard.filter.pinned")) (\(store.pinnedClipboardCount))"
                ],
                selection: Binding(
                    get: { store.pinnedOnly ? 1 : 0 },
                    set: { tab in
                        store.selectedKind = nil
                        store.pinnedOnly = (tab == 1)
                    }
                ),
                style: .gem,
                height: 36,
                fontSize: 13
            )

            VStack(spacing: 3) {
                ForEach(kindRows, id: \.kind) { row in
                    let isSelected = !store.pinnedOnly && store.selectedKind == row.kind
                    JadeSelectableRow(
                        row.title,
                        selected: isSelected,
                        height: 42,
                        radius: 12,
                        fontSize: 15.5,
                        horizontalPadding: 8,
                        spacing: 8
                    ) {
                        store.pinnedOnly = false
                        store.selectedKind = isSelected ? nil : row.kind
                    } leading: {
                        JadeIcon(
                            name: row.icon,
                            size: 23,
                            style: isSelected ? .relief : .duoJade,
                            useSemanticMaterial: true
                        )
                        .frame(width: 24)
                    } trailing: {
                        JadeBadge(
                            count: store.allCountsByKind[row.kind] ?? 0,
                            style: isSelected ? .selected : .subtle,
                            compact: true
                        )
                    }
                }
            }
            .padding(5)
            .jadeSurface(.inset, radius: 16)

            Spacer(minLength: 0)

            VStack(spacing: 8) {
                if store.isPaused {
                    JadePill(
                        localize("clipboard.resume"),
                        icon: .play,
                        selected: true,
                        height: 36,
                        fullWidth: true
                    ) {
                        store.resume()
                    }
                } else {
                    Menu {
                        Button(localize("clipboard.pause.15m")) { store.pause(duration: 15 * 60) }
                        Button(localize("clipboard.pause.1h")) { store.pause(duration: 60 * 60) }
                        Button(localize("clipboard.pause.untilResume")) { store.pause(duration: nil) }
                    } label: {
                        HStack(spacing: 7) {
                            JadeIcon(name: .clock, size: 19, style: .duoJade)
                            Text(localize("clipboard.pause"))
                                .font(JadeTypography.controlCompact)
                                .foregroundStyle(JadePalette.ink)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            JadeIcon(name: .chevronDown, size: 12, style: .engraved, monochromeColor: JadePalette.muted)
                        }
                        .padding(.horizontal, 11)
                        .frame(height: 36)
                        .background {
                            JadeStoneSurface(shape: Capsule(), material: .muttonFatWhite, elevation: 0.72)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                }

                JadePill(
                    localize("clipboard.clear"),
                    icon: .trash,
                    emphasis: .regular,
                    height: 36,
                    fullWidth: true
                ) {
                    showingClearConfirm = true
                }
                .disabled(store.totalClipboardCount == 0)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    // MARK: - Center Column (`.infinity`)

    private var historyColumn: some View {
        VStack(alignment: .leading, spacing: 9) {
            historyToolbar

            if store.isPaused {
                pausedBanner
            }

            if displayedItems.isEmpty {
                VStack(spacing: 10) {
                    JadeIcon(name: hasActiveFilter ? .search : .clipboard, size: 36, style: .relief)
                    Text(localize(hasActiveFilter ? "component.results.none" : "clipboard.empty.title"))
                        .font(JadeTypography.sectionHeader)
                        .foregroundStyle(JadePalette.secondaryInk)
                    Text(localize(hasActiveFilter ? "component.results.tryAnotherSearch" : "clipboard.empty.subtitle"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                historyList
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    private var historyToolbar: some View {
        HStack(spacing: 8) {
            JadeDropdown(
                label: localize("clipboard.filter.all"),
                value: Binding(
                    get: { dropdownFilterTitle },
                    set: { choice in
                        if choice == localize("clipboard.filter.all") {
                            store.pinnedOnly = false
                            store.selectedKind = nil
                        } else if choice == localize("clipboard.filter.pinned") {
                            store.selectedKind = nil
                            store.pinnedOnly = true
                        } else if let match = kindRows.first(where: { $0.title == choice }) {
                            store.pinnedOnly = false
                            store.selectedKind = match.kind
                        }
                    }
                ),
                options: [localize("clipboard.filter.all")] + kindRows.map(\.title) + [localize("clipboard.filter.pinned")],
                height: 38,
                radius: 19,
                fontSize: 15,
                fixedWidth: 132
            )

            Spacer(minLength: 0)

            JadeIconGroup {
                JadeIconButton(icon: .list, title: localize("desk.view.list"), selected: !isGrid, size: 35, standAlone: false) {
                    isGrid = false
                }
                JadeIconButton(icon: .grid, title: localize("desk.view.grid"), selected: isGrid, size: 35, standAlone: false) {
                    isGrid = true
                }
            }

            JadeIconButton(icon: .sortOrder, title: localize("desk.view.list"), selected: isReversed, size: 38) {
                isReversed.toggle()
            }

            JadeIconButton(
                icon: store.mistEnabled ? .shield : .eye,
                title: localize("island.action.mist"),
                selected: store.mistEnabled,
                size: 38
            ) {
                onToggleMist(!store.mistEnabled)
            }
        }
    }

    private var pausedBanner: some View {
        HStack(spacing: 10) {
            JadeIcon(name: .clock, size: 20, style: .relief, material: .amberHoney)
            Text(localize("clipboard.status.paused"))
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
            Spacer()
            JadePill(localize("clipboard.resume"), icon: .play, emphasis: .soft, height: 30, horizontalPadding: 11) {
                store.resume()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 13)
    }

    private var historyList: some View {
        let currentSelectedID = selectedAsset?.id
        return ScrollViewReader { proxy in
            ScrollView {
                if isGrid {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 8)], spacing: 8) {
                        ForEach(Array(displayedItems.enumerated()), id: \.element.id) { index, asset in
                            entryRow(for: asset, index: index, isSelected: asset.id == currentSelectedID)
                                .id(asset.id)
                                .onAppear { store.ensureThumbnail(for: asset) }
                        }
                    }
                    .padding(2)
                } else {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(displayedItems.enumerated()), id: \.element.id) { index, asset in
                            entryRow(for: asset, index: index, isSelected: asset.id == currentSelectedID)
                                .id(asset.id)
                                .onAppear { store.ensureThumbnail(for: asset) }
                        }
                    }
                    .padding(2)
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: selectedAssetID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .focusable()
        .focused($isHistoryFocused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { moveSelection(by: -1) }
        .onKeyPress(.downArrow) { moveSelection(by: 1) }
        .onKeyPress(.return) {
            guard let selectedAsset else { return .ignored }
            copy(selectedAsset)
            return .handled
        }
    }

    private func entryRow(for asset: WeaveAsset, index: Int, isSelected: Bool) -> some View {
        let hint = detectedHint(for: asset)
        let titleText = store.mistEnabled ? MistShieldMask.fixedPlaceholder : asset.defaultDisplayTitle
        let detailText = "\(filterTitle(for: asset.kind)) · \(ClipboardStore.formattedByteCount(asset.byteCount)) · \(ClipboardStore.relativeTimeLabel(for: asset.updatedAt))"

        return HStack(spacing: 6) {
            Button {
                selectedAssetID = asset.id
                isHistoryFocused = true
            } label: {
                HStack(spacing: 10) {
                    entryThumbnail(for: asset)
                    VStack(alignment: .leading, spacing: 3.5) {
                        HStack(spacing: 6) {
                            Text(titleText)
                                .font(JadeTypography.cardTitle)
                                .foregroundStyle(JadePalette.ink)
                                .lineLimit(1)
                            if index < 9 {
                                WeaveKeycapBadge("⌘\(index + 1)")
                            }
                        }
                        Text(detailText)
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .simultaneousGesture(TapGesture(count: 2).onEnded { copy(asset) })

            Button {
                Task { await store.togglePin(asset) }
            } label: {
                JadeIcon(
                    name: asset.isPinned ? .pinFilled : .pin,
                    size: 21,
                    style: asset.isPinned ? .relief : .duoJade,
                    material: asset.isPinned ? .cinnabarRed : nil
                )
                .frame(width: 32, height: 34)
            }
            .buttonStyle(JadePressableStyle(scale: 0.90))
            .accessibilityLabel(localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"))
        }
        .padding(.horizontal, 12)
        .frame(height: 76)
        .jadeSurface(.card, radius: 16, selected: isSelected)
        .jadeHoverTrigger()
        .contextMenu {
            Button {
                copy(asset)
            } label: {
                Label(localize("capture.action.copy"), systemImage: "document.on.document")
            }
            Button {
                Task { await store.promoteToDesk(asset) }
            } label: {
                Label(localize("capture.action.collect"), systemImage: "tray.and.arrow.down")
            }
            if let hint, !store.mistEnabled {
                Button(localize(hint.localizationKey)) {
                    performContextAction(hint)
                }
            }
            Button {
                Task { await store.togglePin(asset) }
            } label: {
                Label(localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"), systemImage: asset.isPinned ? "pin.slash" : "pin")
            }
            Button(role: .destructive) {
                Task { await store.remove(asset) }
            } label: {
                Label(localize("clipboard.action.delete"), systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func entryThumbnail(for asset: WeaveAsset) -> some View {
        if let thumb = store.thumbnails[asset.id] {
            if store.mistEnabled {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(JadePalette.recessedWell)
                    JadeIcon(name: .shield, size: 22, style: .relief)
                }
                .frame(width: 74, height: 52)
            } else {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 74, height: 52)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.65), lineWidth: 0.8) }
                    .accessibilityHidden(true)
            }
        } else {
            JadeGlyph(icon(for: asset.kind), size: 52)
        }
    }

    // MARK: - Right Inspector Column (`26.4%`)

    private var inspectorColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let asset = selectedAsset {
                let contextHint = detectedHint(for: asset)
                let isMasked = store.mistEnabled && !isInspectorPeeking
                let copied = copiedAssetID == asset.id

                HStack(spacing: 6) {
                    JadeGlyph(icon(for: asset.kind), size: 38)
                    Text(filterTitle(for: asset.kind))
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    Spacer(minLength: 4)
                    JadePill(
                        localize("detail.action.openWindow"),
                        icon: .openExternal,
                        height: 34,
                        horizontalPadding: 9
                    ) {
                        previewSheetAsset = asset
                    }
                }

                inspectorPreview(for: asset, height: 148, isMasked: isMasked)
                    .onHover { isInspectorPeeking = $0 }

                if let contextHint, !isMasked {
                    JadePill(localize(contextHint.localizationKey), icon: .regexSparkles, emphasis: .soft, height: 32, fullWidth: true) {
                        performContextAction(contextHint)
                    }
                }

                JadeSectionHeader(localize("detail.section.info"), showsRule: true)
                    .padding(.top, 2)

                VStack(spacing: 0) {
                    JadeDetailRow(title: localize("detail.field.type"), value: filterTitle(for: asset.kind), icon: "clipboard")
                    JadeDetailRow(title: localize("detail.field.size"), value: ClipboardStore.formattedByteCount(asset.byteCount), icon: "doc")
                    JadeDetailRow(title: localize("detail.field.time"), value: ClipboardStore.relativeTimeLabel(for: asset.updatedAt), icon: "clock")
                    JadeDetailRow(
                        title: localize("detail.field.source"),
                        value: (asset.sourceBundleID?.isEmpty == false ? asset.sourceBundleID! : localize("app.name")),
                        icon: "folder"
                    )
                }

                Spacer(minLength: 4)

                // Unified 5-tile carved jade inspector action dock
                HStack(spacing: 4) {
                    JadeCaptionAction(
                        icon: copied ? .check : .copy,
                        title: localize(copied ? "clipboard.copied" : "capture.action.copy"),
                        height: 52,
                        selected: copied
                    ) {
                        copy(asset)
                    }

                    JadeCaptionAction(
                        icon: asset.isPinned ? .pinFilled : .pin,
                        title: localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"),
                        height: 52,
                        selected: asset.isPinned
                    ) {
                        Task { await store.togglePin(asset) }
                    }

                    JadeCaptionAction(
                        icon: .download,
                        title: localize("capture.action.collect"),
                        height: 52
                    ) {
                        Task { await store.promoteToDesk(asset) }
                    }

                    JadeCaptionAction(
                        icon: .trash,
                        title: localize("clipboard.action.delete"),
                        height: 52
                    ) {
                        Task { await store.remove(asset) }
                    }

                    JadeCaptionAction(
                        icon: .eye,
                        title: localize("desk.action.preview"),
                        height: 52
                    ) {
                        previewSheetAsset = asset
                    }
                }
                .padding(4)
                .jadeSurface(.inset, radius: 13)
            } else {
                VStack(spacing: 10) {
                    JadeIcon(name: .clipboard, size: 36, style: .relief)
                    Text(localize("clipboard.empty.title"))
                        .font(JadeTypography.sectionHeader)
                        .foregroundStyle(JadePalette.muted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    @ViewBuilder
    private func inspectorPreview(for asset: WeaveAsset, height: CGFloat, isMasked: Bool) -> some View {
        let contextHint = detectedHint(for: asset)
        if let thumb = store.thumbnails[asset.id] {
            if isMasked {
                ZStack {
                    JadeIcon(name: .shield, size: 34, style: .relief)
                }
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .jadeSurface(.inset, radius: 13)
            } else {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.65), lineWidth: 0.9) }
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if case .hexColor(let rawHex, let rgba) = contextHint, !isMasked {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(rgba.swiftUIColor)
                                .frame(width: 26, height: 26)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.7), lineWidth: 1)
                                }
                            Text(rawHex)
                                .font(JadeTypography.code.weight(.semibold))
                                .foregroundStyle(JadePalette.ink)
                        }
                    }

                    Text(
                        isMasked
                            ? MistShieldMask.fixedPlaceholder
                            : (asset.defaultSearchableText.isEmpty ? asset.defaultDisplayTitle : asset.defaultSearchableText)
                    )
                    .font(asset.kind == .text ? JadeTypography.code : JadeTypography.body)
                    .foregroundStyle(JadePalette.ink)
                    .textSelection(.enabled)
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .jadeSurface(.inset, radius: 13)
        }
    }

    // MARK: - Helpers

    private func moveSelection(by offset: Int) -> KeyPress.Result {
        guard let selectedAsset, let index = displayedItems.firstIndex(where: { $0.id == selectedAsset.id }) else {
            return .ignored
        }
        let nextIndex = min(max(index + offset, 0), displayedItems.count - 1)
        selectedAssetID = displayedItems[nextIndex].id
        return .handled
    }

    private func copy(_ asset: WeaveAsset) {
        selectedAssetID = asset.id
        Task {
            if await store.copyBack(asset) { copiedAssetID = asset.id }
        }
    }

    private func performContextAction(_ hint: AssetContextHint) {
        switch hint {
        case .hexColor(_, let rgba):
            _ = store.copyText(AssetContextDetector.swiftUIColorSnippet(for: rgba))
        case .prettyJSON(let formatted):
            _ = store.copyText(formatted)
        case .webURL(let url):
            NSWorkspace.shared.open(url)
        }
    }

    private func detectedHint(for asset: WeaveAsset) -> AssetContextHint? {
        guard asset.kind == .text || asset.kind == .link,
              case .inlineText(let text) = asset.payloadLocation else {
            return nil
        }
        return AssetContextDetector.detect(in: text)
    }

    private func icon(for kind: AssetKind) -> JadeIconName {
        switch kind {
        case .text: .text
        case .image: .image
        case .file: .document
        case .link: .link
        }
    }

    private func filterTitle(for kind: AssetKind) -> String {
        switch kind {
        case .text: localize("clipboard.filter.text")
        case .image: localize("clipboard.filter.image")
        case .file: localize("clipboard.filter.file")
        case .link: localize("clipboard.filter.link")
        }
    }
}
