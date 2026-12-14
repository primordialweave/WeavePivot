import AppKit
import CoreGraphics
import Foundation
import OSLog
import QuartzCore
import ScreenCaptureKit

/// Pure pixel-aligned geometry describing the collapsed menu-bar strip to freeze while
/// Assessment Mode briefly lifts for a Clock click (`ADR-033`).
public struct MenuBarGhostCurtainGeometry: Equatable, Sendable {
    /// Target `NSPanel` frame in global AppKit coordinates (bottom-left origin, points).
    public let appKitRect: CGRect
    /// Corresponding capture source rect in display-local Quartz coordinates (top-left origin, points).
    public let displayLocalSourceRect: CGRect
    /// Output bitmap width in backing pixels.
    public let pixelWidth: Int
    /// Output bitmap height in backing pixels.
    public let pixelHeight: Int
    /// Display backing scale factor (`1.0` or `2.0`).
    public let backingScaleFactor: CGFloat

    public init(
        appKitRect: CGRect,
        displayLocalSourceRect: CGRect,
        pixelWidth: Int,
        pixelHeight: Int,
        backingScaleFactor: CGFloat
    ) {
        self.appKitRect = appKitRect
        self.displayLocalSourceRect = displayLocalSourceRect
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.backingScaleFactor = backingScaleFactor
    }

    /// Computes the exact strip strictly to the left of the Clock so the Clock itself (and its
    /// native highlight / replayed click) stays uncovered.
    ///
    /// - On notched displays (`auxiliaryTopRightArea != nil`), covers only the right side of the
    ///   notch (`auxiliaryTopRightArea.minX ..< clockMinX`) so the physical notch, left app menus,
    ///   and left-side Wukong collar are never touched.
    /// - On non-notched displays, covers `screenFrame.minX ..< clockMinX` so hidden icons cannot
    ///   peek out anywhere along the bar.
    public nonisolated static func resolve(
        clockAppKitFrame: CGRect,
        screenFrame: CGRect,
        visibleFrame: CGRect?,
        auxiliaryTopRightArea: CGRect?,
        backingScaleFactor: CGFloat
    ) -> MenuBarGhostCurtainGeometry? {
        let scale = max(1, backingScaleFactor)
        let menuBarHeight: CGFloat
        if let visibleFrame {
            menuBarHeight = max(24, min(MenuBarClockClickBridge.menuBarHitZoneHeight, screenFrame.maxY - visibleFrame.maxY))
        } else {
            menuBarHeight = MenuBarClockClickBridge.menuBarHitZoneHeight
        }

        let minX: CGFloat
        if let rightArea = auxiliaryTopRightArea, rightArea.width > 0 {
            minX = max(screenFrame.minX, floor(rightArea.minX))
        } else {
            minX = screenFrame.minX
        }
        let maxX = min(
            screenFrame.maxX,
            floor(clockAppKitFrame.minX - MenuBarClockClickBridge.clockNeighborPadding)
        )
        let width = maxX - minX
        guard width >= 12, menuBarHeight >= 16 else { return nil }

        let appKitRect = CGRect(
            x: minX,
            y: screenFrame.maxY - menuBarHeight,
            width: width,
            height: menuBarHeight
        )
        let displayLocalSourceRect = CGRect(
            x: appKitRect.minX - screenFrame.minX,
            y: screenFrame.maxY - appKitRect.maxY,
            width: appKitRect.width,
            height: appKitRect.height
        )
        let pixelWidth = max(1, Int((displayLocalSourceRect.width * scale).rounded()))
        let pixelHeight = max(1, Int((displayLocalSourceRect.height * scale).rounded()))
        return MenuBarGhostCurtainGeometry(
            appKitRect: appKitRect,
            displayLocalSourceRect: displayLocalSourceRect,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            backingScaleFactor: scale
        )
    }
}

/// Protocol seam allowing deterministic unit tests for `MenuBarClockClickBridge` without
/// invoking live ScreenCaptureKit or AppKit windows.
@MainActor
public protocol MenuBarGhostCurtainControlling: AnyObject {
    /// Captures the collapsed menu bar strip left of the Clock and presents a click-through cover
    /// strictly above `statusWindow`. Returns `true` when the cover is live on screen.
    func present(
        clockAppKitFrame: CGRect,
        screenFrame: CGRect,
        visibleFrame: CGRect?,
        auxiliaryTopRightArea: CGRect?,
        displayID: CGDirectDisplayID,
        backingScaleFactor: CGFloat
    ) async -> Bool

    /// Immediately removes and releases any active cover.
    func dismiss()
}

