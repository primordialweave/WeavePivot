import AppKit
import os
import QuartzCore
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveDesignSystem

extension FluidMotionStageTests {
    func testJadeActiveCursorCoordinatorGeometryResolutionAndIsolation() {
        let coordinator = JadeActiveCursorCoordinator.shared
        coordinator.resetForTesting()
        defer { coordinator.resetForTesting() }

        let islandPanel = NSPanel(
            contentRect: NSRect(x: 200, y: 200, width: 320, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        islandPanel.isReleasedWhenClosed = false
        islandPanel.level = .statusBar
        let islandRoot = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 220))
        islandRoot.wantsLayer = true
        islandPanel.contentView = islandRoot

        let searchWell = NSView(frame: NSRect(x: 20, y: 20, width: 160, height: 120))
        let resizeHandle = NSView(frame: NSRect(x: 110, y: 10, width: 36, height: 28))
        searchWell.addSubview(resizeHandle)
        islandRoot.addSubview(searchWell)

        let inactiveTabRegion = NSView(frame: NSRect(x: 20, y: 20, width: 160, height: 120))
        islandRoot.addSubview(inactiveTabRegion)
        let inactiveActivity = JadeWarmTabSlotActivity(isActive: false)

        let textView = NSTextView(frame: NSRect(x: 200, y: 20, width: 100, height: 80))
        textView.isEditable = true
        islandRoot.addSubview(textView)

        let legacyButtonView = NSView(frame: NSRect(x: 200, y: 130, width: 80, height: 32))
        islandRoot.addSubview(legacyButtonView)

        let searchToken = UUID()
        let resizeToken = UUID()
        let inactiveToken = UUID()
        let legacyPointerToken = UUID()
        let legacyGrabToken = UUID()

        islandPanel.orderFrontRegardless()
        defer { islandPanel.orderOut(nil) }

        // Plan A (macOS HIG KISS): `.pointer` and idle `.grab` normalize to `.automatic`
        // and never register regions or attach window monitors.
        coordinator.registerRegion(token: legacyPointerToken, view: legacyButtonView, style: .pointer)
        coordinator.registerRegion(token: legacyGrabToken, view: legacyButtonView, style: .grab)
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 0)
        XCTAssertEqual(coordinator.registeredRegionCount, 0)

        coordinator.registerRegion(token: searchToken, view: searchWell, style: .text)
        coordinator.registerRegion(token: resizeToken, view: resizeHandle, style: .resizeHorizontal)
        coordinator.registerRegion(
            token: inactiveToken,
            view: inactiveTabRegion,
            style: .resizeVertical,
            warmTabActivity: inactiveActivity
        )

