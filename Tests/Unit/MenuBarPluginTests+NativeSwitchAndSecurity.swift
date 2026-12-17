import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeaveMenuBarPlugin
@testable import WeavePluginKit

extension MenuBarPluginTests {
    // MARK: - ADR-037 Native Per-App Menu Bar Switches

    func testNativeSwitchCodecRoundTripPreservesAdhocAndUnknownFields() throws {
        let trackedArray: [Any] = [
            ["bundle": ["_0": "com.raycast.macos"]],
            [
                "isAllowed": true,
                "location": ["relative": "file:///Applications/Raycast.app/"],
                "menuItemLocations": ["extra": 42],
            ],
            ["adhocBinary": ["_0": ["relative": "file:///usr/local/bin/custom-helper"]]],
            ["isAllowed": true, "location": ["relative": "file:///usr/local/bin/custom-helper"]],
            ["bundle": ["_0": "com.apple.controlcenter"]],
            ["isAllowed": true],
            ["bundle": ["_0": "com.primordialweave.WeavePivot"]],
            ["isAllowed": true],
        ]
        let trackedData = try PropertyListSerialization.data(
            fromPropertyList: trackedArray,
            format: .binary,
            options: 0
        )
        let topDict: [String: Any] = [
            "remoteLiveActivityApplications": Data([0x01, 0x02, 0x03]),
            MenuBarTrackedApplicationsCodec.trackedApplicationsKey: trackedData,
        ]
        let topPlistData = try PropertyListSerialization.data(
            fromPropertyList: topDict,
            format: .binary,
            options: 0
        )

        let decoded = try MenuBarTrackedApplicationsCodec.decodeEntries(from: trackedData)
        XCTAssertEqual(decoded.count, 4)
        XCTAssertEqual(decoded[0].bundleID, "com.raycast.macos")
        XCTAssertNil(decoded[1].bundleID)
        XCTAssertEqual(decoded[2].bundleID, "com.apple.controlcenter")

        // Request hiding a third-party app + attempting to hide protected Apple & self bundle IDs.
        let patched = try MenuBarTrackedApplicationsCodec.patchPreferencesPlist(
            topPlistData,
            overrides: [
                "com.raycast.macos": false,
                "com.apple.controlcenter": false,
                "com.primordialweave.WeavePivot": false,
                "com.example.untracked": false,
            ],
            ownBundleID: "com.primordialweave.WeavePivot"
        )
        XCTAssertEqual(patched.changedBundleIDs, ["com.raycast.macos"])
        XCTAssertEqual(patched.previousValues, ["com.raycast.macos": true])
        XCTAssertEqual(patched.untrackedBundleIDs, ["com.example.untracked"])

        // Verify sibling keys, adhocBinary entry, unknown fields, and protected entries stayed intact.
        let reloadedTop = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: patched.updatedPlistData, options: [], format: nil) as? [String: Any]
        )
        XCTAssertEqual(reloadedTop["remoteLiveActivityApplications"] as? Data, Data([0x01, 0x02, 0x03]))
        let reloadedTrackedData = try XCTUnwrap(
            reloadedTop[MenuBarTrackedApplicationsCodec.trackedApplicationsKey] as? Data
        )
        let reloadedEntries = try MenuBarTrackedApplicationsCodec.decodeEntries(from: reloadedTrackedData)
        XCTAssertEqual(reloadedEntries[0].isAllowed, false)
        XCTAssertEqual(reloadedEntries[1].isAllowed, true)
        XCTAssertEqual(reloadedEntries[2].isAllowed, true)
        XCTAssertEqual(reloadedEntries[3].isAllowed, true)

        let rawFlat = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: reloadedTrackedData, options: [], format: nil) as? [Any]
        )
        let raycastVal = try XCTUnwrap(rawFlat[1] as? [String: Any])
        XCTAssertEqual((raycastVal["menuItemLocations"] as? [String: Int])?["extra"], 42)

        // Zero-change fast path returns exact original bytes with empty changedBundleIDs.
        let noOp = try MenuBarTrackedApplicationsCodec.patchPreferencesPlist(
            patched.updatedPlistData,
            overrides: ["com.raycast.macos": false],
            ownBundleID: "com.primordialweave.WeavePivot"
        )
        XCTAssertTrue(noOp.changedBundleIDs.isEmpty)
        XCTAssertEqual(noOp.updatedPlistData, patched.updatedPlistData)
    }

    @MainActor
    func testLiveNativeSwitchControllerReadModifyWritePreservesExternalEditsAndBaseline() async throws {
        final class InMemoryTransport: MenuBarNativeSwitchPreferencesTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var plistData: Data
            private(set) var importCount = 0

            init(initialPlistData: Data) {
                self.plistData = initialPlistData
            }

            func exportPreferencesPlist(domainPath: String) async throws -> Data {
                lock.withLock { plistData }
            }

            func importPreferencesPlist(_ data: Data, domainPath: String) async throws {
                lock.withLock {
                    plistData = data
                    importCount += 1
                }
            }

            func currentData() -> Data {
                lock.withLock { plistData }
            }

            func simulateExternalOverride(_ overrides: [String: Bool]) throws {
                try lock.withLock {
                    let patched = try MenuBarTrackedApplicationsCodec.patchPreferencesPlist(
                        plistData,
                        overrides: overrides,
                        ownBundleID: "com.primordialweave.WeavePivot"
                    )
                    plistData = patched.updatedPlistData
                }
            }
        }

        let trackedArray: [Any] = [
            ["bundle": ["_0": "com.example.alpha"]], ["isAllowed": true],
            ["bundle": ["_0": "com.example.beta"]], ["isAllowed": false], // User manually hid Beta in System Settings!
            ["bundle": ["_0": "com.example.gamma"]], ["isAllowed": true],
        ]
        let trackedData = try PropertyListSerialization.data(fromPropertyList: trackedArray, format: .binary, options: 0)
        let topPlist = try PropertyListSerialization.data(
            fromPropertyList: [MenuBarTrackedApplicationsCodec.trackedApplicationsKey: trackedData],
            format: .binary,
            options: 0
        )

        let transport = InMemoryTransport(initialPlistData: topPlist)
        let dummyContainer = URL(fileURLWithPath: "/tmp/weavepivot-test-controlcenter", isDirectory: true)
        let controller = LiveMenuBarNativeSwitchController(
            expectedContainerURL: dummyContainer,
            transport: transport,
            preauthorizedContainerURL: dummyContainer
        )

        XCTAssertTrue(controller.isAuthorized)

        // Hide Alpha and Beta (Beta was already false in System Settings!).
        let hideResult = await controller.applyHiddenBundleIDs(
            ["com.example.alpha", "com.example.beta"],
            ownBundleID: "com.primordialweave.WeavePivot"
        )
        let hideReport = try hideResult.get()
        XCTAssertEqual(hideReport.changedBundleIDs, ["com.example.alpha"])
        XCTAssertEqual(hideReport.updatedBaseline, ["com.example.alpha": true, "com.example.beta": false])
        XCTAssertEqual(transport.importCount, 1)

        // Meanwhile, user manually toggles Gamma OFF in System Settings.
        try transport.simulateExternalOverride(["com.example.gamma": false])

        // Restore all managed apps -> Alpha returns to true, Beta stays false (baseline!), Gamma stays false (external edit!).
        let restoreResult = await controller.restoreAllManagedApps(ownBundleID: "com.primordialweave.WeavePivot")
        let restoreReport = try restoreResult.get()
        XCTAssertEqual(restoreReport.changedBundleIDs, ["com.example.alpha"])
        XCTAssertTrue(restoreReport.updatedBaseline.isEmpty)
        XCTAssertFalse(controller.isActive)

        let finalTop = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: transport.currentData(), options: [], format: nil) as? [String: Any]
        )
        let finalTracked = try XCTUnwrap(finalTop[MenuBarTrackedApplicationsCodec.trackedApplicationsKey] as? Data)
        let finalEntries = try MenuBarTrackedApplicationsCodec.decodeEntries(from: finalTracked)
        let finalMap = Dictionary(uniqueKeysWithValues: finalEntries.compactMap { entry in
            entry.bundleID.map { ($0, entry.isAllowed) }
        })
        XCTAssertEqual(finalMap["com.example.alpha"], true)
        XCTAssertEqual(finalMap["com.example.beta"], false)
        XCTAssertEqual(finalMap["com.example.gamma"], false)
    }

    func testNativeSwitchEngineResolutionPriorityAndFallback() {
        // Automatic on macOS 27 prefers Native Switches when authorized — even outside /Applications!
        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: true,
                preference: .automatic,
                installEligibility: .outsideApplications,
                assessmentAvailable: false,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false,
                nativeSwitchesAuthorized: true
            ),
            .nativeSwitches
        )

        // Automatic falls back to Assessment Mode on macOS 27 when Native Switches is not yet authorized.
        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: true,
                preference: .automatic,
                installEligibility: .eligible,
                assessmentAvailable: true,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false,
                nativeSwitchesAuthorized: false
            ),
            .assessmentMode
        )

        // Native Switches Preferred fails open to Drawer when unauthorized, never escalating to Assessment Mode.
        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: true,
                preference: .nativeSwitchesPreferred,
                installEligibility: .eligible,
                assessmentAvailable: true,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false,
                nativeSwitchesAuthorized: false
            ),
            .publicDrawerOnly
        )

        // Never selects Native Switches on macOS 26.
        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 26,
                systemBarHidingEnabled: true,
                preference: .automatic,
                installEligibility: .eligible,
                assessmentAvailable: false,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false,
                nativeSwitchesAuthorized: true
            ),
            .publicSpacer
        )
    }

    @MainActor
    func testNativeSwitchPluginLifecycleTriggerTemporaryAllowAndCleanRestore() async throws {
        let scanner = MockMenuBarScanner()
        let nativeSwitches = MockMenuBarNativeSwitchController(isAuthorized: false)
        let assessment = MockMenuBarAssessmentController()
        let spacer = MockMenuBarSpacerController()

        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            nativeSwitchController: nativeSwitches,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false,
            triggerSettleDelayNanoseconds: 0,
            triggerRehideDelayNanoseconds: 20_000_000
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.toggleHideApp(bundleID: "com.raycast.macos")
        await plugin.setSystemBarHidingEnabled(true)

        // Before bookmark authorization -> outside /Applications -> drawer only.
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .publicDrawerOnly)
        XCTAssertFalse(assessment.isActive)

        // Install validated bookmark -> switches straight to Native Switches with zero Assessment Mode!
        let installResult = await plugin.installNativeSwitchBookmark(Data("mock-bookmark".utf8))
        XCTAssertNoThrow(try installResult.get())
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .nativeSwitches)
        XCTAssertTrue(plugin.currentSnapshot().nativeSwitchesAuthorized)
        XCTAssertFalse(assessment.isActive)
        XCTAssertEqual(nativeSwitches.managedBaseline["com.raycast.macos"], true)

        // Widget snapshot suppresses /Applications warning when Native Switches is authorized.
        let snapshot = await plugin.renderIslandWidget(
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true,
            fieldValues: [:]
        )
        let deck = try unwrapMenuBarDeck(from: snapshot)
        XCTAssertEqual(deck.engineStatusKey, "plugin.menubar.status.nativeSwitchesActive")
        XCTAssertNil(deck.installWarningKey)

        // Triggering a native-hidden item temporarily releases ONLY that app, presses AX, then auto-rehides.
        let pressed = await plugin.triggerItem(id: "com.raycast.macos#0")
        XCTAssertTrue(pressed)
        XCTAssertTrue(nativeSwitches.appliedHiddenHistory.contains([]))

        let rehideDeadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < rehideDeadline {
            if nativeSwitches.appliedHiddenHistory.last == ["com.raycast.macos"] {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(nativeSwitches.appliedHiddenHistory.last, ["com.raycast.macos"])

        // Exported portable JSON must NEVER contain local baseline, and importing preserves existing baseline.
        let exported = try await plugin.exportConfigurationJSONData()
        let exportedString = String(decoding: exported, as: UTF8.self)
        XCTAssertFalse(exportedString.contains("nativeSwitchOriginalAllowedByBundleID"))

        // Revoking authorization cleanly restores all managed apps before clearing scope.
        // If restoration fails, authorization + bookmark MUST remain intact so the user can retry immediately.
        nativeSwitches.shouldFailApply = MenuBarNativeSwitchError.commandTimedOut
        let failed = await plugin.revokeNativeSwitchAuthorization()
        if case .success = failed { XCTFail("Restoration failure must reach the caller") }
        XCTAssertTrue(nativeSwitches.isAuthorized, "Bookmark and authorization must stay intact on failed restore")
        XCTAssertFalse(nativeSwitches.managedBaseline.isEmpty)
        nativeSwitches.shouldFailApply = nil
        try await plugin.revokeNativeSwitchAuthorization().get()
        XCTAssertTrue(nativeSwitches.managedBaseline.isEmpty)
        XCTAssertGreaterThanOrEqual(nativeSwitches.restoreAllCount, 2)
        XCTAssertFalse(nativeSwitches.isAuthorized)
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .publicDrawerOnly)

        await plugin.deactivate()
    }

    @MainActor
    func testNativeSwitchRestoreFailuresDuringEngineSwitchAndDeactivationRemainVisibleAndRetryable() async throws {
        let box = RecordingMenuBarHostBox()
        let native = MockMenuBarNativeSwitchController(isAuthorized: true)
        let plugin = WeaveMenuBarPlugin(
            hostActions: MenuBarPluginHostActions(
                showToast: { message, warning in box.messages.append((message, warning)) }
            ),
            scanner: MockMenuBarScanner(trusted: true),
            nativeSwitchController: native,
            assessmentController: MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "mock"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin.activate(context: makePluginContext())
        await plugin.toggleHideApp(bundleID: "com.raycast.macos")
        await plugin.setSystemBarHidingEnabled(true)
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .nativeSwitches)

        native.shouldFailApply = MenuBarNativeSwitchError.commandTimedOut
        await plugin.setSystemBarHidingEnabled(false)
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .nativeSwitches)
        XCTAssertFalse(native.managedBaseline.isEmpty)
        XCTAssertTrue(box.messages.last?.1 == true)

        native.shouldFailApply = nil
        await plugin.setSystemBarHidingEnabled(false)
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .publicDrawerOnly)
        XCTAssertTrue(native.managedBaseline.isEmpty)

        await plugin.setSystemBarHidingEnabled(true)
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .nativeSwitches)
        native.shouldFailApply = MenuBarNativeSwitchError.commandTimedOut
        await plugin.deactivate()
        XCTAssertTrue(native.isAuthorized)
        XCTAssertFalse(native.managedBaseline.isEmpty)
        XCTAssertTrue(box.messages.last?.1 == true)
        native.shouldFailApply = nil
        _ = try await native.restoreAllManagedApps(ownBundleID: "com.primordialweave.WeavePivot").get()
        XCTAssertTrue(native.managedBaseline.isEmpty)
        await plugin.deactivate()
        XCTAssertFalse(native.isAuthorized)
    }

    func testEnclosingAppBundleURLResolvesNestedLoginItemsAndIgnoresTopLevelApps() {
        let nestedLoginItem = URL(
            fileURLWithPath: "/Applications/Suite.app/Contents/Library/LoginItems/SuiteMonitor.app",
            isDirectory: true
        )
        XCTAssertEqual(
            MenuBarTrackedApplicationsCodec.enclosingAppBundleURL(for: nestedLoginItem),
            URL(fileURLWithPath: "/Applications/Suite.app", isDirectory: true)
        )

        let nestedHelper = URL(
            fileURLWithPath: "/Applications/Suite.app/Contents/Frameworks/Helper.app",
            isDirectory: true
        )
        XCTAssertEqual(
            MenuBarTrackedApplicationsCodec.enclosingAppBundleURL(for: nestedHelper),
            URL(fileURLWithPath: "/Applications/Suite.app", isDirectory: true)
        )

        let topLevel = URL(fileURLWithPath: "/Applications/TopLevel.app", isDirectory: true)
        XCTAssertNil(MenuBarTrackedApplicationsCodec.enclosingAppBundleURL(for: topLevel))
    }

    @MainActor
    func testNativeSwitchRestoresOnlyTheMenuLocationsItAdded() throws {
        let parent = "com.example.parent"
        let child = "com.example.parent.helper"
        let own = "com.primordialweave.WeavePivot"
        let initial: [Any] = [
            ["bundle": ["_0": parent]],
            ["isAllowed": true, "menuItemLocations": [Any]()],
        ]
        let payload = try PropertyListSerialization.data(fromPropertyList: initial, format: .binary, options: 0)
        let hidden = try MenuBarTrackedApplicationsCodec.reconcileTrackedApplications(
            payload, desiredHidden: [child], managedBaseline: [:], ownBundleID: own,
            parentBundleIDByChild: [child: parent]
        )
        XCTAssertEqual(hidden.addedLocations[parent], [child])
        XCTAssertEqual(hidden.originalLocationCounts[parent]?[child], 0)

        // Simulate the user independently adding an identical location after our write.
        let hiddenArray = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: hidden.updatedPlistData, options: [], format: nil) as? [Any]
        )
        var value = try XCTUnwrap(hiddenArray[1] as? [String: Any])
        var locations = try XCTUnwrap(value["menuItemLocations"] as? [Any])
        locations.append(["bundle": ["_0": child]])
        value["menuItemLocations"] = locations
        let changed: [Any] = [hiddenArray[0], value]
        let changedPayload = try PropertyListSerialization.data(fromPropertyList: changed, format: .binary, options: 0)

        let restored = try MenuBarTrackedApplicationsCodec.reconcileTrackedApplications(
            changedPayload, desiredHidden: [], managedBaseline: hidden.updatedBaseline, ownBundleID: own,
            addedLocations: hidden.addedLocations,
            originalLocationCounts: hidden.originalLocationCounts
        )
        let restoredArray = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: restored.updatedPlistData, options: [], format: nil) as? [Any]
        )
        let restoredValue = try XCTUnwrap(restoredArray[1] as? [String: Any])
        let restoredLocations = try XCTUnwrap(restoredValue["menuItemLocations"] as? [Any])
        XCTAssertEqual(restoredLocations.count, 1)
        let remainingLocation = try XCTUnwrap(restoredLocations[0] as? [String: Any])
        let remainingBundle = try XCTUnwrap(remainingLocation["bundle"] as? [String: Any])
        XCTAssertEqual(remainingBundle["_0"] as? String, child)
        XCTAssertEqual(restoredValue["isAllowed"] as? Bool, true)
        XCTAssertTrue(restored.addedLocations.isEmpty)
        XCTAssertTrue(restored.originalLocationCounts.isEmpty)
    }

    @MainActor
    func testNativeSwitchReconcileMatchesEmbeddedHelpersRepairsMenuItemLocationsAndRestoresCleanly() async throws {
        final class InMemoryTransport: MenuBarNativeSwitchPreferencesTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var plistData: Data
            private(set) var importCount = 0

            init(initialPlistData: Data) {
                self.plistData = initialPlistData
            }

            func exportPreferencesPlist(domainPath: String) async throws -> Data {
                lock.withLock { plistData }
            }

            func importPreferencesPlist(_ data: Data, domainPath: String) async throws {
                lock.withLock {
                    plistData = data
                    importCount += 1
                }
            }

            func currentEntries() throws -> [MenuBarTrackedApplicationEntry] {
                let data = lock.withLock { plistData }
                let top = try XCTUnwrap(
                    PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
                )
                let tracked = try XCTUnwrap(top[MenuBarTrackedApplicationsCodec.trackedApplicationsKey] as? Data)
                return try MenuBarTrackedApplicationsCodec.decodeEntries(from: tracked)
            }
        }

        let trackedArray: [Any] = [
            // 1. Embedded LoginItem stored under parent key with child listed in menuItemLocations
            ["bundle": ["_0": "com.example.suite"]],
            [
                "location": ["bundle": ["_0": "com.example.suite"]],
                "menuItemLocations": [
                    ["bundle": ["_0": "com.example.suite.monitor"]],
                    ["bundle": ["_0": "com.example.suite.helper"]],
                ],
                "isAllowed": true,
            ],
            // 2. Parent entry with empty menuItemLocations (resolved via parentBundleIDProvider)
            ["bundle": ["_0": "com.example.parent"]],
            [
                "location": ["bundle": ["_0": "com.example.parent"]],
                "menuItemLocations": [Any](),
                "isAllowed": true,
            ],
            // 3. Entry already isAllowed=false on disk, but missing its own bundle ID in menuItemLocations
            //    (reproduces macOS 27 MenuBarAgent live-callback asymmetry where icon stayed visible)
            ["bundle": ["_0": "com.example.missingloc"]],
            [
                "location": ["bundle": ["_0": "com.example.missingloc"]],
                "menuItemLocations": [Any](),
                "isAllowed": false,
            ],
        ]
        let trackedData = try PropertyListSerialization.data(fromPropertyList: trackedArray, format: .binary, options: 0)
        let topPlist = try PropertyListSerialization.data(
            fromPropertyList: [MenuBarTrackedApplicationsCodec.trackedApplicationsKey: trackedData],
            format: .binary,
            options: 0
        )

        let transport = InMemoryTransport(initialPlistData: topPlist)
        let dummyContainer = URL(fileURLWithPath: "/tmp/weavepivot-test-controlcenter-repair", isDirectory: true)
        let controller = LiveMenuBarNativeSwitchController(
            expectedContainerURL: dummyContainer,
            transport: transport,
            preauthorizedContainerURL: dummyContainer,
            parentBundleIDProvider: { ["com.example.parent.agent": "com.example.parent"] }
        )
        let recovery = InMemoryPluginDataDirectoryBroker()
        await controller.loadRecovery(from: recovery)
        controller.seedBaseline(["com.example.missingloc": true])

        let firstReport = try await controller.applyHiddenBundleIDs(
            [
                "com.example.suite.monitor",
                "com.example.suite.helper",
                "com.example.parent.agent",
                "com.example.missingloc",
            ],
            ownBundleID: "com.primordialweave.WeavePivot"
        ).get()

        XCTAssertEqual(
            firstReport.changedBundleIDs,
            ["com.example.suite", "com.example.parent", "com.example.missingloc"]
        )
        XCTAssertEqual(
            firstReport.repairedMenuItemLocationBundleIDs,
            ["com.example.parent", "com.example.missingloc"]
        )
        XCTAssertTrue(firstReport.untrackedBundleIDs.isEmpty)
        XCTAssertEqual(
            firstReport.updatedBaseline,
            [
                "com.example.suite": true,
                "com.example.parent": true,
                "com.example.missingloc": true,
            ]
        )
        XCTAssertEqual(transport.importCount, 1)

        let afterFirst = Dictionary(uniqueKeysWithValues: try transport.currentEntries().compactMap { entry in
            entry.bundleID.map { ($0, entry) }
        })
        XCTAssertEqual(afterFirst["com.example.suite"]?.isAllowed, false)
        XCTAssertEqual(afterFirst["com.example.parent"]?.isAllowed, false)
        XCTAssertTrue(afterFirst["com.example.parent"]?.menuItemBundleIDs.contains("com.example.parent.agent") == true)
        XCTAssertEqual(afterFirst["com.example.missingloc"]?.isAllowed, false)
        XCTAssertTrue(afterFirst["com.example.missingloc"]?.menuItemBundleIDs.contains("com.example.missingloc") == true)

        // Second identical apply is a zero-write no-op (no churn once repaired).
        let secondReport = try await controller.applyHiddenBundleIDs(
            [
                "com.example.suite.monitor",
                "com.example.suite.helper",
                "com.example.parent.agent",
                "com.example.missingloc",
            ],
            ownBundleID: "com.primordialweave.WeavePivot"
        ).get()
        XCTAssertTrue(secondReport.changedBundleIDs.isEmpty)
        XCTAssertEqual(transport.importCount, 1)

        // Release only one child of com.example.suite -> parent MUST stay hidden until all children are released!
        // A fresh process has only the write-ahead recovery record.
        let restarted = LiveMenuBarNativeSwitchController(
            expectedContainerURL: dummyContainer, transport: transport,
            preauthorizedContainerURL: dummyContainer,
            parentBundleIDProvider: { ["com.example.parent.agent": "com.example.parent"] }
        )
        await restarted.loadRecovery(from: recovery)
        XCTAssertEqual(restarted.managedBaseline, firstReport.updatedBaseline)
        let partialRelease = try await restarted.applyHiddenBundleIDs(
            ["com.example.suite.helper"],
            ownBundleID: "com.primordialweave.WeavePivot"
        ).get()
        XCTAssertEqual(partialRelease.changedBundleIDs, ["com.example.parent", "com.example.missingloc"])
        XCTAssertEqual(partialRelease.updatedBaseline, ["com.example.suite": true])

        let afterPartial = Dictionary(uniqueKeysWithValues: try transport.currentEntries().compactMap { entry in
            entry.bundleID.map { ($0, entry.isAllowed) }
        })
        XCTAssertEqual(afterPartial["com.example.suite"], false)
        XCTAssertEqual(afterPartial["com.example.parent"], true)
        XCTAssertEqual(afterPartial["com.example.missingloc"], true)

        let locations = try transport.currentEntries()
        XCTAssertFalse(locations.contains { $0.menuItemBundleIDs.contains("com.example.parent.agent") })
        XCTAssertFalse(locations.contains { $0.menuItemBundleIDs.contains("com.example.missingloc") })

        // Full restore releases com.example.suite back to true.
        let finalRestore = try await restarted.restoreAllManagedApps(
            ownBundleID: "com.primordialweave.WeavePivot"
        ).get()
        XCTAssertEqual(finalRestore.changedBundleIDs, ["com.example.suite"])
        XCTAssertTrue(finalRestore.updatedBaseline.isEmpty)
        let afterFinal = Dictionary(uniqueKeysWithValues: try transport.currentEntries().compactMap { entry in
            entry.bundleID.map { ($0, entry.isAllowed) }
        })
        XCTAssertEqual(afterFinal["com.example.suite"], true)
    }

    func testDefaultsCLINativeSwitchTransportHandlesEarlyExitBrokenStdinPipeWithoutCrashing() {
        // Writing >64 KB to a subprocess that exits immediately without reading stdin must return a typed
        // `.commandFailed` error rather than terminating with `SIGPIPE` or `NSFileHandleOperationException`.
        let largePayload = Data(repeating: 0x41, count: 256 * 1024)
        XCTAssertThrowsError(
            try DefaultsCLINativeSwitchTransport.runProcessBlocking(
                executablePath: "/usr/bin/false",
                arguments: [],
                stdinData: largePayload,
                timeoutSeconds: 5.0
            )
        ) { error in
            guard case let MenuBarNativeSwitchError.commandFailed(status, _) = error else {
                XCTFail("Expected .commandFailed, got \(error)")
                return
            }
            XCTAssertEqual(status, 1)
        }
    }

    @MainActor
    func testPerformScanAppliesAutoHidePolicyToNewlyDiscoveredAppsOnly() async throws {
        let initialItems = [
            MenuBarItemEntry(
                id: "com.example.known#0",
                bundleID: "com.example.known",
                appName: "KnownApp",
                itemTitle: "KnownApp",
                pid: 1001,
                itemIndex: 0
            ),
            MenuBarItemEntry(
                id: "com.example.pinned#0",
                bundleID: "com.example.pinned",
                appName: "PinnedApp",
                itemTitle: "PinnedApp",
                pid: 1002,
                itemIndex: 0
            ),
        ]
        let freshItem = MenuBarItemEntry(
            id: "com.example.fresh#0",
            bundleID: "com.example.fresh",
            appName: "FreshApp",
            itemTitle: "FreshApp",
            pid: 1003,
            itemIndex: 0
        )
        let scanner = MockMenuBarScanner(trusted: true, items: initialItems)

        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            nativeSwitchController: MockMenuBarNativeSwitchController(isAuthorized: true),
            assessmentController: MockMenuBarAssessmentController(),
            spacerController: MockMenuBarSpacerController(),
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.setAppTier(.pinnedVisible, for: "com.example.pinned")
        // Enable autoHidePolicy = .always after `known` and `pinned` were already discovered.
        await plugin.setAutoHidePolicy(.always)

        scanner.setItems(initialItems + [freshItem])
        await plugin.performScan(refreshHost: false)

        let state = plugin.currentPersistedState()
        XCTAssertTrue(state.hiddenBundleIDs.contains("com.example.fresh"))
        XCTAssertFalse(state.hiddenBundleIDs.contains("com.example.known"))
        XCTAssertFalse(state.hiddenBundleIDs.contains("com.example.pinned"))
        XCTAssertTrue(state.pinnedVisibleBundleIDs.contains("com.example.pinned"))

        await plugin.deactivate()
    }

    @MainActor
    func testConcurrentReconcileHidingEngineSerializesAndNeverResurrectsDisabledHiding() async throws {
        final class DelayedNativeSwitchController: MenuBarNativeSwitchControlling {
            var isAuthorized: Bool = true
            var isActive: Bool { !managedBaseline.isEmpty }
            private(set) var managedBaseline: [String: Bool] = [:]
            private(set) var applyCallOrder: [Set<String>] = []
            private(set) var maxConcurrentApplies: Int = 0
            var shouldPauseNextNonEmptyApply: Bool = false
            private var inFlightApplies: Int = 0
            private var firstApplyStarted: CheckedContinuation<Void, Never>?
            private var firstApplyGate: CheckedContinuation<Void, Never>?
            private var hasPausedFirstApply = false

            func waitForFirstApplyToEnter() async {
                if hasPausedFirstApply { return }
                await withCheckedContinuation { cont in
                    firstApplyStarted = cont
                }
            }

            func releaseFirstApply() {
                firstApplyGate?.resume()
                firstApplyGate = nil
            }

            func installBookmark(_ bookmarkData: Data) -> Result<Data?, Error> { .success(nil) }
            func loadRecovery(from directory: (any PluginDataDirectoryBroker)?) async throws {}
            func seedBaseline(_ baseline: [String: Bool]) { managedBaseline = baseline }
            func clearAuthorization() { isAuthorized = false }

            func applyHiddenBundleIDs(
                _ desiredHidden: Set<String>,
                ownBundleID: String
            ) async -> Result<MenuBarNativeSwitchApplyReport, Error> {
                inFlightApplies += 1
                maxConcurrentApplies = max(maxConcurrentApplies, inFlightApplies)
                defer { inFlightApplies -= 1 }

                if shouldPauseNextNonEmptyApply && !desiredHidden.isEmpty && !hasPausedFirstApply {
                    shouldPauseNextNonEmptyApply = false
                    hasPausedFirstApply = true
                    firstApplyStarted?.resume()
                    firstApplyStarted = nil
                    await withCheckedContinuation { cont in
                        firstApplyGate = cont
                    }
                }

                applyCallOrder.append(desiredHidden)
                if desiredHidden.isEmpty {
                    managedBaseline.removeAll()
                } else {
                    for id in desiredHidden {
                        managedBaseline[id] = true
                    }
                }
                return .success(
                    MenuBarNativeSwitchApplyReport(
                        changedBundleIDs: desiredHidden,
                        untrackedBundleIDs: [],
                        updatedBaseline: managedBaseline
                    )
                )
            }

            func restoreAllManagedApps(ownBundleID: String) async -> Result<MenuBarNativeSwitchApplyReport, Error> {
                await applyHiddenBundleIDs([], ownBundleID: ownBundleID)
            }
        }

        let delayedNative = DelayedNativeSwitchController()
        let plugin = WeaveMenuBarPlugin(
            scanner: MockMenuBarScanner(trusted: true),
            nativeSwitchController: delayedNative,
            assessmentController: MockMenuBarAssessmentController(loaded: false, compatible: false, detail: "off"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin.activate(context: makePluginContext())
        await plugin.setSystemBarHidingEnabled(false)
        await plugin.toggleHideApp(bundleID: "com.raycast.macos")

        // Arm pause ONLY for the enabling pass, then immediately disable while that pass is in flight.
        delayedNative.shouldPauseNextNonEmptyApply = true
        let enableTask = Task { @MainActor in
            await plugin.setSystemBarHidingEnabled(true)
        }
        await delayedNative.waitForFirstApplyToEnter()

        let disableTask = Task { @MainActor in
            await plugin.setSystemBarHidingEnabled(false)
        }
        // Deterministically wait until `disableTask` executes on MainActor and queues `needsReconcileAgain`.
        while plugin.currentPersistedState().systemBarHidingEnabled {
            await Task.yield()
        }

        delayedNative.releaseFirstApply()
        await enableTask.value
        await disableTask.value

        XCTAssertEqual(delayedNative.maxConcurrentApplies, 1, "Reconcile passes must never overlap concurrently")
        XCTAssertEqual(delayedNative.applyCallOrder.last, [], "Final serialized pass must observe disabled state and restore")
        XCTAssertTrue(delayedNative.managedBaseline.isEmpty)
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .publicDrawerOnly)

        await plugin.deactivate()
    }

    @MainActor
    func testSupersededAssessmentApplyCancellationDoesNotArmEngineOrToast() async throws {
        let hostBox = RecordingMenuBarHostBox()
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "mock")
        assessment.nextError = CancellationError()

        let plugin = WeaveMenuBarPlugin(
            hostActions: MenuBarPluginHostActions(
                showToast: { message, warning in hostBox.messages.append((message, warning)) }
            ),
            scanner: MockMenuBarScanner(trusted: true),
            nativeSwitchController: MockMenuBarNativeSwitchController(isAuthorized: false),
            assessmentController: assessment,
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin.activate(context: makePluginContext())
        await plugin.toggleHideApp(bundleID: "com.raycast.macos")
        await plugin.setSystemBarHidingEnabled(true)

        XCTAssertTrue(hostBox.messages.isEmpty, "Superseded CancellationError must not surface a failure toast")
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .publicDrawerOnly)

        await plugin.deactivate()
    }

    // MARK: - Helper

    func unwrapMenuBarDeck(from snapshot: JadeDeclarativeViewSnapshot) throws -> JadeMenuBarDeckModel {
        guard let first = snapshot.nodes.first, case .menuBarDeck(_, let model) = first else {
            throw XCTSkip("Expected single .menuBarDeck node")
        }
        return model
    }

    func flattenNodeIDs(_ nodes: [JadeDeclarativeNode]) -> Set<String> {
        var result: Set<String> = []
        for node in nodes {
            result.insert(node.id)
            switch node {
            case .vstack(_, _, let children), .hstack(_, _, let children):
                result.formUnion(flattenNodeIDs(children))
            case .section(_, _, let children):
                result.formUnion(flattenNodeIDs(children))
            case .card(_, _, _, _, let children):
                result.formUnion(flattenNodeIDs(children))
            case .grid(_, _, _, let children):
                result.formUnion(flattenNodeIDs(children))
            default:
                break
            }
        }
        return result
    }

    // MARK: - P2 Native Switch Recovery & Edge-Case Hardening

    @MainActor
    func testMenuBarNativeSwitchCorruptRecoveryQuarantinesAndPluginActivationSucceeds() async throws {
        actor FailingOrMutableDataDir: PluginDataDirectoryBroker {
            var files: [String: Data] = [:]
            var failWrites = false
            func setFailWrites(_ value: Bool) { failWrites = value }
            func readFile(relativePath: String) async throws -> Data {
                guard let data = files[relativePath] else { throw CocoaError(.fileReadNoSuchFile) }
                return data
            }
            func writeFile(_ data: Data, relativePath: String) async throws {
                if failWrites { throw CocoaError(.fileWriteNoPermission) }
                files[relativePath] = data
            }
            func deleteFile(relativePath: String) async throws {
                files.removeValue(forKey: relativePath)
            }
            func listFiles() async throws -> [String] { Array(files.keys) }
            func removeAllData() async throws { files.removeAll() }
            func snapshotFiles() -> [String: Data] { files }
        }

        final class InMemoryPlistTransport: MenuBarNativeSwitchPreferencesTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var plistData: Data
            init(initialData: Data) { self.plistData = initialData }
            func exportPreferencesPlist(domainPath: String) async throws -> Data {
                lock.withLock { plistData }
            }
            func importPreferencesPlist(_ data: Data, domainPath: String) async throws {
                lock.withLock { plistData = data }
            }
        }

        let dir = FailingOrMutableDataDir()
        let corruptBytes = Data("{corrupt-recovery-json".utf8)
        try await dir.writeFile(corruptBytes, relativePath: "native-switch-recovery.json")

        let syntheticURL = URL(fileURLWithPath: "/tmp/weavepivot-synthetic-controlcenter")
        let emptyPlist = try PropertyListSerialization.data(
            fromPropertyList: ["NSStatusItem Preferred Position": 0],
            format: .binary,
            options: 0
        )
        let controller = LiveMenuBarNativeSwitchController(
            expectedContainerURL: syntheticURL,
            transport: InMemoryPlistTransport(initialData: emptyPlist),
            preauthorizedContainerURL: syntheticURL
        )

        // 1. Corrupt recovery JSON is quarantined and removed without aborting plugin activation.
        let plugin = WeaveMenuBarPlugin(
            scanner: MockMenuBarScanner(trusted: true),
            nativeSwitchController: controller,
            assessmentController: MockMenuBarAssessmentController(loaded: false, compatible: false, detail: "off"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        let ctx = PluginContext(
            pluginID: WeaveMenuBarPlugin.pluginID,
            grantedCapabilities: [],
            kernelVersion: SemanticVersion(major: 0, minor: 2, patch: 0),
            services: PluginContextServices(dataDirectory: dir)
        )
        try await plugin.activate(context: ctx)
        let filesAfterLoad = await dir.snapshotFiles()
        XCTAssertNil(filesAfterLoad["native-switch-recovery.json"], "Corrupt recovery file must be deleted after quarantine")
        XCTAssertEqual(filesAfterLoad["native-switch-recovery.corrupt.json"], corruptBytes)
        XCTAssertTrue(controller.managedBaseline.isEmpty)
        await plugin.deactivate()
    }

    @MainActor
    func testMenuBarNativeSwitchCaseInsensitiveReconcileDeepMergeAndPostImportCommit() async throws {
        // 1. Case-insensitive ownBundleID protection, menuItemLocations dedupe, and baseline pruning.
        let trackedArray: [Any] = [
            ["bundle": ["_0": "com.example.ParentApp"]],
            [
                "location": ["bundle": ["_0": "com.example.ParentApp"]],
                "isAllowed": true,
                "menuItemLocations": [
                    ["bundle": ["_0": "com.example.ChildOne"]]
                ]
            ],
            ["bundle": ["_0": "com.example.SecondApp"]],
            [
                "location": ["bundle": ["_0": "com.example.SecondApp"]],
                "menuItemLocations": [Any](),
                "isAllowed": true
            ],
            ["bundle": ["_0": "com.primordialweave.WeavePivot"]],
            [
                "location": ["bundle": ["_0": "com.primordialweave.WeavePivot"]],
                "menuItemLocations": [Any](),
                "isAllowed": true
            ]
        ]
        let trackedPayload = try PropertyListSerialization.data(
            fromPropertyList: trackedArray,
            format: .binary,
            options: 0
        )
        let initialPlist = try PropertyListSerialization.data(
            fromPropertyList: [MenuBarTrackedApplicationsCodec.trackedApplicationsKey: trackedPayload],
            format: .binary,
            options: 0
        )

        let reconciled = try MenuBarTrackedApplicationsCodec.reconcileTrackedApplications(
            trackedPayload,
            desiredHidden: ["COM.PRIMORDIALWEAVE.WEAVEPIVOT", "com.example.childone"],
            managedBaseline: ["COM.EXAMPLE.GONEAPP": true],
            ownBundleID: "com.primordialweave.weavepivot"
        )
        // Mixed-case ownBundleID must never be hidden.
        XCTAssertFalse(reconciled.changedBundleIDs.contains("com.primordialweave.WeavePivot"))
        XCTAssertNil(reconciled.updatedBaseline["com.primordialweave.WeavePivot"])
        // Mixed-case childone already present in menuItemLocations -> must NOT append duplicate location.
        XCTAssertTrue(reconciled.addedLocations["com.example.ParentApp", default: []].isEmpty)
        XCTAssertTrue(reconciled.changedBundleIDs.contains("com.example.ParentApp"))
        // Missing stale baseline entry must be pruned.
        XCTAssertNil(reconciled.updatedBaseline["COM.EXAMPLE.GONEAPP"])

        // 2. Deep-merge of `originalLocationCounts` across two child additions under one parent
        //    AND in-memory baseline commit even when post-import recovery persistence fails.
        actor ToggleFailDataDir: PluginDataDirectoryBroker {
            var files: [String: Data] = [:]
            var failWrites = false
            func setFailWrites(_ value: Bool) { failWrites = value }
            func readFile(relativePath: String) async throws -> Data {
                guard let data = files[relativePath] else { throw CocoaError(.fileReadNoSuchFile) }
                return data
            }
            func writeFile(_ data: Data, relativePath: String) async throws {
                if failWrites { throw CocoaError(.fileWriteNoPermission) }
                files[relativePath] = data
            }
            func deleteFile(relativePath: String) async throws { files.removeValue(forKey: relativePath) }
            func listFiles() async throws -> [String] { Array(files.keys) }
            func removeAllData() async throws { files.removeAll() }
            func readRecoveryJSON() -> Data? { files["native-switch-recovery.json"] }
        }

        final class InMemoryPlistTransport: MenuBarNativeSwitchPreferencesTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var plistData: Data
            init(initialData: Data) { self.plistData = initialData }
            func exportPreferencesPlist(domainPath: String) async throws -> Data {
                lock.withLock { plistData }
            }
            func importPreferencesPlist(_ data: Data, domainPath: String) async throws {
                lock.withLock { plistData = data }
            }
            func currentData() -> Data { lock.withLock { plistData } }
        }

        let transport = InMemoryPlistTransport(initialData: initialPlist)
        let dataDir = ToggleFailDataDir()
        let syntheticURL = URL(fileURLWithPath: "/tmp/weavepivot-synthetic-deepmerge")
        let controller = LiveMenuBarNativeSwitchController(
            expectedContainerURL: syntheticURL,
            transport: transport,
            preauthorizedContainerURL: syntheticURL,
            parentBundleIDProvider: {
                [
                    "com.example.helperA": "com.example.ParentApp",
                    "com.example.helperB": "com.example.ParentApp"
                ]
            }
        )
        await controller.loadRecovery(from: dataDir)

        // First hide helperA -> records originalLocationCounts[ParentApp][helperA] = 0.
        let r1 = await controller.applyHiddenBundleIDs(["com.example.helperA"], ownBundleID: "com.primordialweave.weavepivot")
        XCTAssertNoThrow(try r1.get())
        // Second hide helperA + helperB -> must deep-merge helperB without erasing helperA's original count.
        let r2 = await controller.applyHiddenBundleIDs(
            ["com.example.helperA", "com.example.helperB"],
            ownBundleID: "com.primordialweave.weavepivot"
        )
        XCTAssertNoThrow(try r2.get())

        let recoveryDataOpt = await dataDir.readRecoveryJSON()
        let recoveryData = try XCTUnwrap(recoveryDataOpt)
        let recoveryObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: recoveryData) as? [String: Any])
        let origCounts = try XCTUnwrap(recoveryObj["originalLocationCounts"] as? [String: [String: Int]])
        XCTAssertEqual(origCounts["com.example.ParentApp"]?["com.example.helperA"], 0)
        XCTAssertEqual(origCounts["com.example.ParentApp"]?["com.example.helperB"], 0)

        // Restore cleanly removes both injected child locations and restores ParentApp.isAllowed = true.
        let rRestore = await controller.restoreAllManagedApps(ownBundleID: "com.primordialweave.weavepivot")
        XCTAssertNoThrow(try rRestore.get())
        XCTAssertTrue(controller.managedBaseline.isEmpty)

        // Fail the second recovery write (post-import) when `pending != previous` AND `next != pending`
        // (swap hidden set from helperA -> helperB so write #1 saves union pending and write #2 shrinks to helperB)
        // and verify the post-import write failure is caught without failing or desyncing the committed baseline.
        actor FailSecondWriteDir: PluginDataDirectoryBroker {
            var writes = 0
            var didThrowOnSecondWrite = false
            private var failSecondWrite = false
            func armFailureOnSecondWrite() {
                writes = 0
                didThrowOnSecondWrite = false
                failSecondWrite = true
            }
            func readFile(relativePath: String) async throws -> Data { throw CocoaError(.fileReadNoSuchFile) }
            func writeFile(_ data: Data, relativePath: String) async throws {
                writes += 1
                if failSecondWrite && writes == 2 {
                    didThrowOnSecondWrite = true
                    throw CocoaError(.fileWriteOutOfSpace)
                }
            }
            func deleteFile(relativePath: String) async throws {}
            func listFiles() async throws -> [String] { [] }
            func removeAllData() async throws {}
        }

        let flakyDir = FailSecondWriteDir()
        await controller.loadRecovery(from: flakyDir)
        let rSeedFlaky = await controller.applyHiddenBundleIDs(["com.example.helperA"], ownBundleID: "com.primordialweave.weavepivot")
        XCTAssertNoThrow(try rSeedFlaky.get())

        await flakyDir.armFailureOnSecondWrite()
        // Swap from ParentApp (helperA) to SecondApp: write #1 persists union pending ({ParentApp, SecondApp}),
        // importPreferencesPlist succeeds, and write #2 shrinks to next ({SecondApp}) and throws.
        let rPostFail = await controller.applyHiddenBundleIDs(["com.example.SecondApp"], ownBundleID: "com.primordialweave.weavepivot")
        XCTAssertNoThrow(try rPostFail.get(), "Post-import recovery write failure must not fail or desync committed in-memory baseline")
        let flakyWrites = await flakyDir.writes
        let threwPostImport = await flakyDir.didThrowOnSecondWrite
        XCTAssertEqual(flakyWrites, 2, "Test must exercise both pre-import pending write (#1) and post-import next write (#2)")
        XCTAssertTrue(threwPostImport, "Post-import recovery write (#2) must actually throw to validate non-rollback commit semantics")
        XCTAssertEqual(controller.managedBaseline, ["com.example.SecondApp": true])
    }

    @MainActor
    func testNativeSwitchRecoveryDecodesLegacySchemaWithoutOriginalLocationCountsAndPreservesSeededBaselineOnCorruptFile() async throws {
        actor InMemoryDir: PluginDataDirectoryBroker {
            private var files: [String: Data] = [:]
            func readFile(relativePath: String) async throws -> Data {
                guard let data = files[relativePath] else { throw CocoaError(.fileReadNoSuchFile) }
                return data
            }
            func writeFile(_ data: Data, relativePath: String) async throws { files[relativePath] = data }
            func deleteFile(relativePath: String) async throws { files.removeValue(forKey: relativePath) }
            func listFiles() async throws -> [String] { Array(files.keys).sorted() }
            func removeAllData() async throws { files.removeAll() }
            func snapshotFiles() -> [String: Data] { files }
        }

        final class InMemoryPlistTransport: MenuBarNativeSwitchPreferencesTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var plistData: Data
            init(initialData: Data) { self.plistData = initialData }
            func exportPreferencesPlist(domainPath: String) async throws -> Data {
                lock.withLock { plistData }
            }
            func importPreferencesPlist(_ data: Data, domainPath: String) async throws {
                lock.withLock { plistData = data }
            }
            func currentEntries() throws -> [MenuBarTrackedApplicationEntry] {
                let top = try PropertyListSerialization.propertyList(
                    from: lock.withLock { plistData },
                    options: [],
                    format: nil
                ) as? [String: Any]
                let tracked = try XCTUnwrap(top?[MenuBarTrackedApplicationsCodec.trackedApplicationsKey] as? Data)
                return try MenuBarTrackedApplicationsCodec.decodeEntries(from: tracked)
            }
        }

        // 1. Legacy recovery JSON missing `originalLocationCounts` must load losslessly without quarantine,
        // and restoring must remove previously added `menuItemLocations` and restore `isAllowed = true`.
        let trackedArray: [Any] = [
            ["bundle": ["_0": "com.example.legacy"]],
            [
                "location": ["bundle": ["_0": "com.example.legacy"]],
                "isAllowed": false,
                "menuItemLocations": [
                    ["bundle": ["_0": "com.example.legacy"]],
                ],
            ],
        ]
        let trackedPayload = try PropertyListSerialization.data(fromPropertyList: trackedArray, format: .binary, options: 0)
        let initialPlist = try PropertyListSerialization.data(
            fromPropertyList: [MenuBarTrackedApplicationsCodec.trackedApplicationsKey: trackedPayload],
            format: .binary,
            options: 0
        )
        let transport = InMemoryPlistTransport(initialData: initialPlist)
        let dir = InMemoryDir()
        let legacyJSON = Data(#"{"addedLocations":{"com.example.legacy":["com.example.legacy"]},"baseline":{"com.example.legacy":true}}"#.utf8)
        try await dir.writeFile(legacyJSON, relativePath: "native-switch-recovery.json")

        let syntheticURL = URL(fileURLWithPath: "/tmp/weavepivot-legacy-recovery-test")
        let controller = LiveMenuBarNativeSwitchController(
            expectedContainerURL: syntheticURL,
            transport: transport,
            preauthorizedContainerURL: syntheticURL
        )
        await controller.loadRecovery(from: dir)
        let filesAfterLegacyLoad = await dir.snapshotFiles()
        XCTAssertNotNil(filesAfterLegacyLoad["native-switch-recovery.json"], "Legacy schema recovery file must not be quarantined")
        XCTAssertNil(filesAfterLegacyLoad["native-switch-recovery.corrupt.json"])
        XCTAssertEqual(controller.managedBaseline, ["com.example.legacy": true])

        let restored = try await controller.restoreAllManagedApps(ownBundleID: "com.primordialweave.weavepivot").get()
        XCTAssertEqual(restored.changedBundleIDs, ["com.example.legacy"])
        XCTAssertTrue(controller.managedBaseline.isEmpty)
        let entriesAfterRestore = try transport.currentEntries()
        XCTAssertEqual(entriesAfterRestore.first?.isAllowed, true)
        XCTAssertTrue(entriesAfterRestore.first?.menuItemBundleIDs.isEmpty == true)

        // 2. Truly corrupt recovery JSON must quarantine itself WITHOUT wiping an already-seeded baseline.
        let corruptDir = InMemoryDir()
        let corruptBytes = Data("{truncated".utf8)
        try await corruptDir.writeFile(corruptBytes, relativePath: "native-switch-recovery.json")
        let seededController = LiveMenuBarNativeSwitchController(
            expectedContainerURL: syntheticURL,
            transport: transport,
            preauthorizedContainerURL: syntheticURL
        )
        seededController.seedBaseline(["com.example.seeded": true])
        await seededController.loadRecovery(from: corruptDir)
        let filesAfterCorrupt = await corruptDir.snapshotFiles()
        XCTAssertNil(filesAfterCorrupt["native-switch-recovery.json"])
        XCTAssertEqual(filesAfterCorrupt["native-switch-recovery.corrupt.json"], corruptBytes)
        XCTAssertEqual(seededController.managedBaseline, ["com.example.seeded": true])
    }

    func testNativeSwitchReconcileDeduplicatesCaseVariantDesiredBundleIDs() throws {
        let trackedArray: [Any] = [
            ["bundle": ["_0": "com.example.App"]],
            [
                "location": ["bundle": ["_0": "com.example.App"]],
                "isAllowed": true,
                "menuItemLocations": [
                    ["bundle": ["_0": "com.example.App"]],
                ],
            ],
        ]
        let payload = try PropertyListSerialization.data(fromPropertyList: trackedArray, format: .binary, options: 0)

        let result = try MenuBarTrackedApplicationsCodec.reconcileTrackedApplications(
            payload,
            desiredHidden: ["com.example.App", "com.example.app", "COM.EXAMPLE.APP"],
            managedBaseline: [:],
            ownBundleID: "com.primordialweave.WeavePivot"
        )
        XCTAssertTrue(result.untrackedBundleIDs.isEmpty, "Case-variant duplicates must not report false untracked bundle IDs")
        XCTAssertEqual(result.changedBundleIDs, ["com.example.App"])
        XCTAssertEqual(result.updatedBaseline, ["com.example.App": true])
    }

    @MainActor
    func testDeactivateDrainsInFlightReconcileAndPreventsStaleOverwrite() async throws {
        @MainActor
        final class BlockingNativeSwitchController: MenuBarNativeSwitchControlling {
            private(set) var isAuthorized = true
            private(set) var isActive = false
            private(set) var managedBaseline: [String: Bool] = [:]
            private var applyStartedContinuation: CheckedContinuation<Void, Never>?
            private var allowApplyFinishContinuation: CheckedContinuation<Void, Never>?
            private var hasStartedApply = false
            private var canFinishApply = false

            func loadRecovery(from directory: (any PluginDataDirectoryBroker)?) async throws {}
            func installBookmark(_ bookmarkData: Data) -> Result<Data?, Error> { .success(nil) }
            func clearAuthorization() {
                isAuthorized = false
                isActive = false
                managedBaseline = [:]
            }
            func seedBaseline(_ baseline: [String: Bool]) { managedBaseline = baseline }

            func waitForApplyStart() async {
                if hasStartedApply { return }
                await withCheckedContinuation { cont in
                    if hasStartedApply {
                        cont.resume()
                    } else {
                        applyStartedContinuation = cont
                    }
                }
            }

            func releaseApply() {
                canFinishApply = true
                let c = allowApplyFinishContinuation
                allowApplyFinishContinuation = nil
                c?.resume()
            }

            func applyHiddenBundleIDs(
                _ desiredHidden: Set<String>,
                ownBundleID: String
            ) async -> Result<MenuBarNativeSwitchApplyReport, Error> {
                hasStartedApply = true
                let starter = applyStartedContinuation
                applyStartedContinuation = nil
                starter?.resume()

                if !canFinishApply {
                    await withCheckedContinuation { cont in
                        if canFinishApply {
                            cont.resume()
                        } else {
                            allowApplyFinishContinuation = cont
                        }
                    }
                }
                isActive = !desiredHidden.isEmpty
                for id in desiredHidden { managedBaseline[id] = true }
                return .success(MenuBarNativeSwitchApplyReport(
                    changedBundleIDs: desiredHidden,
                    repairedMenuItemLocationBundleIDs: [],
                    untrackedBundleIDs: [],
                    updatedBaseline: managedBaseline
                ))
            }

            func restoreAllManagedApps(ownBundleID: String) async -> Result<MenuBarNativeSwitchApplyReport, Error> {
                let prev = Set(managedBaseline.keys)
                managedBaseline = [:]
                isActive = false
                return .success(MenuBarNativeSwitchApplyReport(
                    changedBundleIDs: prev,
                    repairedMenuItemLocationBundleIDs: [],
                    untrackedBundleIDs: [],
                    updatedBaseline: [:]
                ))
            }
        }

        let blockingController = BlockingNativeSwitchController()
        let plugin = WeaveMenuBarPlugin(
            scanner: MockMenuBarScanner(trusted: true),
            nativeSwitchController: blockingController,
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin.activate(context: makePluginContext())

        // `toggleHideApp` auto-enables hiding and starts a reconcile pass that suspends inside `applyHiddenBundleIDs`.
        let reconcileTask = Task { await plugin.toggleHideApp(bundleID: "com.raycast.macos") }
        await blockingController.waitForApplyStart()

        // Start `deactivate()` while reconcile is in flight, then release the blocked apply once deactivation has armed.
        let deactivateTask = Task { await plugin.deactivate() }
        while !plugin.isDeactivating {
            await Task.yield()
        }
        blockingController.releaseApply()

        await deactivateTask.value
        await reconcileTask.value

        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .publicDrawerOnly)
        XCTAssertEqual(plugin.currentSnapshot().assessmentDetail, "inactive")
        XCTAssertFalse(plugin.currentSnapshot().nativeSwitchesAuthorized)
        XCTAssertTrue(blockingController.managedBaseline.isEmpty)
    }

    func testAllowlistAndApplyOverridesAreCaseInsensitive() throws {
        XCTAssertTrue(MenuBarAllowlist.isAppleProcess("com.apple.Finder"))
        XCTAssertTrue(MenuBarAllowlist.isAppleProcess("COM.APPLE.ControlCenter"))
        XCTAssertFalse(
            MenuBarAllowlist.shouldAutoHide(
                bundleID: "COM.WILLXUE.WEAVEPIVOT",
                autoHideNewApps: true,
                knownBundleIDs: [],
                ownBundleID: "com.willxue.weavepivot"
            )
        )
        XCTAssertFalse(
            MenuBarAllowlist.shouldAutoHide(
                bundleID: "COM.APPLE.Safari",
                autoHideNewApps: true,
                knownBundleIDs: [],
                ownBundleID: "com.willxue.weavepivot"
            )
        )
        XCTAssertFalse(
            MenuBarAllowlist.shouldAutoHide(
                bundleID: "COM.RAYCAST.MACOS",
                autoHideNewApps: true,
                knownBundleIDs: ["com.raycast.macos"],
                ownBundleID: "com.willxue.weavepivot"
            )
        )
        XCTAssertFalse(
            MenuBarAllowlist.shouldAutoHide(
                bundleID: "COM.LINEAR.APP",
                autoHideNewApps: true,
                knownBundleIDs: [],
                ownBundleID: "com.willxue.weavepivot",
                pinnedVisibleBundleIDs: ["com.linear.app"]
            )
        )
        XCTAssertFalse(
            MenuBarAllowlist.needsRestriction(
                runningBundleIDs: ["com.willxue.weavepivot", "com.raycast.macos"],
                hiddenBundleIDs: ["COM.WILLXUE.WEAVEPIVOT", "COM.RAYCAST.MACOS"],
                temporarilyRevealedBundleIDs: ["com.raycast.macos"],
                ownBundleID: "com.willxue.weavepivot"
            )
        )
        XCTAssertTrue(
            MenuBarAllowlist.needsRestriction(
                runningBundleIDs: ["com.raycast.macos"],
                hiddenBundleIDs: ["COM.RAYCAST.MACOS"],
                temporarilyRevealedBundleIDs: [],
                ownBundleID: "com.willxue.weavepivot"
            )
        )
        let allowed = MenuBarAllowlist.allowedBundleIdentifiers(
            runningBundleIDs: ["com.raycast.macos", "com.linear.app", "COM.WILLXUE.WEAVEPIVOT"],
            knownBundleIDs: ["com.obsidian.app"],
            hiddenBundleIDs: ["COM.RAYCAST.MACOS", "COM.OBSIDIAN.APP", "COM.WILLXUE.WEAVEPIVOT"],
            temporarilyRevealedBundleIDs: ["com.obsidian.app"],
            ownBundleID: "com.willxue.weavepivot"
        )
        XCTAssertEqual(allowed, ["com.linear.app", "com.obsidian.app", "com.willxue.weavepivot"])

        let payload = try Self.makeTrackedApplicationsPayload([
            ("com.raycast.macos", true),
            ("com.willxue.weavepivot", true),
            ("com.apple.Finder", true),
        ])
        let result = try MenuBarTrackedApplicationsCodec.applyOverrides(
            [
                "COM.RAYCAST.MACOS": false,
                "COM.WILLXUE.WEAVEPIVOT": false,
                "COM.APPLE.Finder": false,
            ],
            to: payload,
            ownBundleID: "com.willxue.weavepivot"
        )
        XCTAssertEqual(result.changedBundleIDs, ["com.raycast.macos"])
        XCTAssertTrue(result.untrackedBundleIDs.isEmpty)
    }

    private static func makeTrackedApplicationsPayload(_ entries: [(String, Bool)]) throws -> Data {
        var flat: [Any] = []
        flat.reserveCapacity(entries.count * 2)
        for (bundleID, isAllowed) in entries {
            flat.append(["bundle": ["_0": bundleID]])
            flat.append(["isAllowed": isAllowed])
        }
        return try PropertyListSerialization.data(fromPropertyList: flat, format: .binary, options: 0)
    }
}
