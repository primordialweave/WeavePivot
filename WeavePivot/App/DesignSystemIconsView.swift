#if DEBUG || WEAVE_DEV_UI
import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

/// Pure, testable multi-dimensional filter state for the Jade Icon Gallery.
struct JadeIconFilter: Equatable, Sendable {
    var query: String = ""
    var category: JadeIconName.Category? = nil
    var motionKind: JadeIconMotionKind? = nil
    var material: JadeMaterial? = nil

    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasStructuredFilter: Bool {
        category != nil || motionKind != nil || material != nil
    }

    var isActive: Bool {
        !trimmedQuery.isEmpty || hasStructuredFilter
    }

    static func populatedStones(accentMaterial: JadeMaterial = .imperialEmerald) -> [JadeMaterial] {
        JadeMaterial.accentChoices.filter { stone in
            JadeIconName.allCases.contains { ($0.semanticMaterial ?? accentMaterial) == stone }
        }
    }

    func matches(
        _ icon: JadeIconName,
        localizedTitle: String,
        accentMaterial: JadeMaterial = .imperialEmerald
    ) -> Bool {
        if let category, icon.category != category {
            return false
        }
        if let motionKind, icon.motionKind != motionKind {
            return false
        }
        if let material {
            let effectiveMaterial = icon.semanticMaterial ?? accentMaterial
            guard effectiveMaterial == material else { return false }
        }
        let needle = trimmedQuery
        guard !needle.isEmpty else { return true }
        let key = "designSystem.icon.\(icon.rawValue)"
        return icon.rawValue.localizedStandardContains(needle)
            || key.localizedStandardContains(needle)
            || localizedTitle.localizedStandardContains(needle)
            || icon.artifactMotif.localizedStandardContains(needle)
            || icon.motionKind.rawValue.localizedStandardContains(needle)
            || icon.motionKind.zhTitle.localizedStandardContains(needle)
            || icon.motionKind.enTitle.localizedStandardContains(needle)
    }

    func matchesAuxiliary(key: String, identifier: String, localizedTitle: String) -> Bool {
        guard !hasStructuredFilter else { return false }
        let needle = trimmedQuery
        guard !needle.isEmpty else { return true }
        return identifier.localizedStandardContains(needle)
            || key.localizedStandardContains(needle)
            || localizedTitle.localizedStandardContains(needle)
    }
}

/// Generates ready-to-paste SwiftUI call snippets for any inspected Jade icon configuration.
enum JadeIconCodeSnippet {
    static let stageSizes: [Int] = [16, 24, 36, 52]

    static func swiftCode(
        for icon: JadeIconName,
        style: JadeIconStyle,
        size: Int,
        materialOverride: JadeMaterial?,
        active: Bool = false
    ) -> String {
        let activeSuffix = active ? ", active: true" : ""
        switch style {
        case .relief:
            if let materialOverride {
                return "JadeGlyph(.\(icon.rawValue), size: \(size), material: .\(materialOverride.rawValue)\(activeSuffix))"
            }
            return "JadeGlyph(.\(icon.rawValue), size: \(size)\(activeSuffix))"
        case .duoJade:
            if let materialOverride {
                return "JadeIcon(name: .\(icon.rawValue), size: \(size), style: .duoJade, material: .\(materialOverride.rawValue)\(activeSuffix))"
            }
            return "JadeIcon(name: .\(icon.rawValue), size: \(size), style: .duoJade, useSemanticMaterial: true\(activeSuffix))"
        case .engraved:
            return "JadeIcon(name: .\(icon.rawValue), size: \(size), style: .engraved\(activeSuffix))"
        }
    }
}

struct DesignSystemIconsView: View {
    let text: (String) -> String
    var onCopySnippet: ((String) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeLanguage) private var language
    @State private var styleIndex = 0
    @State private var query = ""
    @State private var filter = JadeIconFilter()
    @State private var selectedIcon: JadeIconName = .brand
    @State private var snapshotCache = AtlasSnapshotCache()

    private static let atlasGridColumns: [GridItem] = [
        GridItem(.adaptive(minimum: 94, maximum: 136), spacing: 8, alignment: .top)
    ]

    private struct FilterCacheKey: Equatable {
        let filter: JadeIconFilter
        let accentMaterial: JadeMaterial
        let language: ShellLanguage
    }

    private struct FilteredAtlasSnapshot {
        let key: FilterCacheKey
        let jade: [JadeIconName]
        let groupedJade: [(header: JadeIconName.Category, items: [JadeIconName])]
        let brands: [DesignSystemBrandAsset]
        let badges: [DesignSystemBadge]
        let titlesByIcon: [JadeIconName: String]
        let motionTitlesByKind: [JadeIconMotionKind: String]
    }

    /// Non-observable reference cache so Frame 0 caches the computed atlas snapshot inline
    /// without triggering an `.onAppear` `@State` write and second full `body` pass.
    @MainActor
    private final class AtlasSnapshotCache {
        var snapshot: FilteredAtlasSnapshot?
    }

