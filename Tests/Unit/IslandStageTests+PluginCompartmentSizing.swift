import AppKit
import CoreGraphics
import Foundation
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeavePluginKit

extension IslandStageTests {
    @MainActor
    func testMountedPluginCompartmentMatchesIslandWidthAfterVisitingWarmHub() throws {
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

        let calDesc = IslandWidgetDescriptor(
            id: "builtin.calendar.agenda",
            pluginID: "builtin.calendar",
            displayNameKey: "月令",
            iconName: "calendar",
            supportedSizes: [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            defaultSize: .canvas2x2,
            placement: .both,
            preferredCompartmentWidth: 620,
            preferredCompartmentHeight: 264
        )
        let mediaDesc = IslandWidgetDescriptor(
            id: "builtin.media.nowPlaying",
            pluginID: "builtin.media",
            displayNameKey: "清音",
            iconName: "music",
            supportedSizes: [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            defaultSize: .wide2x1,
            placement: .both,
            preferredCompartmentWidth: 548,
            preferredCompartmentHeight: 196
        )
        host.updateRegisteredIslandWidgets([calDesc, mediaDesc])

        var prefs = IslandPreferences.defaults
        prefs.sizePreset = .standard
        prefs.widgetPlacements = [
            IslandWidgetPlacementConfig(
                widgetID: calDesc.id,
                pluginID: calDesc.pluginID,
                enabled: true,
                size: .canvas2x2,
                showInHub: true,
                showAsCompartment: true
            ),
            IslandWidgetPlacementConfig(
                widgetID: mediaDesc.id,
                pluginID: mediaDesc.pluginID,
                enabled: true,
                size: .wide2x1,
                showInHub: true,
                showAsCompartment: true
            )
        ]
        host.applyIslandPreferences(prefs)
        host.reduceMotion = true
        // Pin a standard MacBook Pro 14" display envelope so headless 1024x768 CI VMs (where
        // `maxElasticWidth == 568` and `maxElasticBelowNeckHeight == 312`) do not flatten every
        // compartment onto the same clamped width/height ceiling.
        host.screenTopOverride = IslandScreenTop(
            displayID: 0,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38,
            auxLeft: CGRect(x: 0, y: 944, width: 656, height: 38),
            auxRight: CGRect(x: 856, y: 944, width: 656, height: 38),
            backingScale: 2.0
        )
        host.install(liveMonitoring: false)
        host.panel?.orderBack(nil)

        @MainActor final class SnapshotBox {
            var map: [String: JadeDeclarativeViewSnapshot] = [:]
        }
        let snapshots = SnapshotBox()
        host.onRenderIslandWidget = { _, widgetID, _, _, _ in
            await Task.yield()
            return await MainActor.run { snapshots.map[widgetID] }
        }

        struct ScrollViewMetrics {
            let rect: CGRect
            let docSize: CGSize
            let clipSize: CGSize
        }

        func collectScrollViews(_ view: NSView, root: NSView) -> [ScrollViewMetrics] {
            var out: [ScrollViewMetrics] = []
            if let sv = view as? NSScrollView {
                out.append(ScrollViewMetrics(
                    rect: sv.convert(sv.bounds, to: root),
                    docSize: sv.documentView?.frame.size ?? .zero,
                    clipSize: sv.contentView.bounds.size
                ))
            }
            for sub in view.subviews {
                out.append(contentsOf: collectScrollViews(sub, root: root))
            }
            return out
        }

        func currentBodyHeight() -> CGFloat {
            let layout = host.layout
            let headerHeight: CGFloat = layout.mode == .notchFused
                ? (max(32, layout.safeAreaTop) + IslandExpandedContentMetrics.notchDividerHeight)
                : layout.detachedCollarHeight
            let searchHeight: CGFloat = host.showsSearchField
                ? (IslandExpandedContentMetrics.searchSpacingBefore + 35 + IslandExpandedContentMetrics.searchSpacingAfter)
                : 0
            return max(
                0,
                layout.islandRect.height
                    - headerHeight
                    - searchHeight
                    - IslandExpandedContentMetrics.bodyPaddingBefore
                    - IslandExpandedContentMetrics.bodyPaddingAfter
            )
        }

        func pumpUntil(timeout: TimeInterval = 2.5, _ predicate: () -> Bool) -> Bool {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.016))
                host.containerView?.layoutSubtreeIfNeeded()
                host.panel?.displayIfNeeded()
                if predicate() { return true }
            }
            host.containerView?.layoutSubtreeIfNeeded()
            host.panel?.displayIfNeeded()
            return predicate()
        }

