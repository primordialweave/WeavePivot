import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveDesignSystem

@MainActor
final class AccessibilityContrastAndTypographyTests: XCTestCase {
    private func makeTempDirectory(label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-phase5-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - 1. Batch 5A (`P2-21`): `JadePalette` Increase Contrast & WCAG AA+/AAA Verification

    func testJadePaletteHighContrastMeetsWCAGContrastThresholds() {
        XCTAssertEqual(JadePalette.AdaptiveToken.allCases.count, 17)

        for isDark in [false, true] {
            let mode = isDark ? "dark" : "light"
            let milkyHC = JadePalette.resolvedSRGB(for: .milky, isDark: isDark, highContrast: true)
            let pearlHC = JadePalette.resolvedSRGB(for: .pearl, isDark: isDark, highContrast: true)
            let mistHC = JadePalette.resolvedSRGB(for: .celadonMist, isDark: isDark, highContrast: true)
            let inkHC = JadePalette.resolvedSRGB(for: .ink, isDark: isDark, highContrast: true)
            let secondaryHC = JadePalette.resolvedSRGB(for: .secondaryInk, isDark: isDark, highContrast: true)
            let mutedHC = JadePalette.resolvedSRGB(for: .muted, isDark: isDark, highContrast: true)
            let dividerHC = JadePalette.resolvedSRGB(for: .divider, isDark: isDark, highContrast: true)
            let deepHC = JadePalette.resolvedSRGB(for: .deep, isDark: isDark, highContrast: true)

            // Primary ink achieves WCAG AAA (>= 16:1) on milky, pearl, and celadonMist under Increase Contrast.
            for (surfaceName, surface) in [("milky", milkyHC), ("pearl", pearlHC), ("celadonMist", mistHC)] {
                XCTAssertGreaterThanOrEqual(
                    inkHC.contrastRatio(with: surface),
                    16.0,
                    "ink vs \(surfaceName) (\(mode) HC) must exceed 16:1"
                )
            }

            // Secondary ink & deep achieve WCAG AAA (>= 7.0:1) on milky and pearl under Increase Contrast.
            for (surfaceName, surface) in [("milky", milkyHC), ("pearl", pearlHC)] {
                XCTAssertGreaterThanOrEqual(
                    secondaryHC.contrastRatio(with: surface),
                    7.0,
                    "secondaryInk vs \(surfaceName) (\(mode) HC) must exceed 7.0:1"
                )
                XCTAssertGreaterThanOrEqual(
                    deepHC.contrastRatio(with: surface),
                    7.0,
                    "deep vs \(surfaceName) (\(mode) HC) must exceed 7.0:1"
                )
                XCTAssertGreaterThanOrEqual(
                    mutedHC.contrastRatio(with: surface),
                    7.0,
                    "muted vs \(surfaceName) (\(mode) HC) must meet WCAG AAA (>= 7.0:1)"
                )
                XCTAssertGreaterThanOrEqual(
                    dividerHC.contrastRatio(with: surface),
                    3.0,
                    "divider vs \(surfaceName) (\(mode) HC) must meet UI component boundary 3.0:1"
                )
            }

            // High-contrast secondary/muted/divider must strictly increase contrast over standard mode on milky.
            let milkyStd = JadePalette.resolvedSRGB(for: .milky, isDark: isDark, highContrast: false)
            let mutedStd = JadePalette.resolvedSRGB(for: .muted, isDark: isDark, highContrast: false)
            let dividerStd = JadePalette.resolvedSRGB(for: .divider, isDark: isDark, highContrast: false)
            XCTAssertGreaterThan(
                mutedHC.contrastRatio(with: milkyHC),
                mutedStd.contrastRatio(with: milkyStd),
                "muted contrast must increase under Increase Contrast (\(mode))"
            )
            XCTAssertGreaterThan(
                dividerHC.contrastRatio(with: milkyHC),
                dividerStd.contrastRatio(with: milkyStd),
                "divider contrast must increase under Increase Contrast (\(mode))"
            )
        }
    }

    // MARK: - 2. Batch 5A (`P2-21`): `JadeFocusRingModifier` System Keyboard Focus Indicator Resolution

    func testJadeFocusRingModifierUsesSystemFocusIndicatorInHighContrast() {
        let standardFocused = JadeFocusRingModifier<Capsule>.resolvedParameters(highContrast: false)
        XCTAssertFalse(standardFocused.usesSystemFocusIndicator)
        XCTAssertEqual(standardFocused.lineWidth, 1.8, accuracy: 0.001)
        XCTAssertEqual(standardFocused.shadowRadius, 3.5, accuracy: 0.001)

        let hcFocused = JadeFocusRingModifier<Capsule>.resolvedParameters(highContrast: true)
        XCTAssertTrue(hcFocused.usesSystemFocusIndicator)
        XCTAssertEqual(hcFocused.lineWidth, 2.5, accuracy: 0.001)
        XCTAssertEqual(hcFocused.shadowRadius, 0.0, accuracy: 0.001)

        // ScrollView bleed around JadeTextField (outset = 1.5) must accommodate both the outset stroke
        // and the standard soft halo so focused inputs are never clipped by enclosing ScrollViews.
        let textFieldOutset: CGFloat = 1.5
        let bleed = JadeFocusRingModifier<RoundedRectangle>.scrollViewportBleed(outset: textFieldOutset)
        XCTAssertGreaterThanOrEqual(bleed, textFieldOutset + standardFocused.shadowRadius)
        XCTAssertGreaterThanOrEqual(bleed, textFieldOutset + hcFocused.lineWidth)
        XCTAssertEqual(bleed, 6.0, accuracy: 0.001)
    }

    // MARK: - 3. Batch 5A (`P2-21`): `JadeTypographyScale` & `@Environment(\.jadeTypography)`

    func testJadeTypographyScaleEnvironmentDerivesFromJadeAppearanceAndSupportsExplicitOverride() throws {
        let compact = JadeTypographyScale(uiScale: 0.90, codeScale: 0.90)
        let standard = JadeTypographyScale(uiScale: 1.00, codeScale: 1.00)
        let large = JadeTypographyScale(uiScale: 1.20, codeScale: 1.25)

        XCTAssertNotEqual(compact, standard)
        XCTAssertNotEqual(standard, large)
        XCTAssertEqual(
            JadeTypographyScale(uiScale: 0.20, codeScale: 9.0),
            JadeTypographyScale(uiScale: Double(JadeTypographyScale.minScale), codeScale: Double(JadeTypographyScale.maxScale))
        )

        var env = EnvironmentValues()
        XCTAssertEqual(env.jadeTypography, .standard)

        // Updating `jadeAppearance` automatically propagates to `jadeTypography` without global lock mutation.
        let largestUI = try XCTUnwrap(InterfaceFontScale.allCases.last)
        let largestCode = try XCTUnwrap(CodeFontScale.allCases.last)
        var customAppearance = AppearancePreferences.defaults
        customAppearance.fontScale = largestUI
        customAppearance.codeFontScale = largestCode
        env.jadeAppearance = customAppearance
        XCTAssertEqual(env.jadeTypography.uiScale, largestUI.multiplier, accuracy: 0.001)
        XCTAssertEqual(env.jadeTypography.codeScale, largestCode.multiplier, accuracy: 0.001)

        // Explicit `jadeTypography` override takes precedence over `jadeAppearance`.
        let custom = JadeTypographyScale(uiScale: 0.92, codeScale: 1.08)
        env.jadeTypography = custom
        XCTAssertEqual(env.jadeTypography, custom)
    }

    // MARK: - 4. Batch 5B (`P2-22`): Canonical `JadeKeycapBadge` & `JadeSearchDebouncer`

    func testJadeSearchDebouncerCoalescesFlushesAndCancelsDeterministically() async throws {
        let debouncer = JadeSearchDebouncer(delayMilliseconds: 80)
        var committed: [String] = []

        debouncer.submit("w") { committed.append($0) }
        debouncer.submit("we") { committed.append($0) }
        debouncer.submit("weave") { committed.append($0) }

        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(committed, ["weave"])

        debouncer.submit("pending") { committed.append($0) }
        debouncer.flushImmediately("immediate") { committed.append($0) }
        XCTAssertEqual(committed, ["weave", "immediate"])

        debouncer.submit("cancelled") { committed.append($0) }
        debouncer.cancel()
        try await Task.sleep(for: .milliseconds(130))
        XCTAssertEqual(committed, ["weave", "immediate"])

        _ = JadeKeycapBadge("⌘K", tone: .standard)
        _ = JadeKeycapBadge("⏎", tone: .onDark)
    }

    // MARK: - 5. Batch 5C: `ApplicationController.localizedPluginText` Resolves Plugin Bundle Strings

    func testLocalizedPluginTextResolvesExternalPluginStringCatalogBeforeHostFallback() throws {
        let tempDir = try makeTempDirectory(label: "plugin-l10n")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let xcstringsURL = tempDir.appendingPathComponent("Localizable.xcstrings")
        let payload = """
        {
          "sourceLanguage": "en",
          "strings": {
            "ext.demo.setting.title": {
              "localizations": {
                "en": { "stringUnit": { "state": "translated", "value": "External Webhook Endpoint" } },
                "zh-Hans": { "stringUnit": { "state": "translated", "value": "外部回调端点" } }
              }
            },
            "ext.demo.shortcut.run": {
              "localizations": {
                "en": { "stringUnit": { "state": "translated", "value": "Run Demo Action" } },
                "zh-Hans": { "stringUnit": { "state": "translated", "value": "运行演示动作" } }
              }
            }
          },
          "version": "1.0"
        }
        """
        try Data(payload.utf8).write(to: xcstringsURL, options: .atomic)

        let catalog = PluginStringCatalog.load(from: xcstringsURL)
        let controller = ApplicationController(automated: true)
        controller.pluginLocalizer.register(pluginID: "com.test.extdemo", catalog: catalog)

        _ = controller.state.apply(.chooseLanguage(.en))
        XCTAssertEqual(
            controller.localizedPluginText("ext.demo.setting.title", pluginID: "com.test.extdemo"),
            "External Webhook Endpoint"
        )
        XCTAssertEqual(
            controller.localizedPluginText("ext.demo.shortcut.run", pluginID: "com.test.extdemo"),
            "Run Demo Action"
        )
        // Contrast with `controller.text(...)` which would only return the raw key for external plugins:
        XCTAssertEqual(controller.text("ext.demo.setting.title"), "ext.demo.setting.title")

        _ = controller.state.apply(.chooseLanguage(.zhHans))
        XCTAssertEqual(
            controller.localizedPluginText("ext.demo.setting.title", pluginID: "com.test.extdemo"),
            "外部回调端点"
        )
        XCTAssertEqual(
            controller.localizedPluginText("ext.demo.shortcut.run", pluginID: "com.test.extdemo"),
            "运行演示动作"
        )
    }

    // MARK: - 6. Batch 5C: Unscaled Transparent PNG -> JPEG Composites onto Opaque White

    func testUnscaledTransparentPNGToJPEGCompositesOntoOpaqueWhiteBackground() throws {
        let width = 24
        let height = 24
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("Failed to allocate RGBA test bitmap context")
            return
        }
        // Leave outer canvas completely transparent (0, 0, 0, 0) and paint only a small opaque center square.
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(red: 0.2, green: 0.6, blue: 0.5, alpha: 1.0)
        ctx.fill(CGRect(x: 8, y: 8, width: 8, height: 8))

        guard let cgImage = ctx.makeImage() else {
            XCTFail("Failed to build transparent CGImage")
            return
        }
        let pngData = NSMutableData()
        guard let pngDest = CGImageDestinationCreateWithData(pngData, UTType.png.identifier as CFString, 1, nil) else {
            XCTFail("Failed to create PNG destination")
            return
        }
        CGImageDestinationAddImage(pngDest, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(pngDest))

        // Convert to JPEG with `maxPixelDimension: nil` (unscaled path!).
        let service = ImageConversionService()
        let converted = try service.convert(
            imageData: pngData as Data,
            sourceName: "transparent-badge.png",
            options: ImageConversionOptions(
                format: .jpeg,
                compressionQuality: 1.0,
                maxPixelDimension: nil,
                stripMetadata: true
            )
        )
        XCTAssertEqual(converted.pixelWidth, width)
        XCTAssertEqual(converted.pixelHeight, height)

        guard let jpegSource = CGImageSourceCreateWithData(converted.data as CFData, nil),
              let decodedJPEG = CGImageSourceCreateImageAtIndex(jpegSource, 0, nil) else {
            XCTFail("Failed to decode converted JPEG")
            return
        }

        var pixel = [UInt8](repeating: 0, count: 4)
        guard let sampleCtx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            XCTFail("Failed to create 1x1 sampling context")
            return
        }
        // Draw corner pixel (1, 1) which was 100% transparent in the source PNG.
        sampleCtx.draw(decodedJPEG, in: CGRect(x: -1, y: -1, width: width, height: height))
        XCTAssertGreaterThanOrEqual(pixel[0], 250, "Transparent corner red channel must be composited onto white, got \(pixel[0])")
        XCTAssertGreaterThanOrEqual(pixel[1], 250, "Transparent corner green channel must be composited onto white, got \(pixel[1])")
        XCTAssertGreaterThanOrEqual(pixel[2], 250, "Transparent corner blue channel must be composited onto white, got \(pixel[2])")
    }

    // MARK: - 7. Batch 5C: `FloatingPouchHost` Updates Target Frame & Display ID Across Reused Presentations

    func testFloatingPouchHostUpdatesTargetCenterAndDisplayIDAcrossRepeatedPresentations() throws {
        let tempDir = try makeTempDirectory(label: "pouch")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let sampleURL = tempDir.appendingPathComponent("note.txt")
        try Data("hello".utf8).write(to: sampleURL)

        var recordedDrops: [([URL], CGPoint, UInt32?)] = []
        let host = FloatingPouchHost(
            localize: { $0 },
            onFilesDropped: { urls, center, displayID in
                recordedDrops.append((urls, center, displayID))
            }
        )

        let screenA = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let screenB = CGRect(x: 1440, y: 0, width: 2560, height: 1440)

        // First presentation on display 101, then re-present at a new pointer on display 202 without dismissing first.
        host.present(
            near: CGPoint(x: 220, y: 300),
            on: nil,
            displayIDOverride: 101,
            visibleFrameOverride: screenA,
            presentsWindow: false
        )
        host.present(
            near: CGPoint(x: 2100, y: 760),
            on: nil,
            displayIDOverride: 202,
            visibleFrameOverride: screenB,
            presentsWindow: false
        )

        let expectedFrameB = CursorShakeDetector.pouchFrame(
            near: CGPoint(x: 2100, y: 760),
            visibleFrame: screenB,
            size: FloatingPouchHost.pouchDimension
        )
        XCTAssertEqual(host.currentTargetFrame, expectedFrameB)
        XCTAssertEqual(host.currentDisplayID, 202)

        XCTAssertTrue(host.handleDroppedFiles([sampleURL]))
        XCTAssertFalse(host.isVisible)
        XCTAssertNil(host.currentDisplayID)
        XCTAssertEqual(recordedDrops.count, 1)
        XCTAssertEqual(recordedDrops[0].0, [sampleURL])
        XCTAssertEqual(recordedDrops[0].1.x, expectedFrameB.midX, accuracy: 0.5)
        XCTAssertEqual(recordedDrops[0].1.y, expectedFrameB.midY, accuracy: 0.5)
        XCTAssertEqual(recordedDrops[0].2, 202)
    }

    // MARK: - 8. Batch 5C: `ReturnFlightController.dismissAll()` Cancels Scheduled Tasks & Suppresses Callbacks

    func testReturnFlightControllerDismissAllCancelsScheduledTasksAndSuppressesLateCallbacks() async throws {
        let controller = ReturnFlightController()
        var nearArrivalCount = 0
        var arrivedCount = 0

        controller.present(
            from: CGPoint(x: 420, y: 360),
            to: CGPoint(x: 720, y: 888),
            screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            sourceScreenID: 1,
            islandScreenID: 1,
            reduceMotion: false,
            onNearArrival: { nearArrivalCount += 1 },
            onArrived: { arrivedCount += 1 }
        )

        XCTAssertEqual(controller.activeWindowCount, 1)
        XCTAssertEqual(controller.activeScheduledTaskCount, 2)

        // Immediately dismiss before either ~205ms near-arrival or 360ms safety deadline elapses.
        controller.dismissAll()
        XCTAssertEqual(controller.activeWindowCount, 0)
        XCTAssertEqual(controller.activeScheduledTaskCount, 0)

        try await Task.sleep(for: .milliseconds(420))
        XCTAssertEqual(nearArrivalCount, 0, "onNearArrival must not fire after dismissAll()")
        XCTAssertEqual(arrivedCount, 0, "onArrived must not fire after dismissAll()")
    }
}