    private func buildSnapshot(for key: FilterCacheKey) -> FilteredAtlasSnapshot {
        var titlesByIcon: [JadeIconName: String] = [:]
        titlesByIcon.reserveCapacity(JadeIconName.allCases.count)
        var jade: [JadeIconName] = []
        jade.reserveCapacity(JadeIconName.allCases.count)
        var byCategory: [JadeIconName.Category: [JadeIconName]] = [:]

        for icon in JadeIconName.allCases {
            let localized = text("designSystem.icon.\(icon.rawValue)")
            if filter.matches(icon, localizedTitle: localized, accentMaterial: key.accentMaterial) {
                titlesByIcon[icon] = localized
                jade.append(icon)
                byCategory[icon.category, default: []].append(icon)
            }
        }

        var motionTitlesByKind: [JadeIconMotionKind: String] = [:]
        for kind in JadeIconMotionKind.allCases {
            motionTitlesByKind[kind] = text(kind.localizationKey)
        }

        let groupedJade: [(header: JadeIconName.Category, items: [JadeIconName])] =
            JadeIconName.Category.allCases.compactMap { category in
                guard let items = byCategory[category], !items.isEmpty else { return nil }
                return (header: category, items: items)
            }

        let brands = DesignSystemBrandAsset.allCases.filter {
            filter.matchesAuxiliary(
                key: "designSystem.brand.\($0.rawValue)",
                identifier: $0.rawValue,
                localizedTitle: text("designSystem.brand.\($0.rawValue)")
            )
        }
        let badges = DesignSystemBadge.allCases.filter {
            filter.matchesAuxiliary(
                key: $0.titleKey,
                identifier: $0.searchIdentifier,
                localizedTitle: text($0.titleKey)
            )
        }

        return FilteredAtlasSnapshot(
            key: key,
            jade: jade,
            groupedJade: groupedJade,
            brands: brands,
            badges: badges,
            titlesByIcon: titlesByIcon,
            motionTitlesByKind: motionTitlesByKind
        )
    }

    private var style: JadeIconStyle { JadeIconStyle.allCases[styleIndex] }

    private var allOptionTitle: String { text("designSystem.icons.filter.all") }

    private var availableStones: [JadeMaterial] {
        JadeIconFilter.populatedStones(accentMaterial: accentMaterial)
    }

    private var categorySelectionBinding: Binding<String> {
        Binding(
            get: {
                if let category = filter.category {
                    return text(category.titleKey)
                }
                return allOptionTitle
            },
            set: { chosen in
                if chosen == allOptionTitle {
                    filter.category = nil
                } else {
                    filter.category = JadeIconName.Category.allCases.first { text($0.titleKey) == chosen }
                }
            }
        )
    }

    private var motionSelectionBinding: Binding<String> {
        Binding(
            get: {
                if let motion = filter.motionKind {
                    return text(motion.localizationKey)
                }
                return allOptionTitle
            },
            set: { chosen in
                if chosen == allOptionTitle {
                    filter.motionKind = nil
                } else {
                    filter.motionKind = JadeIconMotionKind.allCases.first { text($0.localizationKey) == chosen }
                }
            }
        )
    }

    private var stoneSelectionBinding: Binding<String> {
        Binding(
            get: {
                if let stone = filter.material {
                    return text("jade.material.\(stone.rawValue)")
                }
                return allOptionTitle
            },
            set: { chosen in
                if chosen == allOptionTitle {
                    filter.material = nil
                } else {
                    filter.material = availableStones.first { text("jade.material.\($0.rawValue)") == chosen }
                }
            }
        )
    }

    var body: some View {
        let snapshotKey = FilterCacheKey(filter: filter, accentMaterial: accentMaterial, language: language)
        let snapshot: FilteredAtlasSnapshot = {
            if let cached = snapshotCache.snapshot, cached.key == snapshotKey {
                return cached
            }
            let built = buildSnapshot(for: snapshotKey)
            snapshotCache.snapshot = built
            return built
        }()
        let jade = snapshot.jade
        let brands = snapshot.brands
        let badges = snapshot.badges
        let empty = jade.isEmpty && brands.isEmpty && badges.isEmpty
        let inspectedIcon = jade.contains(selectedIcon) ? selectedIcon : (jade.first ?? selectedIcon)
        let currentStyle = style

        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    WeaveSearchField(
                        query: $query,
                        placeholder: text("designSystem.iconSearch"),
                        clearAccessibilityLabel: text("component.search.clear"),
                        noResultsMessage: nil,
                        presentation: .jade
                    ) {
                        filter.query = $0
                    }
                    .accessibilityIdentifier("designSystem.iconSearch")

                    JadeSegmentedControl(
                        titles: JadeIconStyle.allCases.map { text("designSystem.iconStyle.\($0.rawValue)") },
                        selection: $styleIndex,
                        style: .celadon,
                        height: 31,
                        fontSize: 14
                    )
                    .frame(maxWidth: 276)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(text("designSystem.iconStyle"))
                    .accessibilityIdentifier("designSystem.iconStyle")
                }

