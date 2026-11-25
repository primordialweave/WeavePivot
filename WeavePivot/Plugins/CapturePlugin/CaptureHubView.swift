import AppKit
import SwiftUI

/// V0.1 Captures workspace tab inside the unified Hub (`CORE-01`, `CAP-01`, ADR-014):
/// surfaces recent captures stored in Weave Desk, Screen Recording permission state,
/// and a direct launch action without V0.2 OCR/annotation bloat.
public struct CaptureHubView: View {
    @Bindable var deskStore: DeskStore
    let permissionState: PermissionState
    let localize: (String) -> String
    let onStartCapture: @MainActor () -> Void
    let onOpenPermissionSettings: @MainActor () -> Void
    let onPinAsset: @MainActor (WeaveAsset) -> Void
    let onExtractText: @MainActor (WeaveAsset) -> Void

    @State private var pendingRemovalIDs: Set<UUID>?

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

    private var captureAssets: [WeaveAsset] {
        deskStore.items.filter { asset in
            asset.kind == .image && asset.contentFingerprint.hasPrefix("capture-png:")
        }
    }

    private var permissionBadgeKind: StatusBadge.Kind {
        switch permissionState {
        case .granted: .succeeded
        case .notDetermined: .info
        case .denied, .revoked: .warning
        }
    }

    private var permissionStatusKey: String {
        switch permissionState {
        case .granted: "capture.permission.status.granted"
        case .notDetermined: "capture.permission.status.notDetermined"
        case .denied, .revoked: "capture.permission.status.denied"
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                StatusBadge(kind: permissionBadgeKind, text: localize(permissionStatusKey))

                if permissionState != .granted {
                    JadeButton(localize("component.permission.openSettings"), variant: .quiet, action: onOpenPermissionSettings)
                }

                Spacer()

                JadeButton(
                    localize("shortcut.action.captureRegion"),
                    systemIcon: .captureRegion,
                    variant: .primary,
                    surfaceStyle: .glass,
                    action: onStartCapture
                )
            }
            .padding(.horizontal, CGFloat(WeaveSpacing.lg.rawValue))
            .padding(.vertical, CGFloat(WeaveSpacing.md.rawValue))

            if captureAssets.isEmpty {
                EmptyStateView(
                    title: localize("capture.empty.title"),
                    subtitle: localize("capture.empty.subtitle"),
                    featureIcon: .captureToDesk,
                    actionTitle: localize("shortcut.action.captureRegion"),
                    onAction: onStartCapture
                )
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 220, maximum: 280), spacing: CGFloat(WeaveSpacing.md.rawValue))],
                        spacing: CGFloat(WeaveSpacing.md.rawValue)
                    ) {
                        ForEach(captureAssets) { asset in
                            AssetTile(
                                model: AssetTileModel(
                                    id: asset.id,
                                    kind: asset.kind,
                                    title: asset.defaultDisplayTitle,
                                    summary: asset.defaultSearchableText,
                                    metadataText: ClipboardStore.formattedByteCount(asset.byteCount),
                                    isExternalReference: false,
                                    isMissingSource: false,
                                    isPinned: asset.isPinned,
                                    isSelected: false,
                                    isDragSource: false,
                                    mistEnabled: deskStore.mistEnabled
                                ),
                                thumbnailImage: deskStore.thumbnails[asset.id],
                                removeTitle: localize("component.asset.removeReference"),
                                onTogglePin: { Task { await deskStore.togglePin(asset) } },
                                onRemove: { pendingRemovalIDs = [asset.id] }
                            )
                            .contextMenu {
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
                            }
                            .onAppear {
                                deskStore.ensureThumbnail(for: asset)
                            }
                            .onDrag {
                                deskStore.dragItemProvider(for: asset)
                            }
                        }
                    }
                    .padding(CGFloat(WeaveSpacing.lg.rawValue))
                }
            }
        }
        .background(WeaveColorToken.surfaceCanvas.color)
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
}