        // Single shared monitor per panel regardless of how many semantic cursor regions are mounted.
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 1)
        XCTAssertEqual(coordinator.registeredRegionCount, 3)

        // 1. Search well -> .text (inactive warm-tab .resizeVertical region is ignored).
        let searchPoint = islandPanel.convertPoint(toScreen: NSPoint(x: 50, y: 80))
        XCTAssertEqual(
            coordinator.resolveStyle(atScreenPoint: searchPoint, respectWindowServerTopmost: false),
            .text
        )

        // 2. Inner resize handle nested inside search well -> .resizeHorizontal outranks .text.
        let handlePoint = islandPanel.convertPoint(toScreen: NSPoint(x: 145, y: 40))
        XCTAssertEqual(
            coordinator.resolveStyle(atScreenPoint: handlePoint, respectWindowServerTopmost: false),
            .resizeHorizontal
        )

        // 3. Bare editable NSTextView -> .text preserved automatically.
        let textPoint = islandPanel.convertPoint(toScreen: NSPoint(x: 240, y: 60))
        XCTAssertEqual(
            coordinator.resolveStyle(atScreenPoint: textPoint, respectWindowServerTopmost: false),
            .text
        )

        // 4. Empty interactive panel background -> nil (releases panel cursor ownership so AppKit /
        //    VisionKit / native controls keep full control without fighting `NSCursor.arrow.set()`).
        let emptyPoint = islandPanel.convertPoint(toScreen: NSPoint(x: 280, y: 180))
        XCTAssertNil(
            coordinator.resolveStyle(atScreenPoint: emptyPoint, respectWindowServerTopmost: false)
        )

        // 5. Outside panel bounds -> nil (never hijacks external app cursor).
        let outsidePoint = NSPoint(x: 20, y: 20)
        XCTAssertNil(
            coordinator.resolveStyle(atScreenPoint: outsidePoint, respectWindowServerTopmost: false)
        )

        // 6. Flipping `ignoresMouseEvents = true` or `alphaValue = 0` immediately drops cursor ownership.
        islandPanel.ignoresMouseEvents = true
        XCTAssertNil(
            coordinator.resolveStyle(atScreenPoint: handlePoint, respectWindowServerTopmost: false)
        )
        islandPanel.ignoresMouseEvents = false
        islandPanel.alphaValue = 0
        XCTAssertNil(
            coordinator.resolveStyle(atScreenPoint: handlePoint, respectWindowServerTopmost: false)
        )
        islandPanel.alphaValue = 1

        // 7. Higher-level overlapping panel (e.g. Popover with text input above Island) wins at overlap coordinates.
        let overlayPanel = NSPanel(
            contentRect: NSRect(x: 210, y: 210, width: 140, height: 140),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        overlayPanel.isReleasedWhenClosed = false
        overlayPanel.level = NSWindow.Level(rawValue: islandPanel.level.rawValue + 2)
        let overlayRoot = NSView(frame: NSRect(x: 0, y: 0, width: 140, height: 140))
        let overlayResize = NSView(frame: NSRect(x: 10, y: 10, width: 120, height: 120))
        overlayRoot.addSubview(overlayResize)
        overlayPanel.contentView = overlayRoot
        overlayPanel.orderFrontRegardless()
        defer { overlayPanel.orderOut(nil) }

        let overlayToken = UUID()
        coordinator.registerRegion(token: overlayToken, view: overlayResize, style: .resizeVertical)
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 2)
        XCTAssertEqual(
            coordinator.resolveStyle(atScreenPoint: searchPoint, respectWindowServerTopmost: false),
            .resizeVertical
        )

        // 8. Active drag override (.grabbing) persists even outside panels and releases cleanly.
        let dragToken = UUID()
        coordinator.setDragOverride(token: dragToken, style: .grabbing)
        XCTAssertEqual(
            coordinator.resolveStyle(atScreenPoint: outsidePoint, respectWindowServerTopmost: false),
            .grabbing
        )
        coordinator.clearDragOverride(token: dragToken)
        XCTAssertNil(
            coordinator.resolveStyle(atScreenPoint: outsidePoint, respectWindowServerTopmost: false)
        )
    }

    func testIslandCompartmentDeckTokenAndSwitcherWidthMetricsStayStable() {
        let appearance = AppearancePreferences()
        let tokenA = IslandCompartmentDeckToken(
            appearance: appearance,
            surfaceStyle: .obsidianGlass,
            rimPalette: .goldenWeft,
            accentMaterial: .imperialEmerald,
            language: .zhHans,
            localizationGeneration: 1,
            reduceMotion: false
        )
        let tokenB = IslandCompartmentDeckToken(
            appearance: appearance,
            surfaceStyle: .obsidianGlass,
            rimPalette: .goldenWeft,
            accentMaterial: .imperialEmerald,
            language: .zhHans,
            localizationGeneration: 1,
            reduceMotion: false
        )
        let tokenDifferentSurface = IslandCompartmentDeckToken(
            appearance: appearance,
            surfaceStyle: .pureObsidian,
            rimPalette: .goldenWeft,
            accentMaterial: .imperialEmerald,
            language: .zhHans,
            localizationGeneration: 1,
            reduceMotion: false
        )
        XCTAssertEqual(tokenA, tokenB)
        XCTAssertNotEqual(tokenA, tokenDifferentSurface)

        // Direct width calculation replaces ViewThatFits double-instantiation and scales monotonically.
        let fullWidth = IslandCompartmentSwitcher.requiredWidth(builtInCount: 4, pluginCount: 0, compact: false)
        let compactWidth = IslandCompartmentSwitcher.requiredWidth(builtInCount: 4, pluginCount: 0, compact: true)
        let withPluginWidth = IslandCompartmentSwitcher.requiredWidth(builtInCount: 4, pluginCount: 1, compact: false)
        XCTAssertGreaterThan(fullWidth, compactWidth)
        XCTAssertGreaterThan(withPluginWidth, fullWidth)
    }

    func testJadeRestingIconCacheCachesRestingActiveEndpointsSeparately() {
        let cache = JadeRestingIconCache.shared
        cache.clear()

        let idleKey = JadeRestingIconCache.cacheKey(
            name: .desk,
            size: 16,
            displayScale: 2.0,
            style: .duoJade,
            material: .imperialEmerald,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .dark,
            progress: 0,
            activeIntensity: 0
        )
        let activeKey = JadeRestingIconCache.cacheKey(
            name: .desk,
            size: 16,
            displayScale: 2.0,
            style: .duoJade,
            material: .imperialEmerald,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .dark,
            progress: 1,
            activeIntensity: 1
        )
        XCTAssertNotEqual(idleKey, activeKey)

        let activeImage1 = cache.restingImage(
            name: .desk,
            size: 16,
            displayScale: 2.0,
            style: .duoJade,
            material: .imperialEmerald,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .dark,
            progress: 1,
            activeIntensity: 1
        )
        XCTAssertNotNil(activeImage1)
        let missesAfterFirst = cache.missCount

        let activeImage2 = cache.restingImage(
            name: .desk,
            size: 16,
            displayScale: 2.0,
            style: .duoJade,
            material: .imperialEmerald,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .dark,
            progress: 1,
            activeIntensity: 1
        )
        XCTAssertNotNil(activeImage2)
        XCTAssertEqual(cache.missCount, missesAfterFirst, "Repeated resting-active icon lookup must hit CGImage cache")
        XCTAssertGreaterThanOrEqual(cache.hitCount, 1)
    }

    func testJadeIconPrewarmerPopulatesRestingIconCacheAndEagerThumbnailDecodeWorks() async throws {
        let cache = JadeRestingIconCache.shared
        cache.clear()

        JadeIconPrewarmer.prewarm(
            icons: [.desk, .clipboard, .capture],
            size: 22,
            displayScale: 2.0,
            style: .duoJade,
            accentMaterial: .celadonJade,
            useSemanticMaterial: false,
            colorScheme: .light,
            budgetMilliseconds: 20,
            pauseMilliseconds: 0
        )

        // Allow the MainActor prewarm task to finish its 3-icon batch.
        try await Task.sleep(for: .milliseconds(80))
        for icon in [JadeIconName.desk, .clipboard, .capture] {
            XCTAssertTrue(
                cache.contains(
                    name: icon,
                    size: 22,
                    displayScale: 2.0,
                    style: .duoJade,
                    material: .celadonJade,
                    colorScheme: .light
                ),
                "Expected \(icon.rawValue) to be prewarmed in JadeRestingIconCache"
            )
        }

        // Verify ThumbnailService eager off-main-thread CGImage decoder.
        XCTAssertNil(ThumbnailService.decodeEagerCGImage(from: Data()))
        XCTAssertNil(ThumbnailService.decodeEagerCGImage(from: Data("not-an-image".utf8)))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: 8,
            height: 8,
            bitsPerComponent: 8,
            bytesPerRow: 32,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let cgImage = try XCTUnwrap(ctx.makeImage())
        let pngData = try XCTUnwrap(ThumbnailService.encodePNG(from: cgImage))
        let decoded = try XCTUnwrap(ThumbnailService.decodeEagerCGImage(from: pngData))
        XCTAssertEqual(decoded.width, 8)
        XCTAssertEqual(decoded.height, 8)
    }

    func testJadeTransitionActivityMarksAndClearsTransitionWindow() {
        let activity = JadeTransitionActivity.shared
        activity.clear()
        XCTAssertFalse(activity.isTransitioning)

        activity.markTransition(duration: 0.28)
        XCTAssertTrue(activity.isTransitioning)

        activity.clear()
        XCTAssertFalse(activity.isTransitioning)
    }

    func testJadeRestingIconCacheNonBlockingMissEnqueuesAndDrainsCooperatively() async throws {
        let cache = JadeRestingIconCache.shared
        cache.clear()
        JadeTransitionActivity.shared.clear()

        // Cold lookup must return nil immediately (zero synchronous ImageRenderer stall)
        // and enqueue a single deduplicated background rasterization descriptor.
        let miss1 = cache.cachedOrEnqueueRestingImage(
            name: .sketchGem,
            size: 40,
            displayScale: 2.0,
            style: .relief,
            material: .celadonJade,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .light
        )
        XCTAssertNil(miss1)
        XCTAssertEqual(cache.pendingRasterizationCount, 1)

        // Duplicate cold lookup for the same descriptor must deduplicate cleanly.
        let miss2 = cache.cachedOrEnqueueRestingImage(
            name: .sketchGem,
            size: 40,
            displayScale: 2.0,
            style: .relief,
            material: .celadonJade,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .light
        )
        XCTAssertNil(miss2)
        XCTAssertEqual(cache.pendingRasterizationCount, 1)

        // Wait for the cooperative idle queue drain (320 ms initial delay + single icon render).
        try await Task.sleep(for: .milliseconds(460))
        let hit = cache.cachedOrEnqueueRestingImage(
            name: .sketchGem,
            size: 40,
            displayScale: 2.0,
            style: .relief,
            material: .celadonJade,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .light
        )
        XCTAssertNotNil(hit, "Cooperative idle queue should rasterize enqueued resting icon off the critical render frame")
        XCTAssertEqual(cache.pendingRasterizationCount, 0)
    }

    func testJadeProgressiveHydrationPlanDefaultsClearTransitionWindow() {
        let plan = JadeProgressiveHydrationPlan(initialCount: 18, batchSize: 18)
        XCTAssertGreaterThanOrEqual(
            plan.initialDelayNanoseconds,
            240_000_000,
            "Hydration must wait until JadeWarmTabDeck's ~220ms GPU spring settles"
        )
        XCTAssertGreaterThanOrEqual(plan.batchIntervalNanoseconds, 16_000_000)
    }

    func testWindowPortalFlightSurfaceFrameBoundsCorridorAndPortalMarksTransitionActivity() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let islandSource = CGRect(x: 1140, y: 1396, width: 280, height: 36)
        let hubTarget = CGRect(x: 680, y: 340, width: 1200, height: 760)
        let corridor = JadeWindowPortalGeometry.flightSurfaceFrame(
            sourceRect: islandSource,
            targetFrame: hubTarget,
            screenFrame: screen,
            padding: 44
        )
        XCTAssertTrue(corridor.contains(islandSource))
        XCTAssertTrue(corridor.contains(hubTarget))
        XCTAssertTrue(screen.contains(corridor))
        XCTAssertLessThan(
            corridor.width * corridor.height,
            screen.width * screen.height * 0.65,
            "Flight bridge surface must stay tightly bounded to the flight corridor rather than allocating full-display IOSurface"
        )

        // ShellWindow stays opaque at rest (preserving WindowServer's 120 Hz opaque scroll fast-path);
        // JadeWindowPortalCoordinator temporarily switches it non-opaque during flight and restores on landing.
        let shellWindow = ShellWindow(kind: .hub, frame: CGRect(x: 120, y: 120, width: 800, height: 560))
        defer { shellWindow.orderOut(nil) }
        XCTAssertTrue(shellWindow.isOpaque)

        guard !NSScreen.screens.isEmpty else { return }
        let coordinator = JadeWindowPortalCoordinator()
        let stageController = JadePortalHostingContainerController(rootView: Text("Portal"))
        shellWindow.contentViewController = stageController
        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        shellWindow.setFrame(
            CGRect(x: screenFrame.midX - 240, y: screenFrame.midY - 160, width: 480, height: 320),
            display: false
        )
        defer {
            coordinator.cancelAllImmediately()
            shellWindow.orderOut(nil)
            shellWindow.contentViewController = nil
        }

        let source = WindowLaunchSource(id: "test.portal.activity", cornerRadius: 18) {
            CGRect(x: screenFrame.midX - 60, y: screenFrame.maxY - 90, width: 120, height: 44)
        }
        JadeTransitionActivity.shared.clear()
        coordinator.present(
            window: shellWindow,
            source: source,
            activate: false,
            rhythm: .spring,
            reduceMotion: false
        )
        XCTAssertTrue(
            JadeTransitionActivity.shared.isTransitioning,
            "Portal open flight must mark JadeTransitionActivity so idle hydration/rasterizers yield"
        )
        XCTAssertFalse(shellWindow.isOpaque)
        XCTAssertEqual(
            stageController.portalAnimStageView.layer?.allowsGroupOpacity,
            false,
            "Portal open flight must disable offscreen group-opacity FBO on portalAnimStageView"
        )

        coordinator.cancelAllImmediately()
        XCTAssertFalse(JadeTransitionActivity.shared.isTransitioning)
        XCTAssertTrue(shellWindow.isOpaque)
    }

    func testWindowPortalParkedCloseLandingAvoidsOpaquePingPongAndPrewarmedSettingsDoesNotStealAnyTarget() async {
        // Hidden prewarmed standalone Settings window (`standaloneVisible == false`) must NEVER steal `.any`
        // requests meant for Hub's `.settings` tab, while still consuming explicit `.standalone` requests.
        XCTAssertFalse(
            SettingsDestinationTarget.any.shouldConsume(
                standaloneWindow: true,
                standaloneVisible: false,
                hubSelectedTab: .settings
            )
        )
        XCTAssertTrue(
            SettingsDestinationTarget.any.shouldConsume(
                standaloneWindow: false,
                standaloneVisible: false,
                hubSelectedTab: .settings
            )
        )
        XCTAssertTrue(
            SettingsDestinationTarget.any.shouldConsume(
                standaloneWindow: true,
                standaloneVisible: true,
                hubSelectedTab: .desk
            )
        )
        XCTAssertTrue(
            SettingsDestinationTarget.standalone.shouldConsume(
                standaloneWindow: true,
                standaloneVisible: false,
                hubSelectedTab: .desk
            )
        )

        guard !NSScreen.screens.isEmpty else { return }
        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let shellWindow = ShellWindow(
            kind: .settings,
            frame: CGRect(x: screenFrame.midX - 240, y: screenFrame.midY - 160, width: 480, height: 320)
        )
        let stageController = JadePortalHostingContainerController(rootView: Text("ParkedClose"))
        shellWindow.contentViewController = stageController
        let coordinator = JadeWindowPortalCoordinator()
        defer {
            coordinator.cancelAllImmediately()
            shellWindow.orderOut(nil)
            shellWindow.contentViewController = nil
        }

        let source = WindowLaunchSource(id: "test.parked.close", cornerRadius: 16) {
            CGRect(x: screenFrame.midX - 60, y: screenFrame.maxY - 90, width: 120, height: 40)
        }
        coordinator.preparkHiddenWindow(shellWindow)
        XCTAssertFalse(shellWindow.isOpaque)

        coordinator.present(
            window: shellWindow,
            source: source,
            activate: false,
            rhythm: .snappy,
            reduceMotion: false
        )
        XCTAssertEqual(coordinator.flightDirection(for: shellWindow), .opening)

        var didCloseLand = false
        let allowImmediate = coordinator.interceptClose(
            window: shellWindow,
            rhythm: .snappy,
            reduceMotion: false
        ) { [weak shellWindow, weak coordinator] in
            didCloseLand = true
            if let shellWindow {
                // Simulates `ShellWindowController.windowWillClose` calling `cancelImmediate(for:)`
                // during `approvedFinalCloseWindowIDs` landing.
                coordinator?.cancelImmediate(for: shellWindow)
                shellWindow.orderOut(nil)
            }
        }
        XCTAssertFalse(allowImmediate)

        let deadline = Date().addingTimeInterval(1.5)
        while !didCloseLand && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertTrue(didCloseLand, "Animated portal close must complete within settling window")
        XCTAssertFalse(shellWindow.isVisible)
        XCTAssertFalse(
            shellWindow.isOpaque,
            "Closed reusable ShellWindow stays parked in non-opaque flight state to avoid BGRX/BGRA BackingStore thrash"
        )

        // Subsequent teardown or synchronous Reduce-Motion open restores the original `isOpaque == true` style.
        coordinator.cancelAllImmediately()
        XCTAssertTrue(shellWindow.isOpaque)
        XCTAssertTrue(shellWindow.hasShadow)
        XCTAssertEqual(stageController.portalAnimStageView.layer?.opacity ?? 0, 1.0, accuracy: 0.001)
    }

    func testWarmTabDeckAlternateThemeTwinSwapAndShellWindowVisibilityFreeze() async {
        let shellWindow = ShellWindow(kind: .settings, frame: CGRect(x: 100, y: 100, width: 640, height: 420))
        defer { shellWindow.orderOut(nil) }
        XCTAssertFalse(shellWindow.visibilityState.isVisible)

        let deck = JadeWarmTabDeckView<String, Int, Text>(
            frame: CGRect(x: 0, y: 0, width: 640, height: 420)
        )
        shellWindow.contentView = deck
        shellWindow.orderFrontRegardless()
        XCTAssertTrue(shellWindow.visibilityState.isVisible)

        var lightBuilds = 0
        var darkBuilds = 0
        let lightBuilder: @MainActor (String) -> Text = { key in
            lightBuilds += 1
            return Text("\(key)-light")
        }
        let darkBuilder: @MainActor (String) -> Text = { key in
            darkBuilds += 1
            return Text("\(key)-dark")
        }

        // Initial Light mount on visible window builds Light slot once.
        deck.apply(
            activeKey: "clipboard",
            direction: 0,
            evictionSignature: "l|landscape|zh-Hans",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            pageBuilder: lightBuilder
        )
        XCTAssertEqual(lightBuilds, 1)
        XCTAssertEqual(darkBuilds, 0)

        // First animated flip to Dark defers building Dark slot off Frame 0 onto next runloop turn.
        deck.apply(
            activeKey: "clipboard",
            direction: 0,
            evictionSignature: "d|landscape|zh-Hans",
            invalidationToken: 2,
            rhythm: .spring,
            disableMotion: false,
            pageBuilder: darkBuilder
        )
        XCTAssertEqual(darkBuilds, 0, "Frame 0 must commit the GPU corona wavefront before building the opposite-theme slot")
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(darkBuilds, 1, "Turn 1 builds the Dark slot while parking the Light twin")

        // Flipping back to Light swaps the parked Light twin in O(1) with ZERO SwiftUI rebuild!
        deck.apply(
            activeKey: "clipboard",
            direction: 0,
            evictionSignature: "l|landscape|zh-Hans",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            pageBuilder: lightBuilder
        )
        XCTAssertEqual(lightBuilds, 1, "Warm alternate-theme twin swap must not rebuild Light slot")

        // Flipping to Dark again swaps the parked Dark twin in O(1) with ZERO SwiftUI rebuild!
        deck.apply(
            activeKey: "clipboard",
            direction: 0,
            evictionSignature: "d|landscape|zh-Hans",
            invalidationToken: 2,
            rhythm: .spring,
            disableMotion: false,
            pageBuilder: darkBuilder
        )
        XCTAssertEqual(darkBuilds, 1, "Warm alternate-theme twin swap must not rebuild Dark slot")

        shellWindow.orderOut(nil)
        XCTAssertFalse(shellWindow.visibilityState.isVisible)
        deck.tearDownAllSlots()
    }

    func testWindowPortalAnchorRegistryResolvesVisibleSlotWhenHiddenTwinSharesID() throws {
        guard !NSScreen.screens.isEmpty else { return }
        let registry = JadeWindowPortalAnchorRegistry()
        let anchorID = "desk.inspector.\(UUID().uuidString)"

        let window = NSWindow(
            contentRect: CGRect(x: 160, y: 160, width: 640, height: 420),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let root = NSView(frame: CGRect(x: 0, y: 0, width: 640, height: 420))
        window.contentView = root
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        // 1. Active visible Desk/Clipboard inspector preview view registers `anchorID`.
        let visibleInspector = NSView(frame: CGRect(x: 380, y: 180, width: 220, height: 160))
        root.addSubview(visibleInspector)
        registry.register(id: anchorID, view: visibleInspector, cornerRadius: 14)
        let beforeTwin = try XCTUnwrap(registry.resolveAnchor(id: anchorID))
        XCTAssertEqual(beforeTwin.cornerRadius, 14, accuracy: 0.01)

        // 2. Hidden opposite-theme `JadeWarmTabDeck` twin mounts at `x = -20_000` and registers the SAME `anchorID`:
        //    must NEVER clobber the active visible inspector view!
        let hiddenTwinContainer = NSView(frame: CGRect(x: -20_000, y: -20_000, width: 640, height: 420))
        hiddenTwinContainer.isHidden = true
        let hiddenTwinInspector = NSView(frame: CGRect(x: 380, y: 180, width: 220, height: 160))
        hiddenTwinContainer.addSubview(hiddenTwinInspector)
        root.addSubview(hiddenTwinContainer)
        registry.register(id: anchorID, view: hiddenTwinInspector, cornerRadius: 14)

        let withHiddenTwin = try XCTUnwrap(
            registry.resolveAnchor(id: anchorID),
            "Hidden alternate-theme twin sharing anchorID must never clobber the visible slot anchor"
        )
        XCTAssertEqual(withHiddenTwin.rect.origin.x, beforeTwin.rect.origin.x, accuracy: 0.5)
        XCTAssertEqual(withHiddenTwin.rect.origin.y, beforeTwin.rect.origin.y, accuracy: 0.5)

        // 3. Unregistering the hidden twin preserves the visible anchor; unregistering the visible view clears cleanly.
        registry.unregister(id: anchorID, view: hiddenTwinInspector)
        XCTAssertNotNil(registry.resolveAnchor(id: anchorID))
        registry.unregister(id: anchorID, view: visibleInspector)
        XCTAssertNil(registry.resolveAnchor(id: anchorID))
    }

    func testIslandPortalAnchorUsesCapsuleSilhouetteAndReturnCallbacksFireOnCloseLanding() async throws {
        guard !NSScreen.screens.isEmpty else { return }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let host = IslandStageHost(
            haptics: IslandStageTests.SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: board
        )
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        let anchorRect = try XCTUnwrap(host.portalAnchorScreenRect)
        XCTAssertEqual(anchorRect.origin.x, host.layout.islandScreenRect.origin.x, accuracy: 0.5)
        XCTAssertEqual(anchorRect.origin.y, host.layout.islandScreenRect.origin.y, accuracy: 0.5)
        XCTAssertEqual(anchorRect.width, host.layout.islandScreenRect.width, accuracy: 0.5)
        XCTAssertEqual(anchorRect.height, host.layout.islandScreenRect.height, accuracy: 0.5)
        XCTAssertLessThan(
            anchorRect.height,
            host.panelFrame.height * 0.5,
            "Island portal anchor must use the compact visible Island silhouette rather than the full-stage panel canvas"
        )

        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let shellWindow = ShellWindow(
            kind: .hub,
            frame: CGRect(x: screenFrame.midX - 240, y: screenFrame.midY - 160, width: 480, height: 320)
        )
        shellWindow.contentViewController = JadePortalHostingContainerController(rootView: Text("IslandReturn"))
        let coordinator = JadeWindowPortalCoordinator()
        defer {
            coordinator.cancelAllImmediately()
            shellWindow.orderOut(nil)
            shellWindow.contentViewController = nil
        }

        var willReturnCount = 0
        var didReturnCount = 0
        let islandSource = WindowLaunchSource(
            id: "island",
            cornerRadius: 16,
            thumbnail: nil,
            prefersObsidianCapsule: true,
            onWillReturn: { willReturnCount += 1 },
            onDidReturn: { didReturnCount += 1 }
        ) {
            anchorRect
        }

        coordinator.present(
            window: shellWindow,
            source: islandSource,
            activate: false,
            rhythm: .snappy,
            reduceMotion: false
        )
        XCTAssertEqual(didReturnCount, 1, "Launch out of Island fires dock bloom once")

        var landed = false
        let immediate = coordinator.interceptClose(
            window: shellWindow,
            rhythm: .snappy,
            reduceMotion: false
        ) { [weak shellWindow] in
            shellWindow?.orderOut(nil)
            landed = true
        }
        XCTAssertFalse(immediate)
        XCTAssertEqual(willReturnCount, 1, "Close toward Island fires receptive dip immediately")

        let deadline = Date().addingTimeInterval(1.5)
        while !landed && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(landed)
        XCTAssertEqual(didReturnCount, 2, "Close landing into Island fires settle impulse")
    }

    func testQuickLookControllerProvidesSourceFrameAndTransitionImageAndRedactsUnderMist() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-ql-zoom-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("preview.txt")
        try Data("hello portal".utf8).write(to: fileURL)

        let ql = ClipboardQuickLookController(stagingDirectory: directory.appendingPathComponent("stage"))
        defer { ql.cleanUpStagedFiles() }

        let expectedRect = CGRect(x: 420, y: 360, width: 220, height: 156)
        let thumb = NSImage(size: NSSize(width: 80, height: 60), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            rect.fill()
            return true
        }
        ql.sourceAnchorProvider = { _, _ in
            .init(screenRect: expectedRect, transitionImage: thumb)
        }

        let assetID = UUID()
        _ = ql.present(filePaths: [fileURL.path], initialIndex: 0, assetID: assetID)
        if let item = ql.previewPanel(nil, previewItemAt: 0) {
            let resolvedRect = ql.previewPanel(nil, sourceFrameOnScreenFor: item)
            XCTAssertEqual(resolvedRect.origin.x, expectedRect.origin.x, accuracy: 0.5)
            XCTAssertEqual(resolvedRect.width, expectedRect.width, accuracy: 0.5)

            var contentRect = NSRect.zero
            let transitionObj = ql.previewPanel(nil, transitionImageFor: item, contentRect: &contentRect) as? NSImage
            XCTAssertNotNil(transitionObj)
            XCTAssertEqual(contentRect.size.width, 80, accuracy: 0.5)

            // Enabling Mist Shield immediately suppresses both source frame and transition image.
            ql.setMistEnabled(true)
            XCTAssertEqual(ql.previewPanel(nil, sourceFrameOnScreenFor: item), .zero)
            XCTAssertNil(ql.previewPanel(nil, transitionImageFor: item, contentRect: &contentRect))
        }
    }

    func testShellWindowThemeLatchAvoidsUnchangedInvalidationAndTransitionWaitSettles() async {
        let latch = ShellWindowThemeLatch()
        let lightSnapshot = ShellWindowThemeSnapshot(
            accent: .imperialEmerald,
            appearance: .defaults,
            resolvedScheme: .light,
            language: .system
        )
        latch.syncIfChanged(lightSnapshot)
        XCTAssertEqual(latch.snapshot, lightSnapshot)

        // Syncing an identical snapshot must NOT trigger `@Observable` invalidation on Frame 0.
        let invalidatedOnUnchanged = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = latch.snapshot
        } onChange: {
            invalidatedOnUnchanged.withLock { $0 = true }
        }
        latch.syncIfChanged(lightSnapshot)
        XCTAssertFalse(
            invalidatedOnUnchanged.withLock { $0 },
            "Identical theme latch sync must not invalidate SwiftUI root body"
        )

        // Syncing a changed theme snapshot MUST trigger invalidation once.
        let invalidatedOnChange = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = latch.snapshot
        } onChange: {
            invalidatedOnChange.withLock { $0 = true }
        }
        let darkSnapshot = ShellWindowThemeSnapshot(
            accent: .imperialEmerald,
            appearance: .defaults,
            resolvedScheme: .dark,
            language: .system
        )
        latch.syncIfChanged(darkSnapshot)
        XCTAssertTrue(invalidatedOnChange.withLock { $0 })
        XCTAssertEqual(latch.snapshot, darkSnapshot)

        // `JadeTransitionActivity.waitUntilTransitionsSettle` returns immediately when idle
        // and yields until an active portal transition window completes.
        JadeTransitionActivity.shared.clear()
        let idleStart = CFAbsoluteTimeGetCurrent()
        await JadeTransitionActivity.shared.waitUntilTransitionsSettle(pollIntervalMs: 20, maxWaitMs: 300)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - idleStart, 0.05)

        JadeTransitionActivity.shared.markTransition(duration: 0.08)
        let activeStart = CFAbsoluteTimeGetCurrent()
        await JadeTransitionActivity.shared.waitUntilTransitionsSettle(pollIntervalMs: 20, maxWaitMs: 400)
        XCTAssertGreaterThanOrEqual(CFAbsoluteTimeGetCurrent() - activeStart, 0.06)
        XCTAssertFalse(JadeTransitionActivity.shared.isTransitioning)
    }

    func testFloatingSurfaceMotionMarksTransitionActivityOnPresentAndDismiss() {
        let panel = NSPanel(
            contentRect: NSRect(x: 120, y: 120, width: 200, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let contentView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 120))
        contentView.wantsLayer = true
        panel.contentView = contentView
        let motion = JadeFloatingSurfaceMotion()
        defer {
            motion.snapHidden(panel: panel)
            panel.orderOut(nil)
            panel.contentView = nil
            JadeTransitionActivity.shared.clear()
        }

        // Tier-0 instant present (context menu) must still mark transition activity so background
        // JadeWarmTabDeck prewarmers defer until floating interaction settles.
        JadeTransitionActivity.shared.clear()
        XCTAssertFalse(JadeTransitionActivity.shared.isTransitioning)
        motion.present(
            on: panel,
            anchor: .topLeading,
            hiddenOffset: CGSize(width: 0, height: -4),
            animatedEntry: false,
            reduceMotion: true
        )
        XCTAssertTrue(JadeTransitionActivity.shared.isTransitioning)

        // Animated present also marks transition activity.
        JadeTransitionActivity.shared.clear()
        motion.present(
            on: panel,
            anchor: .top,
            hiddenOffset: CGSize(width: 0, height: -6),
            animatedEntry: true,
            reduceMotion: false
        )
        XCTAssertTrue(JadeTransitionActivity.shared.isTransitioning)

        // Dismiss marks transition activity as well.
        JadeTransitionActivity.shared.clear()
        motion.dismiss(panel: panel, reduceMotion: true)
        XCTAssertTrue(JadeTransitionActivity.shared.isTransitioning)
    }

    func testEmbeddedShellSettingsViewFixedThemeAndMistMarksTransitionActivity() {
        let controller = ApplicationController(automated: true)
        defer {
            controller.cleanUp()
            JadeTransitionActivity.shared.clear()
        }

        let lightTheme = ShellWindowThemeSnapshot(
            accent: .imperialEmerald,
            appearance: .defaults,
            resolvedScheme: .light,
            language: .system
        )
        let embedded = ShellSettingsView(
            controller: controller,
            standaloneWindow: false,
            fixedTheme: lightTheme
        )
        XCTAssertEqual(embedded.fixedTheme, lightTheme)
        XCTAssertFalse(embedded.standaloneWindow)

        JadeTransitionActivity.shared.clear()
        XCTAssertFalse(JadeTransitionActivity.shared.isTransitioning)
        controller.setMistEnabled(true)
        XCTAssertTrue(
            JadeTransitionActivity.shared.isTransitioning,
            "Mist Veil toggle must mark JadeTransitionActivity so idle warm-tab prewarmers yield"
        )
        controller.setMistEnabled(false)
    }

    func testIslandStageHostPrewarmLayoutAndSuppressesMotionDefaults() {
        guard !NSScreen.screens.isEmpty else { return }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let host = IslandStageHost(
            haptics: IslandStageTests.SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: board
        )
        XCTAssertFalse(host.suppressesMotion)
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        // Prewarming expanded & awake geometry while dormant resolves valid frames without mutating live stage state.
        XCTAssertEqual(host.context.state, .dormant)
        let expandedPreview = host.prewarmLayout(for: .expanded)
        let awakePreview = host.prewarmLayout(for: .awake)
        XCTAssertGreaterThan(expandedPreview.islandRect.width, host.layout.islandRect.width)
        XCTAssertGreaterThan(expandedPreview.islandRect.height, host.layout.islandRect.height)
        XCTAssertGreaterThanOrEqual(awakePreview.islandRect.width, host.layout.islandRect.width)
        XCTAssertEqual(host.context.state, .dormant)

        // Enabling `suppressesMotion` keeps releaseKeyboard on the synchronous automated path.
        host.suppressesMotion = true
        XCTAssertTrue(host.suppressesMotion)
        host.panel?.releaseKeyboard(immediate: true)
    }

    func testV32ThumbnailRevealOverlayRailAndDirectionalPageTransitionsHostCleanly() {
        let testImage = NSImage(size: NSSize(width: 24, height: 24))
        testImage.lockFocus()
        NSColor.systemTeal.setFill()
        NSRect(x: 0, y: 0, width: 24, height: 24).fill()
        testImage.unlockFocus()

        let items = ["a", "b", "c"]
        let view = VStack(spacing: 8) {
            JadeThumbnailImageView(image: testImage, cornerRadius: 10) {
                Color.clear
            }
            .frame(width: 64, height: 48)

            JadeThumbnailImageView(image: nil, cornerRadius: 10) {
                JadeIcon(name: .image, size: 18, style: .duoJade)
            }
            .frame(width: 64, height: 48)

            ScrollView {
                VStack(spacing: 4) {
                    ForEach(items, id: \.self) { item in
                        Text(item)
                            .frame(width: 120, height: 28)
                            .jadeGlidingSelectionItem(item, in: "v32-test-overlay-rail")
                    }
                }
                .jadeGlidingSelectionRail(
                    selection: "b",
                    in: "v32-test-overlay-rail",
                    animatesChange: false,
                    placement: .overlay
                ) { _ in
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(JadePalette.selectionStroke, lineWidth: 1.5)
                }
            }
            .jadeSoftScrollEdge(.top)
            .frame(width: 140, height: 100)
        }
        .transition(JadeStageChoreography.directionalPageTransition(direction: 1, distance: 24, animatesScale: false, reduceMotion: false))

        let hostView = NSHostingView(rootView: view)
        hostView.frame = NSRect(x: 0, y: 0, width: 200, height: 240)
        hostView.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(hostView.fittingSize.width, 0)
        XCTAssertGreaterThan(hostView.fittingSize.height, 0)

        // Reduced-motion directional transition falls back cleanly without throw/crash.
        let reducedView = Text("Page 2")
            .transition(JadeStageChoreography.directionalPageTransition(direction: -1, animatesScale: false, reduceMotion: true))
        let reducedHost = NSHostingView(rootView: reducedView)
        reducedHost.frame = NSRect(x: 0, y: 0, width: 120, height: 40)
        reducedHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(reducedHost.fittingSize.width, 0)
    }

    func testGridListMorphSlotPreservesLayoutValuesOutsideEquatableLeaf() async throws {
        // Regression test: SwiftUI's `EquatableView` (`.equatable()`) swallows `LayoutValueKey`,
        // which previously caused `JadeGridListMorphLayout` to miss `JadeMorphItemIsListKey` and
        // `JadeMorphItemOffsetPlacedKey` (producing 2x X/Y gaps & Frame-0 simultaneous jumps).
        // Verify that a thin non-equatable slot wrapper around an `.equatable()` card leaf
        // preserves exact 3-column Grid frames, List frames, and per-card staggered `isList` keys.
        @MainActor
        final class FrameRecorder {
            var rects: [UUID: CGRect] = [:]
        }

        struct EquatableCardLeaf: View, Equatable {
            let id: UUID
            let itemIsList: Bool
            let recorder: FrameRecorder

            nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
                lhs.id == rhs.id && lhs.itemIsList == rhs.itemIsList
            }

            var body: some View {
                Color.clear
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named("morphRegressionSpace"))
                    } action: { rect in
                        recorder.rects[id] = rect
                    }
            }
        }

        struct MorphSlotWrapper: View {
            let id: UUID
            let slot: JadeGridListMorphCoordinator.ItemState
            let rectPair: JadeGridListMorphRectPair
            let recorder: FrameRecorder

            var body: some View {
                let itemIsList = slot.isList
                let targetRect = itemIsList ? rectPair.listRect : rectPair.gridRect
                EquatableCardLeaf(id: id, itemIsList: itemIsList, recorder: recorder)
                    .equatable()
                    .offset(x: targetRect.minX, y: targetRect.minY)
                    .layoutValue(key: JadeMorphItemRoleKey.self, value: .item)
                    .layoutValue(key: JadeMorphItemIsListKey.self, value: itemIsList)
                    .layoutValue(key: JadeMorphItemOffsetPlacedKey.self, value: true)
            }
        }

        struct MorphStageHostView: View {
            let coordinator: JadeGridListMorphCoordinator
            let ids: [UUID]
            let recorder: FrameRecorder

            var body: some View {
                let rectPairs = JadeGridListMorphLayout.computeItemRectPairs(
                    availableWidth: 680,
                    sectionItemCounts: [ids.count],
                    firstSectionHeaderHeight: 0,
                    subsequentSectionHeaderHeight: 0,
                    columns: .fixed(3),
                    gridColumnSpacing: 10,
                    gridRowSpacing: 10,
                    listRowSpacing: 6,
                    gridItemHeight: 186,
                    listItemHeight: 76
                )
                JadeGridListMorphLayout(
                    isList: coordinator.targetIsList,
                    gridColumns: .fixed(3),
                    gridColumnSpacing: 10,
                    gridRowSpacing: 10,
                    listRowSpacing: 6,
                    gridItemHeight: 186,
                    listItemHeight: 76
                ) {
                    ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                        MorphSlotWrapper(
                            id: id,
                            slot: coordinator.itemState(for: id),
                            rectPair: rectPairs[index],
                            recorder: recorder
                        )
                    }
                }
                .coordinateSpace(name: "morphRegressionSpace")
                .frame(width: 680, alignment: .topLeading)
            }
        }

        let ids = (0..<6).map { _ in UUID() }
        let coordinator = JadeGridListMorphCoordinator(initialIsList: false)
        let recorder = FrameRecorder()

        let window = NSWindow(
            contentRect: NSRect(x: 80, y: 80, width: 680, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let hostView = NSHostingView(
            rootView: MorphStageHostView(coordinator: coordinator, ids: ids, recorder: recorder)
                .frame(width: 680, height: 600, alignment: .topLeading)
        )
        hostView.frame = NSRect(x: 0, y: 0, width: 680, height: 600)
        window.contentView = hostView
        window.orderBack(nil)
        defer { window.orderOut(nil) }

        func pumpLayout(until condition: () -> Bool) async {
            let deadline = Date().addingTimeInterval(1.0)
            while !condition() && Date() < deadline {
                hostView.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(16))
            }
            hostView.layoutSubtreeIfNeeded()
        }

        // 1. Settled 3-column Grid mode: exact column widths, zero right-edge overflow, exact 196 pt Row 1 Y.
        await pumpLayout { recorder.rects.count == 6 }
        let expectedColW: CGFloat = (680.0 - 20.0) / 3.0
        for index in 0..<6 {
            let rect = try XCTUnwrap(recorder.rects[ids[index]], "Missing Grid rect for card \(index)")
            let col = index % 3
            let row = index / 3
            let expectedX = CGFloat(col) * (expectedColW + 10.0)
            let expectedY = CGFloat(row) * (186.0 + 10.0)
            XCTAssertEqual(rect.minX, expectedX, accuracy: 1.0, "Card \(index) Grid minX must not double")
            XCTAssertEqual(rect.minY, expectedY, accuracy: 1.0, "Card \(index) Grid minY must not double")
            XCTAssertEqual(rect.width, expectedColW, accuracy: 1.0)
            XCTAssertEqual(rect.height, 186.0, accuracy: 1.0)
            XCTAssertLessThanOrEqual(rect.maxX, 680.5, "Card \(index) must not clip past container width")
        }

        // 2. Per-card stagger isolation: flipping ONLY card 0's `slot.isList = true` moves card 0
        //    to List geometry while card 1 stays at Grid geometry (proving `JadeMorphItemIsListKey`
        //    reaches `JadeGridListMorphLayout` past `.equatable()`).
        coordinator.itemState(for: ids[0]).isList = true
        await pumpLayout { (recorder.rects[ids[0]]?.width ?? 0) > 600 }
        let card0Stagger = try XCTUnwrap(recorder.rects[ids[0]])
        let card1Stagger = try XCTUnwrap(recorder.rects[ids[1]])
        XCTAssertEqual(card0Stagger.width, 680.0, accuracy: 1.0)
        XCTAssertEqual(card0Stagger.height, 76.0, accuracy: 1.0)
        XCTAssertEqual(card1Stagger.minX, expectedColW + 10.0, accuracy: 1.0)
        XCTAssertEqual(card1Stagger.width, expectedColW, accuracy: 1.0)
        XCTAssertEqual(card1Stagger.height, 186.0, accuracy: 1.0)

        // 3. Settled List mode: exact 76 pt height + 6 pt spacing (zero 2x vertical doubling).
        coordinator.snap(to: true)
        await pumpLayout { abs((recorder.rects[ids[2]]?.minY ?? -1) - 164.0) < 1.5 }
        for index in 0..<6 {
            let rect = try XCTUnwrap(recorder.rects[ids[index]], "Missing List rect for card \(index)")
            let expectedY = CGFloat(index) * (76.0 + 6.0)
            XCTAssertEqual(rect.minX, 0.0, accuracy: 1.0)
            XCTAssertEqual(rect.minY, expectedY, accuracy: 1.0, "Card \(index) List minY must not double")
            XCTAssertEqual(rect.width, 680.0, accuracy: 1.0)
            XCTAssertEqual(rect.height, 76.0, accuracy: 1.0)
        }
    }

    @MainActor
    @Observable
    fileprivate final class FilterFlipTestModel {
        var ids: [UUID]
        init(ids: [UUID]) { self.ids = ids }
    }

    func testGridListMorphLayoutFilterReorganizationPlacesSurvivingCardsWithoutStall() async throws {
        @MainActor
        final class FilterRecorder {
            var rects: [UUID: CGRect] = [:]
        }

        struct FilterCardSlot: View {
            let id: UUID
            let slot: JadeGridListMorphCoordinator.ItemState
            let choreoSlot: JadeCardChoreographyCoordinator<UUID>.ItemSlot
            let recorder: FilterRecorder

            var body: some View {
                Color.clear
                    .jadeCardChoreography(slot: choreoSlot)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named("filterFlipSpace"))
                    } action: { rect in
                        recorder.rects[id] = rect
                    }
                    .transition(JadeCardChoreography.filterTransition(reduceMotion: false))
                    .layoutValue(key: JadeMorphItemRoleKey.self, value: .item)
                    .layoutValue(key: JadeMorphItemIsListKey.self, value: slot.isList)
            }
        }

        struct FilterStageView: View {
            let model: FilterFlipTestModel
            let coordinator: JadeGridListMorphCoordinator
            let choreography: JadeCardChoreographyCoordinator<UUID>
            let recorder: FilterRecorder

            var body: some View {
                JadeGridListMorphLayout(
                    isList: coordinator.targetIsList,
                    gridColumns: .fixed(3),
                    gridColumnSpacing: 10,
                    gridRowSpacing: 10,
                    listRowSpacing: 6,
                    gridItemHeight: 186,
                    listItemHeight: 76
                ) {
                    ForEach(model.ids, id: \.self) { id in
                        FilterCardSlot(
                            id: id,
                            slot: coordinator.itemState(for: id),
                            choreoSlot: choreography.slot(for: id),
                            recorder: recorder
                        )
                    }
                }
                .animation(JadeCardChoreography.filterFlightAnimation, value: model.ids)
                .frame(width: 680, height: 600, alignment: .topLeading)
                .coordinateSpace(name: "filterFlipSpace")
            }
        }

        let ids = (0..<6).map { _ in UUID() }
        let model = FilterFlipTestModel(ids: ids)
        let coordinator = JadeGridListMorphCoordinator(initialIsList: false)
        let choreography = JadeCardChoreographyCoordinator<UUID>()
        choreography.allowsHeadlessExecution = true
        let recorder = FilterRecorder()

        let window = NSWindow(
            contentRect: NSRect(x: 80, y: 80, width: 680, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let hostView = NSHostingView(
            rootView: FilterStageView(
                model: model,
                coordinator: coordinator,
                choreography: choreography,
                recorder: recorder
            )
        )
        hostView.frame = NSRect(x: 0, y: 0, width: 680, height: 600)
        window.contentView = hostView
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }

        func pumpLayout(until condition: () -> Bool) async {
            let deadline = Date().addingTimeInterval(1.2)
            while !condition() && Date() < deadline {
                hostView.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(16))
            }
            hostView.layoutSubtreeIfNeeded()
        }

        await pumpLayout { recorder.rects.count == 6 }
        XCTAssertEqual(recorder.rects[ids[1]]?.minX ?? -1, 230, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[3]]?.minY ?? -1, 196, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[5]]?.minX ?? -1, 460, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[5]]?.minY ?? -1, 196, accuracy: 1.0)

        // Filter to surviving cards [1, 3, 5]: surviving cards must re-home to row-0 slots (0, 230, 460), y = 0.
        model.ids = [ids[1], ids[3], ids[5]]
        await pumpLayout {
            abs((recorder.rects[ids[1]]?.minX ?? -1) - 0) < 1.5
                && abs((recorder.rects[ids[3]]?.minX ?? -1) - 230) < 1.5
                && abs((recorder.rects[ids[5]]?.minY ?? -1) - 0) < 1.5
        }
        XCTAssertEqual(recorder.rects[ids[1]]?.minX ?? -1, 0, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[1]]?.minY ?? -1, 0, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[3]]?.minX ?? -1, 230, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[3]]?.minY ?? -1, 0, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[5]]?.minX ?? -1, 460, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[5]]?.minY ?? -1, 0, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[5]]?.width ?? -1, 220, accuracy: 1.0)
    }

    func testJadeWarmTabDeckRapidABCAcceleratesExitingSlotWithoutHardCut() async {
        let deckBounds = NSRect(x: 0, y: 0, width: 800, height: 600)
        let deck = JadeWarmTabDeckView<String, Int, Text>(frame: deckBounds)
        let builder: @MainActor (String) -> Text = { Text($0) }
        // Use a generous exit duration so CI thread scheduling jitter can never finish A's exit before B -> C arrives.
        let style: JadeWarmTabTransitionStyle = .layeredDepthDissolve(exitDuration: 0.35)

        deck.apply(
            activeKey: "A",
            direction: 0,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )

        // A -> B starts exit on A.
        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.isSlotHidden(for: "A"), false)

        // Immediate B -> C while A is still mid-exit: A must NOT hard-cut synchronously;
        // instead it drops to zPosition = 0.0 and runs a short accelerated opacity fade.
        try? await Task.sleep(for: .milliseconds(5))
        deck.apply(
            activeKey: "C",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.isSlotHidden(for: "A"), false, "Rapid A->B->C must accelerate exiting slot A instead of hard-cutting")
        XCTAssertEqual(deck.slotLayerZPosition(for: "A") ?? -1, 0.0, accuracy: 0.001)
        XCTAssertTrue(deck.slotHasActiveOpacityAnimation(for: "A"))
        XCTAssertEqual(deck.isSlotActive(for: "C"), true)

        // After the accelerated exit completes (45–65 ms), A is cleanly parked off-window.
        let parkDeadline = ContinuousClock.now + .seconds(1.5)
        while deck.isSlotHidden(for: "A") != true && ContinuousClock.now < parkDeadline {
            try? await Task.sleep(for: .milliseconds(15))
        }
        XCTAssertEqual(deck.isSlotHidden(for: "A"), true)
        XCTAssertGreaterThanOrEqual(deck.slotStageFrame(for: "A")?.origin.x ?? 0, 100_000)
        XCTAssertEqual(deck.isSlotHidden(for: "C"), false)
        XCTAssertEqual(deck.slotStageFrame(for: "C")?.origin, .zero)
    }

    func testJadeWarmTabDeckMidFlightABAReversalInjectsNegativeC1Velocity() async {
        let deckBounds = NSRect(x: 0, y: 0, width: 800, height: 600)
        let deck = JadeWarmTabDeckView<String, Int, Text>(frame: deckBounds)
        let window = NSWindow(
            contentRect: deckBounds,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = deck
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        let builder: @MainActor (String) -> Text = { Text($0) }
        // Generous exit duration keeps B -> A reliably mid-flight even under busy CI scheduling.
        let style: JadeWarmTabTransitionStyle = .layeredDepthDissolve(exitDuration: 0.35)

        deck.apply(
            activeKey: "A",
            direction: 0,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )

        // Start A -> B exit (A scales from 1.0 toward 0.992, negative velocity).
        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )

        // Reverse B -> A mid-flight (~20 ms into exit).
        try? await Task.sleep(for: .milliseconds(20))
        deck.apply(
            activeKey: "A",
            direction: -1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )

        let injectedVelocity = deck.lastAppliedEnterInitialVelocity(for: "A")
        XCTAssertNotNil(injectedVelocity)
        if let injectedVelocity {
            XCTAssertLessThan(
                injectedVelocity,
                0.0,
                "Mid-flight A->B->A reversal must preserve opposing C1 velocity instead of resetting to 0"
            )
            XCTAssertGreaterThanOrEqual(injectedVelocity, -12.0)
        }
        XCTAssertEqual(deck.isSlotActive(for: "A"), true)
        XCTAssertTrue(deck.slotHasActiveTransformAnimation(for: "A"))
    }

    func testJadeWarmTabDeckActivationKindsAndSearchKeyboardInstantSwitch() {
        let deckBounds = NSRect(x: 0, y: 0, width: 800, height: 600)
        let deck = JadeWarmTabDeckView<String, Int, Text>(frame: deckBounds)
        let builder: @MainActor (String) -> Text = { Text($0) }
        let style: JadeWarmTabTransitionStyle = .layeredDepthDissolve()

        // 1. Initial mount records `.initialMount`.
        deck.apply(
            activeKey: "A",
            direction: 0,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .pointerClick,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.slotLastActivationKind(for: "A"), .initialMount)

        // 2. First visit to B records `.coldSwitch`.
        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .pointerClick,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.slotLastActivationKind(for: "B"), .coldSwitch)

        // 3. Return to cached A records `.warmReturn`.
        deck.apply(
            activeKey: "A",
            direction: -1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .pointerClick,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.slotLastActivationKind(for: "A"), .warmReturn)

        // 4. Search navigation uses Tier 0 instant cut (no transform/opacity animation, outgoing parked immediately).
        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .search,
            pageBuilder: builder
        )
        XCTAssertFalse(deck.slotHasActiveTransformAnimation(for: "B"))
        XCTAssertFalse(deck.slotHasActiveOpacityAnimation(for: "B"))
        XCTAssertEqual(deck.isSlotHidden(for: "A"), true)

        // 5. Keyboard traversal also uses Tier 0 instant cut.
        deck.apply(
            activeKey: "C",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .keyboard,
            pageBuilder: builder
        )
        XCTAssertFalse(deck.slotHasActiveTransformAnimation(for: "C"))
        XCTAssertEqual(deck.slotLastActivationKind(for: "C"), .coldSwitch)
        XCTAssertEqual(deck.isSlotHidden(for: "B"), true)

        // 6. Eviction signature change on active C drops inactive B so next visit to B is `.coldSwitch`.
        deck.apply(
            activeKey: "C",
            direction: 0,
            evictionSignature: "v2",
            invalidationToken: 2,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .pointerClick,
            pageBuilder: builder
        )
        XCTAssertFalse(deck.isSlotCached(for: "B"))
        deck.apply(
            activeKey: "B",
            direction: -1,
            evictionSignature: "v2",
            invalidationToken: 2,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .pointerClick,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.slotLastActivationKind(for: "B"), .coldSwitch)
    }

    func testJadeActiveCursorCoordinatorFastPathSkipsUntrackedWindowAndEmptyEligibleSet() {
        let coordinator = JadeActiveCursorCoordinator.shared
        coordinator.resetForTesting()
        defer { coordinator.resetForTesting() }

        let regularWindow = NSWindow(
            contentRect: NSRect(x: 160, y: 160, width: 420, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        regularWindow.isReleasedWhenClosed = false
        defer { regularWindow.orderOut(nil) }

        // Untracked regular key window (e.g. Hub / Settings) must short-circuit without taking cursor ownership.
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 0)
        XCTAssertEqual(coordinator.registeredRegionCount, 0)
        coordinator.refreshForCurrentPointerIfTracking(window: regularWindow)
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 0)
        XCTAssertNil(
            coordinator.resolveStyle(
                atScreenPoint: NSPoint(x: 240, y: 240),
                respectWindowServerTopmost: true
            )
        )

        // When a tracked nonactivating panel has a registered region, points outside all tracked panels
        // still short-circuit to nil without claiming cursor ownership.
        let panel = NSPanel(
            contentRect: NSRect(x: 600, y: 200, width: 240, height: 180),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 180))
        let regionView = NSView(frame: NSRect(x: 20, y: 20, width: 120, height: 80))
        root.addSubview(regionView)
        panel.contentView = root
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }

        coordinator.registerRegion(token: UUID(), view: regionView, style: .resizeHorizontal)
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 1)
        XCTAssertNil(
            coordinator.resolveStyle(
                atScreenPoint: NSPoint(x: 20, y: 20),
                respectWindowServerTopmost: true
            )
        )
        let insidePoint = panel.convertPoint(toScreen: NSPoint(x: 60, y: 60))
        XCTAssertEqual(
            coordinator.resolveStyle(
                atScreenPoint: insidePoint,
                respectWindowServerTopmost: false
            ),
            .resizeHorizontal
        )
    }
}