                HStack(spacing: 8) {
                    JadeDropdown(
                        label: text("designSystem.icons.filter.category"),
                        value: categorySelectionBinding,
                        options: [allOptionTitle] + JadeIconName.Category.allCases.map { text($0.titleKey) },
                        displayText: filter.category == nil ? text("designSystem.icons.filter.category") : nil,
                        height: 30,
                        radius: 15,
                        fontSize: 13,
                        horizontalPadding: 11,
                        maxWidth: 158
                    )
                    .accessibilityIdentifier("designSystem.icons.filter.category")

                    JadeDropdown(
                        label: text("designSystem.icons.filter.motion"),
                        value: motionSelectionBinding,
                        options: [allOptionTitle] + JadeIconMotionKind.allCases.map { text($0.localizationKey) },
                        displayText: filter.motionKind == nil ? text("designSystem.icons.filter.motion") : nil,
                        height: 30,
                        radius: 15,
                        fontSize: 13,
                        horizontalPadding: 11,
                        maxWidth: 168
                    )
                    .accessibilityIdentifier("designSystem.icons.filter.motion")

                    JadeDropdown(
                        label: text("designSystem.icons.filter.stone"),
                        value: stoneSelectionBinding,
                        options: [allOptionTitle] + availableStones.map { text("jade.material.\($0.rawValue)") },
                        displayText: filter.material == nil ? text("designSystem.icons.filter.stone") : nil,
                        height: 30,
                        radius: 15,
                        fontSize: 13,
                        horizontalPadding: 11,
                        maxWidth: 156
                    )
                    .accessibilityIdentifier("designSystem.icons.filter.stone")

                    if filter.isActive {
                        JadePill(
                            text("designSystem.icons.filter.reset"),
                            icon: .refresh,
                            emphasis: .soft,
                            height: 30,
                            horizontalPadding: 11,
                            fontSize: 13
                        ) {
                            query = ""
                            filter = JadeIconFilter()
                        }
                        .accessibilityIdentifier("designSystem.icons.filter.reset")
                    }

                    Spacer(minLength: 0)
                    JadeBadge(count: jade.count, compact: true)
                }
            }

            if empty {
                HStack(spacing: 12) {
                    JadeGlyph(.search, size: 28)
                    Text(text("designSystem.iconSearch.empty"))
                        .font(JadeTypography.body)
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer(minLength: 8)
                    if filter.isActive {
                        JadePill(
                            text("designSystem.icons.filter.reset"),
                            icon: .refresh,
                            emphasis: .soft,
                            height: 28,
                            horizontalPadding: 11,
                            fontSize: 12.5
                        ) {
                            query = ""
                            filter = JadeIconFilter()
                        }
                    }
                }
                .padding(16)
                .jadeSurface(.card, radius: 18)
                .accessibilityIdentifier("designSystem.icons.emptyState")
            }

            if !jade.isEmpty {
                JadeIconInspectorCard(
                    icon: inspectedIcon,
                    style: style,
                    text: text,
                    onCopySnippet: onCopySnippet
                )
            }

            ForEach(snapshot.groupedJade, id: \.header) { section in
                lazyGallerySection(section.header.titleKey, items: section.items) { icon in
                    let key = "designSystem.icon.\(icon.rawValue)"
                    let localizedTitle = snapshot.titlesByIcon[icon] ?? text(key)
                    let motionTitle = snapshot.motionTitlesByKind[icon.motionKind] ?? text(icon.motionKind.localizationKey)
                    JadeIconAtlasTile(
                        icon: icon,
                        style: currentStyle,
                        title: localizedTitle,
                        tooltipDetail: "\(icon.rawValue) · \(motionTitle) · \(icon.artifactMotif)",
                        identifier: key,
                        isSelected: inspectedIcon == icon
                    ) { tapped in
                        selectedIcon = tapped
                    }
                    .equatable()
                }
            }

            gallerySection("designSystem.brandAssets", items: brands) { asset in
                let key = "designSystem.brand.\(asset.rawValue)"
                specimen(title: text(key), identifier: key) {
                    asset.image
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(JadePalette.ink)
                        .frame(maxWidth: 92, maxHeight: 40)
                }
                .jadeTooltip(text(key), detail: asset.rawValue)
            }

            gallerySection("designSystem.badges", items: badges) { badge in
                specimen(title: text(badge.titleKey), identifier: badge.titleKey) {
                    badge.graphic
                }
                .jadeTooltip(text(badge.titleKey), detail: badge.searchIdentifier)
            }
        }
        .task(id: "\(currentStyle.rawValue)|\(colorScheme == .dark ? "d" : "l")|\(accentMaterial.rawValue)") {
            JadeIconPrewarmer.prewarm(
                icons: JadeIconName.allCases,
                size: currentStyle == .relief ? 48 * 0.84 : 40,
                style: currentStyle,
                accentMaterial: accentMaterial,
                useSemanticMaterial: true,
                colorScheme: colorScheme,
                budgetMilliseconds: 2.0,
                pauseMilliseconds: 16
            )
        }
        .onChange(of: accentMaterial) { _, newAccent in
            if let selected = filter.material,
               !JadeIconFilter.populatedStones(accentMaterial: newAccent).contains(selected) {
                filter.material = nil
            }
        }
    }

    @ViewBuilder private func lazyGallerySection<Item: Hashable>(
        _ titleKey: String, items: [Item], @ViewBuilder item: @escaping (Item) -> some View
    ) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    JadeSectionHeader(text(titleKey), showsRule: true)
                    JadeBadge(count: items.count, compact: true)
                }
                LazyVGrid(columns: Self.atlasGridColumns, spacing: 12) {
                    ForEach(items, id: \.self, content: item)
                }
            }
            .padding(16)
            .jadeSurface(.card, radius: 18)
        }
    }

    @ViewBuilder private func gallerySection<Item: Hashable>(
        _ titleKey: String, items: [Item], @ViewBuilder item: @escaping (Item) -> some View
    ) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    JadeSectionHeader(text(titleKey), showsRule: true)
                    JadeBadge(count: items.count, compact: true)
                }
                JadeUniformGridLayout(.adaptive(minWidth: 94), columnSpacing: 8, rowSpacing: 12) {
                    ForEach(items, id: \.self, content: item)
                }
            }
            .padding(16)
            .jadeSurface(.card, radius: 18)
        }
    }

    private func specimen(
        title: String, identifier: String, @ViewBuilder graphic: () -> some View
    ) -> some View {
        IconSpecimenTile(title: title, identifier: identifier, isSelected: false, onSelect: nil, graphic: graphic)
    }
}

