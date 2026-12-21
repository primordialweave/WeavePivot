import AppKit
import CoreGraphics
import Foundation
import Observation
import os
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveDesignSystem
@testable import WeaveMediaUI

extension IslandStageTests {
    @MainActor
    func testIslandCollapseZeroGhostingZeroOffscreenGoldRimBlurAndAllPluginCompartmentsAdaptive() throws {
        // 1. State machine: collapsing from expanded clears stale `pointerInside` in one step
        //    so Island retracts straight to resting dormant instead of a two-stage hover-wing hitch.
        var ctx = IslandContext()
        _ = IslandStateMachine.reduce(&ctx, event: .pointerEntered)
        _ = IslandStateMachine.reduce(&ctx, event: .compartmentSelected(.hub))
        XCTAssertEqual(ctx.state, .expanded)
        XCTAssertTrue(ctx.pointerInside)
        _ = IslandStateMachine.reduce(&ctx, event: .outsideClicked)
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertFalse(ctx.pointerInside, "collapseToDormant must clear pointerInside for single-phase collapse")

        // 2. Host: collapsing open -> dormant with resident Wukong must NOT trigger a competing wing-vault arc.
        let isolatedDragBoard = NSPasteboard.withUniqueName()
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        defer {
            host.shutDown()
            isolatedDragBoard.releaseGlobally()
        }
        host.reduceMotion = false
        var prefs = IslandPreferences.defaults
        prefs.companionMode = .wukong
        prefs.hoverAction = .rimShimmerOnly
        host.applyIslandPreferences(prefs)
        host.debugDispatchForProof(.pointerEntered)
        host.selectCompartment(.hub)
        XCTAssertEqual(host.context.state, .expanded)
        let vaultTokenBeforeCollapse = host.motion.wukongWingVaultToken
        host.debugDispatchForProof(.outsideClicked)
        XCTAssertEqual(host.context.state, .dormant)
        XCTAssertFalse(host.context.pointerInside)
        XCTAssertEqual(host.motion.wukongWingVaultToken, vaultTokenBeforeCollapse, "Open -> dormant collapse must not fire wing-vault arc")
        XCTAssertEqual(host.motion.wukongWingVaultDirection, 0)

        // 3. DormantGoldRimNSView: pure-vector soft halo strokes with zero unpathed offscreen Gaussian blur.
        let rimView = DormantGoldRimNSView(frame: CGRect(x: 0, y: 0, width: 720, height: 420))
        XCTAssertFalse(rimView.hasUnpathedOffscreenShadow, "DormantGoldRimNSView must avoid unpathed CAShapeLayer shadowRadius blur at 120 Hz")

        // 4. All built-in + sample plugin compartments resolve comfortable adaptive width/height and resist `.compact` width squeeze.
        let screen = notchedScreen()
        let expectedPluginSizes: [(String, CGFloat, CGFloat)] = [
            ("MenuBar", 620, 332),
            ("QuickNote", 584, 268),
            ("MediaControl", 548, 196),
            ("Zhiwei", 648, 304),
            ("Calendar", 620, 264),
            ("Flow", 584, 268),
            ("Weather", 616, 368),
        ]
        for (name, expectedWidth, expectedHeight) in expectedPluginSizes {
            let compactPresetLayout = try XCTUnwrap(
                IslandLayoutEngine.layout(
                    state: .expanded,
                    on: screen,
                    expandedContent: .plugin(preferredWidth: expectedWidth, preferredHeight: expectedHeight),
                    sizePreset: .compact
                ),
                "Missing layout for \(name)"
            )
            XCTAssertGreaterThanOrEqual(
                compactPresetLayout.islandRect.width,
                expectedWidth - 0.5,
                "\(name) compartment width must not be squeezed below declared width under .compact preset"
            )
            let expectedBelowNeck = min(
                IslandLayoutEngine.maxElasticBelowNeckHeight(for: screen),
                IslandExpandedContentMetrics.chromeHeight(for: .notchFused, includesSearchField: false) + expectedHeight
            )
            XCTAssertEqual(
                compactPresetLayout.islandRect.height,
                screen.safeAreaTop + expectedBelowNeck,
                accuracy: 0.5,
                "\(name) compartment height must match declared adaptive height (screen-clamped)"
            )
        }
    }