        let container = try XCTUnwrap(host.containerView)

        // Mount warm Hub first — historically its IslandNonAnimatingWidthBox inflated the ZStack
        // to hubWidth (~650 pt) and clipped every narrower plugin compartment on the right edge.
        host.selectCompartment(.hub)
        XCTAssertTrue(
            pumpUntil {
                let targetWidth = host.layout.islandRect.width
                return targetWidth >= 600 && collectScrollViews(container, root: container).contains {
                    abs($0.rect.minX - host.layout.islandRect.minX) <= 1.0
                        && abs($0.rect.width - targetWidth) <= 1.0
                        && abs($0.docSize.width - targetWidth) <= 1.5
                }
            },
            "Warm Hub compartment did not mount at expected width"
        )
        let hubWidth = host.layout.islandRect.width

        func waitAlignedPlugin(
            _ label: String,
            widgetID: String,
            revision: UInt64,
            expectWidth: (CGFloat) -> Bool,
            expectBodyHeight: (CGFloat) -> Bool,
            file: StaticString = #filePath,
            line: UInt = #line
        ) -> CGSize {
            var stableCount = 0
            var lastHeight: CGFloat?
            let matched = pumpUntil {
                guard host.widgetSnapshot(widgetID: widgetID, isCompartment: true)?.revision == revision,
                      host.measuredPluginCompartmentHeights[widgetID] != nil
                else {
                    stableCount = 0
                    lastHeight = nil
                    return false
                }
                let island = host.layout.islandRect
                let bodyH = currentBodyHeight()
                guard expectWidth(island.width), expectBodyHeight(bodyH) else {
                    stableCount = 0
                    lastHeight = nil
                    return false
                }
                let svs = collectScrollViews(container, root: container)
                let hasExactPlugin = svs.contains {
                    abs($0.rect.minX - island.minX) <= 1.0
                        && abs($0.rect.width - island.width) <= 1.0
                        && abs($0.rect.height - bodyH) <= 1.0
                        && ($0.docSize.height - $0.clipSize.height) <= 1.0
                }
                let hasFrozenHub = svs.contains { abs($0.docSize.width - hubWidth) <= 1.5 }
                guard hasExactPlugin && hasFrozenHub else {
                    stableCount = 0
                    lastHeight = nil
                    return false
                }
                if let prev = lastHeight, abs(prev - bodyH) <= 0.5 {
                    stableCount += 1
                } else {
                    lastHeight = bodyH
                    stableCount = 1
                }
                return stableCount >= 3
            }
            let island = host.layout.islandRect
            let bodyH = currentBodyHeight()
            let diag = collectScrollViews(container, root: container).map {
                "x=\(Int($0.rect.minX)) f=\(Int($0.rect.width))x\(Int($0.rect.height)) doc=\(Int($0.docSize.width))x\(Int($0.docSize.height)) overY=\(Int($0.docSize.height - $0.clipSize.height))"
            }.joined(separator: " | ")
            XCTAssertTrue(
                matched,
                "[\(label)] island=(\(Int(island.minX)), \(Int(island.width))x\(Int(island.height))) bodyH=\(Int(bodyH)) hubW=\(Int(hubWidth)) :: \(diag)",
                file: file,
                line: line
            )
            return CGSize(width: island.width, height: bodyH)
        }

        let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
        func makeCells(_ count: Int) -> [JadeCalendarDeckDayCell] {
            (1...count).map { idx in
                JadeCalendarDeckDayCell(
                    id: "2026-12-\(idx)",
                    dayNumber: ((idx - 1) % 31) + 1,
                    lunarShort: "初十",
                    isCurrentMonth: idx <= 31,
                    isToday: idx == 18,
                    isSelected: idx == 18,
                    isWeekend: idx % 7 == 6 || idx % 7 == 0
                )
            }
        }
        let spotlight = JadeCalendarDeckEvent(
            id: "ev-spot", title: "WeavePivot 架构同步", calendarTitle: "Work",
            accentHex: "#D4AF37", timeLabel: "14:00", endTimeLabel: "15:00",
            countdownLabel: "12m", location: "A1", meetingURL: "https://example.com/meet"
        )
        let busyEvents = [
            JadeCalendarDeckEvent(id: "ev-all", title: "版本冻结日", timeLabel: "全天", isAllDay: true),
            spotlight,
            JadeCalendarDeckEvent(id: "ev-1", title: "织岛回归", timeLabel: "15:30", endTimeLabel: "16:15"),
            JadeCalendarDeckEvent(id: "ev-2", title: "歌词检查", timeLabel: "16:30", endTimeLabel: "17:00"),
            JadeCalendarDeckEvent(id: "ev-3", title: "发布核对", timeLabel: "19:00", endTimeLabel: "19:30"),
            JadeCalendarDeckEvent(id: "ev-4", title: "晚间复盘", timeLabel: "21:00", endTimeLabel: "21:30")
        ]