/// Interactive Liquid-Glass Jade Icon Inspector: real-time scrubbing (`rease`), single-shot Replay,
/// Light/Dark/`flat`/Keyline stage, size & stone switcher, headless telemetry, and Swift snippet copy.
struct JadeIconInspectorCard: View {
    let icon: JadeIconName
    let style: JadeIconStyle
    let text: (String) -> String
    var onCopySnippet: ((String) -> Void)? = nil

    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum MotionMode {
        case live
        case scrub
    }

    @State private var stageDarkOverride: Bool? = nil
    @State private var flatPreview = false
    @State private var showDiagnostics = false
    @State private var activePreview = false
    @State private var motionMode: MotionMode = .scrub
    @State private var livePulse = 0
    @State private var sizeIndex = 3 // 52 pt hero default
    @State private var linearTime: Double = 0.0
    @State private var isScrubbing = true
    @State private var previewRetreating = false
    @State private var materialOverride: JadeMaterial? = nil
    @State private var copiedFeedback = false
    @State private var replayGeneration = 0
    @State private var replayTask: Task<Void, Never>? = nil
    @State private var copyFeedbackTask: Task<Void, Never>? = nil

    private static let keyframeStops: [Double] = [0.0, 0.25, 0.5, 0.75, 1.0]

    private var stageDark: Bool {
        stageDarkOverride ?? (systemColorScheme == .dark)
    }

    private var selectedSize: Int {
        JadeIconCodeSnippet.stageSizes[min(max(0, sizeIndex), JadeIconCodeSnippet.stageSizes.count - 1)]
    }

    private var easedPreviewProgress: CGFloat {
        JadeIconGeo.rease(CGFloat(linearTime))
    }

    private var snippet: String {
        JadeIconCodeSnippet.swiftCode(
            for: icon,
            style: style,
            size: selectedSize,
            materialOverride: materialOverride,
            active: activePreview
        )
    }

    private struct RestTelemetry {
        let bounds: CGRect
        let layerCount: Int
        let keyline: JadeIconScene.KeylineFit
    }

    @MainActor
    private static var restTelemetryCache: [JadeIconName: RestTelemetry] = [:]

    @MainActor
    private static func restTelemetry(for icon: JadeIconName) -> RestTelemetry {
        if let cached = restTelemetryCache[icon] {
            return cached
        }
        let restScene = JadeIconScene.forIcon(icon, progress: 0)
        let telemetry = RestTelemetry(
            bounds: restScene.contentBounds,
            layerCount: restScene.flattenedLayerCount,
            keyline: restScene.inferredKeyline
        )
        restTelemetryCache[icon] = telemetry
        return telemetry
    }