/// Borderless non-activating panel that refuses AppKit's default menu-bar clamping so it can sit
/// flush over the top menu bar strip (`layer = statusWindow + 1`).
private final class MenuBarGhostCurtainPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Live public-API ghost curtain backed by `SCScreenshotManager.captureImage` + a reusable
/// non-activating click-through `NSPanel`.
///
/// Privacy & permission discipline:
/// - Checks `CGPreflightScreenCaptureAccess()` first and NEVER triggers a Screen Recording prompt.
/// - When Screen Recording is not already granted, returns `false` in O(1) so the Clock bridge
///   gracefully falls back to its short-blink path with zero extra delay.
/// - Reuses a single `isReleasedWhenClosed = false` panel dismissed exclusively via `orderOut(nil)`
///   (`TST-02`), and cleans up in `isolated deinit` (`BKD-12`).
@MainActor
public final class LiveMenuBarGhostCurtain: MenuBarGhostCurtainControlling {
    private static let logger = Logger(subsystem: "com.primordialweave.weavepivot", category: "MenuBarGhostCurtain")

    private var panel: MenuBarGhostCurtainPanel?
    private var contentLayerView: NSView?
    private var isVisible: Bool = false

    public init() {}

    isolated deinit {
        dismiss()
        panel = nil
        contentLayerView = nil
    }

    public func present(
        clockAppKitFrame: CGRect,
        screenFrame: CGRect,
        visibleFrame: CGRect?,
        auxiliaryTopRightArea: CGRect?,
        displayID: CGDirectDisplayID,
        backingScaleFactor: CGFloat
    ) async -> Bool {
        // Silently reuse already-granted Screen Recording access; NEVER prompt.
        guard CGPreflightScreenCaptureAccess() else {
            return false
        }
        guard displayID != kCGNullDirectDisplay,
              let geometry = MenuBarGhostCurtainGeometry.resolve(
                clockAppKitFrame: clockAppKitFrame,
                screenFrame: screenFrame,
                visibleFrame: visibleFrame,
                auxiliaryTopRightArea: auxiliaryTopRightArea,
                backingScaleFactor: backingScaleFactor
              ) else {
            return false
        }

        // Ensure no stale curtain obscures the fresh snapshot.
        dismiss()

        let cgImage: CGImage
        do {
            cgImage = try await Self.captureStrip(displayID: displayID, geometry: geometry)
        } catch {
            Self.logger.debug("Ghost curtain capture skipped: \(error.localizedDescription, privacy: .public)")
            return false
        }

        guard !Task.isCancelled else { return false }

        let targetPanel = ensurePanel(initialFrame: geometry.appKitRect)
        targetPanel.setFrame(geometry.appKitRect, display: false)
        if let view = contentLayerView {
            view.frame = NSRect(origin: .zero, size: geometry.appKitRect.size)
            view.wantsLayer = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.layer?.contentsScale = geometry.backingScaleFactor
            view.layer?.contentsGravity = .resize
            view.layer?.contents = cgImage
            CATransaction.commit()
        }
        targetPanel.orderFrontRegardless()
        targetPanel.displayIfNeeded()
        CATransaction.flush()
        isVisible = true
        return true
    }

    public func dismiss() {
        guard let panel else {
            isVisible = false
            return
        }
        if isVisible || panel.isVisible {
            panel.orderOut(nil)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentLayerView?.layer?.contents = nil
        CATransaction.commit()
        isVisible = false
    }

    private func ensurePanel(initialFrame: CGRect) -> MenuBarGhostCurtainPanel {
        if let existing = panel {
            return existing
        }
        let created = MenuBarGhostCurtainPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isReleasedWhenClosed = false
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.ignoresMouseEvents = true
        created.hidesOnDeactivate = false
        created.canHide = false
        created.animationBehavior = .none
        created.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        created.collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .ignoresCycle,
            .fullScreenAuxiliary,
            .transient,
        ]

        let view = NSView(frame: NSRect(origin: .zero, size: initialFrame.size))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        created.contentView = view

        panel = created
        contentLayerView = view
        return created
    }

    private nonisolated static func captureStrip(
        displayID: CGDirectDisplayID,
        geometry: MenuBarGhostCurtainGeometry
    ) async throws -> CGImage {
        let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = shareable.displays.first(where: { $0.displayID == displayID }) else {
            throw NSError(
                domain: "com.primordialweave.weavepivot.menubar.curtain",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Display \(displayID) not found in SCShareableContent"]
            )
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = geometry.displayLocalSourceRect
        config.width = geometry.pixelWidth
        config.height = geometry.pixelHeight
        config.scalesToFit = true
        config.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
