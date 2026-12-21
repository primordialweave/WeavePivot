import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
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
    func testCodeFileUsesBambooAndFallbackFolioSpineStaysAtLeadingEdge() throws {
        let source = WeaveAsset(
            kind: .file, scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/Fixture/sync.ts"),
            contentFingerprint: "source-bamboo-ts"
        )
        let document = WeaveAsset(
            kind: .file, scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/Fixture/x.txt"),
            contentFingerprint: "folio-short-fallback-title"
        )
        let fileForm = WeftArtifactForm.threadBoundFolio(isDirectory: false)
        XCTAssertEqual(WeftArtifactClassifier.classify(source), .bambooCodeSlip(languageTag: "TS"))
        XCTAssertEqual(JadeInspectorArtifactPreviewCard.resolvedForm(for: source, hasThumbnail: false), .bambooCodeSlip(languageTag: "TS"))
        XCTAssertEqual(WeftArtifactClassifier.classify(source, isDirectoryOverride: true), .threadBoundFolio(isDirectory: true))
        XCTAssertEqual(WeftArtifactClassifier.classify(document), fileForm)

        func verifySpine(_ image: CGImage, label: String) throws {
            let bitmap = NSBitmapImageRep(cgImage: image)
            let edgeColors = try (12..<(bitmap.pixelsHigh - 12)).map { row in
                try XCTUnwrap(bitmap.colorAt(x: 5, y: row)?.usingColorSpace(.deviceRGB)).greenComponent
            }
            let darkest = try XCTUnwrap(edgeColors.min())
            let brightest = try XCTUnwrap(edgeColors.max())
            XCTAssertGreaterThan(brightest - darkest, 0.26, "\(label) should have stitches at the leading edge")
        }

        func card(_ asset: WeaveAsset, form: WeftArtifactForm, theme: ColorScheme) -> some View {
            WeftArtifactBodyView(
                asset: asset, form: form, contentSize: CGSize(width: 148, height: 102),
                thumbnail: nil, isMasked: false, isSelected: false, isHovering: false,
                reduceTransparency: false
            )
            .environment(\.colorScheme, theme)
        }

        for theme in [ColorScheme.light, .dark] {
            let folio = try XCTUnwrap(ImageRenderer(content: card(document, form: fileForm, theme: theme)).cgImage)
            try verifySpine(folio, label: "Hanging folio \(theme)")

            let inspector = JadeInspectorArtifactPreviewCard(asset: document, height: 160, thumbnail: nil, isMasked: false)
                .frame(width: 260)
                .environment(\.colorScheme, theme)
            let inspectorImage = try XCTUnwrap(ImageRenderer(content: inspector).cgImage)
            try verifySpine(inspectorImage, label: "Inspector folio \(theme)")

            if let output = ProcessInfo.processInfo.environment["WEFT_SOURCE_PROOF_DIR"] {
                let directory = URL(fileURLWithPath: output, isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let bamboo = try XCTUnwrap(ImageRenderer(
                    content: card(source, form: .bambooCodeSlip(languageTag: "TS"), theme: theme)
                ).cgImage)
                let samples = [("folio-card", folio), ("folio-inspector", inspectorImage), ("bamboo-card", bamboo)]
                for (name, image) in samples {
                    let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                    try png.write(to: directory.appendingPathComponent("\(name)-\(theme).png"), options: .atomic)
                }
            }
        }
    }

    @MainActor
    func testArtifactPrimitivesSyntaxHighlightingLotusSaucerAndObsidianPlaque() throws {
        // 1. Media classification preserves .ts as code while promoting video/audio to dedicated forms.
        let videoAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/trailer.mov"),
            contentFingerprint: "prim-video"
        )
        let audioAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/chime.wav"),
            contentFingerprint: "prim-audio"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(videoAsset, isDirectoryOverride: false), .filmReelFrame(extensionLabel: "MOV"))
        XCTAssertEqual(WeftArtifactClassifier.classify(audioAsset, isDirectoryOverride: false), .acousticJadeDisc(extensionLabel: "WAV"))

        // 2. Pure-Swift syntax highlighter preserves text fidelity and splits into styled runs.
        let sampleCode = """
        // Song porcelain glaze
        struct JadeArtifact {
            let count = 42
            let title = "青玉"
        }
        """
        for theme in [WeftArtifactSurfaceTheme.celadonLight, .celadonDark, .obsidianGold] {
            let highlighted = WeftCodeSyntaxHighlighter.highlight(sampleCode, languageTag: "SWIFT", theme: theme)
            XCTAssertEqual(String(highlighted.characters), sampleCode)
            XCTAssertGreaterThan(highlighted.runs.count, 4, "Expected lexical runs for \(theme)")
        }

        // 3. Sculpted Song geometry shapes produce valid non-empty bounds.
        let saucerRect = CGRect(x: 0, y: 0, width: 108, height: 108)
        let saucerPath = WeftLotusSaucerShape().path(in: saucerRect)
        XCTAssertFalse(saucerPath.isEmpty)
        XCTAssertGreaterThan(saucerPath.boundingRect.width, 90)

        let sealPath = WeftOctagonalSealShape().path(in: CGRect(x: 0, y: 0, width: 38, height: 38))
        XCTAssertFalse(sealPath.isEmpty)
        XCTAssertGreaterThan(sealPath.boundingRect.width, 30)

        // 4. JadeAssetTitlePlaque renders cleanly under both Celadon and Obsidian Gold palettes.
        for palette in [JadeSurfacePalette.celadon, .obsidianGold] {
            let plaque = JadeAssetTitlePlaque(title: "青瓷丹青碟", size: .compact)
                .padding(8)
                .environment(\.colorScheme, palette == .obsidianGold ? .dark : .light)
                .environment(\.jadeSurfacePalette, palette)
            let renderer = ImageRenderer(content: plaque)
            renderer.scale = 2.0
            XCTAssertNotNil(renderer.cgImage, "Failed to render JadeAssetTitlePlaque for palette \(palette)")
        }
    }

    @MainActor
    func testInspectorArtifactPreviewCardAllEightFormsDualThemeAndMistShield() throws {
        _ = NSApplication.shared

        // 1. Verify external image files with a loaded thumbnail promote to Song Hanging Scroll while
        // non-image files, missing files, and archives keep their folio / casket forms.
        let externalPhotoFile = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/mountain-scroll.png"),
            contentFingerprint: "desk-ext-img-1"
        )
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: externalPhotoFile, hasThumbnail: true),
            .scrollPainting(isScreenshot: false)
        )
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: externalPhotoFile, hasThumbnail: false, isDirectoryOverride: false),
            .threadBoundFolio(isDirectory: false)
        )

        var missingPhotoFile = externalPhotoFile
        missingPhotoFile.sourceAvailability = .missingExternalFile
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: missingPhotoFile, hasThumbnail: true, isDirectoryOverride: false),
            .threadBoundFolio(isDirectory: false)
        )

        let pdfFile = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/Architecture-Spec.pdf"),
            contentFingerprint: "desk-ext-pdf-1"
        )
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: pdfFile, hasThumbnail: true, isDirectoryOverride: false),
            .threadBoundFolio(isDirectory: false)
        )

        let zipArchive = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-v0.2.zip"),
            contentFingerprint: "desk-ext-zip-1"
        )
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: zipArchive, hasThumbnail: true, isDirectoryOverride: false),
            .sealedArchiveCasket(extensionLabel: "ZIP")
        )

        let multiFilePhotoBundle = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/mountain-scroll.png"),
            contentFingerprint: "desk-ext-bundle-3",
            bundledFilePaths: [
                "/tmp/mountain-scroll.png",
                "/tmp/Architecture-Spec.pdf",
                "/tmp/WeavePivot-v0.2.zip"
            ]
        )
        XCTAssertEqual(
            JadeInspectorArtifactPreviewCard.resolvedForm(for: multiFilePhotoBundle, hasThumbnail: true, isDirectoryOverride: false),
            .folioSlipcase(fileCount: 3)
        )

        // 2. Build realistic specimens across all sculpted forms and verify rendering across Light, Dark, Opaque, and Mist Shield.
        let tempFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("WeavePivot-Inspector-Folder-\(UUID().uuidString.prefix(6))", isDirectory: true)
        try FileManager.default.createDirectory(at: tempFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempFolder) }

        let landscapeThumb: NSImage = {
            let img = NSImage(size: NSSize(width: 260, height: 150))
            img.lockFocus()
            NSGradient(
                starting: NSColor(calibratedRed: 0.85, green: 0.94, blue: 0.90, alpha: 1),
                ending: NSColor(calibratedRed: 0.48, green: 0.76, blue: 0.66, alpha: 1)
            )?.draw(in: NSRect(x: 0, y: 0, width: 260, height: 150), angle: -90)
            let hill = NSBezierPath()
            hill.move(to: NSPoint(x: 0, y: 0))
            hill.line(to: NSPoint(x: 0, y: 58))
            hill.curve(to: NSPoint(x: 260, y: 52), controlPoint1: NSPoint(x: 84, y: 98), controlPoint2: NSPoint(x: 176, y: 24))
            hill.line(to: NSPoint(x: 260, y: 0))
            hill.close()
            NSColor(calibratedRed: 0.14, green: 0.42, blue: 0.34, alpha: 0.86).setFill()
            hill.fill()
            img.unlockFocus()
            return img
        }()

        let captureThumb: NSImage = {
            let img = NSImage(size: NSSize(width: 260, height: 150))
            img.lockFocus()
            NSColor(calibratedRed: 0.08, green: 0.14, blue: 0.13, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 260, height: 150).fill()
            NSColor(calibratedRed: 0.16, green: 0.30, blue: 0.26, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 16, y: 18, width: 228, height: 114), xRadius: 10, yRadius: 10).fill()
            NSColor(calibratedRed: 0.28, green: 0.78, blue: 0.60, alpha: 0.92).setFill()
            NSBezierPath(roundedRect: NSRect(x: 32, y: 88, width: 88, height: 22), xRadius: 6, yRadius: 6).fill()
            NSColor.white.withAlphaComponent(0.75).setFill()
            NSBezierPath(roundedRect: NSRect(x: 32, y: 56, width: 164, height: 12), xRadius: 4, yRadius: 4).fill()
            NSBezierPath(roundedRect: NSRect(x: 32, y: 34, width: 124, height: 10), xRadius: 4, yRadius: 4).fill()
            img.unlockFocus()
            return img
        }()

        let pdfThumb: NSImage = {
            let img = NSImage(size: NSSize(width: 210, height: 260))
            img.lockFocus()
            NSColor(calibratedRed: 0.99, green: 0.985, blue: 0.965, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 210, height: 260).fill()
            NSColor(calibratedRed: 0.14, green: 0.46, blue: 0.38, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 20, y: 212, width: 170, height: 24), xRadius: 5, yRadius: 5).fill()
            NSColor(calibratedRed: 0.30, green: 0.36, blue: 0.34, alpha: 0.72).setFill()
            for row in 0..<6 {
                let w: CGFloat = row == 5 ? 105 : 164
                NSBezierPath(roundedRect: NSRect(x: 22, y: CGFloat(182 - row * 24), width: w, height: 9), xRadius: 3, yRadius: 3).fill()
            }
            img.unlockFocus()
            return img
        }()

        let sampleBundleThumbs: [String: NSImage] = [
            "/tmp/mountain-scroll.png": landscapeThumb,
            "/tmp/Architecture-Spec.pdf": pdfThumb
        ]

        let samples: [(WeaveAsset, NSImage?)] = [
            (
                WeaveAsset(
                    kind: .image,
                    scopes: [.deskResident],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "insp-scroll-photo",
                    sourceBundleID: "com.apple.Preview"
                ),
                landscapeThumb
            ),
            (
                WeaveAsset(
                    kind: .image,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "capture-png:insp-demo",
                    sourceBundleID: "com.willxue.pw.weavepivot"
                ),
                captureThumb
            ),
            (
                WeaveAsset(
                    kind: .text,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "rtf"),
                    plainText: "青玉流光·宋版摘录\n温润青玉与液态玻璃相融，织台与剪贴板右侧预览同步呈现八雅器物。",
                    contentFingerprint: "insp-xuan-rich"
                ),
                nil
            ),
            (
                WeaveAsset(
                    kind: .text,
                    scopes: [.clipboardHistory],
                    payloadLocation: .inlineText("struct JadeCard: View {\n    func body() -> some View {\n        return JadeInspectorArtifactPreviewCard(...)\n    }\n}"),
                    contentFingerprint: "insp-bamboo-code"
                ),
                nil
            ),
            (
                WeaveAsset(
                    kind: .text,
                    scopes: [.clipboardHistory],
                    payloadLocation: .inlineText("#2D9E75"),
                    contentFingerprint: "insp-pigment-hex"
                ),
                nil
            ),
            (
                WeaveAsset(
                    kind: .link,
                    scopes: [.clipboardHistory],
                    payloadLocation: .inlineText("https://developer.apple.com/design/human-interface-guidelines"),
                    contentFingerprint: "insp-link-plaque"
                ),
                nil
            ),
            (
                WeaveAsset(
                    kind: .file,
                    scopes: [.deskResident],
                    payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: tempFolder.path),
                    contentFingerprint: "insp-folder-folio"
                ),
                nil
            ),
            (
                multiFilePhotoBundle,
                nil
            ),
            (
                zipArchive,
                nil
            ),
            (
                WeaveAsset(
                    kind: .file,
                    scopes: [.deskResident],
                    payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-Showcase.mov"),
                    contentFingerprint: "insp-video-reel"
                ),
                landscapeThumb
            ),
            (
                WeaveAsset(
                    kind: .file,
                    scopes: [.deskResident],
                    payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/Celadon-Chime.mp3"),
                    contentFingerprint: "insp-audio-disc"
                ),
                nil
            )
        ]

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            for opaque in [false, true] {
                for masked in [false, true] {
                    for (asset, thumb) in samples {
                        let card = JadeInspectorArtifactPreviewCard(
                            asset: asset,
                            height: 172,
                            thumbnail: masked ? nil : thumb,
                            bundleThumbnails: (masked || !asset.isMultiFileBundle) ? [:] : sampleBundleThumbs,
                            isMasked: masked,
                            missingSourceBadgeText: "源文件已移动",
                            relocateActionTitle: "重新定位",
                            onRelocate: {},
                            onOpenURL: { _ in }
                        )
                        .frame(width: 296)
                        .padding(10)
                        .environment(\.colorScheme, scheme)
                        .environment(\.jadeForceOpaqueFallback, opaque)

                        let rendered = renderInteractivePillCGImage(card)
                        XCTAssertNotNil(
                            rendered,
                            "Inspector card failed render for \(asset.contentFingerprint) scheme=\(scheme) opaque=\(opaque) masked=\(masked)"
                        )
                    }
                }
            }
        }

        // 3. Also verify missing-external-file recovery card, focused sub-file preview, and sub-file list render cleanly.
        let missingCard = JadeInspectorArtifactPreviewCard(
            asset: missingPhotoFile,
            height: 158,
            thumbnail: nil,
            isMasked: false,
            missingSourceBadgeText: "Missing source",
            relocateActionTitle: "Relocate",
            onRelocate: {}
        )
        .frame(width: 296)
        .padding(8)
        .environment(\.colorScheme, .dark)
        XCTAssertNotNil(renderInteractivePillCGImage(missingCard))

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let focusedInspector = VStack(spacing: 10) {
                JadeInspectorArtifactPreviewCard(
                    asset: multiFilePhotoBundle,
                    height: 158,
                    thumbnail: nil,
                    bundleThumbnails: sampleBundleThumbs,
                    focusedBundlePath: "/tmp/Architecture-Spec.pdf",
                    isMasked: false,
                    onClearFocusedBundlePath: {},
                    onQuickLookBundlePath: { _ in }
                )
                JadeBundleFileListView(
                    paths: multiFilePhotoBundle.allExternalFilePaths,
                    thumbnails: sampleBundleThumbs,
                    focusedPath: "/tmp/Architecture-Spec.pdf",
                    moreOverflowText: { "+\($0)" },
                    quickLookTitle: "Quick Look",
                    onToggleFocus: { _ in },
                    onQuickLookIndex: { _ in }
                )
            }
            .frame(width: 296)
            .padding(12)
            .jadeSurface(.shell, radius: 20)
            .environment(\.colorScheme, scheme)
            XCTAssertNotNil(renderInteractivePillCGImage(focusedInspector))

            let weftRealPreviewSlipcase = WeftArtifactBodyView(
                asset: multiFilePhotoBundle,
                form: .folioSlipcase(fileCount: 3),
                contentSize: CGSize(width: 148, height: 102),
                thumbnail: nil,
                bundleThumbnails: sampleBundleThumbs,
                isMasked: false,
                isSelected: false,
                isHovering: false,
                reduceTransparency: false
            )
            .padding(10)
            .environment(\.colorScheme, scheme)
            XCTAssertNotNil(ImageRenderer(content: weftRealPreviewSlipcase).cgImage)
        }

        // 4. Optional high-res visual QA sheet output when TEST_RUNNER_INSPECTOR_ARTIFACT_PROOF_DIR is set.
        if let proofDir = ProcessInfo.processInfo.environment["INSPECTOR_ARTIFACT_PROOF_DIR"], !proofDir.isEmpty {
            let folder = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (scheme, tag) in [(ColorScheme.light, "light"), (ColorScheme.dark, "dark")] {
                let sheet = VStack(spacing: 16) {
                    ForEach([false, true], id: \.self) { masked in
                        VStack(spacing: 12) {
                            ForEach([0..<3, 3..<6, 6..<samples.count], id: \.lowerBound) { rowRange in
                                HStack(spacing: 14) {
                                    ForEach(rowRange, id: \.self) { idx in
                                        let (asset, thumb) = samples[idx]
                                        JadeInspectorArtifactPreviewCard(
                                            asset: asset,
                                            height: 158,
                                            thumbnail: masked ? nil : thumb,
                                            bundleThumbnails: (masked || !asset.isMultiFileBundle) ? [:] : sampleBundleThumbs,
                                            isMasked: masked,
                                            onOpenURL: { _ in }
                                        )
                                        .frame(width: 296)
                                        .padding(12)
                                        .jadeSurface(.shell, radius: 20)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(20)
                .background(JadeWallpaper(backdropOverride: .landscape))
                .environment(\.colorScheme, scheme)

                let hosting = NSHostingView(rootView: sheet)
                hosting.appearance = scheme == .dark ? NSAppearance(named: .darkAqua) : NSAppearance(named: .aqua)
                let fitting = hosting.fittingSize
                hosting.frame = CGRect(origin: .zero, size: fitting)
                hosting.layoutSubtreeIfNeeded()
                if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                    hosting.cacheDisplay(in: hosting.bounds, to: rep)
                    if let png = rep.representation(using: .png, properties: [:]) {
                        try png.write(to: folder.appendingPathComponent("inspector-8-artifacts-\(tag).png"), options: .atomic)
                    }
                }

                // Also capture dedicated slipcase comparison sheet: Weft fanned card + Inspector fanned + Inspector focused + sub-file list
                let detailSheet = HStack(alignment: .top, spacing: 18) {
                    VStack(spacing: 12) {
                        JadeInspectorArtifactPreviewCard(
                            asset: multiFilePhotoBundle,
                            height: 158,
                            thumbnail: nil,
                            bundleThumbnails: sampleBundleThumbs,
                            focusedBundlePath: nil,
                            isMasked: false,
                            onOpenURL: { _ in }
                        )
                        JadeBundleFileListView(
                            paths: multiFilePhotoBundle.allExternalFilePaths,
                            thumbnails: sampleBundleThumbs,
                            focusedPath: nil,
                            moreOverflowText: { "+\($0)" },
                            quickLookTitle: "预览",
                            onToggleFocus: { _ in },
                            onQuickLookIndex: { _ in }
                        )
                        WeftArtifactBodyView(
                            asset: multiFilePhotoBundle,
                            form: .folioSlipcase(fileCount: 3),
                            contentSize: CGSize(width: 148, height: 102),
                            thumbnail: nil,
                            bundleThumbnails: sampleBundleThumbs,
                            isMasked: false,
                            isSelected: false,
                            isHovering: false,
                            reduceTransparency: false
                        )
                    }
                    .frame(width: 296)
                    .padding(12)
                    .jadeSurface(.shell, radius: 20)

                    VStack(spacing: 12) {
                        JadeInspectorArtifactPreviewCard(
                            asset: multiFilePhotoBundle,
                            height: 158,
                            thumbnail: nil,
                            bundleThumbnails: sampleBundleThumbs,
                            focusedBundlePath: "/tmp/Architecture-Spec.pdf",
                            isMasked: false,
                            onClearFocusedBundlePath: {},
                            onQuickLookBundlePath: { _ in }
                        )
                        JadeBundleFileListView(
                            paths: multiFilePhotoBundle.allExternalFilePaths,
                            thumbnails: sampleBundleThumbs,
                            focusedPath: "/tmp/Architecture-Spec.pdf",
                            moreOverflowText: { "+\($0)" },
                            quickLookTitle: "预览",
                            onToggleFocus: { _ in },
                            onQuickLookIndex: { _ in }
                        )
                    }
                    .frame(width: 296)
                    .padding(12)
                    .jadeSurface(.shell, radius: 20)
                }
                .padding(20)
                .background(JadeWallpaper(backdropOverride: .landscape))
                .environment(\.colorScheme, scheme)

                let detailHost = NSHostingView(rootView: detailSheet)
                detailHost.appearance = scheme == .dark ? NSAppearance(named: .darkAqua) : NSAppearance(named: .aqua)
                let detailSize = detailHost.fittingSize
                detailHost.frame = CGRect(origin: .zero, size: detailSize)
                detailHost.layoutSubtreeIfNeeded()
                if let rep = detailHost.bitmapImageRepForCachingDisplay(in: detailHost.bounds) {
                    detailHost.cacheDisplay(in: detailHost.bounds, to: rep)
                    if let png = rep.representation(using: .png, properties: [:]) {
                        try png.write(to: folder.appendingPathComponent("slipcase-bundle-detail-\(tag).png"), options: .atomic)
                    }
                }
            }
        }
    }

    func testIslandDropToFlowGeometryHysteresisAndBackwardCompatibility() throws {
        let notchedScreen = IslandScreenTop(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            safeAreaTop: 32,
            auxLeft: CGRect(x: 0, y: 950, width: 656, height: 32),
            auxRight: CGRect(x: 856, y: 950, width: 656, height: 32)
        )

        // 1. Without flow slots, geometry matches enlarged Dual-Zone Drop Dock (114 pt below neck).
        let baseLayout = try XCTUnwrap(IslandLayoutEngine.layout(
            state: .awake,
            on: notchedScreen,
            isDragMagnetActive: true,
            hasFlowDropSlots: false
        ))
        XCTAssertEqual(baseLayout.islandRect.height, 32 + 114)

        // 2. With pinned flow slots, Drop Dock grows by +48 pt while staying well within maxCanvasHeight.
        let flowLayout = try XCTUnwrap(IslandLayoutEngine.layout(
            state: .awake,
            on: notchedScreen,
            isDragMagnetActive: true,
            hasFlowDropSlots: true
        ))
        XCTAssertEqual(flowLayout.islandRect.height, 32 + 114 + 48)
        XCTAssertLessThanOrEqual(flowLayout.islandRect.height, IslandLayoutEngine.maxCanvasHeight)

        let slotA = UUID()
        let slotB = UUID()
        let slotC = UUID()
        let slots = [slotA, slotB, slotC]
        let panelH = flowLayout.panelFrame.height

        func winPt(canvasX: CGFloat, canvasY: CGFloat) -> CGPoint {
            CGPoint(x: canvasX, y: panelH - canvasY)
        }

        // Upper band maps left 60% -> Desk, right 40% -> Weft
        let upperY = flowLayout.bodyRect.minY + 30
        XCTAssertEqual(
            flowLayout.dropZone(atWindowPoint: winPt(canvasX: flowLayout.islandRect.minX + 40, canvasY: upperY), panelHeight: panelH, flowSlotIDs: slots),
            .desk
        )
        XCTAssertEqual(
            flowLayout.dropZone(atWindowPoint: winPt(canvasX: flowLayout.islandRect.maxX - 40, canvasY: upperY), panelHeight: panelH, flowSlotIDs: slots),
            .weft
        )

        // Lower flow strip maps horizontally across the 3 pinned flow slots
        let lowerY = flowLayout.islandRect.maxY - 22
        let innerMinX = flowLayout.islandRect.minX + 14
        let innerW = flowLayout.islandRect.width - 28
        let hitA = flowLayout.dropZone(atWindowPoint: winPt(canvasX: innerMinX + innerW * 0.15, canvasY: lowerY), panelHeight: panelH, flowSlotIDs: slots)
        let hitB = flowLayout.dropZone(atWindowPoint: winPt(canvasX: innerMinX + innerW * 0.50, canvasY: lowerY), panelHeight: panelH, flowSlotIDs: slots)
        let hitC = flowLayout.dropZone(atWindowPoint: winPt(canvasX: innerMinX + innerW * 0.85, canvasY: lowerY), panelHeight: panelH, flowSlotIDs: slots)
        XCTAssertEqual(hitA, .flow(slotA))
        XCTAssertEqual(hitB, .flow(slotB))
        XCTAssertEqual(hitC, .flow(slotC))

        // Horizontal hysteresis around boundary between slotA and slotB prevents flicker
        let boundaryAB = innerMinX + innerW / 3.0
        let stickyA = flowLayout.dropZone(
            atWindowPoint: winPt(canvasX: boundaryAB + 2, canvasY: lowerY),
            panelHeight: panelH,
            previousZone: .flow(slotA),
            flowSlotIDs: slots
        )
        XCTAssertEqual(stickyA, .flow(slotA))
    }

    // MARK: - Weave Island 2.0 Phase 1 (`ADR-024`)

    func testIsland2DynamicFluidSizingCornerSoftnessAndSneakPeekGeometry() throws {
        let notch = notchedScreen()

        // Dynamic fluid sizing eliminates fixed 280 pt empty black box across compartments.
        let hubEmpty = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .hub(hasShelfItems: false)))
        let hubFilled = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .hub(hasShelfItems: true)))
        let shelfEmpty = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .shelf(itemCount: 0)))
        let shelfFilled = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .shelf(itemCount: 5)))
        let activityIdle = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .activity(taskCount: 0, hasActiveQueue: false)))
        let activityBusy = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .activity(taskCount: 3, hasActiveQueue: true)))
        let searchNone = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .search(hitCount: 0)))
        let searchMany = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .search(hitCount: 6)))

        XCTAssertLessThan(hubEmpty.islandRect.height, hubFilled.islandRect.height)
        XCTAssertLessThan(hubFilled.islandRect.height, 260)
        XCTAssertLessThan(shelfEmpty.islandRect.height, shelfFilled.islandRect.height)
        XCTAssertLessThan(activityIdle.islandRect.height, activityBusy.islandRect.height)
        XCTAssertLessThan(searchNone.islandRect.height, searchMany.islandRect.height)
        XCTAssertLessThanOrEqual(searchMany.islandRect.maxY, searchMany.panelFrame.height)

        // Sneak Peek slim tag is markedly slimmer than the hovered 3-action result strip.
        let sneakPeek = try XCTUnwrap(IslandLayoutEngine.layout(state: .result, on: notch, resultPresentation: .sneakPeekSlim))
        let fullResult = try XCTUnwrap(IslandLayoutEngine.layout(state: .result, on: notch, resultPresentation: .expandedActionStrip))
        XCTAssertLessThan(sneakPeek.islandRect.width, fullResult.islandRect.width - 80)
        XCTAssertLessThan(sneakPeek.islandRect.height, fullResult.islandRect.height)

        // CornerSoftness proportionally scales concentric island corners.
        let crisp = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, cornerSoftness: .crisp))
        let warm = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, cornerSoftness: .warm))
        let plush = try XCTUnwrap(IslandLayoutEngine.layout(state: .expanded, on: notch, cornerSoftness: .plush))
        XCTAssertLessThan(crisp.bottomRadius, warm.bottomRadius)
        XCTAssertLessThan(warm.bottomRadius, plush.bottomRadius)
    }

    func testIsland2VerticalPullPushRubberBandAndSneakPeekStateMachine() {
        // 1. Rubber-band math stays finite, bounded, and volume-conserving.
        let smallStretch = IslandRubberBandPhysics.stretch(distance: 20)
        let hugeStretch = IslandRubberBandPhysics.stretch(distance: 900)
        XCTAssertGreaterThan(smallStretch, 0)
        XCTAssertLessThan(smallStretch, hugeStretch)
        XCTAssertLessThanOrEqual(hugeStretch, 44)
        XCTAssertLessThan(IslandRubberBandPhysics.widthDelta(forPullDeltaY: 24), 0)
        XCTAssertGreaterThan(IslandRubberBandPhysics.widthDelta(forPullDeltaY: -18), 0)

        // 2. Vertical pull recognizer: yields to horizontal swipes, mouse wheel, vertical scroll views, and momentum.
        var rec = IslandVerticalPullRecognizer()
        XCTAssertEqual(
            rec.process(.init(hasPreciseDeltas: false, deltaY: 50), isCollapsed: true),
            .passThrough
        )
        XCTAssertEqual(
            rec.process(.init(isBeganOrMayBegin: true, deltaY: 30, isInsideVerticalScrollable: true), isCollapsed: false),
            .passThrough
        )
        _ = rec.process(.init(isEndedOrCancelled: true), isCollapsed: false)

        // Pull down from collapsed across primary threshold -> commits compact.
        _ = rec.process(.init(isBeganOrMayBegin: true, deltaY: 16), isCollapsed: true)
        let pulled = rec.process(.init(deltaY: 24), isCollapsed: true)
        if case let .pulling(progress, _, crossed) = pulled {
            XCTAssertGreaterThanOrEqual(progress, 1.0)
            XCTAssertTrue(crossed)
        } else {
            XCTFail("Expected .pulling across primary threshold, got \(pulled)")
        }
        XCTAssertEqual(rec.process(.init(isEndedOrCancelled: true), isCollapsed: true), .commitOpen(expanded: false))

        // Deep pull crosses openExpandedThreshold -> commits expanded directly.
        _ = rec.process(.init(isBeganOrMayBegin: true, deltaY: 45), isCollapsed: true)
        _ = rec.process(.init(deltaY: 50), isCollapsed: true)
        XCTAssertEqual(rec.process(.init(isEndedOrCancelled: true), isCollapsed: true), .commitOpen(expanded: true))

        // Upward push from open state commits dismiss.
        _ = rec.process(.init(isBeganOrMayBegin: true, deltaY: -20), isCollapsed: false)
        let pushed = rec.process(.init(deltaY: -22), isCollapsed: false)
        if case let .pushing(progress, _, crossed) = pushed {
            XCTAssertGreaterThanOrEqual(progress, 1.0)
            XCTAssertTrue(crossed)
        } else {
            XCTFail("Expected .pushing across dismiss threshold, got \(pushed)")
        }
        XCTAssertEqual(rec.process(.init(isEndedOrCancelled: true), isCollapsed: false), .commitDismiss)

        // 3. State machine: vertical pull/push, compartment direction, and Sneak Peek hover upgrade.
        var ctx = IslandContext()
        _ = IslandStateMachine.reduce(&ctx, event: .verticalPullCommitted(expanded: false))
        XCTAssertEqual(ctx.state, .compact)
        XCTAssertTrue(ctx.holdsKey)

        _ = IslandStateMachine.reduce(&ctx, event: .compartmentSelected(.activity))
        XCTAssertEqual(ctx.state, .expanded)
        XCTAssertEqual(ctx.compartmentTransitionDirection, 1)

        _ = IslandStateMachine.reduce(&ctx, event: .compartmentSelected(.hub))
        XCTAssertEqual(ctx.compartmentTransitionDirection, -1)

        _ = IslandStateMachine.reduce(&ctx, event: .verticalPushDismissed)
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertFalse(ctx.holdsKey)

        // Deliberate collect starts as calm Sneak Peek slim tag and expands on hover.
        _ = IslandStateMachine.reduce(&ctx, event: .deliberateCollect(summary: "screenshot.png"))
        XCTAssertEqual(ctx.state, .result)
        XCTAssertEqual(ctx.resultPresentation, .sneakPeekSlim)

        _ = IslandStateMachine.reduce(&ctx, event: .pointerEntered)
        XCTAssertEqual(ctx.state, .result)
        XCTAssertEqual(ctx.resultPresentation, .expandedActionStrip)
    }

    @MainActor
    func testIsland2ThreePersonasMultiJadeOpticsReduceTransparencyAndVisualProof() throws {
        // 1. All 9 JadeMaterials resolve high-legibility dark-island optics and valid shader RGB.
        for stone in JadeMaterial.accentChoices {
            let optics = IslandAccentOptics.resolve(for: stone)
            XCTAssertGreaterThan(optics.shaderRGB.x + optics.shaderRGB.y + optics.shaderRGB.z, 0.5, "Expected luminous dark-island RGB for \(stone.rawValue)")
        }

        // 2. Render all 3 surface personas (obsidianGlass / pureObsidian / celadonLustre) + flat Reduce Transparency
        //    over bright white backdrop to prove crisp collar protection, zero white-wash bugs, and valid optics.
        let proofDir = ProcessInfo.processInfo.environment["ISLAND_PHASE1_PROOF_DIR"]
        if let proofDir, !proofDir.isEmpty {
            try? FileManager.default.createDirectory(atPath: proofDir, withIntermediateDirectories: true)
        }

        let notchShape = NotchIslandShape(
            midX: 294,
            width: 508,
            height: 228,
            earRadius: 10,
            bottomRadius: 24,
            isNotchFused: true
        )
        let optics = IslandAccentOptics.resolve(for: .imperialEmerald)

        for style in IslandSurfaceStyle.allCases {
            for flat in [false, true] {
                let sampleView = ZStack(alignment: .topLeading) {
                    LinearGradient(
                        colors: [Color(red: 0.92, green: 0.95, blue: 0.94), Color(red: 0.80, green: 0.88, blue: 0.85)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    IslandObsidianSurface(
                        shape: notchShape,
                        bloomAmount: 0,
                        safeAreaTop: 32,
                        canvasHeight: 280,
                        showSheen: true,
                        surfaceStyle: style,
                        translucency: .warm,
                        showsFiligree: true,
                        cursorSpecularX: 0.62,
                        reduceMotion: flat,
                        reduceTransparency: flat,
                        accentColor: optics.body,
                        accentHighlightColor: optics.crown
                    )
                    .weaveJadeRipple(
                        in: notchShape,
                        origin: CGPoint(x: 294, y: 210),
                        progress: flat ? 0 : 0.35,
                        safeTop: 32,
                        maxRadius: 260,
                        accentColor: optics.body,
                        accentHighlight: optics.crown,
                        accentRGB: optics.shaderRGB,
                        reduceMotion: flat
                    )
                    VStack(spacing: 10) {
                        Spacer().frame(height: 38)
                        HStack(spacing: 8) {
                            ForEach(0..<4, id: \.self) { idx in
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(Color.clear)
                                    .frame(height: 58)
                                    .background {
                                        IslandObsidianSlotBackground(
                                            cornerRadius: 11,
                                            accentColor: optics.body,
                                            accentHighlight: optics.crown,
                                            isHighlighted: idx == 1
                                        )
                                    }
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                    .frame(width: 508, height: 228, alignment: .top)
                    .offset(x: 294 - 254, y: 0)
                    .clipShape(notchShape)
                }
                .frame(width: 588, height: 280, alignment: .topLeading)

                let renderer = ImageRenderer(content: sampleView)
                renderer.scale = 2.0
                let cgImage = try XCTUnwrap(renderer.cgImage, "Expected render for \(style.rawValue) flat=\(flat)")
                let bitmap = NSBitmapImageRep(cgImage: cgImage)

                // Hardware collar center (y = 8 pt -> px = 16) must stay strictly pure black (ADR-015).
                let collarColor = bitmap.colorAt(x: 294 * 2, y: 16)?.usingColorSpace(.sRGB)
                if let collarColor {
                    XCTAssertLessThan(collarColor.redComponent, 0.04)
                    XCTAssertLessThan(collarColor.greenComponent, 0.04)
                    XCTAssertLessThan(collarColor.blueComponent, 0.04)
                }
                // Body center (y = 130 pt -> px = 260) preserves persona separation and never white-washes to #FFFFFF:
                // - pureObsidian / flat fallback: strictly darkroom opaque (< 0.20)
                // - obsidianGlass (live): airy smoked glass melting down over the 0.86 bright backdrop (< 0.56 across macOS 26/27)
                // - celadonLustre (live): translucent celadon kiln glaze with green > red chroma (< 0.38)
                let bodyColor = bitmap.colorAt(x: 294 * 2, y: 260)?.usingColorSpace(.sRGB)
                if let bodyColor {
                    if flat || style == .pureObsidian {
                        XCTAssertLessThan(bodyColor.redComponent, 0.20, "Expected darkroom opaque interior for \(style.rawValue) flat=\(flat)")
                        XCTAssertLessThan(bodyColor.greenComponent, 0.25)
                    } else if style == .obsidianGlass {
                        XCTAssertLessThan(bodyColor.redComponent, 0.56, "Expected smoked glass interior (not white-washed) for obsidianGlass")
                        XCTAssertLessThan(bodyColor.greenComponent, 0.58)
                        // Verify monotonic top-black -> bottom-translucent optical melt over the bright backdrop.
                        if let collarColor, let lowerColor = bitmap.colorAt(x: 294 * 2, y: 392)?.usingColorSpace(.sRGB) {
                            XCTAssertGreaterThan(bodyColor.redComponent, collarColor.redComponent + 0.12)
                            XCTAssertGreaterThan(lowerColor.redComponent, bodyColor.redComponent + 0.04)
                        }
                    } else {
                        XCTAssertLessThan(bodyColor.redComponent, 0.52, "Expected translucent celadon glaze interior (not white-washed) for celadonLustre")
                        XCTAssertLessThan(bodyColor.greenComponent, 0.62)
                        XCTAssertGreaterThan(bodyColor.greenComponent, bodyColor.redComponent + 0.04)
                        if let collarColor {
                            XCTAssertGreaterThan(bodyColor.greenComponent, collarColor.greenComponent + 0.12)
                        }
                    }
                }

                if let proofDir, !proofDir.isEmpty, let pngData = bitmap.representation(using: .png, properties: [:]) {
                    let filename = "island-v2-\(style.rawValue)-\(flat ? "flat" : "glass").png"
                    try? pngData.write(to: URL(fileURLWithPath: proofDir).appendingPathComponent(filename))
                }
            }
        }
    }

    func testDormantVerticalPullHitGeometryAndMomentumReset() {
        // 1. Dormant vertical pull hit geometry covers physical notch + immediate hover rim (where users park
        //    the visible cursor tip after hover-opening Golden Weft), while staying strictly above Weft cards.
        let notch = notchedScreen()
        let dormantNotch = IslandLayoutEngine.layout(state: .dormant, on: notch)!
        let notchInterior = CGPoint(x: dormantNotch.islandScreenRect.midX, y: dormantNotch.islandScreenRect.midY)
        let notchBottomRim = CGPoint(x: dormantNotch.islandScreenRect.midX, y: notch.screenFrame.maxY - notch.safeAreaTop - 3)
        let weftCardZone = CGPoint(x: dormantNotch.islandScreenRect.midX, y: notch.screenFrame.maxY - notch.safeAreaTop - 28)
        let flankingMenuBar = CGPoint(x: dormantNotch.islandScreenRect.minX - 14, y: dormantNotch.islandScreenRect.midY)

        XCTAssertTrue(dormantNotch.containsDormantVerticalPullPoint(notchInterior, currentlyInsideHover: true, isWeftVisible: true))
        XCTAssertTrue(dormantNotch.containsDormantVerticalPullPoint(notchBottomRim, currentlyInsideHover: true, isWeftVisible: true))
        XCTAssertFalse(dormantNotch.containsDormantVerticalPullPoint(weftCardZone, currentlyInsideHover: true, isWeftVisible: true))
        XCTAssertFalse(dormantNotch.containsDormantVerticalPullPoint(flankingMenuBar, currentlyInsideHover: true, isWeftVisible: true))

        // Notchless display covers detached capsule hover zone while rejecting off-capsule regions.
        let external = externalScreen()
        let detachedDormant = IslandLayoutEngine.layout(state: .dormant, on: external)!
        XCTAssertTrue(
            detachedDormant.containsDormantVerticalPullPoint(
                CGPoint(x: detachedDormant.islandScreenRect.midX, y: detachedDormant.islandScreenRect.midY),
                currentlyInsideHover: true,
                isWeftVisible: true
            )
        )
        XCTAssertFalse(
            detachedDormant.containsDormantVerticalPullPoint(
                CGPoint(x: external.screenFrame.minX + 40, y: external.screenFrame.midY),
                currentlyInsideHover: true,
                isWeftVisible: true
            )
        )

        // 2. Recognizer momentum frame after locked gesture resets cleanly so subsequent momentum passes through.
        var rec = IslandVerticalPullRecognizer()
        _ = rec.process(.init(isBeganOrMayBegin: true, deltaY: 12), isCollapsed: true)
        XCTAssertEqual(rec.process(.init(isMomentum: true, deltaY: 4), isCollapsed: true), .cancel)
        XCTAssertEqual(rec.process(.init(isMomentum: true, deltaY: 2), isCollapsed: true), .passThrough)
    }

    func testIsland2Phase2PreferencesMigrationSanitizationSizingDetachedFormsAndScenarios() throws {
        // 1. Legacy UserSettings JSON without `island` migrates rimStyle, weftHoverEnabled, and detachedPosition losslessly.
        let legacyJSON = """
        {
          "islandGoldRimStyle": "ambientFlow",
          "weftHoverEnabled": false,
          "appearance": {
            "detachedCapsulePosition": "trailing"
          }
        }
        """
        let decodedLegacy = try JSONDecoder().decode(UserSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.island.rimStyle, .ambientFlow)
        XCTAssertEqual(decodedLegacy.island.hoverAction, .peekIsland)
        XCTAssertEqual(decodedLegacy.island.detachedPosition, .trailing)
        XCTAssertEqual(decodedLegacy.island.surfaceStyle, .obsidianGlass)

        // 2. Full IslandPreferences round-trip preserves all fields and keeps mirrored legacy fields synced.
        var customSettings = UserSettings.defaults
        var customIsland = IslandPreferences(
            surfaceStyle: .celadonLustre,
            sizePreset: .spacious,
            rimStyle: .ambientFlow,
            rimPalette: .followAccent,
            detachedStyle: .autoHideThread,
            detachedPosition: .leading,
            motionStyle: .inkCalm,
            returnFlightEnabled: false,
            jadeRippleEnabled: false,
            cursorSpecularEnabled: false,
            hapticsEnabled: false,
            hoverAction: .rimShimmerOnly,
            hoverDelayMilliseconds: 280,
            clickAction: .openExpanded,
            verticalSwipeEnabled: false,
            dragMagnetEnabled: false,
            cursorShakePouchEnabled: false,
            sneakPeekStyle: .inlineWings,
            displayPolicy: .builtInNotchOnly,
            fullScreenPolicy: .hideCompletely,
            hideInScreenCaptureAndSharing: true,
            defaultCompartment: .shelf,
            enabledCompartments: [.hub, .shelf],
            quickActionIDs: [.clipboard, .captureScroll, .openToolbox, .pinnedFlow],
            showsDormantLiveWings: false
        )
        customSettings.applyIslandPreferences(customIsland)
        XCTAssertEqual(customSettings.islandGoldRimStyle, .ambientFlow)
        XCTAssertFalse(customSettings.weftHoverEnabled)
        XCTAssertEqual(customSettings.appearance.detachedCapsulePosition, .leading)

        let roundTripped = try JSONDecoder().decode(UserSettings.self, from: JSONEncoder().encode(customSettings))
        XCTAssertEqual(roundTripped.island, customIsland.sanitized())
        XCTAssertTrue(roundTripped.island.hideInScreenCaptureAndSharing)
        XCTAssertEqual(roundTripped.island.defaultCompartment, .shelf)

        // 3. Sanitization clamps delay, enforces 3–5 unique quick actions, and guards non-empty compartments.
        customIsland.hoverDelayMilliseconds = 12
        customIsland.enabledCompartments = []
        customIsland.defaultCompartment = .activity
        customIsland.quickActionIDs = [.clipboard, .clipboard]
        let clampedLow = customIsland.sanitized()
        XCTAssertEqual(clampedLow.hoverDelayMilliseconds, 80)
        XCTAssertEqual(clampedLow.enabledCompartments, [.hub])
        XCTAssertEqual(clampedLow.defaultCompartment, .hub)
        XCTAssertEqual(clampedLow.quickActionIDs.count, IslandPreferences.minQuickActions)

        customIsland.hoverDelayMilliseconds = 900
        customIsland.quickActionIDs = IslandQuickActionID.allCases
        let clampedHigh = customIsland.sanitized()
        XCTAssertEqual(clampedHigh.hoverDelayMilliseconds, 400)
        XCTAssertEqual(clampedHigh.quickActionIDs.count, IslandPreferences.maxQuickActions)

        // 4. Scenario presets apply coherent, distinct configurations.
        var focus = IslandPreferences.defaults
        IslandScenarioPreset.minimalFocus.apply(to: &focus)
        XCTAssertEqual(focus.surfaceStyle, .pureObsidian)
        XCTAssertEqual(focus.hoverAction, .rimShimmerOnly)
        XCTAssertEqual(focus.sneakPeekStyle, .inlineWings)

        var warm = IslandPreferences.defaults
        IslandScenarioPreset.warmJade.apply(to: &warm)
        XCTAssertEqual(warm.surfaceStyle, .celadonLustre)
        XCTAssertEqual(warm.rimPalette, .followAccent)

        var power = IslandPreferences.defaults
        IslandScenarioPreset.powerCollector.apply(to: &power)
        XCTAssertEqual(power.sizePreset, .spacious)
        XCTAssertEqual(power.clickAction, .openExpanded)
        XCTAssertEqual(power.quickActionIDs.count, 5)

        // 5. IslandSizePreset scales layout width monotonically (.compact < .standard < .spacious).
        let notch = notchedScreen()
        let compactW = IslandLayoutEngine.layout(state: .expanded, on: notch, sizePreset: .compact)!.islandRect.width
        let standardW = IslandLayoutEngine.layout(state: .expanded, on: notch, sizePreset: .standard)!.islandRect.width
        let spaciousW = IslandLayoutEngine.layout(state: .expanded, on: notch, sizePreset: .spacious)!.islandRect.width
        XCTAssertLessThan(compactW, standardW)
        XCTAssertLessThan(standardW, spaciousW)

        // 6. Inline wings sneak peek drops 0 pt below notch safeAreaTop.
        let inlineResult = IslandLayoutEngine.layout(state: .result, on: notch, resultPresentation: .inlineWings)!
        XCTAssertEqual(inlineResult.islandRect.height, notch.safeAreaTop, accuracy: 0.5)

        // 7. Notchless detached styles & 3 horizontal positions (.leading < .center < .trailing).
        let external = externalScreen()
        let pill = IslandLayoutEngine.layout(state: .dormant, on: external, detachedStyle: .floatingPill)!
        let thread = IslandLayoutEngine.layout(state: .dormant, on: external, detachedStyle: .autoHideThread)!
        let docked = IslandLayoutEngine.layout(state: .dormant, on: external, detachedStyle: .topDockedNotch)!
        XCTAssertEqual(pill.islandRect.height, 28, accuracy: 0.5)
        XCTAssertEqual(thread.islandRect.height, 4, accuracy: 0.5)
        XCTAssertTrue(docked.isTopDocked)
        XCTAssertEqual(docked.earRadius, 8, accuracy: 0.5)
        XCTAssertFalse(pill.isTopDocked)

        let leadingX = IslandLayoutEngine.layout(state: .dormant, on: external, detachedPosition: .leading)!.islandScreenRect.midX
        let centerX = IslandLayoutEngine.layout(state: .dormant, on: external, detachedPosition: .center)!.islandScreenRect.midX
        let trailingX = IslandLayoutEngine.layout(state: .dormant, on: external, detachedPosition: .trailing)!.islandScreenRect.midX
        XCTAssertLessThan(leadingX, centerX)
        XCTAssertLessThan(centerX, trailingX)
    }

    func testIsland2Phase3SatelliteGeometryJadeBeamAndWorkspaceProfileLinkage() throws {
        // 1. Satellite orb geometry fits cleanly inside panelFrame for dormant/compact/result and merges away on expanded/error/drag.
        let notch = notchedScreen()
        let dormantLayout = IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: true)!
        let compactLayout = IslandLayoutEngine.layout(state: .compact, on: notch)!
        let resultLayout = IslandLayoutEngine.layout(state: .result, on: notch, resultPresentation: .sneakPeekSlim)!
        let expandedLayout = IslandLayoutEngine.layout(state: .expanded, on: notch)!
        let errorLayout = IslandLayoutEngine.layout(state: .error, on: notch)!

        let dormantOrb = try XCTUnwrap(dormantLayout.satelliteOrbRect(hasBadge: true))
        XCTAssertEqual(dormantOrb.width, 28, accuracy: 0.5)
        XCTAssertEqual(dormantOrb.minX, dormantLayout.islandRect.maxX + 10, accuracy: 0.5)
        XCTAssertLessThanOrEqual(dormantOrb.maxX, dormantLayout.panelFrame.width - 4)

        let compactOrb = try XCTUnwrap(compactLayout.satelliteOrbRect(hasBadge: true))
        XCTAssertLessThanOrEqual(compactOrb.maxX, compactLayout.panelFrame.width - 4)
        XCTAssertGreaterThan(compactOrb.minY, 0)
        XCTAssertNotNil(compactLayout.satelliteOrbScreenRect(hasBadge: true))

        XCTAssertNotNil(resultLayout.satelliteOrbRect(hasBadge: true))
        XCTAssertNil(compactLayout.satelliteOrbRect(hasBadge: false))
        XCTAssertNil(compactLayout.satelliteOrbRect(hasBadge: true, isDragMagnetActive: true))
        XCTAssertNil(expandedLayout.satelliteOrbRect(hasBadge: true))
        XCTAssertNil(errorLayout.satelliteOrbRect(hasBadge: true))

        // 2. Satellite badge model metadata & icon uniqueness.
        XCTAssertEqual(IslandSatelliteBadgeModel.activeTask(count: 3).countText, "3")
        XCTAssertEqual(IslandSatelliteBadgeModel.activeTask(count: 3).iconName, .bolt)
        XCTAssertTrue(IslandSatelliteBadgeModel.activeTask(count: 1).isTaskProgress)
        XCTAssertEqual(IslandSatelliteBadgeModel.pasteQueue(count: 4).countText, "4")
        XCTAssertEqual(IslandSatelliteBadgeModel.pasteQueue(count: 4).iconName, .queue)
        XCTAssertNil(IslandSatelliteBadgeModel.mistActive.countText)
        XCTAssertEqual(IslandSatelliteBadgeModel.mistActive.iconName, .mistVeil)

        // 3. Built-in WorkspaceProfile Island linkage + capture stealth mapping.
        XCTAssertNil(WorkspaceProfile.allRound.linkedIslandScenario)
        XCTAssertNil(WorkspaceProfile.allRound.hidesIslandInScreenCapture)
        XCTAssertEqual(WorkspaceProfile.coding.linkedIslandScenario, .minimalFocus)
        XCTAssertEqual(WorkspaceProfile.visualCapture.linkedIslandScenario, .powerCollector)
        XCTAssertEqual(WorkspaceProfile.focusPresentation.linkedIslandScenario, .minimalFocus)
        XCTAssertEqual(WorkspaceProfile.focusPresentation.hidesIslandInScreenCapture, true)

        // 4. CustomWorkspaceProfile lossless legacy JSON decoding + Phase 3 round-trip.
        let legacyProfileID = UUID()
        let legacyJSON = """
        {
          "id": "\(legacyProfileID.uuidString)",
          "name": "Legacy Focus",
          "disabledPluginIDs": ["builtin.capture"],
          "enablesMistShield": true,
          "recommendedCategories": []
        }
        """.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(CustomWorkspaceProfile.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.id, legacyProfileID)
        XCTAssertNil(decodedLegacy.islandScenario)
        XCTAssertNil(decodedLegacy.hidesIslandInScreenCapture)

        let linkedProfile = CustomWorkspaceProfile(
            name: "Keynote Stealth",
            disabledPluginIDs: ["builtin.clipboard"],
            enablesMistShield: true,
            islandScenario: .minimalFocus,
            hidesIslandInScreenCapture: true
        )
        let roundTripped = try JSONDecoder().decode(CustomWorkspaceProfile.self, from: JSONEncoder().encode(linkedProfile))
        XCTAssertEqual(roundTripped, linkedProfile)
        XCTAssertEqual(roundTripped.islandScenario, .minimalFocus)
        XCTAssertEqual(roundTripped.hidesIslandInScreenCapture, true)

        // 5. PersistedPreferences preserves islandPreferencesBeforeProfileOverride across JSON round-trip.
        var saved = IslandPreferences.defaults
        saved.surfaceStyle = .celadonLustre
        saved.rimPalette = .followAccent
        let persisted = PersistedPreferences(
            activeProfile: .focusPresentation,
            islandPreferencesBeforeProfileOverride: saved
        )
        let decodedPersisted = try JSONDecoder().decode(PersistedPreferences.self, from: JSONEncoder().encode(persisted))
        XCTAssertEqual(decodedPersisted.islandPreferencesBeforeProfileOverride, saved)
    }

    func testIsland3Step1ElasticCanvasBentoSolverDeskFilterAndPluginCompartments() throws {
        // 1. Default Hub (0 widgets) shrinks elastically to sleek iPhone-proportioned compact form (`102 pt` below neck).
        let notch = notchedScreen()
        let emptyHub = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .hubBento(.empty))
        )
        XCTAssertEqual(emptyHub.islandRect.height - notch.safeAreaTop, 102, accuracy: 0.5)
        XCTAssertEqual(emptyHub.islandRect.width, 436, accuracy: 0.5)

        // 2. Horizontal 2D Bento Grid Solver (`4 × 2` max capacity = up to 4 width-2 plugins, max height = 2 rows).
        let oneWide = [IslandWidgetPlacementConfig(widgetID: "w.music", pluginID: "p.music", enabled: true, size: .wide2x1)]
        let singleSol = IslandBentoGridSolver.solve(widgets: oneWide, maxCanvasWidth: 604)
        XCTAssertEqual(singleSol.columnBudget, 2)
        XCTAssertEqual(singleSol.usedRows, 1)
        XCTAssertEqual(singleSol.gridHeight, IslandBentoGridSolver.unitCellHeight, accuracy: 0.5)

        // Two width-2 widgets arrange horizontally side-by-side in 1 sleek row (4 cols × 1 row).
        let twoWide = [
            IslandWidgetPlacementConfig(widgetID: "w.note", pluginID: "p.note", enabled: true, size: .wide2x1),
            IslandWidgetPlacementConfig(widgetID: "w.cal", pluginID: "p.cal", enabled: true, size: .wide2x1)
        ]
        let twoWideSol = IslandBentoGridSolver.solve(widgets: twoWide, maxCanvasWidth: 604)
        XCTAssertEqual(twoWideSol.usedColumns, 4)
        XCTAssertEqual(twoWideSol.usedRows, 1)
        XCTAssertEqual(twoWideSol.placements.map(\.column), [0, 2])
        XCTAssertEqual(twoWideSol.placements.map(\.row), [0, 0])

        // Four width-2 widgets fill exact 4 × 2 max capacity; a 5th overflows instead of growing to 3 rows.
        let fiveWide = (1...5).map { idx in
            IslandWidgetPlacementConfig(widgetID: "w.\(idx)", pluginID: "p.\(idx)", enabled: true, size: .wide2x1)
        }
        let fiveWideSol = IslandBentoGridSolver.solve(widgets: fiveWide, maxCanvasWidth: 604)
        XCTAssertEqual(fiveWideSol.placements.count, 4)
        XCTAssertEqual(fiveWideSol.usedColumns, 4)
        XCTAssertEqual(fiveWideSol.usedRows, 2)
        XCTAssertEqual(fiveWideSol.occupiedCells, 8)
        XCTAssertEqual(fiveWideSol.overflowWidgetIDs, ["w.5"])

        // True 2D iPhone packing: 2×2 left + two stacked 2×1 on right fill 4 × 2 with zero holes.
        let mixedWidgets = [
            IslandWidgetPlacementConfig(widgetID: "w.note", pluginID: "p.note", enabled: true, size: .canvas2x2),
            IslandWidgetPlacementConfig(widgetID: "w.cal", pluginID: "p.cal", enabled: true, size: .wide2x1),
            IslandWidgetPlacementConfig(widgetID: "w.flow", pluginID: "p.flow", enabled: true, size: .wide2x1)
        ]
        let multiSol = IslandBentoGridSolver.solve(widgets: mixedWidgets, maxCanvasWidth: 604)
        XCTAssertEqual(multiSol.columnBudget, 4)
        XCTAssertEqual(multiSol.usedRows, 2)
        XCTAssertEqual(multiSol.occupiedCells, 8)
        XCTAssertTrue(multiSol.overflowWidgetIDs.isEmpty)
        XCTAssertEqual(multiSol.placements.map { "\($0.column),\($0.row)" }, ["0,0", "2,0", "2,1"])
        XCTAssertGreaterThan(multiSol.suggestedBodyWidth, singleSol.suggestedBodyWidth)
        XCTAssertGreaterThan(multiSol.gridHeight, singleSol.gridHeight)

        let multiHubLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .expanded, on: notch, expandedContent: .hubBento(multiSol))
        )
        XCTAssertGreaterThan(multiHubLayout.islandRect.width, IslandLayoutEngine.maxBodyWidth)
        XCTAssertLessThanOrEqual(multiHubLayout.islandRect.width, IslandLayoutEngine.maxElasticWidth(for: notch))
        XCTAssertLessThanOrEqual(
            multiHubLayout.islandRect.height - notch.safeAreaTop,
            IslandLayoutEngine.maxElasticBelowNeckHeight(for: notch)
        )
        XCTAssertGreaterThanOrEqual(multiHubLayout.panelFrame.height, multiHubLayout.islandRect.height + IslandLayoutEngine.canvasBleed)

        // 3. Dedicated Plugin Compartment scales elastically and respects screen percentage caps.
        let pluginLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .expanded,
                on: notch,
                expandedContent: .plugin(preferredWidth: 960, preferredHeight: 620)
            )
        )
        XCTAssertLessThanOrEqual(pluginLayout.islandRect.width, IslandLayoutEngine.maxElasticWidth(for: notch))
        XCTAssertLessThanOrEqual(
            pluginLayout.islandRect.height - notch.safeAreaTop,
            IslandLayoutEngine.maxElasticBelowNeckHeight(for: notch)
        )

        // 4. IslandStateMachine handles dedicated plugin compartment transitions cleanly.
        var ctx = IslandContext()
        _ = IslandStateMachine.reduce(&ctx, event: .pluginCompartmentSelected(widgetID: "builtin.flow.quickRuns", direction: 1))
        XCTAssertEqual(ctx.state, .expanded)
        XCTAssertEqual(ctx.activePluginCompartmentID, "builtin.flow.quickRuns")
        XCTAssertTrue(ctx.holdsKey)
        _ = IslandStateMachine.reduce(&ctx, event: .compartmentSelected(.shelf))
        XCTAssertNil(ctx.activePluginCompartmentID)
        XCTAssertEqual(ctx.activeCompartment, .shelf)
        XCTAssertEqual(ctx.compartmentTransitionDirection, -1)
        _ = IslandStateMachine.reduce(&ctx, event: .pluginCompartmentSelected(widgetID: "builtin.flow.quickRuns", direction: 1))
        _ = IslandStateMachine.reduce(&ctx, event: .escapePressed)
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertNil(ctx.activePluginCompartmentID)

        // 5. Pure Desk Shelf kind filter matches accurately.
        XCTAssertTrue(IslandShelfKindFilter.all.matches(.file))
        XCTAssertTrue(IslandShelfKindFilter.image.matches(.image))
        XCTAssertFalse(IslandShelfKindFilter.image.matches(.file))
        XCTAssertTrue(IslandShelfKindFilter.document.matches(.file))
        XCTAssertTrue(IslandShelfKindFilter.document.matches(.text))
        XCTAssertFalse(IslandShelfKindFilter.document.matches(.link))
        XCTAssertTrue(IslandShelfKindFilter.link.matches(.link))

        // 6. IslandPreferences.widgetPlacements deduplicates by widgetID and round-trips losslessly.
        var prefs = IslandPreferences.defaults
        prefs.widgetPlacements = [
            IslandWidgetPlacementConfig(widgetID: "builtin.flow.quickRuns", pluginID: "builtin.flow", enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: true),
            IslandWidgetPlacementConfig(widgetID: "builtin.flow.quickRuns", pluginID: "builtin.flow", enabled: false, size: .small1x1)
        ]
        let sanitized = prefs.sanitized()
        XCTAssertEqual(sanitized.widgetPlacements.count, 1)
        XCTAssertTrue(sanitized.widgetPlacements[0].showAsCompartment)
        let decoded = try JSONDecoder().decode(IslandPreferences.self, from: JSONEncoder().encode(sanitized))
        XCTAssertEqual(decoded.widgetPlacements, sanitized.widgetPlacements)
    }

    @MainActor
    func testExpandedAndCompactNotchSurfaceRendersContinuousGoldenWingRim() throws {
        let optics = IslandAccentOptics.resolve(for: .imperialEmerald)
        let scenarios: [(name: String, width: CGFloat, height: CGFloat, bottomRadius: CGFloat)] = [
            ("compact", 480, 96, 20),
            ("expanded", 560, 260, 24),
            ("awakeWingsOnly", 390, 32, 12)
        ]

        for scenario in scenarios {
            let canvasWidth: CGFloat = 640
            let canvasHeight: CGFloat = 300
            let midX: CGFloat = canvasWidth / 2
            let safeTop: CGFloat = 32
            let shape = NotchIslandShape(
                midX: midX,
                width: scenario.width,
                height: scenario.height,
                earRadius: 10,
                bottomRadius: scenario.bottomRadius,
                isNotchFused: true
            )

            let sampleView = ZStack(alignment: .topLeading) {
                Color.black
                IslandObsidianSurface(
                    shape: shape,
                    bloomAmount: 0,
                    safeAreaTop: safeTop,
                    canvasHeight: canvasHeight,
                    showSheen: true,
                    surfaceStyle: .obsidianGlass,
                    translucency: .warm,
                    showsFiligree: false,
                    showDormantGoldRim: true,
                    reduceMotion: true,
                    reduceTransparency: true,
                    accentColor: optics.body,
                    accentHighlightColor: optics.crown
                )
            }
            .frame(width: canvasWidth, height: canvasHeight, alignment: .topLeading)

            let renderer = ImageRenderer(content: sampleView)
            renderer.scale = 2.0
            let cgImage = try XCTUnwrap(renderer.cgImage, "Expected image for \(scenario.name)")
            let bitmap = NSBitmapImageRep(cgImage: cgImage)

            let leftWingX = Int(round((midX - scenario.width / 2 - 1.5) * 2))
            let rightWingX = Int(round((midX + scenario.width / 2 + 1.5) * 2))
            let wingY = Int(round(20 * 2)) // strictly inside wing collar band (earRadius 10 .. safeAreaTop 32)
            let bottomY = Int(round((scenario.height - 1.0) * 2))
            let centerX = Int(round(midX * 2))

            func peakWarmGoldAround(px: Int, py: Int) -> (red: CGFloat, blue: CGFloat) {
                var bestRed: CGFloat = 0
                var bestBlue: CGFloat = 0
                for dy in -2...2 {
                    for dx in -2...2 {
                        let x = max(0, min(bitmap.pixelsWide - 1, px + dx))
                        let y = max(0, min(bitmap.pixelsHigh - 1, py + dy))
                        if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                           color.redComponent > bestRed {
                            bestRed = color.redComponent
                            bestBlue = color.blueComponent
                        }
                    }
                }
                return (bestRed, bestBlue)
            }

            // V4.4 bottom-only fine-gold lip contract: expanded/compact Island keeps side wings free of
            // glowing gold perimeter rings while preserving a crisp fine-gold lip along the bottom edge.
            let leftWing = peakWarmGoldAround(px: leftWingX, py: wingY)
            XCTAssertLessThan(leftWing.red - leftWing.blue, 0.12, "Expected clean left wing free of gold outer glow for \(scenario.name)")

            let rightWing = peakWarmGoldAround(px: rightWingX, py: wingY)
            XCTAssertLessThan(rightWing.red - rightWing.blue, 0.12, "Expected clean right wing free of gold outer glow for \(scenario.name)")

            let bottomCenter = peakWarmGoldAround(px: centerX, py: bottomY)
            XCTAssertGreaterThan(bottomCenter.red, 0.45, "Expected fine-gold bottom lip along bottom edge for \(scenario.name)")
            XCTAssertGreaterThan(bottomCenter.red - bottomCenter.blue, 0.18, "Expected warm gold hue along bottom lip for \(scenario.name)")

            // Top hardware bezel seam (y = 0) and collar center stay strictly #000000 black (ADR-015).
            if let topSeam = bitmap.colorAt(x: centerX, y: 0)?.usingColorSpace(.sRGB) {
                XCTAssertLessThan(topSeam.redComponent, 0.04, "Top seam must stay pure black for \(scenario.name)")
                XCTAssertLessThan(topSeam.greenComponent, 0.04)
                XCTAssertLessThan(topSeam.blueComponent, 0.04)
            }
            if let collarCenter = bitmap.colorAt(x: centerX, y: 24)?.usingColorSpace(.sRGB) {
                XCTAssertLessThan(collarCenter.redComponent, 0.04, "Collar interior must stay pure black for \(scenario.name)")
                XCTAssertLessThan(collarCenter.greenComponent, 0.04)
                XCTAssertLessThan(collarCenter.blueComponent, 0.04)
            }
        }
    }

    @MainActor
    func testGoldRimAmbientShimmerAndPulseRemainActiveInCompactAndExpandedStates() {
        let isolatedDragBoard = NSPasteboard.withUniqueName()
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: isolatedDragBoard
        )
        host.liveMonitoringEnabled = true
        host.reduceMotion = false
        var prefs = IslandPreferences.defaults
        prefs.rimStyle = .ambientFlow
        prefs.fullScreenPolicy = .keepActive
        host.applyIslandPreferences(prefs)

        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

        // 1. Dormant (no Weft): ambient shimmer runs.
        XCTAssertEqual(host.context.state, .dormant)
        if !lowPower {
            XCTAssertTrue(host.goldRimAmbientActive)
        }

        // 2. Compact (search): ambient shimmer stays active and event pulses still fire.
        host.dispatch(.toggleInvoked)
        XCTAssertEqual(host.context.state, .compact)
        if !lowPower {
            XCTAssertTrue(host.goldRimAmbientActive)
            let beforeCompactPulse = host.goldRimPulseToken
            host.triggerGoldRimPulse()
            XCTAssertEqual(host.goldRimPulseToken, beforeCompactPulse &+ 1)
        }

        // 3. Expanded (hub): ambient shimmer stays active and event pulses still fire.
        host.selectCompartment(.hub)
        XCTAssertEqual(host.context.state, .expanded)
        if !lowPower {
            XCTAssertTrue(host.goldRimAmbientActive)
            let beforeExpandedPulse = host.goldRimPulseToken
            host.triggerGoldRimPulse()
            XCTAssertEqual(host.goldRimPulseToken, beforeExpandedPulse &+ 1)
        }

        // 4. Reduce Motion and `.hidden` rim style disable ambient shimmer in expanded state.
        host.reduceMotion = true
        host.syncGoldRimAmbientState()
        XCTAssertFalse(host.goldRimAmbientActive)

        host.reduceMotion = false
        prefs.rimStyle = .hidden
        host.applyIslandPreferences(prefs)
        XCTAssertFalse(host.goldRimAmbientActive)

        // 5. Dormant + Weft hanging suppresses dormant gold rim ambient shimmer.
        prefs.rimStyle = .ambientFlow
        host.applyIslandPreferences(prefs)
        host.dispatch(.escapePressed)
        XCTAssertEqual(host.context.state, .dormant)
        host.setWeftVisible(true)
        XCTAssertFalse(host.goldRimAmbientActive)

        host.shutDown()
        isolatedDragBoard.releaseGlobally()
    }

    @MainActor
    func testGoldRimAndBorderBeamTrackIntermediateMorphGeometryWithoutResizingNSView() {
        let canvas = NSRect(x: 0, y: 0, width: 704, height: 340)
        let rimView = DormantGoldRimNSView(frame: canvas)

        let dormantShape = NotchIslandShape(
            midX: 352,
            width: 212,
            height: 32,
            earRadius: 6,
            bottomRadius: 11,
            isNotchFused: true
        )
        let midShape = NotchIslandShape(
            midX: 352,
            width: 386,
            height: 146,
            earRadius: 8.5,
            bottomRadius: 17.5,
            isNotchFused: true
        )
        let expandedShape = NotchIslandShape(
            midX: 352,
            width: 560,
            height: 260,
            earRadius: 11,
            bottomRadius: 24,
            isNotchFused: true
        )

        func expectedRimFrame(for shape: NotchIslandShape) -> CGRect {
            let outset: CGFloat = shape.isNotchFused ? 1.5 : 0
            let rimShape = NotchIslandShape(
                midX: shape.midX,
                width: shape.width + outset * 2,
                height: shape.height + outset,
                earRadius: shape.earRadius,
                bottomRadius: shape.bottomRadius + outset,
                isNotchFused: shape.isNotchFused
            )
            let body = rimShape.bodyRect
            let expandX = rimShape.isNotchFused ? rimShape.earRadius : 0
            let bleed = DormantGoldRimPalette.glowBleed
            return CGRect(
                x: body.minX - expandX - bleed,
                y: body.minY,
                width: body.width + expandX * 2 + bleed * 2,
                height: body.height + bleed
            )
        }

        for shape in [dormantShape, midShape, expandedShape] {
            rimView.update(
                shape: shape,
                ambientActive: false,
                ambientCycleDuration: DormantGoldRimPalette.ambientDefaultDuration,
                pulseToken: 0,
                reduceMotion: false,
                flat: false,
                increasedContrast: false,
                rimPalette: .goldenWeft,
                accentColor: JadePalette.jade,
                accentHighlightColor: JadePalette.highlight
            )
            XCTAssertEqual(rimView.frame, canvas, "NSView canvas frame must stay fixed while sublayers morph")
            let sublayers = rimView.layer?.sublayers ?? []
            XCTAssertFalse(sublayers.isEmpty)
            let expected = expectedRimFrame(for: shape)
            for layer in sublayers {
                XCTAssertEqual(layer.frame.minX, expected.minX, accuracy: 0.01)
                XCTAssertEqual(layer.frame.minY, expected.minY, accuracy: 0.01)
                XCTAssertEqual(layer.frame.width, expected.width, accuracy: 0.01)
                XCTAssertEqual(layer.frame.height, expected.height, accuracy: 0.01)
            }
        }

        var beam = IslandJadeBorderBeamLayerView(
            shape: dormantShape,
            isActive: true,
            reduceMotion: false,
            flat: false
        )
        beam.animatableData = AnimatablePair(
            AnimatablePair(midShape.width, midShape.height),
            AnimatablePair(midShape.earRadius, midShape.bottomRadius)
        )
        XCTAssertEqual(beam.shape.width, midShape.width, accuracy: 0.01)
        XCTAssertEqual(beam.shape.height, midShape.height, accuracy: 0.01)
        XCTAssertEqual(beam.shape.earRadius, midShape.earRadius, accuracy: 0.01)
        XCTAssertEqual(beam.shape.bottomRadius, midShape.bottomRadius, accuracy: 0.01)
        XCTAssertEqual(beam.shape.midX, dormantShape.midX, accuracy: 0.01, "midX must stay un-interpolated so panel.setFrame canvas resizes never drift horizontally")

        let pin = IslandMidXPinEffect(midX: 353)
        let transform = pin.effectValue(size: CGSize(width: 212, height: 32))
        XCTAssertEqual(transform.m31, 353 - 106, accuracy: 0.01)
        XCTAssertEqual(transform.m32, 0, accuracy: 0.01)
    }

    @MainActor
    func testVerticalPullDirectMidGestureBreachAndHorizontalVelocityIsolation() {
        var recognizer = IslandVerticalPullRecognizer()

        // Timed downward pull crossing `directOpenExpandedThreshold` (116 pt) commits immediately mid-gesture
        // with positive real-time velocity and suppresses duplicate commits on `.ended`.
        var committedOpen = false
        for i in 0..<8 {
            let outcome = recognizer.process(
                .init(
                    isBeganOrMayBegin: i == 0,
                    deltaX: 0,
                    deltaY: 18,
                    timestamp: Double(i + 1) * (1.0 / 120.0)
                ),
                isCollapsed: true
            )
            if outcome == .commitOpen(expanded: true) {
                committedOpen = true
                break
            }
        }
        XCTAssertTrue(committedOpen, "Timed pull > 116 pt must commit open mid-gesture without waiting for finger lift")
        XCTAssertGreaterThan(abs(recognizer.lastReleaseVelocity), 100)

        let postBreachEnded = recognizer.process(
            .init(isEndedOrCancelled: true, deltaX: 0, deltaY: 0, timestamp: 0.12),
            isCollapsed: true
        )
        XCTAssertEqual(postBreachEnded, .passThrough, "Post-breach ended event must passThrough without re-firing commit")

        // Timed upward pull crossing `directDismissThreshold` (64 pt) while expanded commits dismiss mid-gesture.
        var committedDismiss = false
        for i in 0..<6 {
            let outcome = recognizer.process(
                .init(
                    isBeganOrMayBegin: i == 0,
                    deltaX: 0,
                    deltaY: -15,
                    timestamp: 1.0 + Double(i + 1) * (1.0 / 120.0)
                ),
                isCollapsed: false
            )
            if outcome == .commitDismiss {
                committedDismiss = true
                break
            }
        }
        XCTAssertTrue(committedDismiss, "Timed upward pull > 64 pt must commit dismiss mid-gesture")
        XCTAssertEqual(
            recognizer.process(.init(isEndedOrCancelled: true, timestamp: 1.12), isCollapsed: false),
            .passThrough
        )

        // Horizontal compartment step velocity stays isolated from vertical expansion velocity channel.
        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {})
        host.dispatch(.verticalPullCommitted(expanded: true))
        XCTAssertEqual(host.context.state, .expanded)
        host.motion.swipeScrubOffset = 10
        host.cancelSwipeScrub(releaseVelocityPtPerSec: 280)
        XCTAssertEqual(host.motion.swipeScrubOffset, 0, accuracy: 0.001)

        host.pendingReleaseVelocityPtPerSec = 0
        host.stepCompartment(delta: 1, releaseVelocity: 620)
        XCTAssertEqual(host.pendingReleaseVelocityPtPerSec, 0, accuracy: 0.001, "Horizontal swipe velocity must not leak into vertical spring channel")
    }
}
