import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveCalendarPlugin
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveFlowPlugin
@testable import WeaveMediaControlPlugin
@testable import WeaveQuickNotePlugin

extension IslandStageTests {

    @MainActor
    func testQingyinUniversalAudioLyricsAdaptersAndFourSizeMediaDeck() async throws {
        // 1. LRC parser supports multi-timestamps, [offset:] (positive shifts earlier per LRC spec), millisecond stamps, plain lyrics, and active 3-line triplet lookup.
        let lrcSample = """
        [ti:青玉案]
        [offset:500]
        [00:01.00][00:15.50]东风夜放花千树
        [00:06.250]更吹落、星如雨
        [00:11.00]宝马雕车香满路
        """
        let parsedLRC = MediaLyricsEngine.parse(lrcSample)
        XCTAssertEqual(parsedLRC.count, 4)
        XCTAssertEqual(parsedLRC[0].text, "东风夜放花千树")
        XCTAssertEqual(parsedLRC[0].time ?? -1, 0.5, accuracy: 0.01)
        XCTAssertEqual(parsedLRC[1].text, "更吹落、星如雨")
        XCTAssertEqual(parsedLRC[1].time ?? -1, 5.75, accuracy: 0.01)
        XCTAssertEqual(parsedLRC[3].time ?? -1, 15.0, accuracy: 0.01)

        let triplet = MediaLyricsEngine.activeTriplet(in: parsedLRC, at: 7.0)
        XCTAssertEqual(triplet.previous, "东风夜放花千树")
        XCTAssertEqual(triplet.current, "更吹落、星如雨")
        XCTAssertEqual(triplet.next, "宝马雕车香满路")

        let plainParsed = MediaLyricsEngine.parse("空山新雨后\n天气晚来秋\n")
        XCTAssertEqual(plainParsed.count, 2)
        XCTAssertNil(plainParsed[0].time)

        // Local sidecar `.lrc` lookup next to an audio file
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-qingyin-lrc-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let sidecarAudio = tempDir.appendingPathComponent("CeladonRain.flac")
        let sidecarLRC = tempDir.appendingPathComponent("CeladonRain.lrc")
        try Data("[00:02.00]侧畔青玉鸣\n[00:08.00]孤云入墨海\n".utf8).write(to: sidecarLRC)
        let loadedSidecar = MediaLyricsEngine.loadLocalLyrics(
            embeddedText: nil,
            trackTitle: "CeladonRain",
            artist: "Studio Jade",
            localTrackPath: sidecarAudio.path,
            playerBundleID: "com.apple.Music"
        )
        XCTAssertEqual(loadedSidecar.count, 2)
        XCTAssertEqual(loadedSidecar[0].text, "侧畔青玉鸣")

        // 2. CoreAudioProcessResolver unwinds nested helper bundles back to outermost `.app` and filters system daemons.
        XCTAssertEqual(
            CoreAudioProcessResolver.outermostAppBundlePath(
                from: "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/130/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
            ),
            "/Applications/Google Chrome.app"
        )
        XCTAssertEqual(
            CoreAudioProcessResolver.outermostAppBundlePath(
                from: "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari"
            ),
            "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"
        )
        XCTAssertNil(CoreAudioProcessResolver.outermostAppBundlePath(from: "/usr/sbin/coreaudiod"))
        XCTAssertEqual(
            CoreAudioProcessResolver.normalizedBundleID("com.google.Chrome.helper.renderer"),
            "com.google.Chrome"
        )
        XCTAssertEqual(
            CoreAudioProcessResolver.normalizedBundleID("com.apple.WebKit.GPU"),
            "com.apple.Safari"
        )

        // 3. BrowserAudioTitleParser strips site suffixes & unread counters cleanly, and NetEase SQLite JSON parses track metadata.
        let ytParsed = BrowserAudioTitleParser.parse(
            rawTitle: "(3) Lofi Hip Hop Radio - Beats to Study - YouTube",
            fallbackSourceName: "Google Chrome"
        )
        XCTAssertEqual(ytParsed.title, "Lofi Hip Hop Radio - Beats to Study")
        XCTAssertEqual(ytParsed.subtitle, "YouTube")

        let biliParsed = BrowserAudioTitleParser.parse(
            rawTitle: "古琴独奏《流水》_哔哩哔哩_bilibili",
            fallbackSourceName: "Arc"
        )
        XCTAssertEqual(biliParsed.title, "古琴独奏《流水》")
        XCTAssertEqual(biliParsed.subtitle, "Bilibili")

        let neteaseJSON = """
        {"name":"兰亭序","artists":[{"name":"周杰伦"}],"album":{"name":"魔杰座"},"duration":253000}
        """
        let neteaseTrack = try XCTUnwrap(NetEaseLocalAdapter.parseHistoryTrackJSON(neteaseJSON))
        XCTAssertEqual(neteaseTrack.title, "兰亭序")
        XCTAssertEqual(neteaseTrack.artist, "周杰伦")
        XCTAssertEqual(neteaseTrack.album, "魔杰座")
        XCTAssertEqual(neteaseTrack.duration ?? 0, 253.0, accuracy: 0.01)

        // 4. Qingyin plugin renders `.mediaDeck` across all 4 Bento sizes + compartment, handles seek & lyrics toggle, and supports universal systemAudio live wing.
        let universalSnapshot = MediaPlaybackSnapshot(
            player: .systemAudio,
            state: .playing,
            trackTitle: "古琴独奏《流水》",
            artist: "bilibili",
            album: "",
            automationState: .authorized,
            sourceBundleID: "company.thebrowser.Browser",
            sourceAppName: "Arc",
            duration: 240,
            position: 60,
            positionCapturedAt: Date(),
            artworkDominantHex: "#D4AF5A",
            isAppIconFallback: true,
            lyrics: parsedLRC,
            supportsSeek: true,
            supportsTransport: true
        )
        let mockProvider = MockMediaControlProvider(tracks: [universalSnapshot], automationState: .authorized)
        let plugin = MediaControlPlugin(
            provider: mockProvider,
            hostActions: MediaControlPluginHostActions(isMistEnabled: { false }, localize: { $0 })
        )
        let ctx = PluginContext(
            pluginID: MediaControlPlugin.pluginID,
            grantedCapabilities: [.mediaAutomation],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0)
        )
        try await plugin.activate(context: ctx)

        XCTAssertEqual(plugin.manifest.id, "builtin.media")
        XCTAssertEqual(plugin.manifest.displayNameKey, "media.plugin.title")

        let expectedLayouts: [(IslandWidgetSize, Bool, JadeMediaDeckLayout)] = [
            (.small1x1, false, .compact1x1),
            (.wide2x1, false, .wide2x1),
            (.tall1x2, false, .tall1x2),
            (.canvas2x2, false, .canvas2x2),
            (.wide2x1, true, .compartment),
        ]
        for (size, isComp, expectedLayout) in expectedLayouts {
            let snap = await plugin.renderIslandWidget(
                widgetID: MediaControlPlugin.widgetID,
                size: size,
                mode: .live,
                isCompartment: isComp,
                fieldValues: [:]
            )
            guard case .mediaDeck(_, let model) = snap.nodes.first else {
                return XCTFail("Expected .mediaDeck root node for \(size.rawValue) compartment=\(isComp)")
            }
            XCTAssertEqual(model.layout, expectedLayout)
            XCTAssertEqual(model.status, .playing)
            XCTAssertEqual(model.title, "古琴独奏《流水》")
            XCTAssertEqual(model.sourceName, "Arc")
            XCTAssertEqual(model.lyrics.count, 4)
        }

