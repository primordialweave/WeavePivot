import SwiftUI

private enum DeskSampleKind: String, CaseIterable {
    case all = "全部内容", image = "图片", text = "文本", file = "文件"
}

private struct DeskSample: Identifiable {
    enum Preview {
        case landscape(Int, blossoms: Bool)
        case archive
        case code
        case link
        case video
    }

    let id: Int
    let title: String
    let detail: String
    let sizeText: String
    let specText: String
    let timeText: String
    let sourceText: String
    let isToday: Bool
    let kind: DeskSampleKind
    let typeHeading: String
    let icon: JadeIconName
    let preview: Preview

    static let examples: [Self] = [
        .init(
            id: 0,
            title: "晨曦 · 山水 05.png",
            detail: "图片 · 5180 × 2925 · 5.4 MB · 今天 16:42",
            sizeText: "5.4 MB",
            specText: "5180 × 2925",
            timeText: "今天 16:42",
            sourceText: "织枢截图",
            isToday: true,
            kind: .image,
            typeHeading: "图片素材",
            icon: .image,
            preview: .landscape(4, blossoms: false)
        ),
        .init(
            id: 1,
            title: "素材合集.zip",
            detail: "压缩包 · 42.7 MB · 今天 15:27",
            sizeText: "42.7 MB",
            specText: "24 个文件",
            timeText: "今天 15:27",
            sourceText: "访达",
            isToday: true,
            kind: .file,
            typeHeading: "压缩包素材",
            icon: .archive,
            preview: .archive
        ),
        .init(
            id: 2,
            title: "func weave() { return \"WeavePivot\" }",
            detail: "代码 · Swift · 156 B · 今天 14:09",
            sizeText: "156 B",
            specText: "Swift · 3 行",
            timeText: "今天 14:09",
            sourceText: "Xcode",
            isToday: true,
            kind: .text,
            typeHeading: "代码片段",
            icon: .code,
            preview: .code
        ),
        .init(
            id: 3,
            title: "春日亭台.png",
            detail: "图片 · 3840 × 2160 · 3.9 MB · 今天 11:36",
            sizeText: "3.9 MB",
            specText: "3840 × 2160",
            timeText: "今天 11:36",
            sourceText: "织台拖入",
            isToday: true,
            kind: .image,
            typeHeading: "图片素材",
            icon: .image,
            preview: .landscape(9, blossoms: true)
        ),
        .init(
            id: 4,
            title: "https://pw.studio",
            detail: "链接 · 原初织界官网 · 昨天 22:18",
            sizeText: "17 B",
            specText: "HTTPS 链接",
            timeText: "昨天 22:18",
            sourceText: "Safari",
            isToday: false,
            kind: .text,
            typeHeading: "网页链接",
            icon: .link,
            preview: .link
        ),
        .init(
            id: 5,
            title: "青玉山水.mp4",
            detail: "视频 · 1920 × 1080 · 128.6 MB · 昨天 19:05",
            sizeText: "128.6 MB",
            specText: "1920 × 1080 · 02:36",
            timeText: "昨天 19:05",
            sourceText: "屏幕录制",
            isToday: false,
            kind: .file,
            typeHeading: "视频素材",
            icon: .video,
            preview: .video
        )
    ]
}

struct JadeDeskPage: View {
    @State private var filter: DeskSampleKind = .all
    @State private var activeID: Int = 0
    @State private var selected: Set<Int> = [0, 3, 4]
    @State private var favorites: Set<Int> = [0, 3]
    @State private var pinned: Set<Int> = []
    @State private var deleted: Set<Int> = []
    @State private var isGrid = false
    @State private var reversed = false
    @State private var copiedID: Int?
    @State private var showsPreview = false
    @State private var showingListMenu = false
    @State private var showingBatchMenu = false
    @State private var recentAction: String?

    let query: String

    private var visible: [DeskSample] {
        let items = DeskSample.examples.filter { item in
            guard !deleted.contains(item.id) else { return false }
            let matchesKind = filter == .all || item.kind == filter
            let matchesQuery = query.isEmpty
                || item.title.localizedCaseInsensitiveContains(query)
                || item.detail.localizedCaseInsensitiveContains(query)
                || item.typeHeading.localizedCaseInsensitiveContains(query)
            return matchesKind && matchesQuery
        }
        return reversed ? Array(items.reversed()) : items
    }