        // 1. 月令: empty 5-row -> busy 6-row -> empty 5-row (bidirectional width & height, zero clipping)
        let calEmpty = JadeCalendarDeckModel(
            layout: .compartment, status: .authorized, title: "月令",
            monthTitle: "2026年12月", lunarSubtitle: "丙午年冬月初九",
            selectedDayTitle: "12月18日 周五", selectedDayLunar: "冬月初九",
            weekOfYearLabel: "第51周", weekdaySymbols: weekdays,
            dayCells: makeCells(35), events: [], spotlightEvent: nil, isViewingToday: true
        )
        let calBusy = JadeCalendarDeckModel(
            layout: .compartment, status: .authorized, title: "月令",
            monthTitle: "2026年11月", lunarSubtitle: "丙午年冬月初九",
            selectedDayTitle: "11月18日 周三", selectedDayLunar: "冬月初九",
            weekOfYearLabel: "第47周", weekdaySymbols: weekdays,
            dayCells: makeCells(42), events: busyEvents, spotlightEvent: spotlight, isViewingToday: true
        )
        snapshots.map[calDesc.id] = JadeDeclarativeViewSnapshot(
            title: "月令", subtitle: nil, iconName: "calendar",
            nodes: [.calendarDeck(id: "cal", model: calEmpty)], revision: 1
        )
        host.selectPluginCompartment(calDesc.id)
        let calEmptySize = waitAlignedPlugin(
            "cal-empty", widgetID: calDesc.id, revision: 1,
            expectWidth: { $0 < hubWidth - 20 },
            expectBodyHeight: { $0 >= 180 }
        )

        snapshots.map[calDesc.id] = JadeDeclarativeViewSnapshot(
            title: "月令", subtitle: nil, iconName: "calendar",
            nodes: [.calendarDeck(id: "cal", model: calBusy)], revision: 2
        )
        host.refreshActiveIslandWidgetSnapshots()
        let calBusySize = waitAlignedPlugin(
            "cal-busy", widgetID: calDesc.id, revision: 2,
            expectWidth: { $0 > calEmptySize.width + 10 && abs($0 - hubWidth) > 4 },
            expectBodyHeight: { $0 > calEmptySize.height + 5 }
        )

        snapshots.map[calDesc.id] = JadeDeclarativeViewSnapshot(
            title: "月令", subtitle: nil, iconName: "calendar",
            nodes: [.calendarDeck(id: "cal", model: calEmpty)], revision: 3
        )
        host.refreshActiveIslandWidgetSnapshots()
        _ = waitAlignedPlugin(
            "cal-empty-shrink", widgetID: calDesc.id, revision: 3,
            expectWidth: { abs($0 - calEmptySize.width) <= 1.0 },
            expectBodyHeight: { $0 < calBusySize.height - 5 && abs($0 - calEmptySize.height) <= 1.0 }
        )

        // 2. 清音: idle -> 1-line playing -> 2-line wrapped cover -> lyrics -> idle
        let artRep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let coverBase64 = try XCTUnwrap(artRep.representation(using: .png, properties: [:])).base64EncodedString()

        let mediaIdle = JadeMediaDeckModel(
            layout: .compartment, status: .idle, title: "静待清音", sourceName: "Apple Music"
        )
        let mediaOneLine = JadeMediaDeckModel(
            layout: .compartment, status: .playing, title: "青玉案·元夕",
            subtitle: "原初织界", sourceName: "Apple Music", duration: 214, position: 78
        )
        let mediaTwoLine = JadeMediaDeckModel(
            layout: .compartment, status: .playing,
            title: "青玉案·元夕（长标题测试跨两行排版换行效果验证）",
            subtitle: "原初织界 · 玉磬集", sourceName: "Apple Music",
            artworkBase64: coverBase64, duration: 214, position: 78
        )
        let mediaLyrics = JadeMediaDeckModel(
            layout: .compartment, status: .playing, title: "青玉案·元夕",
            subtitle: "原初织界", sourceName: "Apple Music",
            artworkBase64: coverBase64, duration: 214, position: 78,
            lyrics: [
                JadeMediaDeckLyricEntry(time: 64, text: "檐外青烟落玉盘"),
                JadeMediaDeckLyricEntry(time: 76, text: "清音入耳万籁安"),
                JadeMediaDeckLyricEntry(time: 88, text: "琉璃光转金箍影")
            ],
            previousLyric: "檐外青烟落玉盘", currentLyric: "清音入耳万籁安", nextLyric: "琉璃光转金箍影",
            showsLyricsMode: true
        )

