@testable import WeavePluginKit
@testable import WeaveKernelCore

import Carbon.HIToolbox
import XCTest

@MainActor
private final class FakeShortcutRegistrar: GlobalShortcutRegistrar {
    var rejectedCombinations: [KeyCombination: Int32] = [:]
    private(set) var active: [GlobalShortcutRegistrationToken: (combination: KeyCombination, handler: @MainActor () -> Void)] = [:]
    private(set) var lastIssuedHandler: (@MainActor () -> Void)?
    private(set) var registerCalls: [KeyCombination] = []
    private(set) var unregisterCalls: [GlobalShortcutRegistrationToken] = []
    private(set) var unregisterAllCount = 0
    private var nextID: UInt32 = 1

    func register(
        combination: KeyCombination,
        handler: @escaping @MainActor () -> Void
    ) -> GlobalShortcutRegistrationResult {
        registerCalls.append(combination)
        if let status = rejectedCombinations[combination] {
            return .failed(osStatus: status)
        }
        let token = GlobalShortcutRegistrationToken(id: nextID)
        nextID += 1
        lastIssuedHandler = handler
        active[token] = (combination, handler)
        return .registered(token)
    }

    func unregister(token: GlobalShortcutRegistrationToken) {
        unregisterCalls.append(token)
        active.removeValue(forKey: token)
    }

    func unregisterAll() {
        unregisterAllCount += 1
        active.removeAll()
    }

    func fire(combination: KeyCombination) {
        if let entry = active.values.first(where: { $0.combination == combination }) {
            entry.handler()
        }
    }
}

final class GlobalShortcutTests: XCTestCase {
    func testFactoryDefaultsMatchSpecificationAndAvoidSystemScreenshotConflicts() {
        XCTAssertEqual(GlobalShortcutAction.toggleIsland.defaultCombination.displayString, "⌥Space")
        XCTAssertEqual(GlobalShortcutAction.toggleIsland.suggestedAlternative?.displayString, "⇧⌘I")
        XCTAssertEqual(GlobalShortcutAction.showClipboard.defaultCombination.displayString, "⇧⌘V")
        XCTAssertEqual(GlobalShortcutAction.clipboardQuickMenu.defaultCombination.displayString, "⌥⇧V")
        XCTAssertEqual(GlobalShortcutAction.pasteQueueNext.defaultCombination.displayString, "⌃⇧V")
        XCTAssertEqual(GlobalShortcutAction.captureRegion.defaultCombination.displayString, "⇧⌘6")
        XCTAssertEqual(GlobalShortcutAction.openHub.defaultCombination.displayString, "⇧⌘D")
        XCTAssertEqual(GlobalShortcutAction.toggleMist.defaultCombination.displayString, "⇧⌘M")

        let defaults = GlobalShortcutAction.allCases.map(\.defaultCombination)
        XCTAssertEqual(Set(defaults).count, defaults.count, "Factory defaults must not collide with each other")

        for combo in defaults {
            XCTAssertTrue(combo.modifiers.hasPrimaryModifier, combo.displayString)
            XCTAssertNil(SystemShortcutConflictCatalog.conflict(for: combo), combo.displayString)
        }

        // Retired legacy prototype hotkey ⇧⌘5 must be flagged as a known macOS conflict.
        let legacyCapture = KeyCombination(keyCode: KeyCode.ansi5, modifiers: [.shift, .command])
        XCTAssertNotEqual(GlobalShortcutAction.captureRegion.defaultCombination, legacyCapture)
        XCTAssertEqual(SystemShortcutConflictCatalog.conflict(for: legacyCapture), .macOSScreenshotPanel)

        // System "Hide Others" (⌥⌘H) must be flagged as a known macOS conflict, while SIG-06's
        // frozen default (⇧⌘M, ADR-018 2026-11-25 ruling) must remain conflict-free.
        let hideOthers = KeyCombination(keyCode: KeyCode.ansiH, modifiers: [.option, .command])
        XCTAssertEqual(SystemShortcutConflictCatalog.conflict(for: hideOthers), .hideOthers)
        let mistShield = KeyCombination(keyCode: KeyCode.ansiM, modifiers: [.shift, .command])
        XCTAssertNil(SystemShortcutConflictCatalog.conflict(for: mistShield))
    }

