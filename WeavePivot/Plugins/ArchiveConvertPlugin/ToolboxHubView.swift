import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// V0.2 Safe ZIP Archive Inspector & Non-Destructive ImageIO Converter (`ARCH-01`, `PROTO-ARCH-01`)
/// rendered in the unified 2-column Jade layout (`.infinity / 26.4%`).
public struct ToolboxHubView: View {
    private enum ToolCategory: Hashable {
        case all
        case zip
        case image
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var store: ArchiveConvertStore
    let localize: (String) -> String

    @State private var activeCategory: ToolCategory = .all
    @State private var isZipDropTargeted = false
    @State private var isImageDropTargeted = false

    public init(store: ArchiveConvertStore, localize: @escaping (String) -> String) {
        self.store = store
        self.localize = localize
    }

    public var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                catalogColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                shortcutRail
                    .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                    .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(JadePalette.ink)
        .task {
            store.observeTasks()
        }
    }

    // MARK: - Main Catalog Column (`.infinity`)

    private var catalogColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadePill(localize("toolbox.sidebar.title"), icon: .toolbox, selected: activeCategory == .all, height: 37, horizontalPadding: 12) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        activeCategory = .all
                    }
                }
                JadePill(localize("toolbox.zip.title"), icon: .archive, selected: activeCategory == .zip, height: 37, horizontalPadding: 12) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        activeCategory = .zip
                    }
                }
                JadePill(localize("toolbox.image.title"), icon: .convert, selected: activeCategory == .image, height: 37, horizontalPadding: 12) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        activeCategory = .image
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(7)
            .jadeSurface(.shell, radius: 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let error = store.lastErrorMessage {
                        HStack(spacing: 8) {
                            JadeIcon(name: .warning, size: 19, style: .relief, material: .amberHoney)
                            Text(error)
                                .font(JadeTypography.caption)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .jadeSurface(.card, radius: 14)
                        .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -6))
                    }

                    if activeCategory == .all || activeCategory == .zip {
                        zipInspectorCard
                            .transition(JadeMotion.scaleRevealTransition(reduceMotion: reduceMotion))
                    }

                    if activeCategory == .all || activeCategory == .image {
                        imageConverterCard
                            .transition(JadeMotion.scaleRevealTransition(reduceMotion: reduceMotion))
                    }
                }
                .padding(14)
                .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: activeCategory)
                .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.lastErrorMessage)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .jadeSurface(.shell, radius: 20)
        }
    }

    private var zipInspectorCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                JadeArchiveBadge(width: 44, height: 48)
                Text(localize("toolbox.zip.title"))
                    .font(JadeTypography.sectionHeader)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                JadePill(localize("toolbox.zip.choose"), icon: .folderOpen, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    presentZipChooser()
                }
            }

            if store.isInspectingArchive {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(localize("toolbox.zip.title"))
            } else if let report = store.inspectedReport {
                if report.isSafe {
                    let sizeSummary = "\(ClipboardStore.formattedByteCount(Int64(report.totalCompressedBytes))) → \(ClipboardStore.formattedByteCount(Int64(report.totalUncompressedBytes)))"
                    HStack(spacing: 10) {
                        StatusBadge(kind: .succeeded, text: localize("toolbox.zip.safePass"))
                        Text(sizeSummary)
                            .font(JadeTypography.caption.monospacedDigit())
                            .foregroundStyle(JadePalette.muted)
                    }
                } else {
                    HStack(spacing: 8) {
                        JadeIcon(name: .errorCircle, size: 18, style: .relief, material: .cinnabarRed)
                        Text(violationSummary(report.violations))
                            .font(JadeTypography.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(report.entries) { entry in
                            HStack(spacing: 8) {
                                if !entry.isDirectory {
                                    Toggle(entry.path, isOn: Binding(
                                        get: { store.selectedEntryIDs.contains(entry.id) },
                                        set: { selected in
                                            if selected {
                                                store.selectedEntryIDs.insert(entry.id)
                                            } else {
                                                store.selectedEntryIDs.remove(entry.id)
                                            }
                                        }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.jadeCheckbox)
                                }
                                Text(entry.path)
                                    .font(JadeTypography.caption.monospacedDigit())
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .jadeTooltip(entry.path, icon: .document)
                                Spacer()
                                if !entry.isDirectory {
                                    Text(ClipboardStore.formattedByteCount(Int64(entry.uncompressedBytes)))
                                        .font(JadeTypography.micro.monospacedDigit())
                                        .foregroundStyle(JadePalette.muted)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(10)
                }
                .frame(minHeight: 140, maxHeight: 210)
                .jadeSurface(.inset, radius: 14)

                HStack(spacing: 10) {
                    JadePill(localize("toolbox.zip.extractDesk"), icon: .download, emphasis: .soft, height: 36, horizontalPadding: 13) {
                        Task { _ = await store.extractSelectedEntriesToDesk() }
                    }
                    .disabled(!report.isSafe || store.selectedEntryIDs.isEmpty)

                    Spacer()

                    JadePill(localize("toolbox.zip.extractFolder"), icon: .unarchive, selected: true, height: 36, horizontalPadding: 14) {
                        presentFolderDestinationChooser()
                    }
                    .disabled(!report.isSafe || store.selectedEntryIDs.isEmpty)
                }
            } else {
                dropTarget(
                    title: localize("toolbox.drop.zipHint"),
                    icon: .archive,
                    isTargeted: isZipDropTargeted
                )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 18, selected: isZipDropTargeted)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.inspectedReport?.isSafe)
        .onDrop(of: [.fileURL], isTargeted: $isZipDropTargeted) { providers in
            handleDroppedURLs(providers) { urls in
                if let zipURL = urls.first {
                    store.inspectArchive(url: zipURL)
                }
            }
        }
    }

    private var imageConverterCard: some View {
        let formatIndexBinding = Binding<Int>(
            get: { ImageOutputFormat.allCases.firstIndex(of: store.conversionOptions.format) ?? 0 },
            set: { index in
                if ImageOutputFormat.allCases.indices.contains(index) {
                    store.conversionOptions.format = ImageOutputFormat.allCases[index]
                }
            }
        )

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                JadeGlyph(.convert, size: 44)
                Text(localize("toolbox.image.title"))
                    .font(JadeTypography.sectionHeader)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                JadePill(localize("toolbox.image.choose"), icon: .image, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    presentImageChooser()
                }
            }

            if !store.selectedImageURLs.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(store.selectedImageURLs, id: \.path) { url in
                            HStack(spacing: 8) {
                                JadeIcon(name: .image, size: 18, style: .duoJade, useSemanticMaterial: true)
                                Text(url.lastPathComponent)
                                    .font(JadeTypography.caption)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .jadeTooltip(url.lastPathComponent, icon: .image)
                                Spacer()
                            }
                        }
                    }
                    .padding(10)
                }
                .frame(minHeight: 76, maxHeight: 132)
                .jadeSurface(.inset, radius: 14)
            } else {
                dropTarget(
                    title: localize("toolbox.drop.imageHint"),
                    icon: .image,
                    isTargeted: isImageDropTargeted
                )
            }

            JadeSegmentedControl(
                titles: ImageOutputFormat.allCases.map(\.displayName),
                selection: formatIndexBinding,
                style: .gem,
                height: 36,
                fontSize: 14
            )

            HStack(spacing: 12) {
                JadeDropdown(
                    label: localize("toolbox.image.originalSize"),
                    value: Binding(
                        get: { dimensionLabel(store.conversionOptions.maxPixelDimension) },
                        set: { store.conversionOptions.maxPixelDimension = dimensionValue(from: $0) }
                    ),
                    options: dimensionOptions,
                    height: 35,
                    radius: 17.5,
                    fontSize: 14,
                    fixedWidth: 132
                )

                Toggle(localize("toolbox.image.stripMetadata"), isOn: $store.conversionOptions.stripMetadata)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.label)

                Spacer(minLength: 0)
            }

            if store.conversionOptions.format.supportsLossyQuality {
                JadeSlider(
                    label: localize("toolbox.image.quality"),
                    value: Binding(
                        get: { store.conversionOptions.compressionQuality * 100.0 },
                        set: { store.conversionOptions.compressionQuality = $0 / 100.0 }
                    ),
                    range: 20...100,
                    step: 5,
                    display: "\(Int((store.conversionOptions.compressionQuality * 100).rounded()))%",
                    readoutWidth: 48
                )
                .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -4))
            }

            HStack {
                Spacer()
                JadePill(localize("toolbox.image.convert"), icon: .convert, selected: true, height: 38, horizontalPadding: 16) {
                    Task { _ = await store.convertSelectedFilesToDesk() }
                }
                .disabled(store.selectedImageURLs.isEmpty)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 18, selected: isImageDropTargeted)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.conversionOptions.format.supportsLossyQuality)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.selectedImageURLs.isEmpty)
        .onDrop(of: [.fileURL], isTargeted: $isImageDropTargeted) { providers in
            handleDroppedURLs(providers) { urls in
                store.setSelectedImages(urls)
            }
        }
    }

    private func dropTarget(title: String, icon: JadeIconName, isTargeted: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(spacing: 8) {
            JadeIcon(name: icon, size: 30, style: .relief, useSemanticMaterial: true, active: isTargeted)
            Text(title)
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .multilineTextAlignment(.center)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 110)
        .jadeSurface(.inset, radius: 14)
        .overlay {
            shape.strokeBorder(
                isTargeted ? JadePalette.gemMid : JadePalette.divider.opacity(0.24),
                style: StrokeStyle(lineWidth: isTargeted ? 1.8 : 1, dash: [6, 5])
            )
            .allowsHitTesting(false)
        }
        .scaleEffect(isTargeted && !reduceMotion ? 1.012 : 1.0)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isTargeted)
    }

    // MARK: - Trailing Shortcut & Recent Tasks Rail (`26.4%`)

    private var shortcutRail: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    JadeIcon(name: .bolt, size: 22, style: .relief, useSemanticMaterial: true)
                    Text(localize("toolbox.quick.title"))
                        .font(JadeTypography.sectionHeader)
                }
                .accessibilityAddTraits(.isHeader)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                    quickActionTile(icon: .archive, title: localize("toolbox.zip.choose"), disabled: false) {
                        activeCategory = .zip
                        presentZipChooser()
                    }
                    quickActionTile(
                        icon: .unarchive,
                        title: localize("toolbox.zip.extractDesk"),
                        disabled: !(store.inspectedReport?.isSafe ?? false)
                    ) {
                        Task { _ = await store.extractSelectedEntriesToDesk() }
                    }
                    quickActionTile(icon: .image, title: localize("toolbox.image.choose"), disabled: false) {
                        activeCategory = .image
                        presentImageChooser()
                    }
                    quickActionTile(
                        icon: .convert,
                        title: localize("toolbox.image.convert"),
                        disabled: store.selectedImageURLs.isEmpty
                    ) {
                        Task { _ = await store.convertSelectedFilesToDesk() }
                    }
                }
            }
            .padding(14)
            .jadeSurface(.shell, radius: 20)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    JadeIcon(name: .clock, size: 22, style: .relief, useSemanticMaterial: true)
                    Text(localize("flow.studio.history.title"))
                        .font(JadeTypography.sectionHeader)
                    Spacer()
                }
                .accessibilityAddTraits(.isHeader)

                if store.tasks.isEmpty {
                    Text(localize("flow.studio.history.empty"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .frame(maxWidth: .infinity, minHeight: 78)
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(store.tasks.prefix(6)) { record in
                                TaskProgressRow(
                                    model: TaskProgressDisplayModel(record: record, title: localize("toolbox.sidebar.title")),
                                    statusText: localize(taskStatusKey(for: record.state)),
                                    cancelTitle: localize("component.action.cancel"),
                                    retryTitle: localize("component.action.retry"),
                                    onCancel: {
                                        Task { @MainActor in await store.cancelTask(id: record.id) }
                                    }
                                )
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .padding(14)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .jadeSurface(.shell, radius: 20)
        }
    }

    private func quickActionTile(icon: JadeIconName, title: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                JadeGlyph(icon, size: 42)
                Text(title)
                    .font(JadeTypography.captionMedium)
                    .foregroundStyle(disabled ? JadePalette.muted : JadePalette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 86, maxHeight: 86)
            .jadeSurface(.card, radius: 15)
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .jadeHoverTrigger()
        .disabled(disabled)
        .opacity(disabled ? 0.62 : 1)
    }

    // MARK: - Helpers

    private var dimensionOptions: [String] {
        [localize("toolbox.image.originalSize"), "2560 px", "1920 px", "1280 px"]
    }

    private func dimensionLabel(_ value: Int?) -> String {
        guard let value else { return localize("toolbox.image.originalSize") }
        return "\(value) px"
    }

    private func dimensionValue(from label: String) -> Int? {
        if label == localize("toolbox.image.originalSize") { return nil }
        return Int(label.replacingOccurrences(of: " px", with: ""))
    }

    private func violationSummary(_ violations: [ZipSecurityViolation]) -> String {
        guard let first = violations.first else { return localize("toolbox.zip.unsafe") }
        switch first {
        case .pathTraversal: return localize("toolbox.zip.violation.traversal")
        case .symbolicLink: return localize("toolbox.zip.violation.symlink")
        case .suspiciousCompressionRatio, .uncompressedBudgetExceeded, .entryCountExceeded:
            return localize("toolbox.zip.violation.bomb")
        case .encryptedArchiveUnsupported: return localize("toolbox.zip.violation.encrypted")
        case .unsupportedCompressionMethod, .corruptArchive, .crcMismatch:
            return localize("toolbox.zip.unsafe")
        }
    }

    private func presentZipChooser() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            store.inspectArchive(url: url)
        }
    }

    private func presentFolderDestinationChooser() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let dir = panel.url {
            Task { @MainActor in
                _ = await store.extractArchiveToFolder(destinationRoot: dir)
            }
        }
    }

    private func presentImageChooser() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            store.setSelectedImages(panel.urls)
        }
    }

    private func handleDroppedURLs(_ providers: [NSItemProvider], apply: @escaping @MainActor ([URL]) -> Void) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        for provider in fileProviders {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let rawURL = item as? URL {
                    url = rawURL
                } else {
                    url = nil
                }
                guard let url else { return }
                Task { @MainActor in
                    apply([url])
                }
            }
        }
        return true
    }

    private func taskStatusKey(for state: TaskState) -> String {
        switch state {
        case .queued, .running: "desk.task.status.running"
        case .succeeded: "desk.task.status.succeeded"
        case .failed: "desk.task.status.failed"
        case .cancelled: "desk.task.status.cancelled"
        }
    }
}