        snapshots.map[mediaDesc.id] = JadeDeclarativeViewSnapshot(
            title: "清音", subtitle: nil, iconName: "music",
            nodes: [.mediaDeck(id: "med", model: mediaIdle)], revision: 1
        )
        host.selectPluginCompartment(mediaDesc.id)
        let mediaIdleSize = waitAlignedPlugin(
            "media-idle", widgetID: mediaDesc.id, revision: 1,
            expectWidth: { $0 < calEmptySize.width - 10 },
            expectBodyHeight: { $0 >= 100 && $0 < 200 }
        )

        snapshots.map[mediaDesc.id] = JadeDeclarativeViewSnapshot(
            title: "清音", subtitle: nil, iconName: "music",
            nodes: [.mediaDeck(id: "med", model: mediaOneLine)], revision: 2
        )
        host.refreshActiveIslandWidgetSnapshots()
        let mediaOneLineSize = waitAlignedPlugin(
            "media-1line", widgetID: mediaDesc.id, revision: 2,
            expectWidth: { $0 < hubWidth },
            expectBodyHeight: { $0 > mediaIdleSize.height + 10 }
        )

        // State 01 playback capsule keeps fixed horological height regardless of long titles (single-line truncation, zero vertical jolt).
        snapshots.map[mediaDesc.id] = JadeDeclarativeViewSnapshot(
            title: "清音", subtitle: nil, iconName: "music",
            nodes: [.mediaDeck(id: "med", model: mediaTwoLine)], revision: 3
        )
        host.refreshActiveIslandWidgetSnapshots()
        let mediaTwoLineSize = waitAlignedPlugin(
            "media-2line", widgetID: mediaDesc.id, revision: 3,
            expectWidth: { $0 < hubWidth },
            expectBodyHeight: { abs($0 - mediaOneLineSize.height) <= 1.0 }
        )

        // State 02 mechanical shutter morph keeps identical capsule height to State 01 (in-place horizontal morph, zero vertical jump).
        snapshots.map[mediaDesc.id] = JadeDeclarativeViewSnapshot(
            title: "清音", subtitle: nil, iconName: "music",
            nodes: [.mediaDeck(id: "med", model: mediaLyrics)], revision: 4
        )
        host.refreshActiveIslandWidgetSnapshots()
        _ = waitAlignedPlugin(
            "media-lyrics", widgetID: mediaDesc.id, revision: 4,
            expectWidth: { $0 < hubWidth },
            expectBodyHeight: { abs($0 - mediaTwoLineSize.height) <= 1.0 }
        )

        snapshots.map[mediaDesc.id] = JadeDeclarativeViewSnapshot(
            title: "清音", subtitle: nil, iconName: "music",
            nodes: [.mediaDeck(id: "med", model: mediaIdle)], revision: 5
        )
        host.refreshActiveIslandWidgetSnapshots()
        _ = waitAlignedPlugin(
            "media-idle-shrink", widgetID: mediaDesc.id, revision: 5,
            expectWidth: { abs($0 - mediaIdleSize.width) <= 1.0 },
            expectBodyHeight: { abs($0 - mediaIdleSize.height) <= 1.0 }
        )

        // 3. Narrower built-in Shelf stays aligned after visiting warm Hub while Hub remains frozen.
        host.selectCompartment(.shelf)
        XCTAssertTrue(
            pumpUntil {
                let island = host.layout.islandRect
                let svs = collectScrollViews(container, root: container)
                return island.width < hubWidth
                    && svs.contains {
                        abs($0.rect.minX - island.minX) <= 1.0
                            && abs($0.rect.width - island.width) <= 1.0
                            && ($0.docSize.height - $0.clipSize.height) <= 1.0
                    }
                    && svs.contains { abs($0.docSize.width - hubWidth) <= 1.5 }
            },
            "Shelf compartment must align to island width without unfreezing warm Hub"
        )
    }
}
