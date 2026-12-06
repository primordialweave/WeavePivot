import Foundation
import Observation
import WeavePluginKit
import WeaveDesignSystem

/// Focused `@Observable` UI state domain for host runtime, storage degradation/quota,
/// launch-at-login, diagnostics, developer mode, and general host settings (`Stage 3 Wave 1B`).
/// Strictly independent of `Plugins/*` concrete types (`BKD-08`).
@MainActor
@Observable
final class ShellRuntimeState {
    var developerModeEnabled: Bool = false
    var isStorageDegraded: Bool = false
    var storageDegradedReason: String?
    var launchAtLoginState: LaunchAtLoginState = .disabled
    var managedStorageBytes: Int64 = 0
    var isCopyingDiagnostics: Bool = false
    var generalPreferences: GeneralPreferences = .defaults
    var clipboardPersistenceEnabled: Bool = UserSettings.defaults.clipboardPersistenceEnabled
    var clipboardManagedBlobSoftLimitBytes: Int64 = UserSettings.defaultManagedBlobSoftLimitBytes
    var clipboardAutoPasteEnabled: Bool = UserSettings.defaults.clipboardAutoPasteEnabled

    /// Selectively mirrors host/general/storage fields from `UserSettings` using value-equality guards
    /// so appearance-only updates never invalidate general/runtime observers.
    func sync(from settings: UserSettings) {
        if generalPreferences != settings.general {
            generalPreferences = settings.general
        }
        if clipboardPersistenceEnabled != settings.clipboardPersistenceEnabled {
            clipboardPersistenceEnabled = settings.clipboardPersistenceEnabled
        }
        if clipboardManagedBlobSoftLimitBytes != settings.clipboardManagedBlobSoftLimitBytes {
            clipboardManagedBlobSoftLimitBytes = settings.clipboardManagedBlobSoftLimitBytes
        }
        if clipboardAutoPasteEnabled != settings.clipboardAutoPasteEnabled {
            clipboardAutoPasteEnabled = settings.clipboardAutoPasteEnabled
        }
    }
}
