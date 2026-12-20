import Foundation
import XCTest
@testable import WeaveKernelCore
@testable import WeavePluginKit

final class OnboardingSettingsMigrationTests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WeavePivotOnboardingTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testDefaultPreferencesRequireOnboardingOnFreshInstall() {
        let defaults = PersistedPreferences()
        XCTAssertEqual(defaults.completedOnboardingVersion, 0)
        XCTAssertTrue(defaults.needsOnboarding)
        XCTAssertGreaterThanOrEqual(PersistedPreferences.currentOnboardingVersion, 1)
    }

    func testFreshPersistentSettingsStoreNeedsOnboardingWhenFileDoesNotExist() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("settings.json", isDirectory: false)
        let store = SettingsStore(mode: .persistent(fileURL: fileURL))
        XCTAssertEqual(store.current.completedOnboardingVersion, 0)
        XCTAssertTrue(store.current.needsOnboarding)
    }

    func testExistingSettingsFileWithoutOnboardingKeyMigratesSilentlyToCompleted() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("settings.json", isDirectory: false)
        // Simulate a legacy settings.json written before completedOnboardingVersion existed.
        let legacyJSON = """
        {
          "languageRawValue": "zh-Hans",
          "accentMaterialRawValue": "celadonJade"
        }
        """
        try Data(legacyJSON.utf8).write(to: fileURL)

        let store = SettingsStore(mode: .persistent(fileURL: fileURL))
        XCTAssertEqual(
            store.current.completedOnboardingVersion,
            PersistedPreferences.currentOnboardingVersion,
            "Existing users upgrading with an established settings.json must not be interrupted by onboarding."
        )
        XCTAssertFalse(store.current.needsOnboarding)
        XCTAssertEqual(store.current.languageRawValue, "zh-Hans")
    }

    func testExplicitZeroOnboardingVersionInSettingsFileRemainsPending() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("settings.json", isDirectory: false)
        let explicitResetJSON = """
        {
          "languageRawValue": "en",
          "completedOnboardingVersion": 0
        }
        """
        try Data(explicitResetJSON.utf8).write(to: fileURL)

        let store = SettingsStore(mode: .persistent(fileURL: fileURL))
        XCTAssertEqual(store.current.completedOnboardingVersion, 0)
        XCTAssertTrue(store.current.needsOnboarding)
    }

    func testMarkOnboardingCompletedPersistsAcrossStoreReload() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("settings.json", isDirectory: false)
        let store = SettingsStore(mode: .persistent(fileURL: fileURL))
        XCTAssertTrue(store.current.needsOnboarding)

        let updated = store.markOnboardingCompleted()
        XCTAssertEqual(updated.completedOnboardingVersion, PersistedPreferences.currentOnboardingVersion)
        XCTAssertFalse(updated.needsOnboarding)
        store.flushPendingPersistence()

        let reloaded = SettingsStore(mode: .persistent(fileURL: fileURL))
        XCTAssertEqual(reloaded.current.completedOnboardingVersion, PersistedPreferences.currentOnboardingVersion)
        XCTAssertFalse(reloaded.current.needsOnboarding)
    }
}