    @MainActor
    func testPluginCompartmentBidirectionalAutoWidthAndIntrinsicHeightForCalendarAndMedia() throws {
        // 1. Content-driven ideal width adapts dynamically up AND down across live deck states.
        let idleMediaSnap = JadeDeclarativeViewSnapshot(
            title: "media.widget.title",
            nodes: [.mediaDeck(id: "m", model: JadeMediaDeckModel(
                layout: .compartment,
                status: .idle,
                title: "media.empty.idle",
                sourceName: "Apple Music"
            ))]
        )
        let playingMediaSnap = JadeDeclarativeViewSnapshot(
            title: "media.widget.title",
            nodes: [.mediaDeck(id: "m", model: JadeMediaDeckModel(
                layout: .compartment,
                status: .playing,
                title: "Celadon Rain",
                subtitle: "Studio Jade",
                sourceName: "Apple Music",
                artworkBase64: "AAAA",
                lyrics: [
                    JadeMediaDeckLyricEntry(time: 10, text: "檐外青烟落玉盘"),
                    JadeMediaDeckLyricEntry(time: 20, text: "清音入耳万籁安"),
                    JadeMediaDeckLyricEntry(time: 30, text: "琉璃光转金箍影")
                ],
                currentLyric: "清音入耳万籁安",
                showsLyricsMode: false
            ))]
        )
        let lyricsMediaSnap = JadeDeclarativeViewSnapshot(
            title: "media.widget.title",
            nodes: [.mediaDeck(id: "m", model: JadeMediaDeckModel(
                layout: .compartment,
                status: .playing,
                title: "Celadon Rain",
                subtitle: "Studio Jade",
                sourceName: "Apple Music",
                artworkBase64: "AAAA",
                lyrics: [
                    JadeMediaDeckLyricEntry(time: 10, text: "檐外青烟落玉盘"),
                    JadeMediaDeckLyricEntry(time: 20, text: "清音入耳万籁安"),
                    JadeMediaDeckLyricEntry(time: 30, text: "琉璃光转金箍影")
                ],
                previousLyric: "檐外青烟落玉盘",
                currentLyric: "清音入耳万籁安",
                nextLyric: "琉璃光转金箍影",
                showsLyricsMode: true
            ))]
        )

        let idleW = try XCTUnwrap(IslandStageHost.idealPluginCompartmentWidth(for: idleMediaSnap))
        let playingW = try XCTUnwrap(IslandStageHost.idealPluginCompartmentWidth(for: playingMediaSnap))
        let lyricsW = try XCTUnwrap(IslandStageHost.idealPluginCompartmentWidth(for: lyricsMediaSnap))
        XCTAssertLessThan(idleW, playingW, "Qingyin idle width should shrink below playing width")
        XCTAssertLessThan(playingW, lyricsW, "Qingyin lyrics mode should widen slightly for lyric legibility")

        // Detached screen accepts compact 468 pt directly; notched screen applies collar-safe floor (510 pt) instead of hardcoded 584 pt.
        let notched = notchedScreen()
        let detached = IslandScreenTop(
            displayID: 2,
            screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 40, width: 1920, height: 1015),
            safeAreaTop: 0,
            auxLeft: nil,
            auxRight: nil,
            backingScale: 2.0
        )
        let idleNotched = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .expanded, on: notched, expandedContent: .plugin(preferredWidth: idleW, preferredHeight: 150))
        )
        let idleDetached = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .expanded, on: detached, expandedContent: .plugin(preferredWidth: idleW, preferredHeight: 150))
        )
        XCTAssertEqual(idleDetached.islandRect.width, idleW, accuracy: 0.5)
        XCTAssertEqual(idleNotched.islandRect.width, 510, accuracy: 0.5)
        XCTAssertLessThan(idleNotched.islandRect.width, 584, "Notched compact plugin should no longer lock to 584 pt")

        // 2. Real NSHostingView intrinsic height measurement for 月令 (Calendar) & 清音 (Media):
        //    proves zero hardcoded 226 pt clip in Calendar and 3-tier automatic height adaptation in Media.
        func measureDeckHeight<V: View>(_ view: V, width: CGFloat) -> CGFloat {
            let hosting = NSHostingView(
                rootView: view
                    .frame(width: width)
                    .fixedSize(horizontal: false, vertical: true)
            )
            hosting.layoutSubtreeIfNeeded()
            return hosting.fittingSize.height
        }

        let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
        let fiveRowCells = (1...35).map { idx in
            JadeCalendarDeckDayCell(
                id: "2026-12-\(idx)",
                dayNumber: ((idx - 1) % 31) + 1,
                lunarShort: "初一",
                isCurrentMonth: idx <= 31,
                isToday: idx == 18,
                isSelected: idx == 18
            )
        }
        let sixRowCells = (1...42).map { idx in
            JadeCalendarDeckDayCell(
                id: "2026-11-\(idx)",
                dayNumber: ((idx - 1) % 30) + 1,
                lunarShort: "冬至",
                isCurrentMonth: idx <= 30,
                isToday: idx == 18,
                isSelected: idx == 18
            )
        }
        let spotlight = JadeCalendarDeckEvent(
            id: "ev-spot",
            title: "WeavePivot 架构同步与动效验收",
            calendarTitle: "Work",
            accentHex: "#D4AF37",
            timeLabel: "14:00",
            endTimeLabel: "15:00",
            countdownLabel: "12m 后",
            location: "会议室 A",
            meetingURL: "https://meet.example.com/weave",
            isOngoing: false
        )
        let extraEvents = [
            JadeCalendarDeckEvent(id: "ev-all", title: "版本冻结日", timeLabel: "全天", isAllDay: true),
            spotlight,
            JadeCalendarDeckEvent(id: "ev-1", title: "织岛插件自适应回归", timeLabel: "15:30", endTimeLabel: "16:15"),
            JadeCalendarDeckEvent(id: "ev-2", title: "清音歌词排版检查", timeLabel: "16:30", endTimeLabel: "17:00"),
            JadeCalendarDeckEvent(id: "ev-3", title: "晚间发布核对", timeLabel: "19:00", endTimeLabel: "19:30")
        ]

        let emptyCalendarModel = JadeCalendarDeckModel(
            layout: .compartment,
            status: .authorized,
            monthTitle: "2026年12月",
            lunarSubtitle: "丙午年冬月初九",
            selectedDayTitle: "12月18日 周五",
            selectedDayLunar: "冬月初九",
            weekOfYearLabel: "第51周",
            weekdaySymbols: weekdays,
            dayCells: fiveRowCells,
            events: [],
            spotlightEvent: nil,
            isViewingToday: true
        )
        let busyCalendarModel = JadeCalendarDeckModel(
            layout: .compartment,
            status: .authorized,
            monthTitle: "2026年11月",
            lunarSubtitle: "丙午年冬月初九",
            selectedDayTitle: "11月18日 周三",
            selectedDayLunar: "冬月初九",
            weekOfYearLabel: "第47周",
            weekdaySymbols: weekdays,
            dayCells: sixRowCells,
            events: extraEvents,
            spotlightEvent: spotlight,
            isViewingToday: true
        )

        let emptyCalHeight = measureDeckHeight(
            JadeObsidianCalendarDeckView(
                pluginID: "builtin.calendar",
                surfaceID: "builtin.calendar.agenda",
                model: emptyCalendarModel,
                crownColor: .orange,
                resolveText: { $0 },
                onAction: { _ in }
            ),
            width: 568 - 52
        )
        let busyCalHeight = measureDeckHeight(
            JadeObsidianCalendarDeckView(
                pluginID: "builtin.calendar",
                surfaceID: "builtin.calendar.agenda",
                model: busyCalendarModel,
                crownColor: .orange,
                resolveText: { $0 },
                onAction: { _ in }
            ),
            width: 620 - 52
        )
        XCTAssertGreaterThan(
            busyCalHeight,
            230,
            "Busy Calendar compartment must grow past legacy hardcoded 226 pt cap instead of clipping spotlight + timeline (got \(busyCalHeight))"
        )
        XCTAssertGreaterThan(
            busyCalHeight,
            emptyCalHeight + 12,
            "Busy Calendar compartment (\(busyCalHeight)) must auto-expand taller than empty 5-row Calendar (\(emptyCalHeight))"
        )

        let idleMediaModel = JadeMediaDeckModel(
            layout: .compartment,
            status: .idle,
            title: "静待清音",
            sourceName: "Apple Music"
        )
        let playingMediaModel = JadeMediaDeckModel(
            layout: .compartment,
            status: .playing,
            title: "青玉案·元夕",
            subtitle: "原初织界",
            sourceName: "Apple Music",
            duration: 214,
            position: 78,
            lyrics: [JadeMediaDeckLyricEntry(time: 76, text: "清音入耳万籁安")],
            currentLyric: "清音入耳万籁安",
            showsLyricsMode: false
        )
        let lyricsMediaModel = JadeMediaDeckModel(
            layout: .compartment,
            status: .playing,
            title: "青玉案·元夕",
            subtitle: "原初织界",
            sourceName: "Apple Music",
            duration: 214,
            position: 78,
            lyrics: [
                JadeMediaDeckLyricEntry(time: 64, text: "檐外青烟落玉盘"),
                JadeMediaDeckLyricEntry(time: 76, text: "清音入耳万籁安"),
                JadeMediaDeckLyricEntry(time: 88, text: "琉璃光转金箍影")
            ],
            previousLyric: "檐外青烟落玉盘",
            currentLyric: "清音入耳万籁安",
            nextLyric: "琉璃光转金箍影",
            showsLyricsMode: true
        )

        let idleMediaHeight = measureDeckHeight(
            JadeObsidianMediaDeckView(
                pluginID: "builtin.media",
                surfaceID: "builtin.media.nowPlaying",
                model: idleMediaModel,
                crownColor: .orange,
                resolveText: { $0 },
                onAction: { _ in }
            ),
            width: 510 - 52
        )
        let playingMediaHeight = measureDeckHeight(
            JadeObsidianMediaDeckView(
                pluginID: "builtin.media",
                surfaceID: "builtin.media.nowPlaying",
                model: playingMediaModel,
                crownColor: .orange,
                resolveText: { $0 },
                onAction: { _ in }
            ),
            width: 548 - 52
        )
        let lyricsMediaHeight = measureDeckHeight(
            JadeObsidianMediaDeckView(
                pluginID: "builtin.media",
                surfaceID: "builtin.media.nowPlaying",
                model: lyricsMediaModel,
                crownColor: .orange,
                resolveText: { $0 },
                onAction: { _ in }
            ),
            width: 568 - 52
        )
        XCTAssertLessThan(
            idleMediaHeight,
            playingMediaHeight,
            "Qingyin idle (\(idleMediaHeight)) must be more compact than active State 01 (\(playingMediaHeight))"
        )
        XCTAssertEqual(
            playingMediaHeight,
            lyricsMediaHeight,
            accuracy: 1.0,
            "Qingyin State 01 (\(playingMediaHeight)) and State 02 morphed lyrics (\(lyricsMediaHeight)) must stay equal-height for zero vertical jump"
        )

        // 3. Generic/external declarative plugin width probe supports bidirectional grow AND shrink.
        let isolatedDragBoard = NSPasteboard.withUniqueName()
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        defer {
            host.shutDown()
            isolatedDragBoard.releaseGlobally()
        }
        let externalWidgetID = "ext.adaptive.test"
        host.updateRegisteredIslandWidgets([
            IslandWidgetDescriptor(
                id: externalWidgetID,
                pluginID: "ext.adaptive",
                displayNameKey: "External",
                iconName: "plugins",
                placement: .dedicatedCompartment,
                preferredCompartmentWidth: 500,
                preferredCompartmentHeight: 200
            )
        ])
        var prefs = IslandPreferences.defaults
        prefs.widgetPlacements = [
            IslandWidgetPlacementConfig(
                widgetID: externalWidgetID,
                pluginID: "ext.adaptive",
                enabled: true,
                size: .wide2x1,
                showInHub: false,
                showAsCompartment: true
            )
        ]
        host.applyIslandPreferences(prefs)
        host.selectPluginCompartment(externalWidgetID)

        host.updatePluginCompartmentIdealWidth(640, widgetID: externalWidgetID)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(host.measuredPluginCompartmentWidths[externalWidgetID], 640)

        host.updatePluginCompartmentIdealWidth(472, widgetID: externalWidgetID)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(
            host.measuredPluginCompartmentWidths[externalWidgetID],
            472,
            "External plugin width probe must support shrinking back down when content narrows"
        )
    }

    @MainActor
    func testSmokedCrystalVitrineProfileAndCelestialQingyinTourbillon() {
        // 1. Concentric 20 pt smoked-crystal vitrine radii & 3-persona optical differentiation
        XCTAssertEqual(
            IslandVitrineSurfaceProfile.outerShellRadius - IslandVitrineSurfaceProfile.deckHorizontalInset,
            IslandVitrineSurfaceProfile.concentricCardRadius,
            accuracy: 0.001,
            "Card corner radius must stay strictly concentric with the expanded Island shell (32 - 12 = 20 pt)"
        )
        XCTAssertEqual(IslandVitrineSurfaceProfile.concentricCardRadius, 20, accuracy: 0.001)

        let glassRest = IslandVitrineSurfaceProfile.resolve(
            surfaceStyle: .obsidianGlass,
            isHovered: false,
            isEditing: false,
            reduceTransparency: false
        )
        let glassHover = IslandVitrineSurfaceProfile.resolve(
            surfaceStyle: .obsidianGlass,
            isHovered: true,
            isEditing: false,
            reduceTransparency: false
        )
        let pureRest = IslandVitrineSurfaceProfile.resolve(
            surfaceStyle: .pureObsidian,
            isHovered: false,
            isEditing: false,
            reduceTransparency: false
        )
        let celadonRest = IslandVitrineSurfaceProfile.resolve(
            surfaceStyle: .celadonLustre,
            isHovered: false,
            isEditing: false,
            reduceTransparency: false
        )
        let opaqueFallback = IslandVitrineSurfaceProfile.resolve(
            surfaceStyle: .obsidianGlass,
            isHovered: false,
            isEditing: false,
            reduceTransparency: true
        )

        XCTAssertLessThan(glassRest.topFillAlpha, pureRest.topFillAlpha, "Obsidian Glass vitrines must stay airier than Pure Obsidian")
        XCTAssertLessThan(glassRest.bottomFillAlpha, glassRest.topFillAlpha, "Obsidian Glass vitrines must soften downward in lockstep with the vertical melt")
        XCTAssertGreaterThan(celadonRest.topRimAlpha, pureRest.topRimAlpha, "Celadon Lustre vitrines must carry a brighter glaze rim than Pure Obsidian")
        XCTAssertGreaterThan(glassHover.topRimAlpha, glassRest.topRimAlpha, "Hovered vitrines must brighten their specular rim")
        XCTAssertEqual(opaqueFallback.topFillAlpha, 1.0, accuracy: 0.001, "Reduce Transparency must enforce opaque solid vitrine fallback")
        XCTAssertEqual(opaqueFallback.bottomFillAlpha, 1.0, accuracy: 0.001, "Reduce Transparency must enforce opaque solid vitrine fallback")

        // 2. CelestialTurntableKinematics tonearm park/engage sweep, direct scrub, & 3D Y-axis lyrics flip angles
        XCTAssertEqual(
            CelestialTurntableKinematics.tonearmAngleDegrees(isPlaying: false, isScrubbing: false, progress: 0.5),
            CelestialTurntableKinematics.parkedTonearmDegrees,
            accuracy: 0.001,
            "Paused/idle tonearm must park off the platter at -18°"
        )
        XCTAssertEqual(
            CelestialTurntableKinematics.tonearmAngleDegrees(isPlaying: true, isScrubbing: false, progress: 0.0),
            CelestialTurntableKinematics.outerGrooveTonearmDegrees,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CelestialTurntableKinematics.tonearmAngleDegrees(isPlaying: true, isScrubbing: false, progress: 1.0),
            CelestialTurntableKinematics.innerGrooveTonearmDegrees,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CelestialTurntableKinematics.tonearmAngleDegrees(isPlaying: false, isScrubbing: true, progress: 0.5),
            19.5,
            accuracy: 0.001,
            "Direct tonearm scrubbing must track the groove even while paused"
        )
        XCTAssertEqual(
            CelestialTurntableKinematics.tonearmAngleDegrees(isPlaying: true, isScrubbing: false, progress: 1.8),
            CelestialTurntableKinematics.innerGrooveTonearmDegrees,
            accuracy: 0.001,
            "Out-of-range progress must clamp to inner run-out groove"
        )

        let unflipped = CelestialTurntableKinematics.flipFaceAngles(isFlipped: false, reduceMotion: false)
        XCTAssertEqual(unflipped.front, 0, accuracy: 0.001)
        XCTAssertEqual(unflipped.back, -180, accuracy: 0.001)
        let flipped = CelestialTurntableKinematics.flipFaceAngles(isFlipped: true, reduceMotion: false)
        XCTAssertEqual(flipped.front, 180, accuracy: 0.001)
        XCTAssertEqual(flipped.back, 0, accuracy: 0.001)
        let reducedFlip = CelestialTurntableKinematics.flipFaceAngles(isFlipped: true, reduceMotion: true)
        XCTAssertEqual(reducedFlip.front, 0, accuracy: 0.001, "Reduce Motion must crossfade without 3D Y rotation")
        XCTAssertEqual(reducedFlip.back, 0, accuracy: 0.001)

        let outerScrub = CelestialTurntableKinematics.scrubFraction(
            fromLocation: CGPoint(x: 160, y: 100),
            inDialSize: CGSize(width: 200, height: 200)
        )
        let midScrub = CelestialTurntableKinematics.scrubFraction(
            fromLocation: CGPoint(x: 104, y: 100),
            inDialSize: CGSize(width: 200, height: 200)
        )
        let innerScrub = CelestialTurntableKinematics.scrubFraction(
            fromLocation: CGPoint(x: 48, y: 100),
            inDialSize: CGSize(width: 200, height: 200)
        )
        XCTAssertLessThan(outerScrub, midScrub)
        XCTAssertLessThan(midScrub, innerScrub)
        XCTAssertEqual(outerScrub, 0.0, accuracy: 0.01)
        XCTAssertEqual(innerScrub, 1.0, accuracy: 0.01)

        // 2b. Tension Soundstring standing wave, knurled crown fine-scrub detents, & compartment shutter morph kinematics
        let idleWave = CelestialTurntableKinematics.soundstringDisplacement(
            normalizedX: 0.5, progress: 0.5, isPlaying: false, phase: 0
        )
        XCTAssertEqual(idleWave, 0.0, accuracy: 0.0001, "Idle/paused tension string must stay taut and flat")
        let activeWavePeak = CelestialTurntableKinematics.soundstringDisplacement(
            normalizedX: 0.52, progress: 0.5, isPlaying: true, phase: 0.8
        )
        XCTAssertGreaterThan(abs(activeWavePeak), 0.1, "Playing tension string must oscillate around progress node")
        let plucked = CelestialTurntableKinematics.soundstringDisplacement(
            normalizedX: 0.5, progress: 0.2, isPlaying: false, phase: 0, pluckX: 0.5, pluckStrength: 0.75
        )
        XCTAssertGreaterThan(plucked, 0.5, "Direct pointer pluck must deflect tension string smoothly")

        let crownForward = CelestialTurntableKinematics.crownFineScrubFraction(
            currentFraction: 0.5, detentSteps: 2, duration: 240, stepSeconds: 3.0
        )
        XCTAssertEqual(crownForward, 0.525, accuracy: 0.0001)
        let crownClampedLow = CelestialTurntableKinematics.crownFineScrubFraction(
            currentFraction: 0.01, detentSteps: -5, duration: 240, stepSeconds: 3.0
        )
        XCTAssertEqual(crownClampedLow, 0.0, accuracy: 0.0001)
        XCTAssertEqual(CelestialTurntableKinematics.compartmentShutterProgress(showsLyrics: false), 0.0)
        XCTAssertEqual(CelestialTurntableKinematics.compartmentShutterProgress(showsLyrics: true), 1.0)

        // 3. Render all 4 Bento footprints (1×1, 2×1, 1×2, 2×2) + dedicated compartment (State 01 & State 02) across all 3 Island personas
        let fourSizeLayouts: [(JadeMediaDeckLayout, CGSize)] = [
            (.compact1x1, CGSize(width: 102, height: 104)),
            (.wide2x1, CGSize(width: 264, height: 118)),
            (.tall1x2, CGSize(width: 118, height: 264)),
            (.canvas2x2, CGSize(width: 264, height: 266)),
            (.compartment, CGSize(width: 520, height: 158))
        ]
        for style in IslandSurfaceStyle.allCases {
            for (layout, size) in fourSizeLayouts {
                for status in [JadeMediaPlaybackStatus.playing, JadeMediaPlaybackStatus.paused, JadeMediaPlaybackStatus.idle] {
                    let isIdle = status == .idle
                    let model = JadeMediaDeckModel(
                        layout: layout,
                        status: status,
                        title: isIdle ? "静待清音" : "Moonlight over Celadon",
                        subtitle: isIdle ? nil : "Studio Jade",
                        album: isIdle ? nil : "Kiln of Blue",
                        sourceName: "Apple Music",
                        ambientHex: "#4E8E7A",
                        duration: isIdle ? nil : 238,
                        position: isIdle ? nil : 102,
                        supportsSeek: !isIdle,
                        currentLyric: isIdle ? nil : "清风徐来，水波不兴",
                        showsLyricsMode: layout == .compartment && status == .playing
                    )
                    let view = JadeObsidianMediaDeckView(
                        pluginID: "builtin.media",
                        surfaceID: "builtin.media.nowPlaying",
                        model: model,
                        crownColor: JadeObsidianPalette.champagne,
                        resolveText: { $0 },
                        onAction: { _ in }
                    )
                    .environment(\.jadeSurfacePalette, .obsidianGold)
                    .environment(\.islandSurfaceStyle, style)
                    .frame(width: size.width, height: size.height)

                    let hosting = NSHostingView(rootView: view)
                    hosting.frame = CGRect(origin: .zero, size: size)
                    hosting.layoutSubtreeIfNeeded()
                    XCTAssertGreaterThan(hosting.fittingSize.width, 0)
                    XCTAssertGreaterThan(hosting.fittingSize.height, 0)
                    if layout == .compact1x1 {
                        XCTAssertLessThanOrEqual(hosting.fittingSize.width, 102.5, "1×1 Pocket Tourbillon must never overflow compact cell width")
                        XCTAssertLessThanOrEqual(hosting.fittingSize.height, 104.5, "1×1 Pocket Tourbillon must never overflow compact cell height")
                    }
                }
            }
        }

        // 4. Render Song Celadon Control Center audio instruments across all 4 footprints (2×2, 4×1, 2×1, 4×2) in Light & Dark modes
        let ccFootprints: [(ControlCenterTileSize, CGSize)] = [
            (.card2x2, CGSize(width: 158, height: 140)),
            (.bar4x1, CGSize(width: 328, height: 64)),
            (.pill2x1, CGSize(width: 158, height: 64)),
            (.wide4x2, CGSize(width: 328, height: 140))
        ]
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            for (ccSize, pxSize) in ccFootprints {
                let model = JadeMediaDeckModel(
                    layout: ccSize == .card2x2 ? .compact1x1 : .wide2x1,
                    status: ccSize == .pill2x1 ? .paused : .playing,
                    title: "Clair de Lune",
                    subtitle: "Debussy",
                    sourceName: "Apple Music",
                    duration: 292,
                    position: 84,
                    supportsSeek: true,
                    controlCenterTileSize: ccSize
                )
                let view = JadeObsidianMediaDeckView(
                    pluginID: "builtin.media",
                    surfaceID: "builtin.media.nowPlaying",
                    model: model,
                    compactControlCenterCard: true,
                    resolveText: { $0 },
                    onAction: { _ in }
                )
                .environment(\.jadeSurfacePalette, .celadon)
                .environment(\.colorScheme, scheme)
                .frame(width: pxSize.width, height: pxSize.height)

                let hosting = NSHostingView(rootView: view)
                hosting.frame = CGRect(origin: .zero, size: pxSize)
                hosting.layoutSubtreeIfNeeded()
                XCTAssertGreaterThan(hosting.fittingSize.width, 0)
                XCTAssertGreaterThan(hosting.fittingSize.height, 0)
            }
        }
    }
}
