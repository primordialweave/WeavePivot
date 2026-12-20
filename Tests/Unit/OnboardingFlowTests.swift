import AppKit
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeavePluginKit

@MainActor
final class OnboardingFlowTests: XCTestCase {
    func testOnboardingModelNavigationTracksDirectionAndBounds() {
        let model = OnboardingModel()
        XCTAssertEqual(model.currentAct, .tuneJade)
        XCTAssertFalse(model.goPrevious())

        XCTAssertTrue(model.goNext())
        XCTAssertEqual(model.currentAct, .wakeIsland)
        XCTAssertEqual(model.transitionDirection, 1)

        model.jump(to: .privacyPact)
        XCTAssertEqual(model.currentAct, .privacyPact)
        XCTAssertEqual(model.transitionDirection, 1)
        XCTAssertFalse(model.goNext())

        XCTAssertTrue(model.goPrevious())
        XCTAssertEqual(model.currentAct, .setStage)
        XCTAssertEqual(model.transitionDirection, -1)

        model.markIslandAwakened()
        XCTAssertTrue(model.islandAwakened)
        model.markIslandAwakened()
        XCTAssertTrue(model.islandAwakened)

        model.reset(
            hasPhysicalNotch: true,
            activeProfile: .coding,
            launchAtLoginEnabled: true,
            isReplay: true
        )
        XCTAssertEqual(model.currentAct, .tuneJade)
        XCTAssertTrue(model.hasPhysicalNotch)
        XCTAssertEqual(model.selectedProfile, .coding)
        XCTAssertTrue(model.launchAtLoginEnabled)
        XCTAssertTrue(model.isReplaySession)
        XCTAssertFalse(model.islandAwakened)
        XCTAssertFalse(model.welcomeCardDelivered)
    }

    func testOnboardingGeometryCentersAndClampsSafelyAcrossDisplaySizes() {
        XCTAssertGreaterThan(OnboardingGeometry.idealSize.width, OnboardingGeometry.idealSize.height)

        let standard = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let standardFrame = OnboardingGeometry.centeredFrame(in: standard)
        XCTAssertEqual(standardFrame.size, OnboardingGeometry.idealSize)
        XCTAssertEqual(standardFrame.midX, standard.midX, accuracy: 1.0)
        XCTAssertTrue(standard.contains(standardFrame))

        // Headless CI display baseline (1024x768)
        let ciDisplay = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let ciFrame = OnboardingGeometry.centeredFrame(in: ciDisplay)
        XCTAssertEqual(ciFrame.size, OnboardingGeometry.idealSize)
        XCTAssertTrue(ciDisplay.contains(ciFrame))

        // Constrained small viewport must clamp inside visible bounds cleanly
        let tinyDisplay = CGRect(x: 10, y: 20, width: 600, height: 420)
        let tinyFrame = OnboardingGeometry.centeredFrame(in: tinyDisplay)
        XCTAssertLessThanOrEqual(tinyFrame.width, tinyDisplay.width - 32)
        XCTAssertLessThanOrEqual(tinyFrame.height, tinyDisplay.height - 32)
        XCTAssertTrue(tinyDisplay.contains(tinyFrame))
    }

    func testDeliverOnboardingWelcomeCardNeverLocksIslandLivePreviewMode() async {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }

        controller.islandHost.setLivePreviewMode(.compact)
        XCTAssertEqual(controller.islandHost.livePreviewMode, .compact)

