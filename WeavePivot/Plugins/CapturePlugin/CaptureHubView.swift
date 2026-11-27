import AppKit
import SwiftUI

/// Captures saved to Weave Desk and the entry point for a new region capture,
/// using the unified 3-column Jade layout (`15.6% / .infinity / 26.4%`) + bottom filmstrip.
public struct CaptureHubView: View {
    @Bindable var deskStore: DeskStore
    let permissionState: PermissionState
    let localize: (String) -> String
    let onStartCapture: @MainActor () -> Void
    let onOpenPermissionSettings: @MainActor () -> Void
    let onPinAsset: @MainActor (WeaveAsset) -> Void
    let onExtractText: @MainActor (WeaveAsset) -> Void

    @State private var selectedToolIndex = 0
    @State private var selectedCaptureID: UUID?
    @State private var zoomPercent = 100
    @State private var copiedAssetID: UUID?
    @State private var pendingRemovalIDs: Set<UUID>?

    private var annotationTools: [(icon: JadeIconName, titleKey: String)] {
        [
            (.cursor, "capture.tool.select"),
            (.rectShape, "capture.tool.rectangle"),
            (.arrowDiagonal, "capture.tool.arrow"),
            (.text, "capture.tool.text"),
            (.mosaic, "capture.tool.mosaic")
        ]
    }

    private var selectedCapture: WeaveAsset? {
        deskStore.captureItems.first { $0.id == selectedCaptureID } ?? deskStore.captureItems.first
    }

    public init(
        deskStore: DeskStore,
        permissionState: PermissionState,
        localize: @escaping (String) -> String,
        onStartCapture: @escaping @MainActor () -> Void,
        onOpenPermissionSettings: @escaping @MainActor () -> Void = {},
        onPinAsset: @escaping @MainActor (WeaveAsset) -> Void = { _ in },
        onExtractText: @escaping @MainActor (WeaveAsset) -> Void = { _ in }
    ) {
        self.deskStore = deskStore
        self.permissionState = permissionState
        self.localize = localize
        self.onStartCapture = onStartCapture
        self.onOpenPermissionSettings = onOpenPermissionSettings
        self.onPinAsset = onPinAsset
        self.onExtractText = onExtractText
    }

