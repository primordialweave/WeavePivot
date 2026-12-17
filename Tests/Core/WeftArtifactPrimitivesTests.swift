import AppKit
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveDesignSystem
@testable import WeaveMediaUI

final class WeftArtifactPrimitivesTests: XCTestCase {
    func testClassifierCoversAllTenArtifactFormsIncludingMediaAndPreservesTypeScript() {
        XCTAssertEqual(WeftArtifactKind.allCases.count, 10)

        let imageAsset = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/scroll.png"),
            contentFingerprint: "core-img"
        )
        let noteAsset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("青玉织枢手记"),
            contentFingerprint: "core-note"
        )
        let codeAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/App.swift"),
            contentFingerprint: "core-code"
        )
        let tsAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/worker.ts"),
            contentFingerprint: "core-ts"
        )
        let colorAsset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("#2B8A72"),
            contentFingerprint: "core-color"
        )
        let urlAsset = WeaveAsset(
            kind: .link,
            scopes: [.deskResident],
            payloadLocation: .inlineText("https://example.com"),
            contentFingerprint: "core-link"
        )
        let docAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/report.pdf"),
            contentFingerprint: "core-doc"
        )
        let bundleAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/a.txt"),
            contentFingerprint: "core-bundle",
            bundledFilePaths: ["/tmp/a.txt", "/tmp/b.txt", "/tmp/c.txt"]
        )
        let archiveAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/release.zip"),
            contentFingerprint: "core-zip"
        )
        let videoAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/demo.mp4"),
            contentFingerprint: "core-mp4"
        )
        let audioAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/theme.flac"),
            contentFingerprint: "core-flac"
        )

        XCTAssertEqual(WeftArtifactClassifier.classify(imageAsset), .scrollPainting(isScreenshot: false))
        XCTAssertEqual(WeftArtifactClassifier.classify(noteAsset), .xuanPaperNote(isRichText: false))
        XCTAssertEqual(WeftArtifactClassifier.classify(codeAsset, isDirectoryOverride: false), .bambooCodeSlip(languageTag: "SWIFT"))
        XCTAssertEqual(WeftArtifactClassifier.classify(tsAsset, isDirectoryOverride: false), .bambooCodeSlip(languageTag: "TS"))
        XCTAssertEqual(WeftArtifactClassifier.classify(colorAsset).kind, .pigmentColorDish)
        XCTAssertEqual(WeftArtifactClassifier.classify(urlAsset), .jadeLinkPlaque)
        XCTAssertEqual(WeftArtifactClassifier.classify(docAsset, isDirectoryOverride: false), .threadBoundFolio(isDirectory: false))
        XCTAssertEqual(WeftArtifactClassifier.classify(bundleAsset, isDirectoryOverride: false), .folioSlipcase(fileCount: 3))
        XCTAssertEqual(WeftArtifactClassifier.classify(archiveAsset, isDirectoryOverride: false), .sealedArchiveCasket(extensionLabel: "ZIP"))
        XCTAssertEqual(WeftArtifactClassifier.classify(videoAsset, isDirectoryOverride: false), .filmReelFrame(extensionLabel: "MP4"))
        XCTAssertEqual(WeftArtifactClassifier.classify(audioAsset, isDirectoryOverride: false), .acousticJadeDisc(extensionLabel: "FLAC"))

        let kinds = Set(
            [imageAsset, noteAsset, codeAsset, colorAsset, urlAsset, docAsset, bundleAsset, archiveAsset, videoAsset, audioAsset]
                .map { WeftArtifactClassifier.classify($0, isDirectoryOverride: false).kind }
        )
        XCTAssertEqual(kinds, Set(WeftArtifactKind.allCases))
    }

    func testSyntaxHighlighterAppliesTokenRunsAndBoundsLineCount() {
        let sample = """
        // Song celadon bamboo slip
        public struct JadeToken {
            let count = 42
            let label = "青玉"
            return count
        }
        """
        for theme in [WeftArtifactSurfaceTheme.celadonLight, .celadonDark, .obsidianGold] {
            let attributed = WeftCodeSyntaxHighlighter.highlight(sample, languageTag: "SWIFT", theme: theme)
            XCTAssertFalse(attributed.characters.isEmpty)
            XCTAssertGreaterThan(attributed.runs.count, 3, "Expected multiple lexical runs for \(theme)")
        }

        let longSource = (1...40).map { "let line\($0) = \($0)" }.joined(separator: "\n")
        let clipped = WeftCodeSyntaxHighlighter.highlight(longSource, languageTag: "SWIFT", theme: .obsidianGold, maxLines: 6)
        let lineCount = String(clipped.characters).split(separator: "\n", omittingEmptySubsequences: false).count
        XCTAssertLessThanOrEqual(lineCount, 6)
        XCTAssertTrue(WeftCodeSyntaxHighlighter.highlight("", languageTag: "SWIFT", theme: .celadonLight).characters.isEmpty)
    }

    func testCustomArtifactShapesProduceFiniteNonEmptyGeometry() {
        let rect = CGRect(x: 0, y: 0, width: 120, height: 120)
        for path in [
            WeftLotusSaucerShape().path(in: rect),
            WeftOctagonalSealShape().path(in: rect),
            WeftCloudVeilArcShape().path(in: rect),
        ] {
            XCTAssertFalse(path.isEmpty)
            let bounds = path.boundingRect
            XCTAssertTrue(bounds.origin.x.isFinite && bounds.origin.y.isFinite)
            XCTAssertGreaterThan(bounds.width, 10)
            XCTAssertGreaterThan(bounds.height, 10)
        }
    }

    func testSurfaceThemeMapsPaletteAndColorSchemeDistinctly() {
        XCTAssertEqual(WeftArtifactSurfaceTheme(colorScheme: .light, surfacePalette: .celadon), .celadonLight)
        XCTAssertEqual(WeftArtifactSurfaceTheme(colorScheme: .dark, surfacePalette: .celadon), .celadonDark)
        XCTAssertEqual(WeftArtifactSurfaceTheme(colorScheme: .light, surfacePalette: .obsidianGold), .obsidianGold)
        XCTAssertEqual(WeftArtifactSurfaceTheme(colorScheme: .dark, surfacePalette: .obsidianGold), .obsidianGold)
        XCTAssertFalse(WeftArtifactSurfaceTheme.celadonLight.isDark)
        XCTAssertTrue(WeftArtifactSurfaceTheme.celadonDark.isDark)
        XCTAssertTrue(WeftArtifactSurfaceTheme.obsidianGold.isObsidianGold)
    }

    @MainActor
    func testInspectorArtifactPreviewRendersAllTenFormsAndPreservesFolioSpineInvariant() {
        let samples: [WeaveAsset] = [
            WeaveAsset(kind: .image, scopes: [.deskResident], payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/painting.png"), contentFingerprint: "r-img"),
            WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("一纸宣笺记流年"), contentFingerprint: "r-note"),
            WeaveAsset(kind: .file, scopes: [.deskResident], payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/Engine.swift"), contentFingerprint: "r-code"),
            WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("#2B8A72"), contentFingerprint: "r-color"),
            WeaveAsset(kind: .link, scopes: [.deskResident], payloadLocation: .inlineText("https://primordialweave.dev"), contentFingerprint: "r-link"),
            WeaveAsset(kind: .file, scopes: [.deskResident], payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/chronicle.pdf"), contentFingerprint: "r-doc"),
            WeaveAsset(
                kind: .file,
                scopes: [.deskResident],
                payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/1.md"),
                contentFingerprint: "r-bundle",
                bundledFilePaths: ["/tmp/1.md", "/tmp/2.md"]
            ),
            WeaveAsset(kind: .file, scopes: [.deskResident], payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/pack.zip"), contentFingerprint: "r-zip"),
            WeaveAsset(kind: .file, scopes: [.deskResident], payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/reel.mov"), contentFingerprint: "r-mov"),
            WeaveAsset(kind: .file, scopes: [.deskResident], payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/chime.mp3"), contentFingerprint: "r-mp3"),
        ]

        for asset in samples {
            for scheme in [ColorScheme.light, .dark] {
                for masked in [false, true] {
                    let card = JadeInspectorArtifactPreviewCard(
                        asset: asset,
                        height: 172,
                        thumbnail: nil,
                        isMasked: masked
                    )
                    .frame(width: 260, height: 172)
                    .environment(\.colorScheme, scheme)

                    let renderer = ImageRenderer(content: card)
                    renderer.scale = 1
                    XCTAssertNotNil(renderer.cgImage, "Failed to render \(asset.preferredDisplayTitle) scheme=\(scheme) masked=\(masked)")
                }
            }
        }

        // Verify threadBoundFolio spine stays flush at leading edge (x = 5 contrast invariant).
        let folioAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/chronicle.pdf"),
            contentFingerprint: "r-folio-check"
        )
        let folioCard = JadeInspectorArtifactPreviewCard(
            asset: folioAsset,
            height: 160,
            thumbnail: nil,
            isMasked: false
        )
        .frame(width: 260, height: 160)
        .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: folioCard)
        renderer.scale = 1
        guard let cgImage = renderer.cgImage else {
            return XCTFail("Expected rendered folio image")
        }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        var brightest = 0.0
        var darkest = 1.0
        for y in 20..<140 {
            if let color = bitmap.colorAt(x: 5, y: y)?.usingColorSpace(.sRGB) {
                brightest = max(brightest, Double(color.greenComponent))
                darkest = min(darkest, Double(color.greenComponent))
            }
        }
        XCTAssertGreaterThan(brightest - darkest, 0.26, "Expected threadBoundFolio spine stitching contrast at x = 5")
    }

    func testManagedBlobAndImageTypedMP4ClassifyAsFilmReelFrame() {
        // Screen recording / trimmed MP4 stored as `.managedBlob` (no `.mp4` dot in defaultDisplayTitle).
        let recordedMP4 = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "mp4"),
            contentFingerprint: "capture-rec-mp4:test",
            customAlias: "Recording 1920 × 1080 MP4"
        )
        let upperExternalMP4 = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/PromoClip.MP4"),
            contentFingerprint: "ext-upper-mp4"
        )
        let imageKindMP4 = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: ".mp4"),
            contentFingerprint: "img-kind-mp4"
        )
        let managedAudio = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "m4a"),
            contentFingerprint: "managed-m4a"
        )
        let managedZip = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "zip"),
            contentFingerprint: "managed-zip"
        )
        let managedGIF = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "gif"),
            contentFingerprint: "capture-rec-gif:test"
        )

        XCTAssertEqual(WeftArtifactClassifier.resolvedFileExtension(for: recordedMP4), "mp4")
        XCTAssertEqual(WeftArtifactClassifier.classify(recordedMP4, isDirectoryOverride: false), .filmReelFrame(extensionLabel: "MP4"))
        XCTAssertEqual(WeftArtifactClassifier.classify(upperExternalMP4, isDirectoryOverride: false), .filmReelFrame(extensionLabel: "MP4"))
        XCTAssertEqual(WeftArtifactClassifier.classify(imageKindMP4), .filmReelFrame(extensionLabel: "MP4"))
        XCTAssertEqual(WeftArtifactClassifier.classify(managedAudio, isDirectoryOverride: false), .acousticJadeDisc(extensionLabel: "M4A"))
        XCTAssertEqual(WeftArtifactClassifier.classify(managedZip, isDirectoryOverride: false), .sealedArchiveCasket(extensionLabel: "ZIP"))
        XCTAssertEqual(WeftArtifactClassifier.classify(managedGIF).kind, .scrollPainting)
    }

    func testBundleFanMotionSpotlightsHoveredCardPartsSiblingsAndRespectsReduceMotion() {
        let tileW: CGFloat = 200
        let restLeft = WeftBundleFanMotion.cardPose(position: -1, hoveredPosition: nil, cardCount: 3, tileWidth: tileW, compact: false, reduceMotion: false)
        let restCenter = WeftBundleFanMotion.cardPose(position: 0, hoveredPosition: nil, cardCount: 3, tileWidth: tileW, compact: false, reduceMotion: false)
        let restRight = WeftBundleFanMotion.cardPose(position: 1, hoveredPosition: nil, cardCount: 3, tileWidth: tileW, compact: false, reduceMotion: false)

        // Hovering left card lifts it, straightens it, raises zIndex, and parts center & right rightward.
        let hoverLeft = WeftBundleFanMotion.cardPose(position: -1, hoveredPosition: -1, cardCount: 3, tileWidth: tileW, compact: false, reduceMotion: false)
        let siblingCenter = WeftBundleFanMotion.cardPose(position: 0, hoveredPosition: -1, cardCount: 3, tileWidth: tileW, compact: false, reduceMotion: false)
        let siblingRight = WeftBundleFanMotion.cardPose(position: 1, hoveredPosition: -1, cardCount: 3, tileWidth: tileW, compact: false, reduceMotion: false)

        XCTAssertTrue(hoverLeft.isSpotlight)
        XCTAssertLessThan(hoverLeft.offsetY, restLeft.offsetY)
        XCTAssertGreaterThan(hoverLeft.scale, restLeft.scale)
        XCTAssertLessThan(abs(hoverLeft.angle), abs(restLeft.angle))
        XCTAssertGreaterThan(hoverLeft.zIndex, siblingCenter.zIndex)

        XCTAssertFalse(siblingCenter.isSpotlight)
        XCTAssertGreaterThan(siblingCenter.offsetX, restCenter.offsetX, "Center sibling must part away from left-hovered card")
        XCTAssertGreaterThan(siblingRight.offsetX, restRight.offsetX, "Right sibling must part away from left-hovered card")
        XCTAssertLessThan(siblingCenter.opacity, restCenter.opacity)

        // Hovering center card parts left leftwards and right rightwards symmetrically.
        let leftOnCenterHover = WeftBundleFanMotion.cardPose(position: -1, hoveredPosition: 0, cardCount: 3, tileWidth: tileW, compact: false, reduceMotion: false)
        let rightOnCenterHover = WeftBundleFanMotion.cardPose(position: 1, hoveredPosition: 0, cardCount: 3, tileWidth: tileW, compact: false, reduceMotion: false)
        XCTAssertLessThan(leftOnCenterHover.offsetX, restLeft.offsetX)
        XCTAssertGreaterThan(rightOnCenterHover.offsetX, restRight.offsetX)

        // Reduce Motion keeps geometry stationary while preserving spotlight state & zIndex elevation.
        let reducedHover = WeftBundleFanMotion.cardPose(position: -1, hoveredPosition: -1, cardCount: 3, tileWidth: tileW, compact: false, reduceMotion: true)
        XCTAssertEqual(reducedHover.offsetX, restLeft.offsetX)
        XCTAssertEqual(reducedHover.offsetY, restLeft.offsetY)
        XCTAssertEqual(reducedHover.angle, restLeft.angle)
        XCTAssertEqual(reducedHover.scale, restLeft.scale)
        XCTAssertTrue(reducedHover.isSpotlight)
        XCTAssertGreaterThan(reducedHover.zIndex, restCenter.zIndex)
    }

    func testBundleFanHitTestingHandsOffCleanlyBetweenOverlappingCardsWithoutSticking() {
        let stageSize = CGSize(width: 720, height: 266)
        let tileSize = CGSize(width: 220, height: 180)
        let positions = [-1, 1, 0]
        let cx = stageSize.width * 0.5
        let cy = stageSize.height * 0.5

        // 1. Entering the leftmost card (`-1`) from rest focuses `-1`.
        let onLeft = WeftBundleFanMotion.hitTestPosition(
            point: CGPoint(x: cx - 170, y: cy),
            stageSize: stageSize,
            positions: positions,
            currentHoveredPosition: nil,
            tileSize: tileSize,
            compact: false,
            reduceMotion: false
        )
        XCTAssertEqual(onLeft, -1)

        // 2. Moving from leftmost card (`-1`) onto the middle card (`0`) must immediately release `-1` and focus `0`.
        let centerPoint = CGPoint(x: cx + 10, y: cy)
        let movedToCenter = WeftBundleFanMotion.hitTestPosition(
            point: centerPoint,
            stageSize: stageSize,
            positions: positions,
            currentHoveredPosition: -1,
            tileSize: tileSize,
            compact: false,
            reduceMotion: false
        )
        XCTAssertEqual(movedToCenter, 0)

        // 3. Re-evaluating at the exact handoff point after focus shifts to `0` must stay solidly on `0` (no flicker).
        let stableOnCenter = WeftBundleFanMotion.hitTestPosition(
            point: centerPoint,
            stageSize: stageSize,
            positions: positions,
            currentHoveredPosition: 0,
            tileSize: tileSize,
            compact: false,
            reduceMotion: false
        )
        XCTAssertEqual(stableOnCenter, 0)

        // 4. Moving to the rightmost card (`+1`) focuses `+1`, and moving to empty margin clears hover to `nil`.
        let movedToRight = WeftBundleFanMotion.hitTestPosition(
            point: CGPoint(x: cx + 175, y: cy),
            stageSize: stageSize,
            positions: positions,
            currentHoveredPosition: 0,
            tileSize: tileSize,
            compact: false,
            reduceMotion: false
        )
        XCTAssertEqual(movedToRight, 1)

        let outsideCards = WeftBundleFanMotion.hitTestPosition(
            point: CGPoint(x: 8, y: 8),
            stageSize: stageSize,
            positions: positions,
            currentHoveredPosition: 1,
            tileSize: tileSize,
            compact: false,
            reduceMotion: false
        )
        XCTAssertNil(outsideCards)
    }
}