        await controller.deliverOnboardingWelcomeCard(fromScreenPoint: CGPoint(x: 320, y: 320))
        XCTAssertEqual(
            controller.islandHost.livePreviewMode,
            .off,
            "Onboarding must never leave IslandStageHost locked in Settings livePreviewMode."
        )
    }

    func testFeaturedProfileCardsUseDistinctIconsAndCuratedMaterialsMatchDesignBudget() {
        let specs = OnboardingProfileCardSpec.featured
        XCTAssertEqual(specs.count, 3)
        XCTAssertEqual(Set(specs.map(\.icon)).count, 3, "Each WorkspaceProfile card must use a distinct JadeIconName (JUI-15).")
        XCTAssertEqual(OnboardingModel.curatedMaterials.count, 6)
        XCTAssertEqual(Set(OnboardingModel.curatedMaterials).count, 6)
        XCTAssertEqual(OnboardingModel.featuredPermissions, [.accessibility, .screenRecording, .pasteboardRead])
    }

    func testDeliverOnboardingWelcomeCardInsertsSingleNonDestructiveInlineDeskAsset() async throws {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }

        await controller.deliverOnboardingWelcomeCard(fromScreenPoint: nil)
        let firstAssets = try await controller.deskStore.repository.query(
            AssetQuery(scope: .deskResident, limit: 20)
        )
        let matchingFirst = firstAssets.filter { $0.contentFingerprint == "weavepivot.onboarding.welcome.v1" }
        XCTAssertEqual(matchingFirst.count, 1)
        let sample = try XCTUnwrap(matchingFirst.first)
        XCTAssertEqual(sample.kind, .text)
        XCTAssertFalse(sample.payloadLocation.isExternalUserFile)
        XCTAssertTrue(sample.scopes.contains(.deskResident))

        // Replaying the Act 2 flight must upsert idempotently without duplicating Desk cards.
        await controller.deliverOnboardingWelcomeCard(fromScreenPoint: CGPoint(x: 320, y: 320))
        let secondAssets = try await controller.deskStore.repository.query(
            AssetQuery(scope: .deskResident, limit: 20)
        )
        let matchingSecond = secondAssets.filter { $0.contentFingerprint == "weavepivot.onboarding.welcome.v1" }
        XCTAssertEqual(matchingSecond.count, 1)
    }

    func testCompletionUpdatesSettingsAndHelpMenuExposesReplayEntry() throws {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }

        XCTAssertTrue(controller.settingsStore.current.needsOnboarding)
        controller.markOnboardingCompleted()
        XCTAssertFalse(controller.settingsStore.current.needsOnboarding)
        XCTAssertEqual(
            controller.settingsStore.current.completedOnboardingVersion,
            PersistedPreferences.currentOnboardingVersion
        )

        controller.menus.relabel()
        let helpMenu = try XCTUnwrap(controller.menus.mainMenuSection(.help))
        let replayItem = helpMenu.items.first { $0.identifier?.rawValue == "menubar.help.onboarding" }
        XCTAssertNotNil(replayItem)
        XCTAssertEqual(replayItem?.action, #selector(ApplicationController.openOnboardingGuide(_:)))
    }

    func testCapturePermissionGuidanceRoutesToDraggableFloatingPermissionCenter() {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }
        controller.wirePluginCallbacks()

        XCTAssertNotNil(controller.captureCoordinator.onRequestScreenRecordingGuidance)
        XCTAssertFalse(controller.permissionCenter.model.isPresented)

        controller.captureCoordinator.openPermissionSettings()

        XCTAssertTrue(controller.permissionCenter.model.isPresented)
        XCTAssertEqual(controller.permissionCenter.model.focusedPermission, .screenRecording)
        XCTAssertTrue(
            controller.permissionCenter.model.snapshot.shouldShowDragHeroCard(
                focusedPermission: controller.permissionCenter.model.focusedPermission
            ),
            "Screen Recording guidance must show the draggable app icon card inside Permission Center."
        )

        controller.permissionCenter.dismiss(immediate: true)
        XCTAssertFalse(controller.permissionCenter.model.isPresented)

        controller.captureCoordinator.requestPermissionPrompt()
        XCTAssertTrue(controller.permissionCenter.model.isPresented)
        XCTAssertEqual(controller.permissionCenter.model.focusedPermission, .screenRecording)
    }
}
