import AppKit
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

/// Narrow service-layer contract decoupling `CapturePlugin` from `DeskPlugin.DeskStore` (`BKD-03`).
/// Concrete stores annotated with `@Observable` retain full SwiftUI observation tracking through
/// existential references via Swift's runtime `ObservationRegistrar`.
@MainActor
public protocol CaptureDeskBacking: AnyObject {
    var captureItems: [WeaveAsset] { get }
    var mistEnabled: Bool { get }
    var thumbnails: [UUID: NSImage] { get }

    func ensureThumbnail(for asset: WeaveAsset)
    func dragItemProvider(for asset: WeaveAsset) -> NSItemProvider
    func removeCaptures(ids: Set<UUID>) async
    func reload() async
    @discardableResult
    func previewWithQuickLook(_ asset: WeaveAsset) async -> Bool
    @discardableResult
    func copyToPasteboard(_ asset: WeaveAsset, board: NSPasteboard) async -> Bool
    @discardableResult
    func promoteCaptureToDesk(_ asset: WeaveAsset) async -> WeaveAsset?
    @discardableResult
    func saveTextToDesk(_ text: String, title: String?) async -> WeaveAsset?
}

public extension CaptureDeskBacking {
    @discardableResult
    func previewWithQuickLook(_ asset: WeaveAsset) async -> Bool { false }

    @discardableResult
    func copyToPasteboard(_ asset: WeaveAsset) async -> Bool {
        await copyToPasteboard(asset, board: .general)
    }

    @discardableResult
    func saveTextToDesk(_ text: String, title: String? = nil) async -> WeaveAsset? { nil }
}