    func testKeyCodesAndCarbonModifierConversionMatchHIToolboxConstants() {
        XCTAssertEqual(KeyCode.space, UInt32(kVK_Space))
        XCTAssertEqual(KeyCode.ansiV, UInt32(kVK_ANSI_V))
        XCTAssertEqual(KeyCode.ansi6, UInt32(kVK_ANSI_6))
        XCTAssertEqual(KeyCode.ansi5, UInt32(kVK_ANSI_5))
        XCTAssertEqual(KeyCode.ansi4, UInt32(kVK_ANSI_4))
        XCTAssertEqual(KeyCode.ansi3, UInt32(kVK_ANSI_3))
        XCTAssertEqual(KeyCode.ansiD, UInt32(kVK_ANSI_D))
        XCTAssertEqual(KeyCode.ansiI, UInt32(kVK_ANSI_I))
        XCTAssertEqual(KeyCode.ansiQ, UInt32(kVK_ANSI_Q))
        XCTAssertEqual(KeyCode.ansiH, UInt32(kVK_ANSI_H))
        XCTAssertEqual(KeyCode.tab, UInt32(kVK_Tab))
        XCTAssertEqual(KeyCode.escape, UInt32(kVK_Escape))
        XCTAssertEqual(KeyCode.f19, UInt32(kVK_F19))

        XCTAssertEqual(CarbonGlobalShortcutRegistrar.carbonModifiers(from: [.option]), UInt32(optionKey))
        XCTAssertEqual(
            CarbonGlobalShortcutRegistrar.carbonModifiers(from: [.shift, .command]),
            UInt32(shiftKey | cmdKey)
        )
        XCTAssertEqual(
            CarbonGlobalShortcutRegistrar.carbonModifiers(from: [.control, .option, .shift, .command]),
            UInt32(controlKey | optionKey | shiftKey | cmdKey)
        )
    }

    @MainActor
    func testManagerRegistersDefaultsDetectsConflictsAndRebindsCleanly() {
        let fake = FakeShortcutRegistrar()
        let manager = GlobalShortcutManager(registrar: fake)
        var triggered: [GlobalShortcutAction] = []
        manager.onTrigger = { triggered.append($0) }

        manager.applyDefaults()
        XCTAssertTrue(manager.conflictedActions.isEmpty)
        XCTAssertEqual(fake.active.count, GlobalShortcutAction.allCases.count)

        fake.fire(combination: GlobalShortcutAction.captureRegion.defaultCombination)
        XCTAssertEqual(triggered, [.captureRegion])

        // Re-binding the exact same combination is idempotent (no churn).
        let beforeCalls = fake.registerCalls.count
        XCTAssertEqual(
            manager.bind(GlobalShortcutAction.captureRegion.defaultCombination, to: .captureRegion),
            .registered(GlobalShortcutAction.captureRegion.defaultCombination)
        )
        XCTAssertEqual(fake.registerCalls.count, beforeCalls)

        // Binding to macOS screenshot panel (⇧⌘5) produces a non-blocking conflict and drops stale token.
        let shiftCmd5 = KeyCombination(keyCode: KeyCode.ansi5, modifiers: [.shift, .command])
        XCTAssertEqual(
            manager.bind(shiftCmd5, to: .captureRegion),
            .conflicted(combination: shiftCmd5, conflict: .knownSystemReserved(.macOSScreenshotPanel))
        )
        XCTAssertEqual(manager.conflictedActions.map(\.action), [.captureRegion])

        // Bare key or Shift-only must be rejected.
        let shiftOnly = KeyCombination(keyCode: KeyCode.ansi6, modifiers: [.shift])
        XCTAssertEqual(
            manager.bind(shiftOnly, to: .captureRegion),
            .conflicted(combination: shiftOnly, conflict: .invalidNoPrimaryModifier)
        )

        // Duplicate within app fails without unbinding the existing owner (.openHub).
        let hubCombo = GlobalShortcutAction.openHub.defaultCombination
        XCTAssertEqual(
            manager.bind(hubCombo, to: .captureRegion),
            .conflicted(combination: hubCombo, conflict: .duplicateWithinApp(conflictingAction: .openHub))
        )
        XCTAssertEqual(manager.status(for: .openHub), .registered(hubCombo))

        // Rebinding to a clean combination recovers and triggers properly.
        let customCapture = KeyCombination(keyCode: KeyCode.ansi7, modifiers: [.shift, .command])
        XCTAssertEqual(manager.bind(customCapture, to: .captureRegion), .registered(customCapture))
        XCTAssertTrue(manager.conflictedActions.isEmpty)
        fake.fire(combination: customCapture)
        XCTAssertEqual(triggered, [.captureRegion, .captureRegion])

        // Clearing a shortcut sets `.unassigned` and unregisters it; stale callbacks must be ignored.
        let staleCaptureHandler = fake.lastIssuedHandler
        XCTAssertEqual(manager.bind(nil, to: .captureRegion), .unassigned)
        staleCaptureHandler?()
        XCTAssertEqual(triggered, [.captureRegion, .captureRegion])

        XCTAssertEqual(manager.bind(nil, to: .showClipboard), .unassigned)
        XCTAssertEqual(fake.active.count, GlobalShortcutAction.allCases.count - 2)

        manager.unregisterAll()
        XCTAssertTrue(fake.active.isEmpty)
        XCTAssertEqual(fake.unregisterAllCount, 1)
    }