    var body: some View {
        let telemetry = Self.restTelemetry(for: icon)

        JadeAdaptiveTwoColumnLayout(
            breakpoint: 580,
            leadingWidth: 226,
            horizontalSpacing: 14,
            verticalSpacing: 12
        ) {
            stagePanel
            controlsPanel(
                restBounds: telemetry.bounds,
                layerCount: telemetry.layerCount,
                keyline: telemetry.keyline
            )
        }
        .padding(14)
        .jadeSurface(.card, radius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("designSystem.inspector")
        .onChange(of: icon) { _, _ in
            replayTask?.cancel()
            replayTask = nil
            isScrubbing = true
            previewRetreating = false
            linearTime = 0.0
        }
        .onDisappear {
            replayTask?.cancel()
            replayTask = nil
            copyFeedbackTask?.cancel()
            copyFeedbackTask = nil
        }
    }

    private var stagePanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                JadeIconButton(
                    icon: .sunHorizon,
                    title: text(stageDark ? "designSystem.inspector.stageLight" : "designSystem.inspector.stageDark"),
                    selected: stageDark,
                    size: 27
                ) {
                    stageDarkOverride = !stageDark
                }
                .accessibilityIdentifier("designSystem.inspector.stageScheme")

                JadeIconButton(
                    icon: .overlayLayers,
                    title: text("designSystem.inspector.flatPreview"),
                    selected: flatPreview,
                    size: 27
                ) {
                    flatPreview.toggle()
                }
                .accessibilityIdentifier("designSystem.inspector.flat")

                JadeIconButton(
                    icon: .pixelRuler,
                    title: text("designSystem.inspector.keylineOverlay"),
                    selected: showDiagnostics,
                    size: 27
                ) {
                    showDiagnostics.toggle()
                }
                .accessibilityIdentifier("designSystem.inspector.keylines")

                JadeIconButton(
                    icon: .bolt,
                    title: text("designSystem.inspector.active"),
                    selected: activePreview,
                    size: 27
                ) {
                    activePreview.toggle()
                }
                .accessibilityIdentifier("designSystem.inspector.active")

                Spacer(minLength: 0)

                Text(verbatim: "\(selectedSize) pt")
                    .font(JadeTypography.micro.monospacedDigit())
                    .foregroundStyle(JadePalette.secondaryInk)
            }

            ZStack {
                inspectedIconView
                    .environment(\.jadeForceOpaqueFallback, flatPreview)
                    .environment(\.jadeIconPreviewProgress, motionMode == .live ? nil : easedPreviewProgress)
                    .environment(\.jadeIconPreviewAnimated, !isScrubbing)
                    .environment(\.jadeIconPreviewRetreating, previewRetreating)
                    .environment(\.jadeIconDiagnostics, showDiagnostics ? .all : [])
            }
            .frame(maxWidth: .infinity)
            .frame(height: 108)
            .contentShape(Rectangle())
            .jadeHoverTrigger()
            .onTapGesture {
                if motionMode == .live {
                    livePulse += 1
                } else {
                    triggerReplay()
                }
            }

