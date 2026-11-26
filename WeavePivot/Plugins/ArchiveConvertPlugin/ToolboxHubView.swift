import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// V0.2 Safe ZIP Archive Inspector & Non-Destructive ImageIO Converter (`ARCH-01`, `PROTO-ARCH-01`).
public struct ToolboxHubView: View {
    @Bindable var store: ArchiveConvertStore
    let localize: (String) -> String

    @State private var isZipDropTargeted = false
    @State private var isImageDropTargeted = false

    public init(store: ArchiveConvertStore, localize: @escaping (String) -> String) {
        self.store = store
        self.localize = localize
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.md.rawValue)) {
                headerBar

                HStack(alignment: .top, spacing: CGFloat(WeaveSpacing.md.rawValue)) {
                    zipInspectorCard
                    imageConverterCard
                }

                if let error = store.lastErrorMessage {
                    StatusBadge(kind: .error, text: error)
                }

                taskQueueSection
            }
            .padding(CGFloat(WeaveSpacing.lg.rawValue))
        }
        .background(WeaveColorToken.surfaceCanvas.color)
        .task {
            store.observeTasks()
        }
    }

    private var headerBar: some View {
        HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            WeaveIcons.system(.archiveBrowse)
                .foregroundStyle(WeaveColorToken.jadeDeep.color)
            Text(localize("toolbox.sidebar.title"))
                .font(WeaveTypography.sectionTitle.font)
                .foregroundStyle(WeaveColorToken.textPrimary.color)
            Spacer()
        }
    }

    private var zipInspectorCard: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            HStack {
                WeaveIcons.system(.archiveCompress)
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                Text(localize("toolbox.zip.title"))
                    .font(WeaveTypography.body.font.weight(.semibold))
                Spacer()
                JadeButton(localize("toolbox.zip.choose"), systemIcon: .fileOpen, variant: .secondary) {
                    presentZipChooser()
                }
            }

            if let report = store.inspectedReport {
                if report.isSafe {
                    let sizeSummary = "\(ClipboardStore.formattedByteCount(Int64(report.totalCompressedBytes))) → \(ClipboardStore.formattedByteCount(Int64(report.totalUncompressedBytes)))"
                    StatusBadge(kind: .succeeded, text: "\(localize("toolbox.zip.safePass")) · \(sizeSummary)")
                } else {
                    StatusBadge(kind: .error, text: violationSummary(report.violations))
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(report.entries) { entry in
                            HStack(spacing: 6) {
                                if !entry.isDirectory {
                                    Toggle("", isOn: Binding(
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
                                    .toggleStyle(.checkbox)
                                }
                                Text(entry.path)
                                    .font(WeaveTypography.caption.monospacedDigitFont)
                                    .lineLimit(1)
                                Spacer()
                                if !entry.isDirectory {
                                    Text(ClipboardStore.formattedByteCount(Int64(entry.uncompressedBytes)))
                                        .font(WeaveTypography.compactLabel.monospacedDigitFont)
                                        .foregroundStyle(WeaveColorToken.textSecondary.color)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .frame(minHeight: 160, maxHeight: 240)
                .padding(CGFloat(WeaveSpacing.xs.rawValue))
                .background(WeaveColorToken.surfacePanelSubtle.color, in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))

                HStack {
                    JadeButton(localize("toolbox.zip.extractDesk"), systemIcon: .fileImport, variant: .secondary) {
                        Task { @MainActor in
                            _ = await store.extractSelectedEntriesToDesk()
                        }
                    }
                    .disabled(!report.isSafe)

                    Spacer()

                    JadeButton(localize("toolbox.zip.extractFolder"), systemIcon: .archiveExtract, variant: .primary) {
                        presentFolderDestinationChooser()
                    }
                    .disabled(!report.isSafe)
                }
            } else {
                EmptyStateView(
                    title: localize("toolbox.zip.emptyTitle"),
                    subtitle: localize("toolbox.zip.emptySubtitle"),
                    systemIcon: .archiveBrowse
                )
                .frame(minHeight: 190)
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .frame(maxWidth: .infinity, alignment: .leading)
        .weaveSolidCard(radius: .md, selected: isZipDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isZipDropTargeted) { providers in
            handleDroppedURLs(providers) { urls in
                if let zipURL = urls.first {
                    store.inspectArchive(url: zipURL)
                }
            }
        }
    }

    private var imageConverterCard: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            HStack {
                WeaveIcons.system(.capturePreview)
                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                Text(localize("toolbox.image.title"))
                    .font(WeaveTypography.body.font.weight(.semibold))
                Spacer()
                JadeButton(localize("toolbox.image.choose"), systemIcon: .fileOpen, variant: .secondary) {
                    presentImageChooser()
                }
            }

            if !store.selectedImageURLs.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(store.selectedImageURLs, id: \.path) { url in
                            HStack {
                                WeaveIcons.system(.capturePreview)
                                    .font(.system(size: 11))
                                    .foregroundStyle(WeaveColorToken.jadeDeep.color)
                                Text(url.lastPathComponent)
                                    .font(WeaveTypography.caption.font)
                                    .lineLimit(1)
                                Spacer()
                            }
                        }
                    }
                }
                .frame(minHeight: 80, maxHeight: 130)
                .padding(CGFloat(WeaveSpacing.xs.rawValue))
                .background(WeaveColorToken.surfacePanelSubtle.color, in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
            }

            Picker(localize("toolbox.image.format"), selection: $store.conversionOptions.format) {
                ForEach(ImageOutputFormat.allCases) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                Picker("", selection: Binding(
                    get: { store.conversionOptions.maxPixelDimension ?? 0 },
                    set: { store.conversionOptions.maxPixelDimension = $0 == 0 ? nil : $0 }
                )) {
                    Text(localize("toolbox.image.originalSize")).tag(0)
                    Text("2560 px").tag(2560)
                    Text("1920 px").tag(1920)
                    Text("1280 px").tag(1280)
                }
                .labelsHidden()
                .frame(width: 112)

                Toggle(localize("toolbox.image.stripMetadata"), isOn: $store.conversionOptions.stripMetadata)
                    .toggleStyle(.checkbox)
            }

            if store.conversionOptions.format.supportsLossyQuality {
                HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    Text("\(Int((store.conversionOptions.compressionQuality * 100).rounded()))%")
                        .font(WeaveTypography.compactLabel.monospacedDigitFont)
                        .frame(width: 42, alignment: .leading)
                    Slider(value: $store.conversionOptions.compressionQuality, in: 0.2...1.0, step: 0.05)
                }
            }

            Spacer(minLength: 8)

            HStack {
                Spacer()
                JadeButton(localize("toolbox.image.convert"), systemIcon: .flowStart, variant: .primary) {
                    Task { @MainActor in
                        _ = await store.convertSelectedFilesToDesk()
                    }
                }
                .disabled(store.selectedImageURLs.isEmpty)
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .frame(maxWidth: .infinity, alignment: .leading)
        .weaveSolidCard(radius: .md, selected: isImageDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isImageDropTargeted) { providers in
            handleDroppedURLs(providers) { urls in
                store.setSelectedImages(urls)
            }
        }
    }

    @ViewBuilder
    private var taskQueueSection: some View {
        if !store.tasks.isEmpty {
            VStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                ForEach(store.tasks.prefix(4)) { record in
                    TaskProgressRow(
                        model: TaskProgressDisplayModel(record: record, title: localize("toolbox.sidebar.title")),
                        statusText: localize(taskStatusKey(for: record.state)),
                        cancelTitle: localize("component.action.cancel"),
                        retryTitle: localize("component.action.retry"),
                        onCancel: {
                            Task { @MainActor in
                                await store.cancelTask(id: record.id)
                            }
                        }
                    )
                }
            }
        }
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