    @MainActor
    func testOSRegistrationRejectionIsIsolatedAndRecoverable() {
        let fake = FakeShortcutRegistrar()
        let optionSpace = GlobalShortcutAction.toggleIsland.defaultCombination
        fake.rejectedCombinations[optionSpace] = OSStatus(eventHotKeyExistsErr)

        let manager = GlobalShortcutManager(registrar: fake)
        manager.applyDefaults()

        // Only toggleIsland is conflicted; the other three actions remain registered.
        XCTAssertEqual(
            manager.status(for: .toggleIsland),
            .conflicted(combination: optionSpace, conflict: .systemRegistrationRejected(osStatus: OSStatus(eventHotKeyExistsErr)))
        )
        XCTAssertEqual(manager.status(for: .captureRegion), .registered(GlobalShortcutAction.captureRegion.defaultCombination))
        XCTAssertEqual(manager.status(for: .showClipboard), .registered(GlobalShortcutAction.showClipboard.defaultCombination))
        XCTAssertEqual(manager.status(for: .openHub), .registered(GlobalShortcutAction.openHub.defaultCombination))

        // Rebinding to the spec alternative (⇧⌘I) resolves the conflict.
        let fallback = GlobalShortcutAction.toggleIsland.suggestedAlternative!
        XCTAssertEqual(manager.bind(fallback, to: .toggleIsland), .registered(fallback))
        XCTAssertTrue(manager.conflictedActions.isEmpty)
    }

    @MainActor
    func testCarbonRegistrarLiveRoundTripAndDuplicateGuard() {
        let registrar = CarbonGlobalShortcutRegistrar()
        let combo = KeyCombination(keyCode: KeyCode.f19, modifiers: [.control, .option, .shift, .command])

        let first = registrar.register(combination: combo) {}
        guard case .registered(let token) = first else {
            XCTFail("Expected real Carbon registration to succeed for \(combo.displayString), got \(first)")
            return
        }

        // Duplicate registration of the same combination in the same registrar must fail cleanly.
        let duplicate = registrar.register(combination: combo) {}
        XCTAssertEqual(duplicate, .failed(osStatus: OSStatus(eventHotKeyExistsErr)))

        // After unregistering, re-registering succeeds again, then full teardown leaves zero handles.
        registrar.unregister(token: token)
        let reregistered = registrar.register(combination: combo) {}
        guard case .registered = reregistered else {
            XCTFail("Expected re-registration after unregister to succeed, got \(reregistered)")
            return
        }

        // Suspending releases the Carbon hotkey temporarily and resuming restores it without losing ownership.
        registrar.setSuspended(true)
        registrar.setSuspended(false)
        XCTAssertEqual(
            registrar.register(combination: combo) {},
            .failed(osStatus: OSStatus(eventHotKeyExistsErr))
        )
        registrar.unregisterAll()
    }

    func testKeyCodeLabelsCoverPunctuationFunctionAndNavigationKeys() {
        XCTAssertEqual(KeyCode.label(for: KeyCode.ansiSemicolon), ";")
        XCTAssertEqual(KeyCode.label(for: KeyCode.ansiSlash), "/")
        XCTAssertEqual(KeyCode.label(for: KeyCode.ansiGrave), "`")
        XCTAssertEqual(KeyCode.label(for: KeyCode.ansiLeftBracket), "[")
        XCTAssertEqual(KeyCode.label(for: KeyCode.ansiRightBracket), "]")
        XCTAssertEqual(KeyCode.label(for: KeyCode.f1), "F1")
        XCTAssertEqual(KeyCode.label(for: KeyCode.f12), "F12")
        XCTAssertEqual(KeyCode.label(for: KeyCode.f20), "F20")
        XCTAssertEqual(KeyCode.label(for: KeyCode.leftArrow), "←")
        XCTAssertEqual(KeyCode.label(for: KeyCode.rightArrow), "→")
        XCTAssertEqual(KeyCode.label(for: KeyCode.upArrow), "↑")
        XCTAssertEqual(KeyCode.label(for: KeyCode.downArrow), "↓")
        XCTAssertEqual(KeyCode.label(for: KeyCode.forwardDelete), "⌦")
        XCTAssertEqual(
            KeyCombination(keyCode: KeyCode.ansiSemicolon, modifiers: [.command, .shift]).displayString,
            "⇧⌘;"
        )
    }

    @MainActor
    func testClearedPluginShortcutsStayUnassignedAcrossReSync() {
        let fake = FakeShortcutRegistrar()
        let manager = GlobalShortcutManager(registrar: fake)
        let descriptor = PluginShortcutDescriptor(
            id: "builtin.capture.customAction",
            ownerPluginID: "builtin.capture",
            titleKey: "shortcut.action.captureRegion",
            defaultCombination: KeyCombination(keyCode: KeyCode.ansi8, modifiers: [.shift, .command])
        )
        manager.registerPluginShortcuts(
            [descriptor],
            persistedBindings: [:],
            clearedActionIDs: [descriptor.id],
            allowDefaults: true
        )
        XCTAssertEqual(manager.status(forActionID: descriptor.id), .unassigned)
        XCTAssertTrue(fake.active.isEmpty)
    }
}