    private var activeAsset: DeskSample? {
        visible.first { $0.id == activeID } ?? visible.first
    }

    private var selectedVisibleCount: Int {
        visible.filter { selected.contains($0.id) }.count
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 10) {
                HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                    showcaseCard
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    detailCard
                        .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                        .frame(maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                batchBar
            }
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 2)
        .foregroundStyle(JadePalette.ink)
        .sheet(isPresented: $showsPreview) {
            if let asset = activeAsset {
                VStack(alignment: .trailing, spacing: 14) {
                    HStack {
                        JadeGlyph(asset.icon, size: 30)
                        Text(asset.title).font(JadeTypography.panelTitle).lineLimit(1)
                        Spacer(minLength: 8)
                        JadePill("关闭", selected: true) { showsPreview = false }
                            .keyboardShortcut(.defaultAction)
                    }
                    previewSurface(asset, height: 240)
                }
                .padding(24)
                .frame(width: 540)
            }
        }
    }

    // MARK: - Left Card: Showcase (Clipboard History Card Style)

    private var showcaseCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            showcaseToolbar

            if visible.isEmpty {
                VStack(spacing: 8) {
                    JadeIcon(name: .search, size: 32, style: .relief)
                    Text("没有匹配的素材")
                        .font(JadeTypography.sectionHeader)
                        .foregroundStyle(JadePalette.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    if isGrid {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                            ForEach(visible) { asset in
                                showcaseGridTile(asset)
                            }
                        }
                        .padding(2)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            let today = visible.filter(\.isToday)
                            let yesterday = visible.filter { !$0.isToday }
                            if !today.isEmpty {
                                JadeSectionHeader(filter == .all && query.isEmpty ? "今天（\(today.count)）" : "今天")
                                    .padding(.leading, 3)
                                ForEach(today) { asset in
                                    showcaseRow(asset)
                                }
                            }
                            if !yesterday.isEmpty {
                                JadeSectionHeader(filter == .all && query.isEmpty ? "昨天（\(yesterday.count)）" : "昨天")
                                    .padding(.leading, 3)
                                    .padding(.top, today.isEmpty ? 0 : 8)
                                ForEach(yesterday) { asset in
                                    showcaseRow(asset)
                                }
                            }
                        }
                        .padding(2)
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    private var showcaseToolbar: some View {
        HStack(spacing: 9) {
            JadeDropdown(
                label: "筛选素材类型",
                value: Binding(
                    get: { filter.rawValue },
                    set: { newValue in
                        filter = DeskSampleKind(rawValue: newValue) ?? .all
                    }
                ),
                options: DeskSampleKind.allCases.map(\.rawValue),
                height: 38,
                radius: 19,
                fontSize: 15.5,
                fixedWidth: 136
            )

            Spacer(minLength: 0)

            JadeIconGroup {
                JadeIconButton(symbol: "list.bullet", title: "列表", selected: !isGrid, size: 35, standAlone: false) {
                    isGrid = false
                }
                JadeIconButton(symbol: "square.grid.2x2", title: "网格", selected: isGrid, size: 35, standAlone: false) {
                    isGrid = true
                }
            }

            JadeIconButton(symbol: "arrow.up.arrow.down", title: "反转顺序", selected: reversed, size: 38) {
                reversed.toggle()
            }

            Button {
                showingListMenu.toggle()
            } label: {
                JadeIcon(name: .more, size: 22, style: .duoJade, active: showingListMenu)
                    .frame(width: 38, height: 38)
                    .background {
                        JadeStoneSurface(shape: Circle(), material: .muttonFatWhite, hovered: showingListMenu, elevation: 0.65)
                    }
            }
            .buttonStyle(JadePressableStyle(scale: 0.94))
            .accessibilityLabel("更多展示选项")
            .popover(isPresented: $showingListMenu, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Button("全选当前素材") {
                        selected.formUnion(visible.map(\.id))
                        showingListMenu = false
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10)
                    .frame(height: 28, alignment: .leading)

                    Button("清除选择") {
                        selected.removeAll()
                        showingListMenu = false
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10)
                    .frame(height: 28, alignment: .leading)

                    Button("恢复示例素材") {
                        deleted.removeAll()
                        filter = .all
                        activeID = 0
                        showingListMenu = false
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10)
                    .frame(height: 28, alignment: .leading)
                }
                .font(JadeTypography.label)
                .padding(6)
                .frame(minWidth: 128, alignment: .leading)
            }
        }
    }

    private func showcaseRow(_ asset: DeskSample) -> some View {
        let isFocused = activeAsset?.id == asset.id
        let isChecked = selected.contains(asset.id)
        return HStack(spacing: 8) {
            Button {
                toggleSelection(asset.id)
            } label: {
                JadeCheckBadge(selected: isChecked, size: 24, unselectedShape: .roundedSquare)
                    .frame(width: 30, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(JadePressableStyle(scale: 0.90))
            .accessibilityLabel(isChecked ? "取消勾选 \(asset.title)" : "勾选 \(asset.title)")
            .accessibilityAddTraits(isChecked ? .isSelected : [])

            Button {
                activeID = asset.id
            } label: {
                HStack(spacing: 12) {
                    rowThumbnail(asset)
                    VStack(alignment: .leading, spacing: 4.5) {
                        Text(asset.title)
                            .font(JadeTypography.cardTitle)
                            .foregroundStyle(JadePalette.ink)
                            .lineLimit(1)
                        Text(asset.detail)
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
            .accessibilityAddTraits(isFocused ? .isSelected : [])

            Button {
                toggleFavorite(asset.id)
            } label: {
                JadeIcon(
                    name: favorites.contains(asset.id) ? .starFilled : .star,
                    size: 23,
                    style: favorites.contains(asset.id) ? .relief : .duoJade,
                    material: favorites.contains(asset.id) ? .amberHoney : nil
                )
                .frame(width: 32, height: 34)
            }
            .buttonStyle(JadePressableStyle(scale: 0.90))
            .accessibilityLabel(favorites.contains(asset.id) ? "取消收藏" : "收藏")
        }
        .padding(.horizontal, 12)
        .frame(height: 78)
        .jadeSurface(.card, radius: 16, selected: isFocused)
        .jadeHoverTrigger()
    }

    private func showcaseGridTile(_ asset: DeskSample) -> some View {
        let isFocused = activeAsset?.id == asset.id
        let isChecked = selected.contains(asset.id)
        return Button {
            activeID = asset.id
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    previewSurface(asset, height: 118)
                    Button {
                        toggleSelection(asset.id)
                    } label: {
                        JadeCheckBadge(selected: isChecked, size: 22, unselectedShape: .roundedSquare)
                            .padding(7)
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.90))
                    .accessibilityLabel(isChecked ? "取消勾选 \(asset.title)" : "勾选 \(asset.title)")
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(asset.title)
                        .font(JadeTypography.control)
                        .foregroundStyle(JadePalette.ink)
                        .lineLimit(1)
                    Text("\(asset.sizeText) · \(asset.timeText)")
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .padding(.horizontal, 3)
            }
            .padding(10)
            .jadeSurface(.card, radius: 16, selected: isFocused)
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .jadeHoverTrigger()
        .accessibilityAddTraits(isFocused ? .isSelected : [])
    }

    @ViewBuilder
    private func rowThumbnail(_ asset: DeskSample) -> some View {
        switch asset.preview {
        case .landscape(let seed, let blossoms):
            JadeLandscape(seed: seed, variant: blossoms ? .branch : .lake)
                .frame(width: 82, height: 56)
                .clipShape(.rect(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.65), lineWidth: 0.8) }
                .accessibilityHidden(true)

        case .video:
            ZStack {
                JadeLandscape(seed: 7, variant: .lake)
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 28, height: 28)
                JadeIcon(name: .play, size: 15, style: .engraved, monochromeColor: .white)
                    .offset(x: 0.5)
            }
            .frame(width: 82, height: 56)
            .clipShape(.rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.65), lineWidth: 0.8) }
            .accessibilityHidden(true)

        case .archive:
            JadeArchiveBadge(width: 52, height: 56)

        case .code:
            JadeGlyph(.code, size: 54, material: .lavenderViolet)

        case .link:
            JadeGlyph(.link, size: 54, material: .blueWater)
        }
    }

    // MARK: - Right Card: Detail Inspector (Clipboard Inspector Card Style)

    private var detailCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let asset = activeAsset {
                HStack(spacing: 6) {
                    JadeGlyph(asset.icon, size: 38)
                    Text(asset.typeHeading)
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    Spacer(minLength: 4)
                    JadePill("在新窗口打开", icon: "arrow.up.right", height: 34, horizontalPadding: 9) {
                        showsPreview = true
                    }
                }

                previewSurface(asset, height: 154)

                JadeSectionHeader("详细信息", showsRule: true)
                    .padding(.top, 2)

                VStack(spacing: 0) {
                    JadeDetailRow(title: "名称", value: asset.title, icon: "doc")
                    JadeDetailRow(title: "类型", value: asset.typeHeading, icon: "clipboard")
                    JadeDetailRow(title: "规格", value: asset.specText, icon: "number")
                    JadeDetailRow(title: "大小", value: asset.sizeText, icon: "doc.zipper")
                    JadeDetailRow(title: "时间", value: asset.timeText, icon: "clock")
                    JadeDetailRow(title: "来源", value: asset.sourceText, icon: "folder")
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    JadeCaptionAction(
                        symbol: copiedID == asset.id ? "checkmark" : "document.on.document",
                        title: copiedID == asset.id ? "已复制" : "复制",
                        height: 52,
                        selected: copiedID == asset.id
                    ) {
                        copiedID = asset.id
                    }
                    JadeCaptionAction(
                        symbol: pinned.contains(asset.id) ? "pin.fill" : "pin",
                        title: pinned.contains(asset.id) ? "已置顶" : "置顶",
                        height: 52,
                        selected: pinned.contains(asset.id)
                    ) {
                        if !pinned.insert(asset.id).inserted { pinned.remove(asset.id) }
                    }
                    JadeCaptionAction(
                        symbol: favorites.contains(asset.id) ? "star.fill" : "star",
                        title: "收藏",
                        height: 52,
                        selected: favorites.contains(asset.id)
                    ) {
                        toggleFavorite(asset.id)
                    }
                    JadeCaptionAction(symbol: "trash", title: "移除", height: 52) {
                        deleted.insert(asset.id)
                        selected.remove(asset.id)
                    }
                    JadeCaptionAction(symbol: "eye", title: "预览", height: 52) {
                        showsPreview = true
                    }
                }
                .padding(4)
                .jadeSurface(.inset, radius: 13)
            } else {
                VStack(spacing: 8) {
                    JadeIcon(name: .desk, size: 34, style: .relief)
                    Text("选择一项织台素材")
                        .font(JadeTypography.sectionHeader)
                        .foregroundStyle(JadePalette.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
    }

    @ViewBuilder
    private func previewSurface(_ asset: DeskSample, height: CGFloat) -> some View {
        switch asset.preview {
        case .landscape(let seed, let blossoms):
            JadeLandscape(seed: seed, variant: .lake)
                .overlay(alignment: .topTrailing) {
                    if blossoms {
                        JadeLandscape(seed: seed, variant: .branch)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .clipShape(.rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.68), lineWidth: 0.9) }
                .accessibilityLabel(asset.title)

        case .video:
            ZStack(alignment: .bottomTrailing) {
                JadeLandscape(seed: 7, variant: .lake)
                    .overlay {
                        ZStack {
                            Circle()
                                .fill(.ultraThinMaterial)
                                .frame(width: 42, height: 42)
                                .overlay { Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.1) }
                                .shadow(color: .black.opacity(0.22), radius: 5, y: 2.5)
                            JadeIcon(name: .play, size: 19, style: .engraved, monochromeColor: .white)
                                .offset(x: 1.5)
                        }
                    }
                Text("02:36")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.60), in: Capsule())
                    .padding(7)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .clipShape(.rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.68), lineWidth: 0.9) }
            .accessibilityLabel(asset.title)

        case .archive:
            VStack(spacing: 7) {
                JadeArchiveBadge(width: 48, height: 52)
                Text(asset.title)
                    .font(JadeTypography.cardTitle)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .jadeSurface(.inset, radius: 13)

        case .code:
            VStack(alignment: .leading, spacing: 5) {
                Text("\(Text("func").foregroundStyle(Color(red: 0.45, green: 0.24, blue: 0.68))) weave() {")
                Text("\(Text("  return ").foregroundStyle(Color(red: 0.45, green: 0.24, blue: 0.68)))\(Text("\"WeavePivot\"").foregroundStyle(JadePalette.deep))")
                Text("}")
            }
            .font(JadeTypography.code)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(12)
            .frame(height: height)
            .jadeSurface(.inset, radius: 13)

        case .link:
            VStack(spacing: 6) {
                JadeIcon(name: .link, size: 38, style: .relief, material: .blueWater)
                Text(asset.title)
                    .font(JadeTypography.cardTitle)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                Text("原初织界官网")
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .jadeSurface(.inset, radius: 13)
        }
    }

    // MARK: - Retained Bottom Floating Liquid-Glass Batch Toolbar

    private var batchBar: some View {
        JadeFloatingBar(radius: 23, height: 60, horizontalPadding: 18) {
            HStack(spacing: 16) {
                HStack(spacing: 10) {
                    JadeCheckBadge(selected: selectedVisibleCount > 0, size: 29)
                    Text("已选择 \(selectedVisibleCount) 项")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(JadePalette.ink)
                        .monospacedDigit()
                }
                .frame(width: 184, alignment: .leading)

                Rectangle()
                    .fill(JadePalette.divider.opacity(0.16))
                    .frame(width: 1, height: 28)

                ForEach(
                    [("复制", JadeIconName.copy), ("移动", .moveFolder), ("导出", .export), ("批量处理", .flow)],
                    id: \.0
                ) { title, icon in
                    BatchToolbarAction(title: title, icon: icon, disabled: selectedVisibleCount == 0) {
                        recentAction = title
                    }
                }

                Button {
                    showingBatchMenu.toggle()
                } label: {
                    JadeIcon(name: .more, size: 23, style: .relief, active: showingBatchMenu)
                        .frame(width: 38, height: 38)
                        .contentShape(Circle())
                }
                .buttonStyle(JadePressableStyle(scale: 0.92))
                .accessibilityLabel("更多批量操作")
                .popover(isPresented: $showingBatchMenu, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Button("清除选择") {
                            selected.removeAll()
                            showingBatchMenu = false
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .frame(height: 28, alignment: .leading)
                        Button("全选当前素材") {
                            selected.formUnion(visible.map(\.id))
                            showingBatchMenu = false
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .frame(height: 28, alignment: .leading)
                    }
                    .font(JadeTypography.label)
                    .padding(6)
                    .frame(minWidth: 124, alignment: .leading)
                }
            }
        }
        .alert(recentAction ?? "批量操作", isPresented: Binding(
            get: { recentAction != nil },
            set: { if !$0 { recentAction = nil } }
        )) {
            Button("好") { recentAction = nil }
        } message: {
            Text("已为 \(selectedVisibleCount) 项样例素材选择此操作。")
        }
    }

    private func toggleSelection(_ id: Int) {
        if !selected.insert(id).inserted {
            selected.remove(id)
        }
    }

    private func toggleFavorite(_ id: Int) {
        if !favorites.insert(id).inserted {
            favorites.remove(id)
        }
    }
}

private struct BatchToolbarAction: View {
    @State private var isHovered = false

    let title: String
    let icon: JadeIconName
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                JadeIcon(
                    name: icon,
                    size: 24,
                    style: isHovered && !disabled ? .relief : .duoJade,
                    active: isHovered && !disabled
                )
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isHovered && !disabled ? JadePalette.deep : JadePalette.ink)
            }
            .fixedSize()
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background {
                if isHovered && !disabled {
                    Capsule().fill(.white.opacity(0.55))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .onHover { isHovered = $0 }
        .disabled(disabled)
    }
}