        // Scrubbing via `media.seek` updates MockMediaControlProvider fraction & position.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: MediaControlPlugin.pluginID,
                surfaceID: MediaControlPlugin.widgetID,
                actionID: "media.seek",
                fieldValues: ["fraction": .double(0.5)]
            ),
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        let seeked = await mockProvider.seekedFractions
        XCTAssertEqual(seeked.count, 1)
        XCTAssertEqual(seeked[0], 0.5, accuracy: 0.001)

        // Toggling lyrics switches `showsLyricsMode` on the rendered `.mediaDeck`.
        let toggledLyricsSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: MediaControlPlugin.pluginID,
                surfaceID: MediaControlPlugin.widgetID,
                actionID: "media.toggleLyrics"
            ),
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        if case .mediaDeck(_, let toggledModel) = toggledLyricsSnap?.nodes.first {
            XCTAssertFalse(toggledModel.showsLyricsMode)
        } else {
            XCTFail("Expected .mediaDeck after toggling lyrics")
        }

        // Universal `.systemAudio` playback surfaces on the dormant live wing.
        let liveWing = await plugin.islandLiveWingSnapshot(widgetID: MediaControlPlugin.widgetID)
        XCTAssertEqual(liveWing?.widgetID, MediaControlPlugin.widgetID)
        XCTAssertEqual(liveWing?.rightLabel, "♪")

        // Live idle mode renders the unified player-deck layout (same structure as active playback:
        // calm waveform + transport controls + zero secondary placeholder subtitle).
        await mockProvider.setTracks([], automationState: .playerNotRunning)
        let liveIdleSnap = await plugin.renderIslandWidget(
            widgetID: MediaControlPlugin.widgetID,
            size: .wide2x1,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        if case .mediaDeck(_, let idleModel) = liveIdleSnap.nodes.first {
            XCTAssertEqual(idleModel.status, .idle)
            XCTAssertEqual(idleModel.title, "media.empty.idle")
            XCTAssertNil(idleModel.subtitle)
            XCTAssertTrue(idleModel.supportsTransport)
            XCTAssertFalse(idleModel.waveformSeeds.isEmpty)
            XCTAssertEqual(idleModel.playPauseActionID, "media.playPause")
        } else {
            XCTFail("Expected unified .mediaDeck model in live idle mode")
        }
        XCTAssertEqual(plugin.islandWidgets.first?.preferredCompartmentWidth, 548)

        // ego lite browser is recognized as a known audio-capable browser, and local audio matching locates files under a music folder.
        XCTAssertTrue(SystemMediaControlProvider.isKnownBrowserBundleID("com.citrolabs.ego.lite"))
        let artistSubdir = tempDir.appendingPathComponent("StudioJade", isDirectory: true)
        try FileManager.default.createDirectory(at: artistSubdir, withIntermediateDirectories: true)
        let localTrackFile = artistSubdir.appendingPathComponent("Studio Jade - Qing Yu An.flac")
        try Data().write(to: localTrackFile)
        let matchedAudio = LocalAudioMetadataExtractor.findLocalAudioFile(
            trackTitle: "Qing Yu An",
            artist: "Studio Jade",
            in: [tempDir]
        )
        XCTAssertEqual(matchedAudio?.lastPathComponent, "Studio Jade - Qing Yu An.flac")

        // Preview mode on an idle provider still renders a rich sample deck rather than a blank idle box.
        let previewSnap = await plugin.renderIslandWidget(
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        if case .mediaDeck(_, let previewModel) = previewSnap.nodes.first {
            XCTAssertEqual(previewModel.status, .playing)
            XCTAssertFalse(previewModel.lyrics.isEmpty)
            XCTAssertFalse(previewModel.title.isEmpty)
        } else {
            XCTFail("Expected rich .mediaDeck sample in preview mode")
        }

        await plugin.deactivate()
    }

    func testQingyinOnlineMetadataPolicyAndQuerySanitization() {
        let plugin = MediaControlPlugin()
        XCTAssertTrue(plugin.manifest.requiredCapabilities.isEmpty)
        XCTAssertTrue(plugin.manifest.optionalCapabilities.contains(.networkOutbound))
        XCTAssertTrue(plugin.manifest.declaresNetworkCapability)
        XCTAssertEqual(plugin.manifest.networkPolicy, QingyinOnlineNetworkPolicy.policy)
        XCTAssertEqual(
            plugin.manifest.networkPolicy?.normalizedDeclaredHosts,
            Set(["lrclib.net", "api.deezer.com", "cdn-images.dzcdn.net"])
        )
        XCTAssertEqual(plugin.manifest.networkPolicy?.allowLocalhost, false)
        XCTAssertEqual(plugin.manifest.networkPolicy?.allowUserCustomEndpoints, false)

        // Reject idle, file paths, URLs, and generic browser/player window titles.
        XCTAssertNil(QingyinMetadataQuery.sanitize(from: .idle))
        XCTAssertNil(QingyinMetadataQuery.sanitize(from: MediaPlaybackSnapshot(
            state: .playing,
            trackTitle: "/Users/alice/Music/private-demo.mp3"
        )))
        XCTAssertNil(QingyinMetadataQuery.sanitize(from: MediaPlaybackSnapshot(
            state: .playing,
            trackTitle: "https://internal.example/audio"
        )))
        XCTAssertNil(QingyinMetadataQuery.sanitize(from: MediaPlaybackSnapshot(
            state: .playing,
            trackTitle: "ego lite",
            sourceAppName: "ego lite"
        )))
        XCTAssertNil(QingyinMetadataQuery.sanitize(from: MediaPlaybackSnapshot(
            state: .playing,
            trackTitle: "网易云音乐",
            sourceAppName: "网易云音乐"
        )))

        // Browser title "Song - Artist (Official Video)" splits & cleans cleanly.
        let browserSnap = MediaPlaybackSnapshot(
            player: .systemAudio,
            state: .playing,
            trackTitle: "晴天 - 周杰伦",
            artist: "YouTube",
            sourceBundleID: "com.citrolabs.ego.lite",
            sourceAppName: "ego lite",
            duration: 269.4
        )
        let query = QingyinMetadataQuery.sanitize(from: browserSnap)
        XCTAssertEqual(query?.title, "晴天")
        XCTAssertEqual(query?.artist, "周杰伦")
        XCTAssertEqual(query?.durationSeconds, 269)

        let mvSnap = MediaPlaybackSnapshot(
            player: .spotify,
            state: .playing,
            trackTitle: "Bohemian Rhapsody (Official Video)",
            artist: "Queen"
        )
        XCTAssertEqual(QingyinMetadataQuery.sanitize(from: mvSnap)?.title, "Bohemian Rhapsody")
    }

    func testQingyinOnlineEnrichmentOfflineDefaultMistShieldAndOptInCaching() async throws {
        actor MockQingyinNetworkBroker: PluginNetworkBroker {
            var enabled: Bool = false
            var hosts: Set<String> = []
            var recordedURLs: [URL] = []
            let sampleImageData: Data

            init(sampleImageData: Data) {
                self.sampleImageData = sampleImageData
            }

            func setAuth(enabled: Bool, hosts: Set<String>) {
                self.enabled = enabled
                self.hosts = hosts
            }

            func recordedCount() -> Int { recordedURLs.count }
            func recordedHosts() -> [String] { recordedURLs.compactMap { $0.host?.lowercased() } }

            func isNetworkEnabled() async -> Bool { enabled }
            func approvedHosts() async -> Set<String> { enabled ? hosts : [] }

            func send(_ request: PluginHTTPRequest) async throws -> PluginHTTPResponse {
                recordedURLs.append(request.url)
                guard enabled else { throw PluginNetworkError.networkDisabledByUser }
                let host = request.url.host?.lowercased() ?? ""
                guard hosts.contains(host) else { throw PluginNetworkError.domainNotAuthorized(host) }

                switch host {
                case "lrclib.net":
                    let payload = #"{"trackName":"晴天","artistName":"周杰伦","duration":269.0,"instrumental":false,"syncedLyrics":"[00:12.00]故事的小黄花\n[00:18.50]从出生那年就飘着"}"#
                    return PluginHTTPResponse(statusCode: 200, body: Data(payload.utf8), finalHost: host)
                case "api.deezer.com":
                    let payload = #"{"data":[{"title":"晴天","duration":269,"artist":{"name":"周杰伦"},"album":{"cover_medium":"https://cdn-images.dzcdn.net/images/cover/test-hash/250x250-000000-80-0-0.jpg"}}]}"#
                    return PluginHTTPResponse(statusCode: 200, body: Data(payload.utf8), finalHost: host)
                case "cdn-images.dzcdn.net":
                    return PluginHTTPResponse(statusCode: 200, body: sampleImageData, finalHost: host)
                default:
                    return PluginHTTPResponse(statusCode: 404, body: Data(), finalHost: host)
                }
            }
        }

        actor MockQingyinDataDirectory: PluginDataDirectoryBroker {
            var files: [String: Data] = [:]
            func readFile(relativePath: String) async throws -> Data {
                guard let data = files[relativePath] else {
                    throw CocoaError(.fileReadNoSuchFile)
                }
                return data
            }
            func writeFile(_ data: Data, relativePath: String) async throws {
                files[relativePath] = data
            }
            func deleteFile(relativePath: String) async throws {
                files.removeValue(forKey: relativePath)
            }
            func listFiles() async throws -> [String] { Array(files.keys) }
            func removeAllData() async throws { files.removeAll() }
        }

        actor StaticTrackMediaProvider: MediaControlProviding {
            let snap: MediaPlaybackSnapshot
            init(snap: MediaPlaybackSnapshot) { self.snap = snap }
            func startObserving(onChange: @escaping @Sendable (MediaPlaybackSnapshot) -> Void) async {}
            func stopObserving() async {}
            func passiveAutomationState(preferredPlayer: MediaPlayerTarget?) async -> MediaAutomationPermissionState { .authorized }
            func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot { snap }
            func perform(_ command: MediaTransportCommand, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot { snap }
            func openPlayer(_ preferredPlayer: MediaPlayerTarget?) async {}
        }

        // Synthesize a small 24×24 warm gold PNG for offline artwork decoding.
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 24,
            pixelsHigh: 24,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            NSColor(calibratedRed: 0.87, green: 0.72, blue: 0.42, alpha: 1.0).setFill()
            NSRect(x: 0, y: 0, width: 24, height: 24).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let sampleImageData = try XCTUnwrap(rep.representation(using: .png, properties: [:]))

        let streamingTrack = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .playing,
            trackTitle: "晴天",
            artist: "周杰伦",
            automationState: .authorized,
            sourceBundleID: "com.netease.163music",
            sourceAppName: "网易云音乐",
            duration: 269,
            position: 15,
            artworkBase64: "fallback-app-icon",
            isAppIconFallback: true,
            lyrics: []
        )

        final class MistFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isEnabled: Bool { lock.withLock { value } }
            func set(_ next: Bool) { lock.withLock { value = next } }
        }

        let mistFlag = MistFlag()
        let broker = MockQingyinNetworkBroker(sampleImageData: sampleImageData)
        let dataDir = MockQingyinDataDirectory()
        let enricher = QingyinOnlineMetadataEnricher()
        await enricher.configure(
            networkBroker: broker,
            dataDirectory: dataDir,
            isMistEnabled: { mistFlag.isEnabled },
            onEnriched: nil
        )

        // 1. Default offline state MUST make zero outbound requests.
        let offlineResult = await enricher.enrichNow(for: streamingTrack)
        let countOffline = await broker.recordedCount()
        XCTAssertEqual(countOffline, 0)
        XCTAssertTrue(offlineResult.lyrics.isEmpty)
        XCTAssertTrue(offlineResult.isAppIconFallback)

        // 2. Mist Shield active MUST block outbound requests even when network is authorized.
        await broker.setAuth(enabled: true, hosts: Set(["lrclib.net", "api.deezer.com", "cdn-images.dzcdn.net"]))
        mistFlag.set(true)
        let mistResult = await enricher.enrichNow(for: streamingTrack)
        let countMist = await broker.recordedCount()
        XCTAssertEqual(countMist, 0)
        XCTAssertTrue(mistResult.lyrics.isEmpty)

        // 3. Domain-scoped opt-in: LRCLIB only fetches lyrics without touching Deezer.
        mistFlag.set(false)
        await broker.setAuth(enabled: true, hosts: Set(["lrclib.net"]))
        let lyricsOnly = await enricher.enrichNow(for: streamingTrack)
        let hostsAfterLyricsOnly = await broker.recordedHosts()
        XCTAssertEqual(hostsAfterLyricsOnly, ["lrclib.net"])
        XCTAssertEqual(lyricsOnly.lyrics.count, 2)
        XCTAssertEqual(lyricsOnly.lyrics.first?.text, "故事的小黄花")
        XCTAssertTrue(lyricsOnly.isAppIconFallback)

        // 4. Enabling artwork hosts fetches Deezer cover, replaces fallback icon, and extracts ambient hex.
        await broker.setAuth(enabled: true, hosts: Set(["lrclib.net", "api.deezer.com", "cdn-images.dzcdn.net"]))
        await enricher.handleAuthorizationChanged()
        let fullResult = await enricher.enrichNow(for: streamingTrack)
        XCTAssertFalse(fullResult.isAppIconFallback)
        XCTAssertNotNil(fullResult.artworkBase64)
        XCTAssertNotEqual(fullResult.artworkBase64, "fallback-app-icon")
        XCTAssertNotNil(fullResult.artworkDominantHex)
        XCTAssertEqual(fullResult.lyrics.count, 2)

        // 5. Managed disk cache hit on a fresh enricher & live MediaControlPlugin makes ZERO new network calls.
        let requestsBeforeCacheHit = await broker.recordedCount()
        let cachedPlugin = MediaControlPlugin(
            provider: StaticTrackMediaProvider(snap: streamingTrack),
            hostActions: MediaControlPluginHostActions(isMistEnabled: { false })
        )
        let context = PluginContext(
            pluginID: MediaControlPlugin.pluginID,
            grantedCapabilities: [],
            optionalGrantedCapabilities: [.mediaAutomation, .networkOutbound],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: PluginContextServices(
                dataDirectory: dataDir,
                network: broker
            )
        )
        try await cachedPlugin.activate(context: context)
        let rendered = await cachedPlugin.renderIslandWidget(
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        let requestsAfterCacheHit = await broker.recordedCount()
        XCTAssertEqual(requestsAfterCacheHit, requestsBeforeCacheHit, "Persisted managed cache must avoid repeat outbound calls")

        if case .mediaDeck(_, let model) = rendered.nodes.first {
            XCTAssertFalse(model.lyrics.isEmpty)
            XCTAssertEqual(model.lyrics.first?.text, "故事的小黄花")
            XCTAssertNotNil(model.artworkBase64)
            XCTAssertNotEqual(model.artworkBase64, "fallback-app-icon")
            XCTAssertNotNil(model.ambientHex)
        } else {
            XCTFail("Expected enriched .mediaDeck node")
        }
        await cachedPlugin.deactivate()
    }

    func testPlayerAccessibilityMetadataReaderParsesNetEaseAndQQBottomBarsAndNormalizesHelperBundles() {
        // 1. NetEase Cloud Music 3.x bottom bar: combined clock + song title + artist + chrome buttons to ignore.
        let neteaseElements: [PlayerAccessibilityMetadataReader.ElementSample] = [
            .init(role: "AXButton", text: "喜欢", x: 180, y: 760),
            .init(role: "AXButton", text: "999+", x: 210, y: 760),
            .init(role: "AXStaticText", text: "稻香", x: 96, y: 748),
            .init(role: "AXLink", text: "周杰伦", x: 96, y: 768),
            .init(role: "AXButton", text: "播放", x: 460, y: 748),
            .init(role: "AXStaticText", text: "01:18 / 03:43", x: 420, y: 774),
            .init(role: "AXButton", text: "无损", x: 680, y: 760),
            .init(role: "AXButton", text: "词", x: 720, y: 760)
        ]
        let neteaseParsed = PlayerAccessibilityMetadataReader.parseElements(neteaseElements, appName: "网易云音乐")
        XCTAssertEqual(neteaseParsed?.title, "稻香")
        XCTAssertEqual(neteaseParsed?.artist, "周杰伦")
        XCTAssertEqual(neteaseParsed?.elapsedSeconds, 78)
        XCTAssertEqual(neteaseParsed?.durationSeconds, 223)

        // 2. QQ Music bottom bar: separate left/right clocks + "Title - Artist" combined text.
        let qqElements: [PlayerAccessibilityMetadataReader.ElementSample] = [
            .init(role: "AXStaticText", text: "夜曲 - 周杰伦", x: 110, y: 750),
            .init(role: "AXStaticText", text: "00:45", x: 320, y: 775),
            .init(role: "AXStaticText", text: "03:46", x: 580, y: 775),
            .init(role: "AXButton", text: "SQ", x: 640, y: 760)
        ]
        let qqParsed = PlayerAccessibilityMetadataReader.parseElements(qqElements, appName: "QQ音乐")
        XCTAssertEqual(qqParsed?.title, "夜曲")
        XCTAssertEqual(qqParsed?.artist, "周杰伦")
        XCTAssertEqual(qqParsed?.elapsedSeconds, 45)
        XCTAssertEqual(qqParsed?.durationSeconds, 226)

        // 3. Helper bundle normalization includes ego lite + NetEase + Chrome.
        XCTAssertEqual(CoreAudioProcessResolver.normalizedBundleID("com.citrolabs.ego.helper"), "com.citrolabs.ego.lite")
        XCTAssertEqual(CoreAudioProcessResolver.normalizedBundleID("com.netease.163music.helper.renderer"), "com.netease.163music")
        XCTAssertEqual(CoreAudioProcessResolver.normalizedBundleID("com.google.Chrome.helper"), "com.google.Chrome")
    }

    func testQingyinOnlineEnricherBackfillsMissingDurationAndHandlesMultiArtistDeezerFallback() async throws {
        actor DurationFallbackBroker: PluginNetworkBroker {
            var queries: [String] = []
            func isNetworkEnabled() async -> Bool { true }
            func approvedHosts() async -> Set<String> { ["lrclib.net", "api.deezer.com", "cdn-images.dzcdn.net"] }
            func send(_ request: PluginHTTPRequest) async throws -> PluginHTTPResponse {
                queries.append(request.url.absoluteString)
                let host = request.url.host?.lowercased() ?? ""
                if host == "lrclib.net" {
                    let json = """
                    {"trackName":"千里之外","artistName":"周杰伦 / 费玉清","duration":256.0,"syncedLyrics":"[00:12.00]屋檐如悬崖"}
                    """
                    return PluginHTTPResponse(statusCode: 200, body: Data(json.utf8), finalHost: host)
                }
                if host == "api.deezer.com" {
                    // Simulate empty hit on full multi-artist query, hit on primary-artist fallback.
                    if request.url.absoluteString.contains("%E8%B4%B9%E7%8E%89%E6%B8%85") {
                        return PluginHTTPResponse(statusCode: 200, body: Data(#"{"data":[]}"#.utf8), finalHost: host)
                    }
                    let json = """
                    {"data":[{"title":"千里之外","duration":256,"artist":{"name":"周杰伦"},"album":{"cover_medium":"https://cdn-images.dzcdn.net/images/cover/abc/250x250.jpg"}}]}
                    """
                    return PluginHTTPResponse(statusCode: 200, body: Data(json.utf8), finalHost: host)
                }
                if host == "cdn-images.dzcdn.net" {
                    let rep = NSBitmapImageRep(
                        bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
                        samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
                    )!
                    let png = rep.representation(using: .png, properties: [:])!
                    return PluginHTTPResponse(statusCode: 200, body: png, finalHost: host)
                }
                return PluginHTTPResponse(statusCode: 404, body: Data(), finalHost: host)
            }
            func recordedQueries() -> [String] { queries }
        }

        let broker = DurationFallbackBroker()
        let enricher = QingyinOnlineMetadataEnricher()
        await enricher.configure(networkBroker: broker, dataDirectory: nil, isMistEnabled: { false }, onEnriched: nil)

        let snapWithoutDuration = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .playing,
            trackTitle: "千里之外",
            artist: "周杰伦 / 费玉清",
            automationState: .authorized,
            sourceBundleID: "com.netease.163music",
            sourceAppName: "网易云音乐",
            duration: nil,
            position: 14,
            isAppIconFallback: true
        )
        let enriched = await enricher.enrichNow(for: snapWithoutDuration)
        XCTAssertEqual(enriched.duration, 256)
        XCTAssertFalse(enriched.isAppIconFallback)
        XCTAssertEqual(enriched.lyrics.first?.text, "屋檐如悬崖")
    }

    @MainActor
    func testJadeTooltipBlocksHiddenWarmTabSlotAncestors() {
        let stage = JadeWarmTabSlotStageView(frame: NSRect(x: 0, y: 0, width: 320, height: 220))
        stage.wantsLayer = true
        stage.layer?.opacity = 1.0
        stage.isRestingHidden = false

        let child = NSView(frame: NSRect(x: 12, y: 12, width: 100, height: 40))
        stage.addSubview(child)
        XCTAssertTrue(child.jadeIsEffectivelyVisibleInHierarchy)

        // When JadeWarmTabDeck hides an inactive tab (Shelf / Clips / Flow), `isHidden` stays false
        // while `isRestingHidden = true` and `layer.opacity = 0`. Tooltip eligibility MUST reject it.
        stage.isRestingHidden = true
        stage.layer?.opacity = 0.0
        XCTAssertFalse(child.jadeIsEffectivelyVisibleInHierarchy)
        XCTAssertFalse(child.jadeIsTooltipAnchorEligible(checkingPointer: false))
    }

    func testQingyinFourStatePlaybackModeCycleAndPlayerScriptMapping() {
        // 4-state cycle: shuffle -> sequential -> repeatAll -> repeatOne -> shuffle
        XCTAssertEqual(JadeMediaPlaybackMode.shuffle.next, .sequential)
        XCTAssertEqual(JadeMediaPlaybackMode.sequential.next, .repeatAll)
        XCTAssertEqual(JadeMediaPlaybackMode.repeatAll.next, .repeatOne)
        XCTAssertEqual(JadeMediaPlaybackMode.repeatOne.next, .shuffle)

        XCTAssertEqual(JadeMediaPlaybackMode.shuffle.iconName, "playShuffle")
        XCTAssertEqual(JadeMediaPlaybackMode.sequential.iconName, "playSequential")
        XCTAssertEqual(JadeMediaPlaybackMode.repeatAll.iconName, "repeatAll")
        XCTAssertEqual(JadeMediaPlaybackMode.repeatOne.iconName, "repeatOne")

        // Scriptable players generate tailored AppleScripts
        XCTAssertTrue(SystemMediaControlProvider.playbackModeScript(for: .appleMusic, mode: .repeatOne)?.contains("set song repeat to one") == true)
        XCTAssertTrue(SystemMediaControlProvider.playbackModeScript(for: .appleMusic, mode: .shuffle)?.contains("set shuffle enabled to true") == true)
        XCTAssertTrue(SystemMediaControlProvider.playbackModeScript(for: .spotify, mode: .sequential)?.contains("set repeating to false") == true)
        XCTAssertTrue(SystemMediaControlProvider.playbackModeScript(for: .swinsian, mode: .repeatAll)?.contains("set repeat mode to all") == true)
        XCTAssertTrue(SystemMediaControlProvider.playbackModeScript(for: .swinsian, mode: .sequential)?.contains("set repeat mode to none") == true)
        XCTAssertTrue(SystemMediaControlProvider.playbackModeScript(for: .vox, mode: .repeatOne)?.contains("set repeat state to 1") == true)
        XCTAssertTrue(SystemMediaControlProvider.playbackModeScript(for: .vox, mode: .repeatAll)?.contains("set repeat state to 2") == true)

        // Non-scriptable players return nil so SystemMediaControlProvider falls back to MediaRemote bridge
        XCTAssertNil(SystemMediaControlProvider.playbackModeScript(for: .vlc, mode: .shuffle))
        XCTAssertNil(SystemMediaControlProvider.playbackModeScript(for: .neteaseMusic, mode: .repeatOne))
        XCTAssertNil(SystemMediaControlProvider.playbackModeScript(for: .qqMusic, mode: .repeatAll))
        XCTAssertNil(SystemMediaControlProvider.playbackModeScript(for: .systemAudio, mode: .sequential))

        // Bidirectional readback token parsing across Apple Music, Spotify, Swinsian, and VOX
        XCTAssertEqual(SystemMediaControlProvider.parsePlaybackModeToken("true|all"), .shuffle)
        XCTAssertEqual(SystemMediaControlProvider.parsePlaybackModeToken("1|0"), .shuffle)
        XCTAssertEqual(SystemMediaControlProvider.parsePlaybackModeToken("false|off"), .sequential)
        XCTAssertEqual(SystemMediaControlProvider.parsePlaybackModeToken("false|none"), .sequential)
        XCTAssertEqual(SystemMediaControlProvider.parsePlaybackModeToken("false|0"), .sequential)
        XCTAssertEqual(SystemMediaControlProvider.parsePlaybackModeToken("false|false"), .sequential)
        XCTAssertEqual(SystemMediaControlProvider.parsePlaybackModeToken("false|all"), .repeatAll)
        XCTAssertEqual(SystemMediaControlProvider.parsePlaybackModeToken("false|2"), .repeatAll)
        XCTAssertEqual(SystemMediaControlProvider.parsePlaybackModeToken("false|true"), .repeatAll)
        XCTAssertEqual(SystemMediaControlProvider.parsePlaybackModeToken("false|one"), .repeatOne)
        XCTAssertEqual(SystemMediaControlProvider.parsePlaybackModeToken("false|1"), .repeatOne)
        XCTAssertNil(SystemMediaControlProvider.parsePlaybackModeToken(""))
        XCTAssertNil(SystemMediaControlProvider.parsePlaybackModeToken(nil))

        // NetEase Cloud Music AXMenuBar menu classification & resolution (zh-Hans & en)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "关", parentTitle: "循环播放"), .sequential)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "单曲", parentTitle: "循环播放"), .repeatOne)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "全部", parentTitle: "循环播放"), .repeatAll)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "随机播放", parentTitle: nil), .shuffleDirect)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "Off", parentTitle: "Repeat"), .sequential)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "One", parentTitle: "Repeat"), .repeatOne)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "All", parentTitle: "Repeat"), .repeatAll)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "Shuffle", parentTitle: nil), .shuffleDirect)

        let neteaseRepeatOneEntries: [PlayerAccessibilityPlaybackModeController.MenuEntry] = [
            .init(title: "关", parentTitle: "循环播放", isChecked: false),
            .init(title: "单曲", parentTitle: "循环播放", isChecked: true),
            .init(title: "全部", parentTitle: "循环播放", isChecked: false),
            .init(title: "随机播放", parentTitle: nil, isChecked: false),
        ]
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.resolvePlaybackMode(from: neteaseRepeatOneEntries), .repeatOne)

        let neteaseShuffleEntries: [PlayerAccessibilityPlaybackModeController.MenuEntry] = [
            .init(title: "关", parentTitle: "循环播放", isChecked: false),
            .init(title: "单曲", parentTitle: "循环播放", isChecked: false),
            .init(title: "全部", parentTitle: "循环播放", isChecked: false),
            .init(title: "随机播放", parentTitle: nil, isChecked: true),
        ]
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.resolvePlaybackMode(from: neteaseShuffleEntries), .shuffle)

        // QQ Music (`播放控制 -> 播放模式 -> 顺序播放 / 循环播放 / 单曲循环 / 随机播放`)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "顺序播放", parentTitle: "播放模式"), .sequential)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "循环播放", parentTitle: "播放模式"), .repeatAll)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "单曲循环", parentTitle: "播放模式"), .repeatOne)
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.classifyMenuItem(title: "随机播放", parentTitle: "播放模式"), .shuffleDirect)

        let qqRepeatAllEntries: [PlayerAccessibilityPlaybackModeController.MenuEntry] = [
            .init(title: "顺序播放", parentTitle: "播放模式", isChecked: false),
            .init(title: "循环播放", parentTitle: "播放模式", isChecked: true),
            .init(title: "单曲循环", parentTitle: "播放模式", isChecked: false),
            .init(title: "随机播放", parentTitle: "播放模式", isChecked: false),
        ]
        XCTAssertEqual(PlayerAccessibilityPlaybackModeController.resolvePlaybackMode(from: qqRepeatAllEntries), .repeatAll)
    }

    func testQingyinNonScriptablePlayerRoutesPlaybackModeThroughMediaRemoteBridge() async {
        actor RecordingMediaRemoteBridge: MediaRemoteBridgeServing {
            var recordedModes: [JadeMediaPlaybackMode] = []
            func setSnapshotHandler(_ handler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?) async {}
            func ensureActive() async -> Bool { true }
            func latestSnapshot(requestIfCold: Bool) async -> MediaRemoteBridgeSnapshot? {
                MediaRemoteBridgeSnapshot(
                    hasInfo: true,
                    isPlaying: true,
                    bundleIdentifier: "com.netease.163music",
                    appName: "网易云音乐",
                    title: "晴天",
                    artist: "周杰伦",
                    album: "叶惠美",
                    duration: 269,
                    elapsedTime: 42,
                    playbackRate: 1.0
                )
            }
            func sendTransport(_ command: MediaTransportCommand) async -> Bool { true }
            func seek(toSeconds seconds: Double) async -> Bool { true }
            func setPlaybackMode(_ mode: JadeMediaPlaybackMode) async -> Bool {
                recordedModes.append(mode)
                return true
            }
            func scheduleIdleTeardown(afterSeconds: TimeInterval) async {}
            func cancelIdleTeardown() async {}
            func stop() async {}
            func modes() -> [JadeMediaPlaybackMode] { recordedModes }
        }

        let bridge = RecordingMediaRemoteBridge()
        let provider = SystemMediaControlProvider(
            mediaRemoteBridge: bridge,
            runningBundleChecker: { $0 == "com.netease.163music" },
            activeCoreSourcesProvider: { [] }
        )

        await provider.setPlaybackMode(.sequential, preferredPlayer: .neteaseMusic)
        await provider.setPlaybackMode(.repeatAll, preferredPlayer: .neteaseMusic)
        await provider.setPlaybackMode(.repeatOne, preferredPlayer: .neteaseMusic)

        let recorded = await bridge.modes()
        XCTAssertEqual(recorded, [.sequential, .repeatAll, .repeatOne])
    }

    func testQingyinPlaybackModeBidirectionalSyncAndSpotifyRepeatOnePreservation() async throws {
        let initialTrack = MediaPlaybackSnapshot(
            player: .appleMusic,
            state: .playing,
            trackTitle: "稻香",
            artist: "周杰伦",
            album: "魔杰座",
            automationState: .authorized,
            duration: 223,
            position: 18,
            playbackMode: .repeatOne
        )
        let mockProvider = MockMediaControlProvider(tracks: [initialTrack])
        let plugin = MediaControlPlugin(
            provider: mockProvider,
            hostActions: MediaControlPluginHostActions(isMistEnabled: { false }, localize: { $0 })
        )
        let ctx = PluginContext(
            pluginID: MediaControlPlugin.pluginID,
            grantedCapabilities: [.mediaAutomation],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0)
        )
        try await plugin.activate(context: ctx)

        // Initial snapshot syncs playbackMode from player readback (`.repeatOne`).
        let initialSnap = await plugin.renderIslandWidget(
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        if case let .mediaDeck(_, model) = initialSnap.nodes.first {
            XCTAssertEqual(model.playbackMode, .repeatOne)
        } else {
            XCTFail("Expected mediaDeck node")
        }

        // Action cycles `.repeatOne` -> `.shuffle` and dispatches to provider.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: MediaControlPlugin.pluginID,
                surfaceID: MediaControlPlugin.widgetID,
                actionID: "media.cyclePlaybackMode",
                fieldValues: [:]
            ),
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        let applied = await mockProvider.appliedPlaybackModes
        XCTAssertEqual(applied, [.shuffle])

        // Switching to Spotify and cycling to `.repeatOne` should survive Spotify's boolean `repeating=true` (`.repeatAll`) readback.
        let spotifyTrack = MediaPlaybackSnapshot(
            player: .spotify,
            state: .playing,
            trackTitle: "夜曲",
            artist: "周杰伦",
            album: "十一月的萧邦",
            automationState: .authorized,
            duration: 226,
            position: 10,
            playbackMode: .repeatAll
        )
        await mockProvider.setTracks([spotifyTrack])
        // Synchronously flush snapshot into stateActor so player switch syncs `.repeatAll` deterministically.
        let spotifyInitialSnap = await plugin.renderIslandWidget(
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        if case let .mediaDeck(_, model) = spotifyInitialSnap.nodes.first {
            XCTAssertEqual(model.playbackMode, .repeatAll)
        } else {
            XCTFail("Expected mediaDeck node")
        }
        // Cycle from `.repeatAll` -> `.repeatOne`
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: MediaControlPlugin.pluginID,
                surfaceID: MediaControlPlugin.widgetID,
                actionID: "media.cyclePlaybackMode",
                fieldValues: [:]
            ),
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        // Simulate Spotify polling back `shuffling=false|repeating=true` (`.repeatAll`)
        await mockProvider.setTracks([spotifyTrack])
        let afterPollSnap = await plugin.renderIslandWidget(
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        if case let .mediaDeck(_, model) = afterPollSnap.nodes.first {
            XCTAssertEqual(model.playbackMode, .repeatOne)
        } else {
            XCTFail("Expected mediaDeck node")
        }
        await plugin.deactivate()
    }

    func testQingyinSettingsLyricsOverridePreferredPushArbitrationAndForegroundOnlyNetwork() async throws {
        actor ArbitratingMediaProvider: MediaControlProviding {
            private let preferredSnapshot: MediaPlaybackSnapshot
            private var changeHandler: (@Sendable (MediaPlaybackSnapshot) -> Void)?
            private(set) var queriedPreferredTargets: [MediaPlayerTarget?] = []

            init(preferredSnapshot: MediaPlaybackSnapshot) {
                self.preferredSnapshot = preferredSnapshot
            }

            func startObserving(onChange: @escaping @Sendable (MediaPlaybackSnapshot) -> Void) async {
                changeHandler = onChange
            }

            func stopObserving() async {
                changeHandler = nil
            }

            func push(_ snapshot: MediaPlaybackSnapshot) {
                changeHandler?(snapshot)
            }

            func passiveAutomationState(preferredPlayer: MediaPlayerTarget?) async -> MediaAutomationPermissionState {
                .authorized
            }

            func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
                queriedPreferredTargets.append(preferredPlayer)
                return preferredSnapshot
            }

            func perform(_ command: MediaTransportCommand, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
                preferredSnapshot
            }

            func openPlayer(_ preferredPlayer: MediaPlayerTarget?) async {}
        }

        actor ForegroundPolicyNetworkBroker: PluginNetworkBroker {
            var foregroundOnly = true
            private(set) var recordedRequests: [(host: String, isUserInitiated: Bool)] = []

            func isNetworkEnabled() async -> Bool { true }
            func approvedHosts() async -> Set<String> { ["lrclib.net"] }

            func send(_ request: PluginHTTPRequest) async throws -> PluginHTTPResponse {
                let host = request.url.host?.lowercased() ?? ""
                recordedRequests.append((host: host, isUserInitiated: request.isUserInitiated))
                if foregroundOnly && !request.isUserInitiated {
                    throw PluginNetworkError.backgroundRequestDisallowed
                }
                let payload = #"{"trackName":"兰亭序","artistName":"周杰伦","duration":253.0,"instrumental":false,"syncedLyrics":"[00:10.00]兰亭临帖 行书如行云流水"}"#
                return PluginHTTPResponse(statusCode: 200, body: Data(payload.utf8), finalHost: host)
            }
        }

        let appleTrack = MediaPlaybackSnapshot(
            player: .appleMusic,
            state: .playing,
            trackTitle: "兰亭序",
            artist: "周杰伦",
            automationState: .authorized,
            sourceBundleID: MediaPlayerTarget.appleMusic.bundleIdentifier,
            sourceAppName: "Apple Music",
            duration: 253,
            position: 20,
            lyrics: []
        )
        let otherPlayerTrack = MediaPlaybackSnapshot(
            player: .spotify,
            state: .playing,
            trackTitle: "Other Song",
            artist: "Other Artist",
            automationState: .authorized,
            sourceBundleID: MediaPlayerTarget.spotify.bundleIdentifier,
            sourceAppName: "Spotify",
            duration: 180,
            position: 5,
            lyrics: []
        )

        let provider = ArbitratingMediaProvider(preferredSnapshot: appleTrack)
        let networkBroker = ForegroundPolicyNetworkBroker()
        let plugin = MediaControlPlugin(
            provider: provider,
            hostActions: MediaControlPluginHostActions(isMistEnabled: { false })
        )

        // 1. Dead `automationPermissionLink` must not be declared in settings schema.
        guard case .declarative(let schema) = plugin.settingsDescriptor.presentation else {
            return XCTFail("Expected declarative settings schema for MediaControlPlugin")
        }
        let fieldIDs = schema.sections.flatMap(\.fields).map(\.id)
        XCTAssertEqual(fieldIDs, ["preferredMediaPlayer", "showLyricsByDefault"])

        let context = PluginContext(
            pluginID: MediaControlPlugin.pluginID,
            grantedCapabilities: [],
            optionalGrantedCapabilities: [.mediaAutomation, .networkOutbound],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: PluginContextServices(network: networkBroker)
        )
        try await plugin.activate(context: context)

        // 2. Session-local toggle (`media.toggleLyrics`) is cleared when Settings changes or resets `showLyricsByDefault`.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: MediaControlPlugin.pluginID,
                surfaceID: MediaControlPlugin.widgetID,
                actionID: "media.toggleLyrics",
                fieldValues: [:]
            ),
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        let toggledSnap = await plugin.renderIslandWidget(
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        if case let .mediaDeck(_, model) = toggledSnap.nodes.first {
            XCTAssertFalse(model.showsLyricsMode, "Island toggle should temporarily hide lyrics")
        } else {
            XCTFail("Expected mediaDeck node")
        }

        await plugin.handleSettingChanged(key: "showLyricsByDefault", value: .bool(true))
        let afterExplicitOn = await plugin.renderIslandWidget(
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        if case let .mediaDeck(_, model) = afterExplicitOn.nodes.first {
            XCTAssertTrue(model.showsLyricsMode, "Explicit Settings update must clear session-local lyrics override")
        } else {
            XCTFail("Expected mediaDeck node")
        }

        await plugin.handleSettingChanged(key: "showLyricsByDefault", value: .bool(false))
        await plugin.handleSettingChanged(key: "showLyricsByDefault", value: nil)
        let afterReset = await plugin.renderIslandWidget(
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        if case let .mediaDeck(_, model) = afterReset.nodes.first {
            XCTAssertTrue(model.showsLyricsMode, "Resetting showLyricsByDefault to nil must restore default true")
        } else {
            XCTFail("Expected mediaDeck node")
        }

        // 3. Preferred player arbitration on pushed snapshots + foreground-only network enforcement without cooldown poisoning.
        await plugin.handleSettingChanged(key: "preferredMediaPlayer", value: .string("appleMusic"))
        await provider.push(otherPlayerTrack)
        try? await Task.sleep(for: .milliseconds(80))

        let diagnostics = await plugin.diagnosticMetrics()
        XCTAssertEqual(diagnostics["preferredPlayer"], "appleMusic")
        XCTAssertEqual(diagnostics["activePlayer"], "Apple Music", "Non-preferred push must arbitrate back to preferred player")

        // Background push must send `isUserInitiated == false` (blocked by foregroundOnly), NOT poison negative cooldown.
        let enricher = QingyinOnlineMetadataEnricher()
        await enricher.configure(
            networkBroker: networkBroker,
            dataDirectory: nil,
            isMistEnabled: { false },
            onEnriched: nil
        )
        let blockedBg = await enricher.enrichNow(for: appleTrack, isUserInitiated: false)
        XCTAssertTrue(blockedBg.lyrics.isEmpty, "Background fetch must be blocked when foregroundOnly is enabled")

        let fgAfterBlock = await enricher.enrichNow(for: appleTrack, isUserInitiated: true)
        XCTAssertEqual(fgAfterBlock.lyrics.first?.text, "兰亭临帖 行书如行云流水", "Policy-blocked background fetch must not poison 15-minute cooldown for subsequent foreground fetch")

        let recorded = await networkBroker.recordedRequests
        XCTAssertTrue(recorded.contains(where: { !$0.isUserInitiated }), "Background enrichment path must mark requests as non-user-initiated")
        XCTAssertTrue(recorded.contains(where: { $0.isUserInitiated }), "Foreground enrichment path must mark requests as user-initiated")

        await plugin.deactivate()
    }

    func testQingyinFiltersSystemNotificationSoundsDuplexCallsAndTransientChimes() async throws {
        // 1. Layer 1: macOS alert/notification/speech/UI feedback daemons & paths are ignored (case-insensitive),
        //    while real Apple & third-party media apps and WebKit helpers remain allowed.
        let ignoredBundles = [
            "systemsoundserverd",
            "com.apple.systemsoundserverd",
            "com.apple.CoreSpeech",
            "corespeechd",
            "audiomxd",
            "com.apple.PowerChime",
            "com.apple.sirittsd",
            "com.apple.speech.speechsynthesisd",
            "com.apple.accessibility.heard",
            "com.apple.usernoted",
            "com.apple.notificationcenterui",
            "com.apple.finder",
            "com.apple.dock",
            "com.apple.screencaptureui",
            "com.apple.avconferenced"
        ]
        for bid in ignoredBundles {
            XCTAssertTrue(CoreAudioProcessResolver.shouldIgnore(bundleID: bid), "Expected \(bid) to be ignored")
        }

        XCTAssertTrue(
            CoreAudioProcessResolver.shouldIgnore(
                bundleID: "com.apple.unknown",
                executablePath: "/usr/sbin/systemsoundserverd"
            )
        )
        XCTAssertTrue(
            CoreAudioProcessResolver.shouldIgnore(
                bundleID: "com.apple.unknown",
                executablePath: "/usr/libexec/audiomxd"
            )
        )
        XCTAssertTrue(
            CoreAudioProcessResolver.shouldIgnore(
                bundleID: "com.apple.PowerChime",
                executablePath: "/System/Library/CoreServices/PowerChime.app/Contents/MacOS/PowerChime"
            )
        )
        XCTAssertFalse(
            CoreAudioProcessResolver.shouldIgnore(
                bundleID: "com.apple.Safari",
                executablePath: "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.GPU.xpc/Contents/MacOS/com.apple.WebKit.GPU"
            ),
            "Safari WebKit.GPU helper must NOT be ignored"
        )
        XCTAssertFalse(
            CoreAudioProcessResolver.shouldIgnore(
                bundleID: "com.apple.Music",
                executablePath: "/System/Applications/Music.app/Contents/MacOS/Music"
            )
        )

        XCTAssertTrue(CoreAudioProcessResolver.isDedicatedMediaPlayer(bundleID: "com.apple.Music"))
        XCTAssertTrue(CoreAudioProcessResolver.isDedicatedMediaPlayer(bundleID: "com.netease.163music"))
        XCTAssertTrue(CoreAudioProcessResolver.isDedicatedMediaPlayer(bundleID: "com.colliderli.iina"))
        XCTAssertFalse(CoreAudioProcessResolver.isDedicatedMediaPlayer(bundleID: "com.tencent.xinWeChat"))
        XCTAssertFalse(CoreAudioProcessResolver.isDedicatedMediaPlayer(bundleID: "com.google.Chrome"))

        // 2. Layer 2 & 3: Stability filter passes dedicated players immediately, drops short notification
        //    chimes & duplex calls, and promotes sustained browser/general-app playback once matured.
        var filter = CoreAudioPlaybackStabilityFilter(minimumSustainedDuration: 1.8)
        let netease = CoreAudioActiveSource(pid: 101, bundleID: "com.netease.163music", appName: "网易云音乐")
        let wechatChime = CoreAudioActiveSource(pid: 202, bundleID: "com.tencent.xinWeChat", appName: "微信")
        let zoomCall = CoreAudioActiveSource(
            pid: 303,
            bundleID: "us.zoom.xos",
            appName: "Zoom",
            isOutputRunning: true,
            isInputRunning: true
        )
        let chromeVideo = CoreAudioActiveSource(pid: 404, bundleID: "com.google.Chrome", appName: "Google Chrome")

        // Dedicated player passes at t = 0 with zero delay; duplex call is excluded immediately.
        let e0 = filter.evaluate(rawSources: [netease, zoomCall], at: 10.0)
        XCTAssertEqual(e0.confirmedSources, [netease])
        XCTAssertNil(e0.nextCheckDelay)

        // Short WeChat notification chime appears at t = 20.0 -> held back; disappears by t = 21.0 -> clock resets.
        let e1 = filter.evaluate(rawSources: [wechatChime], at: 20.0)
        XCTAssertTrue(e1.confirmedSources.isEmpty, "Notification chime must not trigger Island immediately")
        XCTAssertEqual(e1.nextCheckDelay ?? -1, 1.8, accuracy: 0.001)

        let e2 = filter.evaluate(rawSources: [], at: 21.0)
        XCTAssertTrue(e2.confirmedSources.isEmpty)
        XCTAssertNil(e2.nextCheckDelay)

        // Second separate chime at t = 22.0 must start a fresh timer (never accumulate across gaps).
        let e3 = filter.evaluate(rawSources: [wechatChime], at: 22.0)
        XCTAssertTrue(e3.confirmedSources.isEmpty)
        XCTAssertEqual(e3.nextCheckDelay ?? -1, 1.8, accuracy: 0.001)

        // Sustained browser video active from t = 30.0 through t = 31.8 promotes cleanly at >= 1.8s.
        let e4 = filter.evaluate(rawSources: [chromeVideo], at: 30.0)
        XCTAssertTrue(e4.confirmedSources.isEmpty)
        let e5 = filter.evaluate(rawSources: [chromeVideo], at: 31.0)
        XCTAssertTrue(e5.confirmedSources.isEmpty)
        XCTAssertEqual(e5.nextCheckDelay ?? -1, 0.8, accuracy: 0.001)
        let e6 = filter.evaluate(rawSources: [chromeVideo], at: 31.8)
        XCTAssertEqual(e6.confirmedSources, [chromeVideo])
        XCTAssertNil(e6.nextCheckDelay)

        // 3. Layer 4: MediaRemoteBridgeSnapshot filters short (< 3s) web/app sound effects and ignored daemons,
        //    while preserving real videos and short tracks in dedicated music players.
        let webPing = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: true,
            bundleIdentifier: "com.google.Chrome",
            appName: "Google Chrome",
            title: "Slack Notification",
            duration: 0.8
        )
        XCTAssertTrue(webPing.isLikelyTransientSoundEffect)
        XCTAssertFalse(webPing.hasUsableTrackMetadata)

        let daemonSnap = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: true,
            bundleIdentifier: "com.apple.systemsoundserverd",
            appName: "systemsoundserverd",
            title: "Glass",
            duration: 12.0
        )
        XCTAssertFalse(daemonSnap.hasUsableTrackMetadata)

        let dedicatedShortInterlude = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: true,
            bundleIdentifier: "com.apple.Music",
            appName: "Music",
            title: "Interlude",
            duration: 2.0
        )
        XCTAssertFalse(dedicatedShortInterlude.isLikelyTransientSoundEffect)
        XCTAssertTrue(dedicatedShortInterlude.hasUsableTrackMetadata)

        let webVideo = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: true,
            bundleIdentifier: "com.google.Chrome",
            appName: "Google Chrome",
            title: "Lo-Fi Study Beats",
            duration: 3600.0
        )
        XCTAssertFalse(webVideo.isLikelyTransientSoundEffect)
        XCTAssertTrue(webVideo.hasUsableTrackMetadata)

        // 4. End-to-end provider ignores duplex call sources, system daemons, and short browser pings.
        actor SilentMockBridge: MediaRemoteBridgeServing {
            var snapshot: MediaRemoteBridgeSnapshot?
            init(snapshot: MediaRemoteBridgeSnapshot?) { self.snapshot = snapshot }
            func setSnapshotHandler(_ handler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?) async {}
            func ensureActive() async -> Bool { true }
            func latestSnapshot(requestIfCold: Bool) async -> MediaRemoteBridgeSnapshot? { snapshot }
            func sendTransport(_ command: MediaTransportCommand) async -> Bool { false }
            func seek(toSeconds seconds: Double) async -> Bool { false }
            func scheduleIdleTeardown(afterSeconds: TimeInterval) async {}
            func cancelIdleTeardown() async {}
            func stop() async {}
        }

        let pingProvider = SystemMediaControlProvider(
            mediaRemoteBridge: SilentMockBridge(snapshot: webPing),
            runningBundleChecker: { $0 == "com.google.Chrome" },
            activeCoreSourcesProvider: {
                [
                    CoreAudioActiveSource(pid: 99, bundleID: "systemsoundserverd", appName: "systemsoundserverd"),
                    zoomCall
                ]
            }
        )
        let resolved = await pingProvider.currentSnapshot(preferredPlayer: nil)
        XCTAssertEqual(resolved.state, .idle, "System alert daemons, duplex calls, and <3s web pings must keep Island idle")
    }

    func testMediaRemoteBridgeSanitizedEnvironmentStripsPerlAndDyldInjectionVars() {
        let hostileEnv: [String: String] = [
            "HOME": "/Users/fixture",
            "TMPDIR": "/var/folders/fixture",
            "USER": "fixture",
            "LANG": "en_US.UTF-8",
            "PATH": "/tmp/attacker:/usr/bin:/bin",
            "PERL5OPT": "-Mstrict -e 'system(\"id\")'",
            "PERL5LIB": "/tmp/evil-perl",
            "PERLLIB": "/tmp/evil-perl-legacy",
            "PERL5DB": "BEGIN { system('id') }",
            "DYLD_INSERT_LIBRARIES": "/tmp/evil.dylib",
            "DYLD_LIBRARY_PATH": "/tmp/evil-libs",
            "AWS_SECRET_ACCESS_KEY": "do-not-leak"
        ]

        let sanitized = MediaRemoteBridgeClient.sanitizedChildEnvironment(from: hostileEnv)
        XCTAssertEqual(sanitized["HOME"], "/Users/fixture")
        XCTAssertEqual(sanitized["TMPDIR"], "/var/folders/fixture")
        XCTAssertEqual(sanitized["USER"], "fixture")
        XCTAssertEqual(sanitized["LANG"], "en_US.UTF-8")
        XCTAssertEqual(sanitized["PATH"], "/usr/bin:/bin")
        XCTAssertEqual(sanitized["WP_MR_ACTION"], "stream")
        XCTAssertNil(sanitized["PERL5OPT"])
        XCTAssertNil(sanitized["PERL5LIB"])
        XCTAssertNil(sanitized["PERLLIB"])
        XCTAssertNil(sanitized["PERL5DB"])
        XCTAssertNil(sanitized["DYLD_INSERT_LIBRARIES"])
        XCTAssertNil(sanitized["DYLD_LIBRARY_PATH"])
        XCTAssertNil(sanitized["AWS_SECRET_ACCESS_KEY"])
    }

    func testNetEaseCoreAudioActivePreservesMediaRemoteTrackMetadataWhenPlaybackRateLags() async {
        actor LaggingRateMockBridge: MediaRemoteBridgeServing {
            var snapshot: MediaRemoteBridgeSnapshot?
            var invalidateCount = 0
            var refreshCount = 0
            init(snapshot: MediaRemoteBridgeSnapshot?) { self.snapshot = snapshot }
            func setSnapshotHandler(_ handler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?) async {}
            func ensureActive() async -> Bool { true }
            func latestSnapshot(requestIfCold: Bool) async -> MediaRemoteBridgeSnapshot? { snapshot }
            func sendTransport(_ command: MediaTransportCommand) async -> Bool { false }
            func seek(toSeconds seconds: Double) async -> Bool { false }
            func scheduleIdleTeardown(afterSeconds: TimeInterval) async {}
            func cancelIdleTeardown() async {}
            func stop() async {}
            func invalidateCachedSnapshot(forBundleIdentifier bundleIdentifier: String) async {
                invalidateCount += 1
            }
            func requestSnapshotRefresh() async {
                refreshCount += 1
            }
            func counts() -> (invalidates: Int, refreshes: Int) {
                (invalidateCount, refreshCount)
            }
        }

        let laggingNetEase = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: false,
            bundleIdentifier: "com.netease.163music",
            appName: "网易云音乐",
            title: "遇见",
            artist: "孙燕姿",
            album: "The Moment",
            duration: 209.8,
            elapsedTime: 42.0,
            playbackRate: 0.0
        )
        let bridge = LaggingRateMockBridge(snapshot: laggingNetEase)
        let provider = SystemMediaControlProvider(
            mediaRemoteBridge: bridge,
            runningBundleChecker: { $0 == "com.netease.163music" },
            activeCoreSourcesProvider: {
                [CoreAudioActiveSource(pid: 888, bundleID: "com.netease.163music", appName: "网易云音乐")]
            }
        )

        let resolved = await provider.currentSnapshot(preferredPlayer: nil)
        XCTAssertEqual(resolved.state, .playing, "Active CoreAudio + MediaRemote track metadata must stay .playing")
        XCTAssertEqual(resolved.trackTitle, "遇见", "Must preserve real track title instead of falling back to app name")
        XCTAssertEqual(resolved.artist, "孙燕姿")
        XCTAssertEqual(resolved.duration ?? 0, 209.8, accuracy: 0.1)

        // A transient empty MediaRemote event while CoreAudio still streams NetEase must not downgrade cached metadata.
        let transientEmpty = MediaRemoteBridgeSnapshot(
            hasInfo: false,
            isPlaying: false,
            bundleIdentifier: "com.netease.163music",
            appName: "网易云音乐",
            title: ""
        )
        await provider.handleMediaRemoteSnapshot(transientEmpty)
        let countsAfterEmpty = await bridge.counts()
        XCTAssertEqual(countsAfterEmpty.invalidates, 0, "Transient empty MR gap during active CoreAudio must not invalidate rich metadata")
        XCTAssertEqual(countsAfterEmpty.refreshes, 0, "Invalidation path must never trigger a feedback-loop refresh")
    }

    func testMediaPlaybackSnapshotSemanticEquivalenceDeduplicatesTimestampDrift() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let t1 = t0.addingTimeInterval(0.4)
        let base = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .playing,
            trackTitle: "遇见",
            artist: "孙燕姿",
            album: "The Moment",
            automationState: .authorized,
            sourceBundleID: "com.netease.163music",
            sourceAppName: "网易云音乐",
            duration: 209.8,
            position: 42.0,
            positionCapturedAt: t0,
            supportsSeek: true
        )
        let refreshedSame = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .playing,
            trackTitle: "遇见",
            artist: "孙燕姿",
            album: "The Moment",
            automationState: .authorized,
            sourceBundleID: "com.netease.163music",
            sourceAppName: "网易云音乐",
            duration: 209.8,
            position: 42.4,
            positionCapturedAt: t1,
            supportsSeek: true
        )
        XCTAssertTrue(base.isSemanticallyEquivalent(to: refreshedSame))

        let seeked = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .playing,
            trackTitle: "遇见",
            artist: "孙燕姿",
            album: "The Moment",
            automationState: .authorized,
            sourceBundleID: "com.netease.163music",
            sourceAppName: "网易云音乐",
            duration: 209.8,
            position: 95.0,
            positionCapturedAt: t1,
            supportsSeek: true
        )
        XCTAssertFalse(base.isSemanticallyEquivalent(to: seeked))

        let paused = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .paused,
            trackTitle: "遇见",
            artist: "孙燕姿",
            album: "The Moment",
            automationState: .authorized,
            sourceBundleID: "com.netease.163music",
            sourceAppName: "网易云音乐",
            duration: 209.8,
            position: 42.4,
            positionCapturedAt: t1,
            supportsSeek: true
        )
        XCTAssertFalse(base.isSemanticallyEquivalent(to: paused))
    }

    func testMediaControlPluginOnlineLyricsActionOpensNetworkSettingsAndReflectsAuthorization() async {
        final class FlagBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            func mark() {
                lock.lock()
                value = true
                lock.unlock()
            }
            var isMarked: Bool {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
        }

        actor StaticSnapshotMediaProvider: MediaControlProviding {
            let snapshot: MediaPlaybackSnapshot
            init(snapshot: MediaPlaybackSnapshot) { self.snapshot = snapshot }
            func startObserving(onChange: @escaping @Sendable (MediaPlaybackSnapshot) -> Void) async {}
            func stopObserving() async {}
            func passiveAutomationState(preferredPlayer: MediaPlayerTarget?) async -> MediaAutomationPermissionState { .authorized }
            func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot { snapshot }
            func perform(_ command: MediaTransportCommand, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot { snapshot }
            func openPlayer(_ preferredPlayer: MediaPlayerTarget?) async {}
        }

        let openedNetworkSettings = FlagBox()
        let snapshot = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .playing,
            trackTitle: "遇见",
            artist: "孙燕姿",
            sourceBundleID: "com.netease.163music",
            sourceAppName: "网易云音乐",
            duration: 209.8,
            position: 42.0,
            positionCapturedAt: Date(),
            supportsSeek: true
        )
        let provider = StaticSnapshotMediaProvider(snapshot: snapshot)
        let plugin = MediaControlPlugin(
            provider: provider,
            hostActions: MediaControlPluginHostActions(
                isMistEnabled: { false },
                localize: { $0 },
                openNetworkSettings: { openedNetworkSettings.mark() }
            )
        )

        let viewSnapshot = await plugin.renderIslandWidget(
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .mediaDeck(_, let model) = viewSnapshot.nodes.first else {
            return XCTFail("Expected mediaDeck declarative node")
        }
        XCTAssertFalse(model.onlineLyricsAuthorized, "Without authorized lrclib.net broker, onlineLyricsAuthorized must be false")
        XCTAssertEqual(model.openNetworkSettingsActionID, "media.openNetworkSettings")

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: MediaControlPlugin.pluginID,
                surfaceID: MediaControlPlugin.widgetID,
                actionID: model.openNetworkSettingsActionID,
                fieldValues: [:]
            ),
            widgetID: MediaControlPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        XCTAssertTrue(openedNetworkSettings.isMarked, "Firing media.openNetworkSettings must invoke hostActions.openNetworkSettings")
    }

    @MainActor
    func testQingyinLyricSyncClockAccuracyAndAdaptiveMultiLineWindows() async throws {
        // 1. LRC negative offset delays timestamps while positive offset shifts them earlier per LRC spec.
        let delayed = MediaLyricsEngine.parse("[offset:-500]\n[00:10.00]迟半拍入镜\n")
        XCTAssertEqual(delayed.first?.time ?? -1, 10.5, accuracy: 0.01)

        // 2. MediaRemoteBridgeSnapshot.liveElapsedSeconds(assumingPlaying: true) extrapolates smoothly
        //    instead of rewinding back to stale track-start elapsedTime when CoreAudio overrides playback.
        let anchorEpoch: Double = 1_797_753_000.0
        let sampleNow = Date(timeIntervalSince1970: anchorEpoch + 120.0)
        let flappedMR = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: false,
            bundleIdentifier: "com.netease.163music",
            appName: "网易云音乐",
            title: "后来",
            artist: "刘若英",
            album: "我等你",
            duration: 341.0,
            elapsedTime: 0.1,
            playbackRate: 0.0,
            timestampEpoch: anchorEpoch,
            emittedAtEpoch: anchorEpoch + 120.0
        )
        XCTAssertEqual(flappedMR.liveElapsedSeconds(at: sampleNow, assumingPlaying: false) ?? -1, 0.1, accuracy: 0.01)
        XCTAssertEqual(
            flappedMR.liveElapsedSeconds(at: sampleNow, assumingPlaying: true) ?? -1,
            120.1,
            accuracy: 0.05,
            "CoreAudio active override must extrapolate instead of snapping lyric clock back to 0:00"
        )

        // 3. Semantic equivalence rejects >= 0.35s clock resyncs while suppressing tiny sub-0.35s jitter.
        let baseDate = Date(timeIntervalSince1970: 1_797_754_000)
        let snapA = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .playing,
            trackTitle: "后来",
            artist: "刘若英",
            duration: 341,
            position: 60.0,
            positionCapturedAt: baseDate
        )
        let snapMinorJitter = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .playing,
            trackTitle: "后来",
            artist: "刘若英",
            duration: 341,
            position: 61.10,
            positionCapturedAt: baseDate.addingTimeInterval(1.0)
        )
        let snapRealResync = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .playing,
            trackTitle: "后来",
            artist: "刘若英",
            duration: 341,
            position: 61.80,
            positionCapturedAt: baseDate.addingTimeInterval(1.0)
        )
        XCTAssertTrue(snapA.isSemanticallyEquivalent(to: snapMinorJitter), "0.10s jitter must stay deduplicated")
        XCTAssertFalse(snapA.isSemanticallyEquivalent(to: snapRealResync), "0.80s clock correction must propagate to lyrics")

        // 4. Adaptive multi-line lyric window scales with vertical space and shifts unused edge slots cleanly.
        let eightTimedLines = (0..<8).map { idx in
            JadeMediaDeckLyricEntry(time: Double(idx * 10), text: "第\(idx + 1)句歌词")
        }
        let counts1x1 = JadeObsidianMediaDeckView.recommendedLineWindowCounts(
            availableHeight: 80,
            lineStride: 19,
            maxBefore: 1,
            maxAfter: 2
        )
        XCTAssertEqual(counts1x1.before, 1)
        XCTAssertEqual(counts1x1.after, 2)

        let counts2x1 = JadeObsidianMediaDeckView.recommendedLineWindowCounts(
            availableHeight: 52,
            lineStride: 15.5,
            maxBefore: 1,
            maxAfter: 2
        )
        XCTAssertEqual(counts2x1.before, 1)
        XCTAssertEqual(counts2x1.after, 1)

        let counts2x2 = JadeObsidianMediaDeckView.recommendedLineWindowCounts(
            availableHeight: 185,
            lineStride: 23.5,
            maxBefore: 3,
            maxAfter: 3
        )
        XCTAssertEqual(counts2x2.before, 3)
        XCTAssertEqual(counts2x2.after, 3)

        // At track start (pos = 2s -> activeIndex 0), 7-line window shifts surplus slots forward to show lines 1..7.
        let startWindow = JadeObsidianMediaDeckView.resolvedLyricLines(
            entries: eightTimedLines,
            fallbackTriplet: (nil, nil, nil),
            position: 2.0,
            duration: 100.0,
            beforeCount: 3,
            afterCount: 3
        )
        XCTAssertEqual(startWindow.count, 7)
        XCTAssertEqual(startWindow.first?.distance, 0)
        XCTAssertEqual(startWindow.last?.text, "第7句歌词")

        // Mid-track (pos = 40.0s -> activeIndex 4) centers active line with 3 previous and 3 upcoming lines.
        let midWindow = JadeObsidianMediaDeckView.resolvedLyricLines(
            entries: eightTimedLines,
            fallbackTriplet: (nil, nil, nil),
            position: 40.0,
            duration: 100.0,
            beforeCount: 3,
            afterCount: 3
        )
        XCTAssertEqual(midWindow.count, 7)
        XCTAssertEqual(midWindow.first(where: { $0.distance == 0 })?.text, "第5句歌词")
        XCTAssertEqual(midWindow.filter { $0.distance < 0 }.count, 3)
        XCTAssertEqual(midWindow.filter { $0.distance > 0 }.count, 3)

        // Plain untimed lyrics advance proportionally with duration instead of freezing on line 0 forever.
        let plainLines = (0..<10).map { JadeMediaDeckLyricEntry(time: nil, text: "纯文本第\($0 + 1)行") }
        let plainMid = JadeObsidianMediaDeckView.resolvedLyricLines(
            entries: plainLines,
            fallbackTriplet: (nil, nil, nil),
            position: 100.0,
            duration: 200.0,
            beforeCount: 2,
            afterCount: 2
        )
        XCTAssertEqual(plainMid.count, 5)
        XCTAssertEqual(plainMid.first(where: { $0.distance == 0 })?.text, "纯文本第6行")
        let enginePlain = MediaLyricsEngine.lyricWindow(in: plainLines, at: 100.0, duration: 200.0, beforeCount: 2, afterCount: 2)
        XCTAssertEqual(enginePlain.currentLine, "纯文本第6行")
        XCTAssertEqual(enginePlain.previousLines.count, 2)
        XCTAssertEqual(enginePlain.nextLines.count, 2)
    }

    func testQingyinLRCLIBPrefersDurationMatchedSyncedLyricsOverPlainOrWrongDurationGet() async throws {
        actor LRCLIBStubBroker: PluginNetworkBroker {
            var requestedPaths: [String] = []
            func isNetworkEnabled() async -> Bool { true }
            func approvedHosts() async -> Set<String> { [QingyinOnlineNetworkPolicy.lrclibHost] }
            func send(_ request: PluginHTTPRequest) async throws -> PluginHTTPResponse {
                requestedPaths.append(request.url.path)
                if request.url.path == "/api/get" {
                    // Exact endpoint returns plain-only lyrics (no timestamps)
                    let body = """
                    {"trackName":"海阔天空","artistName":"Beyond","duration":239,"plainLyrics":"今天我 寒夜里看雪飘过\\n怀着冷却了的心窝漂远方"}
                    """
                    return PluginHTTPResponse(
                        statusCode: 200,
                        headers: [:],
                        body: Data(body.utf8),
                        finalHost: QingyinOnlineNetworkPolicy.lrclibHost,
                        durationMs: 12
                    )
                }
                // Search returns a wrong-duration synced cut (239s) AND the true studio cut (326s)
                let searchBody = """
                [
                  {"trackName":"海阔天空","artistName":"Beyond","duration":239,"syncedLyrics":"[00:10.00]短版错位歌词"},
                  {"trackName":"海阔天空","artistName":"Beyond","duration":326,"syncedLyrics":"[00:19.00]今天我 寒夜里看雪飘过\\n[00:25.00]怀着冷却了的心窝漂远方"}
                ]
                """
                return PluginHTTPResponse(
                    statusCode: 200,
                    headers: [:],
                    body: Data(searchBody.utf8),
                    finalHost: QingyinOnlineNetworkPolicy.lrclibHost,
                    durationMs: 12
                )
            }
        }

        let broker = LRCLIBStubBroker()
        let enricher = QingyinOnlineMetadataEnricher()
        await enricher.configure(
            networkBroker: broker,
            dataDirectory: nil,
            isMistEnabled: { false },
            onEnriched: nil
        )
        let snap = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .playing,
            trackTitle: "海阔天空",
            artist: "Beyond",
            duration: 326.0,
            position: 20.0,
            positionCapturedAt: Date(),
            artworkBase64: "already-has-art",
            isAppIconFallback: false
        )
        let enriched = await enricher.enrichNow(for: snap, isUserInitiated: true)
        let paths = await broker.requestedPaths
        XCTAssertTrue(paths.contains("/api/get"))
        XCTAssertTrue(paths.contains("/api/search"), "Plain-only /api/get must fall through to /api/search for synced lyrics")
        XCTAssertEqual(enriched.lyrics.first?.text, "今天我 寒夜里看雪飘过")
        XCTAssertEqual(enriched.lyrics.first?.time ?? -1, 19.0, accuracy: 0.01)

        // Mismatched duration snapshot (e.g. a 210s live cut) must not reuse 326s cached timed lyrics.
        let differentCut = MediaPlaybackSnapshot(
            player: .neteaseMusic,
            state: .playing,
            trackTitle: "海阔天空",
            artist: "Beyond",
            duration: 210.0,
            position: 20.0,
            positionCapturedAt: Date(),
            artworkBase64: "already-has-art",
            isAppIconFallback: false
        )
        let mergedMismatch = await enricher.applyCachedEnrichment(to: differentCut)
        XCTAssertTrue(mergedMismatch.lyrics.isEmpty, "Timed cached lyrics off by >15s must not be applied to a different cut")
    }
}
