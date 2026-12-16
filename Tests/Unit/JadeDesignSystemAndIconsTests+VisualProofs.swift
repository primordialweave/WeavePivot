import AppKit
import Darwin
import QuickLookUI
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveArchiveConvertPlugin
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveDeskPlugin
@testable import WeaveFlowPlugin
@testable import WeaveMediaControlPlugin

@MainActor

extension JadeDesignSystemAndIconsTests {
    func testStatusMenuKeepsABodyAndAnchorsToTheClickedDisplay() throws {
        let primaryButton = CGRect(x: 24, y: 876, width: 20, height: 24)
        let secondary = CGRect(x: 1440, y: -50, width: 1280, height: 800)
        let pointer = CGPoint(x: 2480, y: 738)
        let anchor = try XCTUnwrap(JadeMenuPlacement.menuBarAnchor(
            buttonFrame: primaryButton, pointer: pointer, screenFrame: secondary, thickness: 24
        ))
        XCTAssertEqual(anchor.midX, pointer.x)
        XCTAssertEqual(anchor.maxY, secondary.maxY)
        let entries: [JadeMenuEntry] = [
            .divider(), .submenu("Compartments", id: "compartments", items: [.item("Desk") {}]),
            .item("Open Golden Weft", id: "weft") {}
        ]
        let size = JadeMenuPlacement.bodySize(
            from: .zero, padding: .forElevation(.menu, arrowEdge: .top), arrowEdge: .top,
            entries: entries, viewportHeight: 62
        )
        XCTAssertEqual(size.height, 62)
        XCTAssertGreaterThanOrEqual(size.width, 168)
        let layout = JadeMenuPlacement.resolveDropdown(bodySize: size, anchorFrame: anchor, visibleScreenFrame: secondary)
        XCTAssertLessThanOrEqual(layout.origin.y + layout.totalSize.height, anchor.minY)
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: nil, step: 1), "compartments")
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: "compartments", step: 1), "weft")
    }

    func testTopStageMenuUsesWarmDarkChromeWithOpaqueAccessibilityFallback() throws {
        let menu = JadeMenuSurface(
            entries: [.item("Island", icon: .weaveIsland, shortcut: "⌥Space") {}],
            highlight: JadeMenuHighlightModel(),
            onExecute: { _ in }
        )
        .padding(16)
        .environment(\.colorScheme, .light)
        .environment(\.jadeForceOpaqueFallback, true)
        let image = try XCTUnwrap(ImageRenderer(content: menu
            .environment(\.jadeSurfacePalette, .obsidianGold)
            .environment(\.jadeAccentMaterial, .obsidianGold)
        ).cgImage)
        let pixel = try XCTUnwrap(NSBitmapImageRep(cgImage: image)
            .colorAt(x: 22, y: image.height / 2)?
            .usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(pixel.alphaComponent, 0.98)
        XCTAssertLessThan(pixel.redComponent, 0.4)
        XCTAssertGreaterThanOrEqual(pixel.redComponent, pixel.blueComponent)
    }

    func testJadeTooltipPlacementFlipsNearTopEdgeAndClampsInsideScreen() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: 140, height: 32)

        // Normal middle anchor places tooltip above the anchor with 6 pt gap.
        let midAnchor = CGRect(x: 700, y: 400, width: 32, height: 32)
        let aboveOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: midAnchor,
            visibleScreenFrame: screen,
            placement: .automatic
        )
        XCTAssertEqual(aboveOrigin.y, midAnchor.maxY + 6, accuracy: 1)
        XCTAssertEqual(aboveOrigin.x, midAnchor.midX - size.width / 2, accuracy: 1)

        // Anchor near top screen edge automatically flips below the anchor.
        let topAnchor = CGRect(x: 700, y: 868, width: 32, height: 28)
        let flippedOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: topAnchor,
            visibleScreenFrame: screen,
            placement: .automatic
        )
        XCTAssertEqual(flippedOrigin.y, topAnchor.minY - 6 - size.height, accuracy: 1)

        // Left and right edge clamping stay within 8 pt screen margin.
        let leftAnchor = CGRect(x: 4, y: 400, width: 24, height: 24)
        let leftOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: leftAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(leftOrigin.x, 8, accuracy: 1)

        let rightAnchor = CGRect(x: 1412, y: 400, width: 24, height: 24)
        let rightOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: rightAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(rightOrigin.x, screen.maxX - 8 - size.width, accuracy: 1)

        // Bubble renders cleanly in both standard and opaque fallback modes.
        let bubble = JadeTooltipBubble("置顶", detail: "玉簪定针", icon: .pin, shortcut: "⌘P").padding(16)
        let normal = ImageRenderer(content: bubble)
        normal.scale = 2
        XCTAssertNotNil(normal.cgImage)

        let fallback = ImageRenderer(content: bubble.environment(\.jadeForceOpaqueFallback, true))
        fallback.scale = 2
        XCTAssertNotNil(fallback.cgImage)

        // Compact tooltips shrink-wrap tightly to content while long details cap at 272 pt.
        let compactSize = NSHostingView(rootView: JadeTooltipBubble("复制", icon: .copy, shortcut: "⌘C")).fittingSize
        XCTAssertLessThan(compactSize.width, 150, "Compact JadeTooltipBubble should hug its content width")

        let longDetailSize = NSHostingView(
            rootView: JadeTooltipBubble(
                "设计系统",
                detail: "这是一段故意超长的悬停辅助说明文字用于验证气泡在最大宽度上限处优雅折行而不会无限制拉宽",
                icon: .designSystem
            )
        ).fittingSize
        XCTAssertLessThanOrEqual(longDetailSize.width, 274, "Detailed JadeTooltipBubble should cap at 272 pt max width")

        // Presenter dismiss is safe and idempotent when no tooltip is visible.
        let token = UUID()
        JadeTooltipPresenter.shared.dismiss(token: token)
        XCTAssertFalse(JadeTooltipPresenter.shared.isVisible)
    }

    func testJadeMenuPlacementNavigationAndSurfaceRendering() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let menuSize = CGSize(width: 200, height: 140)

        // Dropdown opens below anchor when space permits.
        let midAnchor = CGRect(x: 300, y: 500, width: 120, height: 34)
        let belowOrigin = JadeMenuPlacement.computeDropdownOrigin(
            menuSize: menuSize,
            anchorFrame: midAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(belowOrigin.x, midAnchor.minX, accuracy: 1)
        XCTAssertEqual(belowOrigin.y, midAnchor.minY - 6 - menuSize.height, accuracy: 1)

        // Dropdown near screen bottom flips cleanly above the anchor.
        let bottomAnchor = CGRect(x: 300, y: 40, width: 120, height: 34)
        let flippedOrigin = JadeMenuPlacement.computeDropdownOrigin(
            menuSize: menuSize,
            anchorFrame: bottomAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(flippedOrigin.y, bottomAnchor.maxY + 6, accuracy: 1)

        // Context menu flips left and above when cursor is near bottom-right corner.
        let cornerCursor = CGPoint(x: 1410, y: 50)
        let contextOrigin = JadeMenuPlacement.computeContextOrigin(
            menuSize: menuSize,
            cursorPoint: cornerCursor,
            visibleScreenFrame: screen
        )
        XCTAssertLessThanOrEqual(contextOrigin.x + menuSize.width, screen.maxX - 8)
        XCTAssertGreaterThanOrEqual(contextOrigin.y, cornerCursor.y)

        // Submenu flips left when parent menu is close to right screen edge.
        let rightParent = CGRect(x: 1230, y: 400, width: 200, height: 140)
        let subOrigin = JadeMenuPlacement.computeSubmenuOrigin(
            submenuSize: CGSize(width: 180, height: 90),
            parentMenuFrame: rightParent,
            rowTopOffsetFromMenuTop: 32,
            visibleScreenFrame: screen
        )
        XCTAssertLessThan(subOrigin.x, rightParent.minX)

        // Keyboard focus navigation skips sections, dividers, and disabled items.
        let entries: [JadeMenuEntry] = [
            .section("Header", id: "s"),
            .item("One", id: "a", icon: .copy) {},
            .divider(id: "d"),
            .item("Disabled", id: "off", enabled: false) {},
            .item("Two", id: "b", icon: .trash, role: .destructive) {}
        ]
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: nil, step: 1), "a")
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: "a", step: 1), "b")
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: "b", step: 1), "a")
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: "a", step: -1), "b")

        // JadeMenuSurface renders cleanly in standard and opaque fallback modes.
        let highlight = JadeMenuHighlightModel()
        highlight.highlightedID = "a"
        let surface = JadeMenuSurface(entries: entries, highlight: highlight, onExecute: { _ in }).padding(16)
        let normal = ImageRenderer(content: surface)
        normal.scale = 2
        XCTAssertNotNil(normal.cgImage)

        let fallback = ImageRenderer(content: surface.environment(\.jadeForceOpaqueFallback, true))
        fallback.scale = 2
        XCTAssertNotNil(fallback.cgImage)

        // Dismiss is safe and idempotent when no menu is presented.
        JadeMenuPresenter.shared.dismiss()
        XCTAssertFalse(JadeMenuPresenter.shared.isVisible)
    }

    func testJadePopoverAlertSpinnerSkeletonAndToastPrimitives() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let popSize = CGSize(width: 260, height: 180)

        // Bottom-anchored popover flips above when anchor is near bottom edge.
        let lowAnchor = CGRect(x: 500, y: 40, width: 100, height: 32)
        let flippedUp = JadePopoverPlacement.computeOrigin(
            popoverSize: popSize,
            anchorFrame: lowAnchor,
            visibleScreenFrame: screen,
            preferredEdge: .bottom
        )
        XCTAssertEqual(flippedUp.y, lowAnchor.maxY + 7, accuracy: 1)

        // Top-anchored popover flips below when anchor is near top edge.
        let highAnchor = CGRect(x: 500, y: 850, width: 100, height: 32)
        let flippedDown = JadePopoverPlacement.computeOrigin(
            popoverSize: popSize,
            anchorFrame: highAnchor,
            visibleScreenFrame: screen,
            preferredEdge: .top
        )
        XCTAssertEqual(flippedDown.y, highAnchor.minY - 7 - popSize.height, accuracy: 1)

        // Leading-anchored popover near left edge flips to trailing side and clamps inside margin.
        let leftAnchor = CGRect(x: 20, y: 400, width: 40, height: 32)
        let flippedRight = JadePopoverPlacement.computeOrigin(
            popoverSize: popSize,
            anchorFrame: leftAnchor,
            visibleScreenFrame: screen,
            preferredEdge: .leading
        )
        XCTAssertGreaterThanOrEqual(flippedRight.x, leftAnchor.maxX)

        // Toast placement centers horizontally near bottom of host window and clamps inside screen.
        let hostFrame = CGRect(x: 200, y: 120, width: 1000, height: 680)
        let toastSize = CGSize(width: 180, height: 36)
        let toastOrigin = JadeToastPlacement.computeOrigin(
            toastSize: toastSize,
            hostFrame: hostFrame,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(toastOrigin.x, hostFrame.midX - toastSize.width / 2, accuracy: 1)
        XCTAssertEqual(toastOrigin.y, hostFrame.minY + JadeToastPlacement.defaultBottomInset, accuracy: 1)

        // Render all P0/P1/P2 primitives in both standard and opaque fallback modes.
        let primitives = VStack(spacing: 12) {
            JadePopoverSurface {
                Text("Popover").padding(12)
            }
            JadeAlertDialog(
                tone: .warning,
                title: "Conflict",
                message: "A sample with this name already exists.",
                confirmTitle: "Keep Both",
                cancelTitle: "Cancel",
                onCancel: {},
                onConfirm: {}
            )
            HStack(spacing: 8) {
                JadeSpinner(size: 18)
                JadeDivider(orientation: .vertical).frame(height: 18)
                JadeSkeleton(width: 120, height: 12)
                JadeToastBubble(item: JadeToastItem(tone: .success, title: "Copied"))
            }
        }
        .padding(16)

        for fallback in [false, true] {
            let cgImage = renderInteractiveViewCGImage(
                primitives
                    .environment(\.jadeForceOpaqueFallback, fallback)
                    .environment(\.colorScheme, .light),
                size: CGSize(width: 520, height: 420),
                scale: 2
            )
            XCTAssertNotNil(cgImage, "Failed to render P0-P2 primitives (fallback=\(fallback))")
        }

        JadePopoverPresenter.shared.dismiss()
        XCTAssertFalse(JadePopoverPresenter.shared.isVisible)
        JadeToastPresenter.shared.dismiss()
        XCTAssertFalse(JadeToastPresenter.shared.isVisible)
    }

    func testJadeCalloutShapeGeometryDirectionalPlacementAndVisualProofs() throws {
        // 1. JadeCalloutShape exact geometry, 4-edge symmetry, inset(by:) parallelism, and tiny-rect safety.
        let rect = CGRect(x: 0, y: 0, width: 240, height: 140)
        for edge in JadeCalloutArrowEdge.allCases {
            for offset in [nil as CGFloat?, 12.0, 70.0, 228.0] {
                let shape = JadeCalloutShape(metrics: .popover, arrow: JadeCalloutArrow(edge: edge, offset: offset))
                let outerPath = shape.path(in: rect)
                let outerBounds = outerPath.boundingRect
                XCTAssertFalse(outerPath.isEmpty, "Path should not be empty for edge=\(edge) offset=\(String(describing: offset))")
                XCTAssertEqual(outerBounds.minX, rect.minX, accuracy: 0.2, "edge=\(edge)")
                XCTAssertEqual(outerBounds.minY, rect.minY, accuracy: 0.2, "edge=\(edge)")
                XCTAssertEqual(outerBounds.maxX, rect.maxX, accuracy: 0.2, "edge=\(edge)")
                XCTAssertEqual(outerBounds.maxY, rect.maxY, accuracy: 0.2, "edge=\(edge)")

                // Verify inset(by: 0.5) stays strictly nested inside outer bounds on all 4 sides.
                let insetBounds = shape.inset(by: 0.5).path(in: rect).boundingRect
                XCTAssertGreaterThanOrEqual(insetBounds.minX, rect.minX + 0.45, "edge=\(edge)")
                XCTAssertGreaterThanOrEqual(insetBounds.minY, rect.minY + 0.45, "edge=\(edge)")
                XCTAssertLessThanOrEqual(insetBounds.maxX, rect.maxX - 0.45, "edge=\(edge)")
                XCTAssertLessThanOrEqual(insetBounds.maxY, rect.maxY - 0.45, "edge=\(edge)")
            }
        }

        // Verify beak protrusion point is inside and corner cutout outside for top-beak centered shape.
        let topShape = JadeCalloutShape(metrics: .popover, arrow: JadeCalloutArrow(edge: .top))
        let topPath = topShape.path(in: rect)
        XCTAssertTrue(topPath.contains(CGPoint(x: rect.midX, y: 2.0)), "Center of top beak should be inside path")
        XCTAssertFalse(topPath.contains(CGPoint(x: 4.0, y: 2.0)), "Area beside top beak should be outside path")
        XCTAssertTrue(topPath.contains(CGPoint(x: rect.midX, y: rect.midY)), "Body center should be inside path")

        // Tiny / narrow surfaces gracefully scale beak without NaN or overflowing rect.
        for tiny in [CGSize(width: 44, height: 28), CGSize(width: 28, height: 24), CGSize(width: 16, height: 16)] {
            let tinyRect = CGRect(origin: .zero, size: tiny)
            for edge in JadeCalloutArrowEdge.allCases {
                let p = JadeCalloutShape(metrics: .tooltip(hasDetail: false), arrow: JadeCalloutArrow(edge: edge)).path(in: tinyRect)
                let b = p.boundingRect
                XCTAssertFalse(b.minX.isNaN || b.minY.isNaN || b.width.isNaN || b.height.isNaN)
                XCTAssertGreaterThanOrEqual(b.minX, -0.2)
                XCTAssertGreaterThanOrEqual(b.minY, -0.2)
                XCTAssertLessThanOrEqual(b.maxX, tiny.width + 0.2)
                XCTAssertLessThanOrEqual(b.maxY, tiny.height + 0.2)
            }
        }

        // 2. JadePopoverPlacement.resolve directional beak, edge flip, and screen-edge beak tracking.
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let popBody = CGSize(width: 240, height: 150)
        let midAnchor = CGRect(x: 660, y: 520, width: 120, height: 35)
        let belowPop = JadePopoverPlacement.resolve(bodySize: popBody, anchorFrame: midAnchor, visibleScreenFrame: screen, preferredEdge: .bottom)
        XCTAssertEqual(belowPop.arrow.edge, .top)
        XCTAssertEqual(belowPop.totalSize.height, popBody.height + JadeCalloutMetrics.popover.arrowHeight, accuracy: 0.1)
        XCTAssertEqual(belowPop.origin.y + belowPop.totalSize.height, midAnchor.minY - JadeCalloutMetrics.popover.tipGap, accuracy: 1.0)
        XCTAssertEqual(belowPop.arrow.offset ?? -1, belowPop.totalSize.width / 2, accuracy: 1.0)

        let lowAnchor = CGRect(x: 660, y: 40, width: 120, height: 35)
        let flippedUpPop = JadePopoverPlacement.resolve(bodySize: popBody, anchorFrame: lowAnchor, visibleScreenFrame: screen, preferredEdge: .bottom)
        XCTAssertEqual(flippedUpPop.arrow.edge, .bottom)
        XCTAssertEqual(flippedUpPop.origin.y, lowAnchor.maxY + JadeCalloutMetrics.popover.tipGap, accuracy: 1.0)

        // Right-edge clamping slides the beak right toward `anchor.midX`.
        let rightEdgeAnchor = CGRect(x: 1360, y: 520, width: 60, height: 35)
        let clampedRightPop = JadePopoverPlacement.resolve(bodySize: popBody, anchorFrame: rightEdgeAnchor, visibleScreenFrame: screen, preferredEdge: .bottom)
        XCTAssertEqual(clampedRightPop.arrow.edge, .top)
        XCTAssertLessThanOrEqual(clampedRightPop.origin.x + clampedRightPop.totalSize.width, screen.maxX - JadePopoverPlacement.defaultScreenMargin + 0.5)
        XCTAssertGreaterThan(clampedRightPop.arrow.offset ?? 0, clampedRightPop.totalSize.width / 2 + 40)

        // Trailing popover near top screen edge converts AppKit Y-up to SwiftUI Y-down offset accurately.
        let highSideAnchor = CGRect(x: 200, y: 830, width: 40, height: 32)
        let trailingPop = JadePopoverPlacement.resolve(bodySize: popBody, anchorFrame: highSideAnchor, visibleScreenFrame: screen, preferredEdge: .trailing)
        XCTAssertEqual(trailingPop.arrow.edge, .leading)
        XCTAssertLessThan(trailingPop.arrow.offset ?? 999, trailingPop.totalSize.height / 2, "High anchor should move side beak toward SwiftUI top")

        // 3. JadeTooltipPlacement.resolve directional beak and clamping.
        let tipBody = CGSize(width: 140, height: 30)
        let aboveTip = JadeTooltipPlacement.resolve(bodySize: tipBody, anchorFrame: midAnchor, visibleScreenFrame: screen, placement: .automatic)
        XCTAssertEqual(aboveTip.arrow.edge, .bottom)
        XCTAssertEqual(aboveTip.origin.y, midAnchor.maxY + JadeCalloutMetrics.tooltip(hasDetail: false).tipGap, accuracy: 1.0)

        let topAnchor = CGRect(x: 700, y: 868, width: 32, height: 28)
        let belowTip = JadeTooltipPlacement.resolve(bodySize: tipBody, anchorFrame: topAnchor, visibleScreenFrame: screen, placement: .automatic)
        XCTAssertEqual(belowTip.arrow.edge, .top)
        XCTAssertEqual(belowTip.origin.y + belowTip.totalSize.height, topAnchor.minY - JadeCalloutMetrics.tooltip(hasDetail: false).tipGap, accuracy: 1.0)

        let farLeftAnchor = CGRect(x: 10, y: 400, width: 28, height: 28)
        let clampedLeftTip = JadeTooltipPlacement.resolve(bodySize: tipBody, anchorFrame: farLeftAnchor, visibleScreenFrame: screen, placement: .automatic)
        XCTAssertEqual(clampedLeftTip.origin.x, 8, accuracy: 1.0)
        XCTAssertEqual(clampedLeftTip.arrow.offset ?? -1, farLeftAnchor.midX - clampedLeftTip.origin.x, accuracy: 1.0)

        // Above-menu-bar / statusBar host (e.g., Weave Island top bar) extends top bound to full screen maxY
        // so tooltips stay `tipGap` below the icon instead of being clamped down below `visibleFrame.maxY - 8`.
        let fullScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visibleWithNotch = CGRect(x: 0, y: 81, width: 1512, height: 868) // maxY = 949
        let islandIconAnchor = CGRect(x: 560, y: 956, width: 28, height: 20)
        let regularBounds = JadeCalloutScreenBounds.boundingFrame(
            visibleFrame: visibleWithNotch,
            fullScreenFrame: fullScreen,
            hostLevelRawValue: NSWindow.Level.normal.rawValue,
            anchorRect: CGRect(x: 560, y: 880, width: 32, height: 32)
        )
        XCTAssertEqual(regularBounds.maxY, visibleWithNotch.maxY, accuracy: 0.1)

        let islandBounds = JadeCalloutScreenBounds.boundingFrame(
            visibleFrame: visibleWithNotch,
            fullScreenFrame: fullScreen,
            hostLevelRawValue: NSWindow.Level.statusBar.rawValue,
            anchorRect: islandIconAnchor
        )
        XCTAssertEqual(islandBounds.maxY, fullScreen.maxY, accuracy: 0.1)
        XCTAssertEqual(islandBounds.minY, visibleWithNotch.minY, accuracy: 0.1)

        let islandTip = JadeTooltipPlacement.resolve(
            bodySize: CGSize(width: 82, height: 28),
            anchorFrame: islandIconAnchor,
            visibleScreenFrame: islandBounds,
            placement: .automatic
        )
        XCTAssertEqual(islandTip.arrow.edge, .top)
        let expectedApexY = islandIconAnchor.minY - JadeCalloutMetrics.tooltip(hasDetail: false).tipGap
        XCTAssertEqual(
            islandTip.origin.y + islandTip.totalSize.height,
            expectedApexY,
            accuracy: 1.0,
            "Island tooltip beak apex must sit directly below the notch-bar icon, not pushed below visibleFrame.maxY"
        )

        // Real NSHostingView + NSPanel regression: `sizingOptions = [.intrinsicContentSize]` prevents
        // 0-width wrapped `.minSize` probes from inflating panel height and adding phantom anchor gaps.
        _ = NSApplication.shared
        let liveHosting = NSHostingView(
            rootView: JadeTooltipBubble("雾隐遮罩", icon: .mistVeil, arrow: JadeCalloutArrow(edge: .top))
                .padding(16)
        )
        liveHosting.sizingOptions = [.intrinsicContentSize]
        let expectedPaddedSize = liveHosting.fittingSize
        let probePanel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        probePanel.isReleasedWhenClosed = false
        defer { probePanel.orderOut(nil) }
        probePanel.minSize = .zero
        let targetPanelFrame = CGRect(x: 420, y: 420, width: expectedPaddedSize.width, height: expectedPaddedSize.height)
        liveHosting.frame = CGRect(origin: .zero, size: expectedPaddedSize)
        probePanel.setFrame(targetPanelFrame, display: false)
        probePanel.contentView = liveHosting
        probePanel.setFrame(targetPanelFrame, display: true)
        XCTAssertEqual(probePanel.frame.height, expectedPaddedSize.height, accuracy: 0.5)
        XCTAssertEqual(probePanel.frame.width, expectedPaddedSize.width, accuracy: 0.5)
        XCTAssertEqual(probePanel.minSize.height, 0, accuracy: 0.5)

        // 4. JadeMenuPlacement.resolveDropdown, resolveContext, resolveSubmenu, and bodyFrame stripping.
        let menuBody = CGSize(width: 210, height: 140)
        let dropLayout = JadeMenuPlacement.resolveDropdown(bodySize: menuBody, anchorFrame: midAnchor, visibleScreenFrame: screen)
        XCTAssertEqual(dropLayout.arrow.edge, .top)
        XCTAssertEqual(dropLayout.arrow.offset ?? -1, dropLayout.totalSize.width / 2, accuracy: 1.0)

        let dropFlipped = JadeMenuPlacement.resolveDropdown(bodySize: menuBody, anchorFrame: lowAnchor, visibleScreenFrame: screen)
        XCTAssertEqual(dropFlipped.arrow.edge, .bottom)

        let centerCursor = CGPoint(x: 720, y: 500)
        let ctxBelow = JadeMenuPlacement.resolveContext(bodySize: menuBody, cursorPoint: centerCursor, visibleScreenFrame: screen)
        XCTAssertEqual(ctxBelow.arrow.edge, .top)
        XCTAssertEqual(ctxBelow.origin.y + ctxBelow.totalSize.height, centerCursor.y - JadeCalloutMetrics.contextMenuTipGap, accuracy: 1.0)
        XCTAssertEqual(ctxBelow.arrow.offset ?? -1, ctxBelow.totalSize.width / 2, accuracy: 1.0)

        let bottomRightCursor = CGPoint(x: 1412, y: 48)
        let ctxFlipped = JadeMenuPlacement.resolveContext(bodySize: menuBody, cursorPoint: bottomRightCursor, visibleScreenFrame: screen)
        XCTAssertEqual(ctxFlipped.arrow.edge, .bottom)
        XCTAssertGreaterThan(ctxFlipped.arrow.offset ?? 0, ctxFlipped.totalSize.width * 0.75)

        let parentCalloutRect = CGRect(origin: ctxBelow.origin, size: ctxBelow.totalSize)
        let parentBodyRect = JadeMenuPlacement.bodyFrame(fromCalloutFrame: parentCalloutRect, arrow: ctxBelow.arrow)
        XCTAssertEqual(parentBodyRect.height, menuBody.height, accuracy: 0.1)
        XCTAssertEqual(parentBodyRect.maxY, parentCalloutRect.maxY - JadeCalloutMetrics.menu.arrowHeight, accuracy: 0.1)

        let subRight = JadeMenuPlacement.resolveSubmenu(
            bodySize: CGSize(width: 180, height: 96),
            parentBodyFrame: parentBodyRect,
            rowTopOffsetFromBodyTop: 37,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(subRight.arrow.edge, .leading)
        XCTAssertGreaterThanOrEqual(subRight.origin.x, parentBodyRect.maxX)

        let rightEdgeParent = CGRect(x: 1220, y: 420, width: 200, height: 140)
        let subLeft = JadeMenuPlacement.resolveSubmenu(
            bodySize: CGSize(width: 180, height: 96),
            parentBodyFrame: rightEdgeParent,
            rowTopOffsetFromBodyTop: 37,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(subLeft.arrow.edge, .trailing)
        XCTAssertLessThan(subLeft.origin.x + subLeft.totalSize.width, rightEdgeParent.minX)

        // 5. Render full Light / Dark / Opaque proof sheets & @4x beak close-up.
        let proofDir = ProcessInfo.processInfo.environment["CALLOUT_PROOF_DIR"]
        let demoEntries: [JadeMenuEntry] = [
            .item("复制", id: "copy", icon: .copy, shortcut: "⌘C") {},
            .item("置顶到织台", id: "pin", icon: .pin, selected: true) {},
            .submenu("交付织流", id: "flow", icon: .flow, items: [
                .item("图压归档", id: "f1", icon: .compressImage) {}
            ]),
            .divider(id: "div1"),
            .item("移除引用", id: "del", icon: .trash, role: .destructive) {}
        ]
        let demoSubEntries: [JadeMenuEntry] = [
            .item("图压归档", id: "s1", icon: .compressImage) {},
            .item("去隐私直出", id: "s2", icon: .exifScrub) {},
            .item("青玉贴屏", id: "s3", icon: .pinOnScreen) {}
        ]
        let hl1 = JadeMenuHighlightModel()
        hl1.highlightedID = "copy"
        let hl2 = JadeMenuHighlightModel()
        hl2.highlightedID = "s1"

        func proofBoard(scheme: ColorScheme, opaque: Bool) -> some View {
            ZStack {
                JadeWallpaper()
                VStack(alignment: .leading, spacing: 22) {
                    JadeSectionHeader("青玉浮层尖角体系 · Popover / Dropdown / Tooltip / Context Menu", showsRule: true)

                    // Row 1: Dropdown trigger + popover matching reference screenshot
                    HStack(alignment: .top, spacing: 28) {
                        VStack(spacing: 3) {
                            HStack(spacing: 12) {
                                Text("字体设置")
                                    .font(JadeTypography.label)
                                    .foregroundStyle(JadePalette.ink)
                                HStack(spacing: 6) {
                                    Text("系统默认 (PingFang SC)")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(JadePalette.ink)
                                    Spacer(minLength: 4)
                                    JadeIcon(name: .chevronDown, size: 14, style: .engraved, monochromeColor: JadePalette.muted)
                                }
                                .padding(.horizontal, 12)
                                .frame(width: 220, height: 35)
                                .background {
                                    JadeStoneSurface(shape: RoundedRectangle(cornerRadius: 17.5, style: .continuous), material: .muttonFatWhite, elevation: 0.72)
                                }
                            }
                            JadePopoverSurface(arrow: JadeCalloutArrow(edge: .top)) {
                                VStack(alignment: .leading, spacing: 3) {
                                    ForEach(["系统默认 (PingFang SC)", "Songti SC", "Heiti SC"], id: \.self) { opt in
                                        let sel = opt == "系统默认 (PingFang SC)"
                                        let fg = JadeMaterial.imperialEmerald.resolvedSoftSelectionSpec(for: scheme).foreground
                                        HStack(spacing: 8) {
                                            JadeIcon(name: .check, size: 14, style: .engraved, monochromeColor: fg)
                                                .opacity(sel ? 1 : 0)
                                                .frame(width: 16)
                                            Text(opt)
                                                .font(.system(size: 14, weight: sel ? .semibold : .regular))
                                                .foregroundStyle(sel ? fg : JadePalette.ink)
                                            Spacer(minLength: 8)
                                        }
                                        .padding(.horizontal, 8)
                                        .frame(height: 32)
                                        .background {
                                            if sel { JadeSelectionLozenge(radius: 9) }
                                        }
                                    }
                                }
                                .padding(6)
                                .frame(width: 244)
                            }
                            .offset(x: 34)
                        }

                        // Right-click context menu + side-beak submenu
                        HStack(alignment: .top, spacing: 6) {
                            JadeMenuSurface(
                                entries: demoEntries,
                                highlight: hl1,
                                arrow: JadeCalloutArrow(edge: .top),
                                onExecute: { _ in }
                            )
                            JadeMenuSurface(
                                entries: demoSubEntries,
                                highlight: hl2,
                                arrow: JadeCalloutArrow(edge: .leading, offset: 22),
                                onExecute: { _ in }
                            )
                            .padding(.top, 70)
                        }
                    }

                    // Row 2: Tooltips (bottom / top / detailed / clamped) + flipped bottom popover + side popovers
                    HStack(alignment: .center, spacing: 20) {
                        JadeTooltipBubble("复制", icon: .copy, shortcut: "⌘C", arrow: JadeCalloutArrow(edge: .bottom))
                        JadeTooltipBubble("雾隐护盾", icon: .mistVeil, shortcut: "⇧⌘M", arrow: JadeCalloutArrow(edge: .top))
                        JadeTooltipBubble(
                            "青玉贴屏",
                            detail: "悬浮置顶并支持滚轮缩放与双击穿透",
                            icon: .pinOnScreen,
                            shortcut: "⌥P",
                            arrow: JadeCalloutArrow(edge: .bottom, offset: 42)
                        )
                        JadePopoverSurface(arrow: JadeCalloutArrow(edge: .bottom, offset: 148)) {
                            Text("底部翻转 + 右偏尖角")
                                .font(JadeTypography.controlCompact)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                        }
                        JadePopoverSurface(arrow: JadeCalloutArrow(edge: .trailing)) {
                            Text("侧向尖角")
                                .font(JadeTypography.controlCompact)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                        }
                    }
                }
                .padding(26)
            }
            .frame(width: 980, height: 470)
            .environment(\.colorScheme, scheme)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.jadeForceOpaqueFallback, opaque)
        }

        let variants: [(String, ColorScheme, Bool)] = [
            ("callout-light", .light, false),
            ("callout-dark", .dark, false),
            ("callout-light-opaque", .light, true)
        ]
        for (name, scheme, opaque) in variants {
            let renderer = ImageRenderer(content: proofBoard(scheme: scheme, opaque: opaque))
            renderer.scale = 2
            let cgImage = try XCTUnwrap(renderer.cgImage, "Failed to render \(name)")
            if let proofDir, !proofDir.isEmpty {
                let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try savePNG(cgImage, to: dirURL.appendingPathComponent("\(name).png"))
            }
        }

        if let proofDir, !proofDir.isEmpty {
            let zoomCard = ZStack {
                Color(red: 0.90, green: 0.96, blue: 0.94)
                JadePopoverSurface(arrow: JadeCalloutArrow(edge: .top)) {
                    Text("系统默认 (PingFang SC)")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
                .padding(24)
            }
            .frame(width: 280, height: 110)
            .environment(\.colorScheme, .light)
            .environment(\.jadeAccentMaterial, .imperialEmerald)

            let zoomRenderer = ImageRenderer(content: zoomCard)
            zoomRenderer.scale = 4
            if let zoomImg = zoomRenderer.cgImage {
                let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
                try savePNG(zoomImg, to: dirURL.appendingPathComponent("callout-beak-4x.png"))
            }
        }
    }

    func testFiligreeDividersAndAllSurfaceTiersRenderCleanly() throws {
        let specimen = ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 14) {
                JadeSectionHeader("宋式青玉纹样边框与分割线 · Filigree Surfaces & Dividers", showsRule: true)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Shell 面板").font(JadeTypography.sectionHeader)
                        JadeDivider()
                        Text("青玉盘长水平分割线").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                        JadeDivider(label: "玉纹分区")
                        Text("素雅细线分割").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                        JadeDivider(style: .hairline)
                        HStack(spacing: 12) {
                            Text("织台").font(JadeTypography.controlCompact)
                            JadeDivider(orientation: .vertical).frame(height: 30)
                            Text("织流").font(JadeTypography.controlCompact)
                            JadeDivider(orientation: .vertical, style: .hairline).frame(height: 22)
                            Text("剪贴板").font(JadeTypography.controlCompact)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .jadeSurface(.inset, radius: 11)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 210, alignment: .topLeading)
                    .jadeSurface(.shell, radius: 20)

                    VStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Card 标准卡片").font(JadeTypography.sectionHeader)
                            Text("四角嵌丝折角与首尾盘长织结").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                        .jadeSurface(.card, radius: 16)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Card 选中态卡片").font(JadeTypography.sectionHeader)
                            Text("选中时青玉边饰随之提亮").font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                        .jadeSurface(.card, radius: 16, selected: true)
                    }
                    .frame(maxWidth: .infinity)
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Inset 凹面画布（大尺寸显示微纹）").font(JadeTypography.control)
                        Text("小型输入框与分段轨自动保持清爽无装饰").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                    .jadeSurface(.inset, radius: 16)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("FloatingGlass 悬浮玻璃").font(JadeTypography.control)
                        Text("首尾盘长织结 + 三隅嵌丝").font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                    .jadeSurface(.floatingGlass, radius: 20)
                }
            }
            .padding(18)
        }
        .frame(width: 780, height: 420)
        .foregroundStyle(JadePalette.ink)
        .environment(\.jadeAccentMaterial, .imperialEmerald)
        .environment(\.colorScheme, .light)

        for fallback in [false, true] {
            let renderer = ImageRenderer(
                content: specimen.environment(\.jadeForceOpaqueFallback, fallback)
            )
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage, "Filigree specimen failed to render (fallback=\(fallback))")
            XCTAssertGreaterThan(image.width, 1000)
            XCTAssertGreaterThan(image.height, 600)

            if !fallback,
               let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
                let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try savePNG(image, to: dirURL.appendingPathComponent("ds-filigree-surfaces-and-dividers.png"))
            }
        }
    }

    @MainActor
    func testBoundedJadeControlsRespectMaxWidthAndActionlessBannerRenders() throws {
        var measuredDropdownWidth: CGFloat = 0
        var measuredSegmentWidth: CGFloat = 0

        let content = VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("保留天数")
                Spacer(minLength: 12)
                JadeDropdown(
                    label: "保留天数",
                    value: .constant("30 天"),
                    options: ["7 天", "30 天"],
                    maxWidth: 210
                )
                .background(GeometryReader { proxy in
                    Color.clear.onAppear { measuredDropdownWidth = proxy.size.width }
                })
            }

            HStack {
                Text("保存方式")
                Spacer(minLength: 12)
                JadeSegmentedControl(
                    titles: ["保存在本机", "仅本次会话"],
                    selection: .constant(0),
                    style: .celadon,
                    height: 30,
                    fontSize: 13,
                    maxWidth: 236
                )
                .background(GeometryReader { proxy in
                    Color.clear.onAppear { measuredSegmentWidth = proxy.size.width }
                })
            }

            JadeDivider(opacity: 0.22)
            JadeActionBanner(tone: .warning, message: "本地数据库降级为仅内存会话。")
            JadeSpinner(size: 16)
        }
        .padding(16)
        .frame(width: 800, alignment: .topLeading)
        .environment(\.jadeAccentMaterial, .imperialEmerald)
        .environment(\.colorScheme, .light)

        let window = makeHostWindow(content: content, size: NSSize(width: 800, height: 260))
        defer { window.orderOut(nil) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))

        XCTAssertGreaterThan(measuredDropdownWidth, 120)
        XCTAssertLessThanOrEqual(measuredDropdownWidth, 210.5)
        XCTAssertGreaterThan(measuredSegmentWidth, 120)
        XCTAssertLessThanOrEqual(measuredSegmentWidth, 236.5)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, 800)
        XCTAssertGreaterThan(image.height, 150)
    }

    /// Enforces `docs/design/JADE_UI_STANDARD.md` across all production SwiftUI views on every test run.
    func testProductionViewsComplyWithJadeUIStandard() throws {
        let repoRoot = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let scanDirs = [
            "WeavePivot/App",
            "WeavePivot/Plugins",
            "WeavePivot/WeaveKernel/StageHosts",
            "WeavePivot/WeaveMediaUI"
        ]
        let iconOnlyScanDirs = [
            "WeavePivot/DesignSystem/Components"
        ]
        let allowlist: [String: Set<String>] = [
            "JUI-09": [
                "WeavePivot/App/GalleryFoundationNavigation.swift",
                "WeavePivot/App/GalleryComponentLibrary.swift"
            ],
            "JUI-10": [
                "WeavePivot/WeaveKernel/StageHosts/WeaveWeftView.swift"
            ],
            "JUI-15": [
                "WeavePivot/App/Settings/SettingsShellView.swift"
            ]
        ]

        struct StringFrame {
            let isTriple: Bool
            let rawHashes: Int
            var interpParenDepth: Int
        }

        func lexSwift(_ source: String, blankStrings: Bool) -> String {
            let normalized = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            let chars = Array(normalized)
            let n = chars.count
            var out: [Character] = []
            out.reserveCapacity(n)
            var i = 0
            var blockDepth = 0
            var frames: [StringFrame] = []

            func matchesHashes(from start: Int, count: Int) -> Bool {
                guard start + count <= n else { return false }
                for offset in 0..<count where chars[start + offset] != "#" {
                    return false
                }
                return true
            }

            func isTripleQuote(at pos: Int) -> Bool {
                pos + 2 < n && chars[pos] == "\"" && chars[pos + 1] == "\"" && chars[pos + 2] == "\""
            }

            while i < n {
                let ch = chars[i]
                let nxt: Character? = (i + 1 < n) ? chars[i + 1] : nil

                if blockDepth > 0 {
                    if ch == "/" && nxt == "*" {
                        blockDepth += 1; out.append(" "); out.append(" "); i += 2
                    } else if ch == "*" && nxt == "/" {
                        blockDepth -= 1; out.append(" "); out.append(" "); i += 2
                    } else {
                        out.append(ch == "\n" ? "\n" : " "); i += 1
                    }
                    continue
                }

                if let top = frames.last, top.interpParenDepth == 0 {
                    let h = top.rawHashes
                    if ch == "\\" && matchesHashes(from: i + 1, count: h) {
                        let afterHashes = i + 1 + h
                        if afterHashes < n && chars[afterHashes] == "(" {
                            frames[frames.count - 1].interpParenDepth = 1
                            if blankStrings {
                                for _ in 0..<(1 + h) { out.append(" ") }
                                out.append("(")
                            } else {
                                out.append(contentsOf: chars[i...afterHashes])
                            }
                            i = afterHashes + 1
                            continue
                        }
                        if afterHashes < n {
                            let escCh = chars[afterHashes]
                            if blankStrings {
                                for _ in 0..<(1 + h) { out.append(" ") }
                                out.append(escCh == "\n" ? "\n" : " ")
                            } else {
                                out.append(contentsOf: chars[i...afterHashes])
                            }
                            i = afterHashes + 1
                            continue
                        }
                    }

                    if top.isTriple {
                        if isTripleQuote(at: i) && matchesHashes(from: i + 3, count: h) {
                            frames.removeLast()
                            out.append("\""); out.append("\""); out.append("\"")
                            for _ in 0..<h { out.append(blankStrings ? " " : "#") }
                            i += 3 + h
                            continue
                        }
                    } else {
                        if ch == "\"" && matchesHashes(from: i + 1, count: h) {
                            frames.removeLast()
                            out.append("\"")
                            for _ in 0..<h { out.append(blankStrings ? " " : "#") }
                            i += 1 + h
                            continue
                        }
                        if ch == "\n" {
                            frames.removeLast()
                            out.append("\n")
                            i += 1
                            continue
                        }
                    }

                    out.append(blankStrings ? (ch == "\n" ? "\n" : " ") : ch)
                    i += 1
                    continue
                }

                if ch == "/" && nxt == "/" {
                    while i < n && chars[i] != "\n" { out.append(" "); i += 1 }
                    continue
                }
                if ch == "/" && nxt == "*" {
                    blockDepth = 1; out.append(" "); out.append(" "); i += 2; continue
                }

                if let top = frames.last, top.interpParenDepth > 0 {
                    if ch == "(" {
                        frames[frames.count - 1].interpParenDepth += 1
                        out.append(ch); i += 1; continue
                    }
                    if ch == ")" {
                        frames[frames.count - 1].interpParenDepth -= 1
                        out.append(ch); i += 1; continue
                    }
                }

                if ch == "#" || ch == "\"" {
                    var k = 0
                    while i + k < n && chars[i + k] == "#" { k += 1 }
                    if isTripleQuote(at: i + k) {
                        frames.append(StringFrame(isTriple: true, rawHashes: k, interpParenDepth: 0))
                        for _ in 0..<k { out.append(blankStrings ? " " : "#") }
                        out.append("\""); out.append("\""); out.append("\"")
                        i += k + 3
                        continue
                    }
                    if i + k < n && chars[i + k] == "\"" {
                        frames.append(StringFrame(isTriple: false, rawHashes: k, interpParenDepth: 0))
                        for _ in 0..<k { out.append(blankStrings ? " " : "#") }
                        out.append("\"")
                        i += k + 1
                        continue
                    }
                }

                out.append(ch)
                i += 1
            }
            return String(out)
        }

        func stripComments(_ source: String) -> String {
            lexSwift(source, blankStrings: false)
        }

        func blankStringLiterals(_ code: String) -> String {
            lexSwift(code, blankStrings: true)
        }

        func extractBalancedCall(in nsText: NSString, openParenIndex: Int) -> String {
            var depth = 0
            var inStr = false
            var escaped = false
            var endIdx = min(nsText.length, openParenIndex + 600)
            for pos in openParenIndex..<nsText.length {
                let u = nsText.character(at: pos)
                if escaped { escaped = false; continue }
                if u == 92 && inStr { escaped = true; continue } // '\\'
                if u == 34 { inStr.toggle(); continue } // '"'
                if inStr { continue }
                if u == 40 { depth += 1 } // '('
                else if u == 41 { // ')'
                    depth -= 1
                    if depth == 0 { endIdx = pos + 1; break }
                }
            }
            return nsText.substring(with: NSRange(location: openParenIndex, length: endIdx - openParenIndex))
        }

        func hasTopLevelArg(_ callBody: String, named argName: String) -> Bool {
            var parenDepth = 0
            var braceDepth = 0
            var bracketDepth = 0
            var topChars: [Character] = []
            for ch in callBody {
                if ch == "(" {
                    parenDepth += 1
                    if parenDepth == 1 { continue }
                    topChars.append(" ")
                    continue
                }
                if ch == ")" {
                    parenDepth -= 1
                    if parenDepth == 0 { break }
                    topChars.append(" ")
                    continue
                }
                if ch == "{" { braceDepth += 1; topChars.append(" "); continue }
                if ch == "}" { braceDepth = max(0, braceDepth - 1); topChars.append(" "); continue }
                if ch == "[" { bracketDepth += 1; topChars.append(" "); continue }
                if ch == "]" { bracketDepth = max(0, bracketDepth - 1); topChars.append(" "); continue }
                topChars.append((parenDepth == 1 && braceDepth == 0 && bracketDepth == 0) ? ch : " ")
            }
            let topLevel = String(topChars)
            return topLevel.range(of: #"\b\#(argName)\s*:"# , options: .regularExpression) != nil
        }

        let simpleRules: [(String, NSRegularExpression)] = try [
            ("JUI-01", #"\bDivider\s*\("#),
            ("JUI-02", #"\bProgressView\s*\("#),
            ("JUI-03", #"\bDisclosureGroup\s*\("#),
            ("JUI-04", #"\b(?:Picker|Slider)\s*\("#),
            ("JUI-05", #"\.(?:alert|confirmationDialog)\s*\("#),
            ("JUI-06", #"\.help\s*\("#),
            ("JUI-09", #"\bJadeDivider\s*\([^)]*\.hairline"#),
            ("JUI-10", #"\b(?:TextField|TextEditor)\s*\("#),
            ("JUI-13", #"\.glassEffect\s*\("#)
        ].map { ($0.0, try NSRegularExpression(pattern: $0.1)) }
        let neonGreenRegex = try NSRegularExpression(pattern: #"27[Ee]684"#)

        let imageSystemRegex = try NSRegularExpression(pattern: #"\bImage\s*\(\s*systemName\s*:"#)
        let labelCallRegex = try NSRegularExpression(pattern: #"\bLabel\s*\("#)
        let weaveSystemRegex = try NSRegularExpression(pattern: #"\bWeaveIcons\.system\s*\("#)
        let weaveFeatureRegex = try NSRegularExpression(pattern: #"\bWeaveIcons\.feature\s*\("#)
        let toggleRegex = try NSRegularExpression(pattern: #"\bToggle\s*\("#)
        let rawSwitchRegex = try NSRegularExpression(pattern: #"\.toggleStyle\s*\(\s*\.switch\s*\)"#)
        let jadeToggleRegex = try NSRegularExpression(pattern: #"\.toggleStyle\s*\(\s*\.(?:jadeSwitch|jadeCheckbox)\s*\)"#)
        let shellRadiusRegex = try NSRegularExpression(pattern: #"\.jadeSurface\s*\(\s*\.shell\s*,\s*radius\s*:\s*([0-9]+(?:\.[0-9]+)?)"#)
        let settingsBoundedRegex = try NSRegularExpression(pattern: #"\b(JadeDropdown|JadeSegmentedControl)\s*\("#)
        let widthArgRegex = try NSRegularExpression(pattern: #"\b(?:fixedWidth|maxWidth)\s*:"#)
        let jui15SwitchRegex = try NSRegularExpression(pattern: #"(?:var|func)\s+\w*[Ii]con\w*(?:\([^)]*\))?\s*(?:->|:)\s*JadeIconName\s*\{([^}]+(?:\{[^}]*\}[^}]*)*)\}"#)
        let jui15CaseRegex = try NSRegularExpression(pattern: #"case\s+([^:]+):\s*(?:return\s+)?(\.[a-zA-Z0-9_]+)"#)
        let jui15TupleArrayRegex = try NSRegularExpression(pattern: #"\[[^\]]*JadeIconName[^\]]*\]\s*(?:=|\{)\s*\[([^\]]+)\]"#, options: [.dotMatchesLineSeparators])
        let jui15TupleEntryRegex = try NSRegularExpression(pattern: #"\(\s*[^,]+,\s*(\.[a-zA-Z0-9_]+)\s*,"#)
        let jui15SemanticForbidden: [(NSRegularExpression, String)] = try [
            (#"rotate90[^)\n]*\.refresh|\.refresh[^)\n]*rotate90"#, "Use dedicated .rotateClockwise instead of .refresh"),
            (#"capture\.tool\.blur[^)\n]*\.mistVeil|\.mistVeil[^)\n]*capture\.tool\.blur"#, "Use dedicated .gaussianBlur instead of .mistVeil"),
            (#"capture\.tool\.spotlight[^)\n]*\.lightbulbHint|\.lightbulbHint[^)\n]*capture\.tool\.spotlight"#, "Use dedicated .spotlight instead of .lightbulbHint"),
            (#"capture\.tool\.magnifier[^)\n]*\.search|\.search[^)\n]*capture\.tool\.magnifier"#, "Use dedicated .loupeMagnifier instead of .search"),
            (#"capture\.tool\.line[^)\n]*\.minus|\.minus[^)\n]*capture\.tool\.line"#, "Use dedicated .lineStroke instead of .minus"),
            (#"pixelRuler[^)\n]*\.crop|\.crop[^)\n]*pixelRuler"#, "Use dedicated .pixelRuler instead of .crop"),
            (#"(?:qrBarcode|qr\.decode)[^)\n]*\.grid|\.grid[^)\n]*(?:qrBarcode|qr\.decode)"#, "Use dedicated .qrCode instead of .grid"),
            (#"(?:aiCutout|cutout\.(?:run|dropHint))[^)\n]*\.(?:crop|sketchGem)|\.(?:crop|sketchGem)[^)\n]*(?:aiCutout|cutout\.(?:run|dropHint))"#, "Use dedicated .subjectCutout instead of .crop/.sketchGem"),
            (#"toolbox\.data\.minify[^)\n]*\.compressImage|\.compressImage[^)\n]*toolbox\.data\.minify"#, "Use dedicated .minifyCode instead of .compressImage")
        ].map { (try NSRegularExpression(pattern: $0.0), $0.1) }

        var filesChecked = 0
        var violations: [String] = []
        let fm = FileManager.default

        func auditJUI07(relPath: String, rawLines: [String], callText: String) {
            if allowlist["JUI-07"]?.contains(relPath) == true { return }
            let nsCall = callText as NSString
            let fullRange = NSRange(location: 0, length: nsCall.length)
            func lineNo(for offset: Int) -> Int {
                nsCall.substring(to: offset).components(separatedBy: "\n").count
            }
            func snippet(at line: Int) -> String {
                (line >= 1 && line <= rawLines.count) ? rawLines[line - 1].trimmingCharacters(in: .whitespaces) : ""
            }
            for match in imageSystemRegex.matches(in: callText, range: fullRange) {
                let ln = lineNo(for: match.range.location)
                violations.append("[JUI-07] \(relPath):\(ln) \(snippet(at: ln))")
            }
            for match in labelCallRegex.matches(in: callText, range: fullRange) {
                let body = extractBalancedCall(in: nsCall, openParenIndex: match.range.location + match.range.length - 1)
                if hasTopLevelArg(body, named: "systemImage") {
                    let ln = lineNo(for: match.range.location)
                    violations.append("[JUI-07] \(relPath):\(ln) \(snippet(at: ln))")
                }
            }
            for match in weaveSystemRegex.matches(in: callText, range: fullRange) {
                let ln = lineNo(for: match.range.location)
                violations.append("[JUI-07] \(relPath):\(ln) \(snippet(at: ln))")
            }
            for match in weaveFeatureRegex.matches(in: callText, range: fullRange) {
                let ln = lineNo(for: match.range.location)
                violations.append("[JUI-07] \(relPath):\(ln) \(snippet(at: ln))")
            }
        }

        for dir in scanDirs {
            let dirURL = repoRoot.appendingPathComponent(dir, isDirectory: true)
            guard let enumerator = fm.enumerator(at: dirURL, includingPropertiesForKeys: nil) else { continue }
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
                filesChecked += 1
                let relPath = fileURL.resolvingSymlinksInPath().path.replacingOccurrences(of: repoRoot.path + "/", with: "")
                let source = try String(contentsOf: fileURL, encoding: .utf8)
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                let rawLines = source.components(separatedBy: "\n")
                let strippedSource = stripComments(source)
                let codeLines = strippedSource.components(separatedBy: "\n")
                let callText = blankStringLiterals(strippedSource)
                let callLines = callText.components(separatedBy: "\n")

                auditJUI07(relPath: relPath, rawLines: rawLines, callText: callText)

                for (idx, line) in codeLines.enumerated() {
                    let callLine = idx < callLines.count ? callLines[idx] : line
                    let nsCodeLine = line as NSString
                    let codeRange = NSRange(location: 0, length: nsCodeLine.length)
                    if nsCodeLine.length > 0,
                       allowlist["JUI-12"]?.contains(relPath) != true,
                       neonGreenRegex.firstMatch(in: line, range: codeRange) != nil {
                        violations.append("[JUI-12] \(relPath):\(idx + 1) \(line.trimmingCharacters(in: .whitespaces))")
                    }

                    let nsLine = callLine as NSString
                    let fullRange = NSRange(location: 0, length: nsLine.length)
                    if nsLine.length == 0 { continue }

                    for (ruleID, regex) in simpleRules {
                        if allowlist[ruleID]?.contains(relPath) == true { continue }
                        if regex.firstMatch(in: callLine, range: fullRange) != nil {
                            let rawSnippet = idx < rawLines.count ? rawLines[idx].trimmingCharacters(in: .whitespaces) : callLine.trimmingCharacters(in: .whitespaces)
                            violations.append("[\(ruleID)] \(relPath):\(idx + 1) \(rawSnippet)")
                        }
                    }

                    if toggleRegex.firstMatch(in: callLine, range: fullRange) != nil {
                        let endIdx = min(callLines.count, idx + 16)
                        let window = callLines[idx..<endIdx].joined(separator: "\n")
                        let winRange = NSRange(location: 0, length: (window as NSString).length)
                        if rawSwitchRegex.firstMatch(in: window, range: winRange) != nil
                            || jadeToggleRegex.firstMatch(in: window, range: winRange) == nil {
                            violations.append("[JUI-08] \(relPath):\(idx + 1) Toggle missing .jadeSwitch/.jadeCheckbox")
                        }
                    }

                    if let match = shellRadiusRegex.firstMatch(in: callLine, range: fullRange),
                       let numRange = Range(match.range(at: 1), in: callLine),
                       let radius = Double(callLine[numRange]),
                       !(20.0...22.0).contains(radius) {
                        violations.append("[JUI-14] \(relPath):\(idx + 1) .shell radius \(radius) outside 20–22 pt")
                    }
                }

                if relPath.hasPrefix("WeavePivot/App/Settings/") {
                    let nsJoined = callText as NSString
                    let matches = settingsBoundedRegex.matches(
                        in: callText,
                        range: NSRange(location: 0, length: nsJoined.length)
                    )
                    for match in matches {
                        let callSlice = extractBalancedCall(in: nsJoined, openParenIndex: match.range.location + match.range.length - 1)
                        let sliceRange = NSRange(location: 0, length: (callSlice as NSString).length)
                        if widthArgRegex.firstMatch(in: callSlice, range: sliceRange) == nil {
                            let prefix = nsJoined.substring(to: match.range.location)
                            let lineNo = prefix.components(separatedBy: "\n").count
                            violations.append("[JUI-11] \(relPath):\(lineNo) unbounded JadeDropdown/JadeSegmentedControl in Settings")
                        }
                    }
                }

                if allowlist["JUI-15"]?.contains(relPath) != true {
                    let nsCall = callText as NSString
                    let fullCallRange = NSRange(location: 0, length: nsCall.length)
                    for m in jui15SwitchRegex.matches(in: callText, range: fullCallRange) {
                        let bodyRange = m.range(at: 1)
                        let body = nsCall.substring(with: bodyRange)
                        let nsBody = body as NSString
                        var seenIcons: [String: String] = [:]
                        for cm in jui15CaseRegex.matches(in: body, range: NSRange(location: 0, length: nsBody.length)) {
                            let caseLabel = nsBody.substring(with: cm.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                            let iconName = nsBody.substring(with: cm.range(at: 2))
                            if let prev = seenIcons[iconName] {
                                let absPos = bodyRange.location + cm.range.location
                                let lineNo = nsCall.substring(to: absPos).components(separatedBy: "\n").count
                                violations.append("[JUI-15] \(relPath):\(lineNo) Duplicate icon '\(iconName)' reused by '\(caseLabel)' and '\(prev)'")
                            } else {
                                seenIcons[iconName] = caseLabel
                            }
                        }
                    }
                    for m in jui15TupleArrayRegex.matches(in: callText, range: fullCallRange) {
                        let arrRange = m.range(at: 1)
                        let arrBody = nsCall.substring(with: arrRange)
                        let nsArr = arrBody as NSString
                        var seenArr: Set<String> = []
                        for tm in jui15TupleEntryRegex.matches(in: arrBody, range: NSRange(location: 0, length: nsArr.length)) {
                            let iconName = nsArr.substring(with: tm.range(at: 1))
                            if !seenArr.insert(iconName).inserted {
                                let absPos = arrRange.location + tm.range.location
                                let lineNo = nsCall.substring(to: absPos).components(separatedBy: "\n").count
                                violations.append("[JUI-15] \(relPath):\(lineNo) Duplicate toolbar icon '\(iconName)'")
                            }
                        }
                    }
                    for (idx, line) in codeLines.enumerated() {
                        let nsLine = line as NSString
                        let lineRange = NSRange(location: 0, length: nsLine.length)
                        for (pat, hint) in jui15SemanticForbidden where pat.firstMatch(in: line, range: lineRange) != nil {
                            violations.append("[JUI-15] \(relPath):\(idx + 1) \(hint)")
                        }
                    }
                }
            }
        }

        for dir in iconOnlyScanDirs {
            let dirURL = repoRoot.appendingPathComponent(dir, isDirectory: true)
            guard let enumerator = fm.enumerator(at: dirURL, includingPropertiesForKeys: nil) else { continue }
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
                filesChecked += 1
                let relPath = fileURL.resolvingSymlinksInPath().path.replacingOccurrences(of: repoRoot.path + "/", with: "")
                let source = try String(contentsOf: fileURL, encoding: .utf8)
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                let rawLines = source.components(separatedBy: "\n")
                let callText = blankStringLiterals(stripComments(source))
                auditJUI07(relPath: relPath, rawLines: rawLines, callText: callText)
            }
        }

        XCTAssertGreaterThan(filesChecked, 30, "Expected to audit all production SwiftUI files")
        XCTAssertTrue(
            violations.isEmpty,
            "Jade UI Standard violations detected (\(violations.count)):\n" + violations.joined(separator: "\n")
        )
    }
}