            JadeSegmentedControl(
                titles: JadeIconCodeSnippet.stageSizes.map { "\($0)" },
                selection: $sizeIndex,
                style: .celadon,
                height: 26,
                fontSize: 12
            )
            .frame(maxWidth: 204)
            .accessibilityIdentifier("designSystem.inspector.size")
        }
        .padding(10)
        .background {
            if stageDark {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(red: 0.08, green: 0.11, blue: 0.10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.8)
                    }
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(red: 0.945, green: 0.980, blue: 0.965))
                    .jadeSurface(.inset, radius: 14)
            }
        }
        .environment(\.colorScheme, stageDark ? .dark : .light)
    }

    @ViewBuilder
    private var inspectedIconView: some View {
        let size = CGFloat(selectedSize)
        if style == .relief {
            JadeGlyph(
                icon,
                size: size,
                material: materialOverride,
                useSemanticMaterial: true,
                active: activePreview,
                pulse: livePulse
            )
        } else {
            JadeIcon(
                name: icon,
                size: size,
                style: style,
                material: materialOverride,
                useSemanticMaterial: true,
                active: activePreview,
                pulse: livePulse
            )
        }
    }

    private func controlsPanel(
        restBounds: CGRect,
        layerCount: Int,
        keyline: JadeIconScene.KeylineFit
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(text("designSystem.icon.\(icon.rawValue)"))
                    .font(JadeTypography.sectionHeader)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                Text(verbatim: ".\(icon.rawValue)")
                    .font(JadeTypography.micro.monospaced())
                    .foregroundStyle(JadePalette.secondaryInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                JadePill(
                    text(copiedFeedback ? "designSystem.inspector.copied" : "designSystem.inspector.copyCode"),
                    icon: copiedFeedback ? .check : .copy,
                    emphasis: copiedFeedback ? .prominent : .soft,
                    height: 28,
                    horizontalPadding: 11,
                    fontSize: 12.5
                ) {
                    copySnippet()
                }
                .accessibilityIdentifier("designSystem.inspector.copyCode")
            }

            HStack(spacing: 6) {
                JadeTagPill(
                    title: text(icon.motionKind.localizationKey),
                    material: materialOverride ?? icon.semanticMaterial,
                    emphasis: .soft
                )
                JadeTagPill(
                    title: text(keyline.localizationKey),
                    emphasis: .neutral
                )
                JadeTagPill(
                    title: "\(layerCount)L",
                    emphasis: .neutral
                )
                JadeTagPill(
                    title: String(format: "%.1f×%.1f", restBounds.width, restBounds.height),
                    emphasis: .neutral
                )
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    JadeIconButton(
                        icon: .play,
                        title: text("designSystem.inspector.replay"),
                        size: 28
                    ) {
                        triggerReplay()
                    }
                    .accessibilityIdentifier("designSystem.inspector.replay")

                    JadeSlider(
                        label: text("designSystem.inspector.timeline"),
                        value: $linearTime,
                        range: 0...1,
                        step: 0.01,
                        display: "\(Int((linearTime * 460).rounded())) ms",
                        readoutWidth: 52,
                        onEditingChanged: { editing in
                            if editing {
                                replayTask?.cancel()
                                replayTask = nil
                                motionMode = .scrub
                                previewRetreating = false
                                isScrubbing = true
                            }
                        }
                    )
                    .accessibilityIdentifier("designSystem.inspector.scrubber")
                }

                HStack(spacing: 6) {
                    ForEach(Self.keyframeStops, id: \.self) { stop in
                        let pct = Int((stop * 100).rounded())
                        let selected = motionMode == .scrub && abs(linearTime - stop) < 0.015
                        JadePill(
                            "\(pct)%",
                            selected: selected,
                            emphasis: selected ? .prominent : .regular,
                            height: 25,
                            horizontalPadding: 9,
                            fontSize: 12
                        ) {
                            replayTask?.cancel()
                            replayTask = nil
                            motionMode = .scrub
                            previewRetreating = false
                            isScrubbing = true
                            linearTime = stop
                        }
                        .accessibilityIdentifier("designSystem.inspector.stop.\(pct)")
                    }
                    Spacer(minLength: 0)
                    JadePill(
                        text("designSystem.inspector.live"),
                        icon: .cursor,
                        selected: motionMode == .live,
                        emphasis: motionMode == .live ? .prominent : .soft,
                        height: 25,
                        horizontalPadding: 9,
                        fontSize: 12
                    ) {
                        replayTask?.cancel()
                        replayTask = nil
                        previewRetreating = false
                        motionMode = motionMode == .live ? .scrub : .live
                    }
                    .accessibilityIdentifier("designSystem.inspector.live")
                }
            }
            .padding(10)
            .jadeSurface(.inset, radius: 12)

            JadeInspectorWrapLayout(spacing: 7) {
                JadePill(
                    text("designSystem.inspector.materialAuto"),
                    selected: materialOverride == nil,
                    emphasis: materialOverride == nil ? .prominent : .regular,
                    height: 26,
                    horizontalPadding: 10,
                    fontSize: 12
                ) {
                    materialOverride = nil
                }
                .accessibilityIdentifier("designSystem.inspector.materialAuto")

                ForEach(JadeMaterial.accentChoices) { stone in
                    JadeColorSwatch(
                        material: stone,
                        selected: materialOverride == stone,
                        tooltipLabel: text("jade.material.\(stone.rawValue)")
                    ) {
                        materialOverride = stone
                    }
                    .accessibilityIdentifier("designSystem.inspector.stone.\(stone.rawValue)")
                }
            }

            HStack(spacing: 8) {
                Text(verbatim: snippet)
                    .font(JadeTypography.micro.monospaced())
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .jadeSurface(.inset, radius: 10)
            .accessibilityIdentifier("designSystem.inspector.snippet")
        }
    }

    private func triggerReplay() {
        replayTask?.cancel()
        replayGeneration += 1
        let gen = replayGeneration
        motionMode = .scrub
        previewRetreating = false

        if reduceMotion {
            isScrubbing = true
            linearTime = linearTime < 0.5 ? 1.0 : 0.0
            return
        }

        isScrubbing = true
        linearTime = 0.0
        let returnsToRest = icon.motionKind.returnsToRestAtEnd
        replayTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, replayGeneration == gen else { return }
            isScrubbing = false
            linearTime = 1.0
            try? await Task.sleep(for: .milliseconds(720))
            guard !Task.isCancelled, replayGeneration == gen else { return }
            if returnsToRest {
                isScrubbing = true
                linearTime = 0.0
            } else {
                previewRetreating = true
                linearTime = 0.0
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, replayGeneration == gen else { return }
                previewRetreating = false
            }
        }
    }

    private func copySnippet() {
        let code = snippet
        if let onCopySnippet {
            onCopySnippet(code)
        } else {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(code, forType: .string)
        }
        copiedFeedback = true
        copyFeedbackTask?.cancel()
        copyFeedbackTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            copiedFeedback = false
        }
    }
}

/// Equatable leaf tile for the 248-icon atlas so selecting an icon only re-evaluates the two
/// changed tiles, and inner `JadeGlyph` / `JadeIcon` suppress duplicate hover tracking areas.
private struct JadeIconAtlasTile: View, Equatable {
    let icon: JadeIconName
    let style: JadeIconStyle
    let title: String
    let tooltipDetail: String
    let identifier: String
    let isSelected: Bool
    let onSelect: (JadeIconName) -> Void