    public var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 10) {
                HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                    toolRail
                        .frame(width: geometry.size.width * JadeLayout.leadingColumnRatio)
                        .frame(maxHeight: .infinity)

                    canvasColumn
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    inspectorColumn
                        .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                        .frame(maxHeight: .infinity)
                }
                .frame(maxHeight: .infinity)

                filmstrip
                    .frame(height: 108)
            }
            .padding(.bottom, 2)
        }
        .foregroundStyle(JadePalette.ink)
        .onChange(of: selectedCapture?.id, initial: true) { _, id in
            selectedCaptureID = id
            if let asset = selectedCapture {
                deskStore.ensureThumbnail(for: asset)
            }
        }
        .sheet(
            isPresented: Binding(
                get: { pendingRemovalIDs != nil },
                set: { if !$0 { pendingRemovalIDs = nil } }
            )
        ) {
            ConfirmSheet(
                model: ConfirmSheetModel(
                    title: localize("desk.remove.confirmTitle"),
                    scopeSummary: localize("desk.remove.confirmScope"),
                    externalFilesNotice: localize("component.confirm.externalSafe"),
                    confirmTitle: localize("component.asset.removeReference"),
                    cancelTitle: localize("component.action.cancel")
                ),
                onCancel: { pendingRemovalIDs = nil },
                onConfirm: {
                    let ids = pendingRemovalIDs ?? []
                    pendingRemovalIDs = nil
                    Task { await deskStore.removeAssets(ids: ids) }
                }
            )
        }
        .task {
            await deskStore.reload()
        }
    }

    // MARK: - Leading Tool Rail (`15.6%`)

    private var toolRail: some View {
        VStack(alignment: .leading, spacing: 8) {
            JadePill(
                localize("shortcut.action.captureRegion"),
                icon: .capture,
                selected: true,
                height: 38,
                horizontalPadding: 11,
                fullWidth: true,
                action: onStartCapture
            )

            VStack(spacing: 3) {
                ForEach(annotationTools.indices, id: \.self) { index in
                    let tool = annotationTools[index]
                    JadeSelectableRow(
                        localize(tool.titleKey),
                        selected: selectedToolIndex == index,
                        height: 42,
                        radius: 12,
                        fontSize: 15,
                        horizontalPadding: 8,
                        spacing: 8
                    ) {
                        selectedToolIndex = index
                    } leading: {
                        JadeIcon(
                            name: tool.icon,
                            size: 23,
                            style: selectedToolIndex == index ? .relief : .duoJade,
                            useSemanticMaterial: true
                        )
                        .frame(width: 24)
                    }
                }
            }
            .padding(5)
            .jadeSurface(.inset, radius: 15)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
    }

    // MARK: - Center Canvas (`.infinity`)

    private var canvasColumn: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                JadeDropdown(
                    label: localize("capture.sidebar.title"),
                    value: Binding(
                        get: { "\(zoomPercent)%" },
                        set: { zoomPercent = Int($0.replacingOccurrences(of: "%", with: "")) ?? 100 }
                    ),
                    options: ["50%", "75%", "100%", "125%"],
                    height: 36,
                    radius: 18,
                    fontSize: 14.5,
                    horizontalPadding: 10,
                    fixedWidth: 96
                )

                JadeIconButton(icon: .capture, title: "100%", size: 36) {
                    zoomPercent = 100
                }

                Spacer(minLength: 0)

                if let asset = selectedCapture {
                    JadePill(localize("capture.action.ocr"), icon: .ocr, emphasis: .soft, height: 36, horizontalPadding: 12) {
                        onExtractText(asset)
                    }
                    JadePill(localize("capture.action.pin"), icon: .pin, emphasis: .regular, height: 36, horizontalPadding: 12) {
                        onPinAsset(asset)
                    }
                }
            }

            if permissionState == .denied || permissionState == .revoked {
                permissionNotice
            }

            ZStack {
                if let asset = selectedCapture {
                    if let thumb = deskStore.thumbnails[asset.id] {
                        if deskStore.mistEnabled {
                            VStack(spacing: 8) {
                                JadeIcon(name: .shield, size: 38, style: .relief)
                                Text(MistShieldMask.fixedPlaceholder)
                                    .font(JadeTypography.label)
                                    .foregroundStyle(JadePalette.muted)
                            }
                        } else {
                            GeometryReader { proxy in
                                let scale = CGFloat(zoomPercent) / 100.0
                                Image(nsImage: thumb)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(
                                        maxWidth: max(120, (proxy.size.width - 36) * scale),
                                        maxHeight: max(120, (proxy.size.height - 32) * scale)
                                    )
                                    .clipShape(.rect(cornerRadius: 12))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(.white.opacity(0.72), lineWidth: 1)
                                    }
                                    .shadow(color: JadePalette.deep.opacity(0.14), radius: 10, y: 4)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            .onDrag { deskStore.dragItemProvider(for: asset) }
                            .contextMenu { captureContextMenu(for: asset) }
                        }
                    } else {
                        ProgressView()
                            .onAppear { deskStore.ensureThumbnail(for: asset) }
                    }
                } else {
                    VStack(spacing: 12) {
                        JadeIcon(name: .capture, size: 44, style: .relief)
                        Text(localize("capture.empty.title"))
                            .font(JadeTypography.sectionHeader)
                            .foregroundStyle(JadePalette.secondaryInk)
                        Text(localize("capture.empty.subtitle"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 320)
                        JadePill(localize("shortcut.action.captureRegion"), icon: .capture, selected: true, height: 38) {
                            onStartCapture()
                        }
                    }
                    .padding(20)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .jadeSurface(.inset, radius: 18)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 9)
        .frame(maxHeight: .infinity)
        .jadeSurface(.shell, radius: 21)
    }

    // MARK: - Trailing Inspector (`26.4%`)

    private var inspectorColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                JadeGlyph(.capture, size: 38)
                Text(localize("capture.sidebar.title"))
                    .font(.system(size: 19, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            if let asset = selectedCapture {
                let copied = copiedAssetID == asset.id

                JadeSectionHeader(localize("detail.section.info"), showsRule: true)

                VStack(spacing: 0) {
                    JadeDetailRow(title: localize("detail.field.name"), value: asset.defaultDisplayTitle, icon: "doc")
                    JadeDetailRow(title: localize("detail.field.type"), value: localize("clipboard.filter.image"), icon: "photo")
                    JadeDetailRow(title: localize("detail.field.size"), value: ClipboardStore.formattedByteCount(asset.byteCount), icon: "doc.zipper")
                    JadeDetailRow(title: localize("detail.field.time"), value: ClipboardStore.relativeTimeLabel(for: asset.updatedAt, localize: localize), icon: "clock")
                }

                Spacer(minLength: 4)

                VStack(spacing: 8) {
                    JadePill(
                        localize(copied ? "clipboard.copied" : "capture.action.copy"),
                        icon: copied ? .check : .copy,
                        selected: true,
                        height: 38,
                        fullWidth: true
                    ) {
                        copyCapture(asset)
                    }
                    JadePill(
                        localize("capture.action.pin"),
                        icon: .pin,
                        emphasis: .soft,
                        height: 36,
                        fullWidth: true
                    ) {
                        onPinAsset(asset)
                    }
                    JadePill(
                        localize("capture.action.ocr"),
                        icon: .ocr,
                        emphasis: .regular,
                        height: 36,
                        fullWidth: true
                    ) {
                        onExtractText(asset)
                    }
                    JadePill(
                        localize("component.asset.removeReference"),
                        icon: .trash,
                        emphasis: .regular,
                        height: 36,
                        fullWidth: true
                    ) {
                        pendingRemovalIDs = [asset.id]
                    }
                }
            } else {
                VStack(spacing: 8) {
                    JadeIcon(name: .image, size: 34, style: .relief)
                    Text(localize("capture.empty.title"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.muted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
    }

    // MARK: - Bottom Filmstrip (`height: 108`)

    private var filmstrip: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Text(localize("capture.filmstrip.title"))
                    .font(JadeTypography.control)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                JadeBadge(count: deskStore.captureItems.count, style: .subtle, compact: true)
            }
            .frame(minWidth: 96, alignment: .leading)

            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(deskStore.captureItems) { asset in
                        let isSelected = selectedCapture?.id == asset.id
                        Button {
                            selectedCaptureID = asset.id
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                if let thumb = deskStore.thumbnails[asset.id], !deskStore.mistEnabled {
                                    Image(nsImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    ZStack {
                                        JadePalette.recessedWell
                                        JadeIcon(name: deskStore.mistEnabled ? .shield : .image, size: 22, style: .relief)
                                    }
                                }
                                if isSelected {
                                    JadeCheckBadge(selected: true, size: 20)
                                        .padding(4)
                                }
                            }
                            .frame(width: 104, height: 70)
                            .clipShape(.rect(cornerRadius: 10))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isSelected ? JadePalette.gemMid : .white.opacity(0.76), lineWidth: isSelected ? 2 : 1)
                            }
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.96))
                        .accessibilityLabel(asset.defaultDisplayTitle)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .onAppear { deskStore.ensureThumbnail(for: asset) }
                        .onDrag { deskStore.dragItemProvider(for: asset) }
                        .contextMenu { captureContextMenu(for: asset) }
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(JadePalette.divider.opacity(0.16))
                .frame(width: 1, height: 54)

            JadeCaptionAction(
                icon: .copy,
                title: localize("capture.action.copy"),
                height: 64,
                elevated: false
            ) {
                if let asset = selectedCapture { copyCapture(asset) }
            }
            .disabled(selectedCapture == nil)

            JadeCaptionAction(
                icon: .pin,
                title: localize("capture.action.pin"),
                height: 64,
                elevated: false
            ) {
                if let asset = selectedCapture { onPinAsset(asset) }
            }
            .disabled(selectedCapture == nil)

            JadeCaptionAction(
                icon: .ocr,
                title: localize("capture.action.ocr"),
                height: 64,
                elevated: false
            ) {
                if let asset = selectedCapture { onExtractText(asset) }
            }
            .disabled(selectedCapture == nil)

            JadeCaptionAction(
                icon: .trash,
                title: localize("component.asset.removeReference"),
                height: 64,
                elevated: false
            ) {
                if let asset = selectedCapture { pendingRemovalIDs = [asset.id] }
            }
            .disabled(selectedCapture == nil)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .jadeSurface(.shell, radius: 21)
    }

    private var permissionNotice: some View {
        HStack(spacing: 10) {
            JadeIcon(name: .info, size: 20, style: .relief, material: .amberHoney)
            Text(localize("capture.permission.status.denied"))
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.ink)
            Spacer()
            JadePill(
                localize("component.permission.openSettings"),
                emphasis: .soft,
                height: 30,
                horizontalPadding: 11,
                action: onOpenPermissionSettings
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 13)
    }

    @ViewBuilder
    private func captureContextMenu(for asset: WeaveAsset) -> some View {
        Button {
            copyCapture(asset)
        } label: {
            Label(localize("capture.action.copy"), systemImage: "document.on.document")
        }
        Button {
            onPinAsset(asset)
        } label: {
            Label(localize("capture.action.pin"), systemImage: WeaveSystemIcon.clipboardPin.preferredSymbolName)
        }
        Button {
            onExtractText(asset)
        } label: {
            Label(localize("capture.action.ocr"), systemImage: WeaveSystemIcon.captureExtractText.preferredSymbolName)
        }
        Button(role: .destructive) {
            pendingRemovalIDs = [asset.id]
        } label: {
            Label(localize("component.asset.removeReference"), systemImage: "trash")
        }
    }

    private func copyCapture(_ asset: WeaveAsset) {
        Task {
            guard await deskStore.copyToPasteboard(asset) else { return }
            copiedAssetID = asset.id
            try? await Task.sleep(for: .seconds(0.9))
            if copiedAssetID == asset.id { copiedAssetID = nil }
        }
    }
}