    @State private var isHovered = false

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.icon == rhs.icon
            && lhs.style == rhs.style
            && lhs.title == rhs.title
            && lhs.tooltipDetail == rhs.tooltipDetail
            && lhs.identifier == rhs.identifier
            && lhs.isSelected == rhs.isSelected
    }

    var body: some View {
        Button {
            onSelect(icon)
        } label: {
            VStack(spacing: 6) {
                Group {
                    if style == .relief {
                        JadeGlyph(icon, size: 48)
                    } else {
                        JadeIcon(name: icon, size: 40, style: style, useSemanticMaterial: true)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .environment(\.jadeIconHovered, isHovered)
                .environment(\.jadeIconSuppressLocalHover, true)
                .accessibilityHidden(true)

                Text(title)
                    .font(JadeTypography.caption)
                    .foregroundStyle((isHovered || isSelected) ? JadePalette.ink : JadePalette.secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(JadePalette.celadonMist.opacity(0.82))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(JadePalette.jade.opacity(0.55), lineWidth: 1.0)
                        }
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(JadePalette.celadonMist.opacity(0.68))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .jadeTooltip(title, detail: tooltipDetail, icon: icon)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(identifier)
    }
}

private struct IconSpecimenTile<Graphic: View>: View {
    let title: String
    let identifier: String
    let isSelected: Bool
    let onSelect: (() -> Void)?
    let graphic: Graphic
    @State private var isHovered = false

    init(
        title: String,
        identifier: String,
        isSelected: Bool,
        onSelect: (() -> Void)?,
        @ViewBuilder graphic: () -> Graphic
    ) {
        self.title = title
        self.identifier = identifier
        self.isSelected = isSelected
        self.onSelect = onSelect
        self.graphic = graphic()
    }

    var body: some View {
        let content = VStack(spacing: 6) {
            graphic
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .environment(\.jadeIconHovered, onSelect != nil && isHovered)
                .accessibilityHidden(true)
            Text(title)
                .font(JadeTypography.caption)
                .foregroundStyle((isHovered || isSelected) ? JadePalette.ink : JadePalette.secondaryInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(JadePalette.celadonMist.opacity(0.82))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(JadePalette.jade.opacity(0.55), lineWidth: 1.0)
                    }
            } else if isHovered {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(JadePalette.celadonMist.opacity(0.68))
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }

        if let onSelect {
            Button(action: onSelect) {
                content
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier(identifier)
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier(identifier)
        }
    }
}

private extension JadeIconName.Category {
    var titleKey: String {
        switch self {
        case .modules: "designSystem.icons.modules"
        case .actions: "designSystem.icons.actions"
        case .content: "designSystem.icons.content"
        case .tools: "designSystem.icons.tools"
        case .settings: "designSystem.icons.settings"
        case .editor: "designSystem.icons.editor"
        }
    }
}

private enum DesignSystemBadge: String, CaseIterable {
    case file, archive, check, seal

    var titleKey: String { "designSystem.badge.\(rawValue)" }

    var searchIdentifier: String {
        switch self {
        case .file: "JadeFileBadge · PDF"
        case .archive: "JadeArchiveBadge · ZIP"
        case .check: "JadeCheckBadge"
        case .seal: "CinnabarSealBadge"
        }
    }

    @MainActor @ViewBuilder var graphic: some View {
        switch self {
        case .file: JadeFileBadge(code: "PDF", material: .cinnabarRed, size: 40)
        case .archive: JadeArchiveBadge(width: 38, height: 40)
        case .check: JadeCheckBadge(selected: true, size: 31)
        case .seal: CinnabarSealBadge(size: 34)
        }
    }
}

enum DesignSystemBrandAsset: String, CaseIterable {
    case appIcon = "AppIcon"
    case menuIcon = "icon-weavepivot-menu-bar-template"
    case jadeMark = "brand-jade-mark"
    case primaryMark = "brand-weavepivot-mark-primary"
    case seal = "brand-weavepivot-seal-vermilion"
    case chineseWordmark = "brand-weavepivot-wordmark-zh"
    case englishWordmark = "brand-weavepivot-wordmark-en"

    @MainActor var image: Image {
        switch self {
        case .appIcon: Image(nsImage: NSApplication.shared.applicationIconImage)
        case .menuIcon: Image(rawValue).renderingMode(.template)
        default: Image(rawValue).renderingMode(.original)
        }
    }
}

private struct JadeInspectorWrapLayout: Layout {
    var spacing: CGFloat = 7

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var lineWidth: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var widestLine: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if lineWidth > 0 && lineWidth + spacing + size.width > maxWidth {
                totalHeight += lineHeight + spacing
                widestLine = max(widestLine, lineWidth)
                lineWidth = size.width
                lineHeight = size.height
            } else {
                lineWidth = lineWidth > 0 ? (lineWidth + spacing + size.width) : size.width
                lineHeight = max(lineHeight, size.height)
            }
        }
        totalHeight += lineHeight
        widestLine = max(widestLine, lineWidth)
        return CGSize(
            width: maxWidth.isFinite ? max(widestLine, min(maxWidth, widestLine)) : widestLine,
            height: totalHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        var row: [(LayoutSubview, CGSize)] = []

        func flushRow() {
            var curX = bounds.minX
            for (subview, size) in row {
                let centeredY = y + (lineHeight - size.height) / 2
                subview.place(at: CGPoint(x: curX, y: centeredY), proposal: ProposedViewSize(size))
                curX += size.width + spacing
            }
            row.removeAll(keepingCapacity: true)
        }

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if !row.isEmpty && x + size.width > bounds.maxX + 0.5 {
                flushRow()
                y += lineHeight + spacing
                x = bounds.minX
                lineHeight = 0
            }
            row.append((subview, size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        if !row.isEmpty {
            flushRow()
        }
    }
}

struct DesignSystemMaterialsView: View {
    let text: (String) -> String
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.self) private var environment
    @State private var selected: JadeMaterial?

    private var material: JadeMaterial { selected ?? accentMaterial }

    var body: some View {
        JadeAdaptiveTwoColumnLayout(
            breakpoint: 600,
            leadingWidth: 194,
            horizontalSpacing: 14,
            verticalSpacing: 14
        ) {
            stonePicker(columns: .adaptive(minWidth: 154))
            inspector
        }
    }

    private func stonePicker(columns: JadeUniformGridLayout.Columns) -> some View {
        JadeUniformGridLayout(columns, columnSpacing: 6, rowSpacing: 4) {
            ForEach(JadeMaterial.allCases) { stone in
                let title = text("jade.material.\(stone.rawValue)")
                JadeSelectableRow(
                    title, selected: material == stone,
                    height: 46, radius: 12, fontSize: 14.5, horizontalPadding: 8,
                    spacing: 8, titleLineLimit: 2
                ) {
                    selected = stone
                } leading: {
                    JadeStoneSurface(shape: Circle(), material: stone)
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                }
                .environment(\.jadeAccentMaterial, stone)
                .accessibilityLabel(title)
                .accessibilityIdentifier("designSystem.material.\(stone.rawValue)")
            }
        }
        .padding(9)
        .jadeSurface(.card, radius: 16)
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            JadeSectionHeader(text("jade.material.\(material.rawValue)"), showsRule: true)

            HStack(spacing: 14) {
                JadeStoneSurface(shape: Circle(), material: material, elevation: 1.05)
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                JadeGlyph(.sketchGem, size: 44, material: material)
                    .accessibilityHidden(true)
                JadePill(
                    text("designSystem.optics.base"),
                    emphasis: .prominent,
                    material: material,
                    height: 32,
                    horizontalPadding: 13
                )
                .allowsHitTesting(false)
                JadeTagPill(
                    title: text("designSystem.optics.soft"),
                    icon: .sketchGem,
                    material: material,
                    emphasis: .soft
                )
                Spacer(minLength: 0)
            }
            .padding(12)
            .jadeSurface(.inset, radius: 14)

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    JadeTagPill(title: text("designSystem.optics.base"), material: material, emphasis: .prominent)
                    JadeTagPill(title: text("designSystem.optics.soft"), material: material, emphasis: .soft)
                }

                opticalColor("crown", \.crown)
                opticalColor("body", \.body)
                opticalColor("deepEdge", \.deepEdge)
                opticalColor("caustic", \.caustic)
                opticalColor("rimLight", \.rimLight)
                opticalColor("castShadow", \.castShadow)
                opticalColor("foreground", \.foreground)

                JadeDivider().gridCellUnsizedAxes(.horizontal)

                opticalRow("luster") { spec in
                    Text(spec.luster, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                opticalRow("isLight") { spec in
                    Text(text(spec.isLight ? "designSystem.optics.light" : "designSystem.optics.dark"))
                }
            }
            .font(JadeTypography.caption)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .jadeSurface(.card, radius: 16)
    }

    private func opticalRow<Content: View>(
        _ field: String, @ViewBuilder value: (JadeMaterial.OpticalSpec) -> Content
    ) -> some View {
        GridRow {
            Text(text("designSystem.optics.\(field)"))
                .foregroundStyle(JadePalette.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
            value(material.spec)
                .frame(maxWidth: .infinity, alignment: .leading)
            value(material.softSelectionSpec)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("designSystem.optics.\(field)")
    }

    private func opticalColor(
        _ field: String, _ color: KeyPath<JadeMaterial.OpticalSpec, Color>
    ) -> some View {
        opticalRow(field) { spec in
            let swatch = spec[keyPath: color]
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(swatch)
                    .overlay {
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(JadePalette.muted.opacity(0.45), lineWidth: 0.75)
                    }
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text(verbatim: swatch.designSystemHex(in: environment))
                    .font(JadeTypography.micro.monospaced())
                    .textSelection(.enabled)
            }
        }
    }
}

extension Color {
    func designSystemHex(in environment: EnvironmentValues) -> String {
        let resolved = resolve(in: environment)
        func byte(_ component: Float) -> Int {
            Int((min(1, max(0, component)) * 255).rounded())
        }
        let rgb = String(format: "#%02X%02X%02X", byte(resolved.red), byte(resolved.green), byte(resolved.blue))
        return resolved.opacity < 1 ? rgb + String(format: "%02X", byte(resolved.opacity)) : rgb
    }
}
#endif
