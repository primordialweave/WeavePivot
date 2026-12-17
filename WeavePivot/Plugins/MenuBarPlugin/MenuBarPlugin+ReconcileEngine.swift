import AppKit
import Foundation
import os
import WeaveKernelCore
import WeavePluginKit

extension WeaveMenuBarPlugin {
    /// Reconciles the hiding engine (Native Switches / Assessment Mode / Public Spacer / Public Drawer Only)
    /// against persisted config, display/scenario/Mist/power overlays, running apps, `/Applications`
    /// eligibility, native-switch authorization, and fail-open rules (`ADR-033` / `ADR-037`).
    ///
    /// Serialized and coalesced on `@MainActor` so concurrent callers never let an older async apply
    /// overwrite a later disable or reveal toggle.
    public func reconcileHidingEngine() async {
        while true {
            let existingTask: Task<Void, Never>? = await MainActor.run {
                guard !self.isDeactivating else {
                    self.needsReconcileAgain = false
                    return nil
                }
                if let running = self.activeReconcileTask {
                    self.needsReconcileAgain = true
                    return running
                }
                self.needsReconcileAgain = false
                let task = Task { [weak self] in
                    guard let self else { return }
                    await self.runSerializedReconcileLoop()
                }
                self.activeReconcileTask = task
                return task
            }
            guard let existingTask else { return }
            await existingTask.value
            let pending = await MainActor.run {
                !self.isDeactivating && (self.needsReconcileAgain || self.activeReconcileTask != nil)
            }
            if !pending { return }
        }
    }

    private func runSerializedReconcileLoop() async {
        while true {
            let cancelledOrDeactivating = await MainActor.run {
                self.isDeactivating || Task.isCancelled
            }
            if cancelledOrDeactivating {
                await MainActor.run {
                    self.needsReconcileAgain = false
                    self.activeReconcileTask = nil
                }
                return
            }
            await performReconcileHidingEnginePass()
            let shouldRunAgain: Bool = await MainActor.run {
                if !self.isDeactivating && !Task.isCancelled && self.needsReconcileAgain {
                    self.needsReconcileAgain = false
                    return true
                }
                self.needsReconcileAgain = false
                self.activeReconcileTask = nil
                return false
            }
            if !shouldRunAgain { break }
        }
    }

    private func performReconcileHidingEnginePass() async {
        let abortBeforeStart = await MainActor.run { self.isDeactivating || Task.isCancelled }
        if abortBeforeStart { return }
        let running = scanner.runningApplicationBundleIDs()
        let majorVersion = macOSMajorVersionProvider()
        let eligibility = eligibilityProvider()

        let (state, revealed, tempAllowed, displayEnv, profileID, mistActive, currentPower, probe, nativeAuthorized) = await MainActor.run {
            let p = self.assessmentController.probeAvailability()
            return (
                self.persistedState,
                self.isTemporarilyRevealed,
                self.temporarilyAllowedBundleIDs,
                self.displayEnvironment,
                self.activeWorkspaceProfileID,
                self.isMistShieldEnabled,
                self.powerState,
                p,
                self.nativeSwitchController.isAuthorized
            )
        }

        let resolution = MenuBarProfileEngine.resolveEffectiveSets(
            state: state,
            runningBundleIDs: running,
            isTemporarilyRevealed: revealed,
            temporarilyAllowedBundleIDs: tempAllowed,
            displayEnvironment: displayEnv,
            activeWorkspaceProfileID: profileID,
            isMistShieldEnabled: mistActive,
            powerState: currentPower,
            ownBundleID: ownBundleID
        )

        let hasActiveHidden = MenuBarAllowlist.needsRestriction(
            runningBundleIDs: running,
            hiddenBundleIDs: resolution.effectiveHiddenBundleIDs,
            temporarilyRevealedBundleIDs: resolution.effectiveTemporarilyRevealedBundleIDs,
            ownBundleID: ownBundleID
        )
        let hasStrictHiddenRunning = MenuBarAllowlist.needsRestriction(
            runningBundleIDs: running,
            hiddenBundleIDs: resolution.strictHiddenBundleIDs,
            temporarilyRevealedBundleIDs: tempAllowed,
            ownBundleID: ownBundleID
        )

        let targetEngine = MenuBarAllowlist.resolveEngine(
            macOSMajorVersion: majorVersion,
            systemBarHidingEnabled: state.systemBarHidingEnabled,
            preference: state.enginePreference,
            installEligibility: eligibility,
            assessmentAvailable: probe.compatible,
            hasActiveHiddenRunningApps: hasActiveHidden,
            isTemporarilyRevealed: revealed,
            isAssessmentSuspended: await MainActor.run { self.assessmentController.isSuspended },
            hasAlwaysHiddenRunningApps: hasStrictHiddenRunning,
            nativeSwitchesAuthorized: nativeAuthorized
        )

        var restoreFailure: Error?
        // Whenever leaving `.nativeSwitches` (e.g. hiding turned off, Temporary Reveal, or engine switched),
        // restore all managed native switches back to their pre-WeavePivot baseline so nothing is orphaned.
        if targetEngine != .nativeSwitches {
            let shouldRestoreNative = await MainActor.run {
                self.nativeSwitchController.isAuthorized && self.nativeSwitchController.isActive
            }
            if shouldRestoreNative {
                let restoreResult = await nativeSwitchController.restoreAllManagedApps(ownBundleID: ownBundleID)
                if case .success(let report) = restoreResult {
                    let baselineChanged = await MainActor.run { () -> Bool in
                        guard self.persistedState.nativeSwitchOriginalAllowedByBundleID != report.updatedBaseline else {
                            return false
                        }
                        self.persistedState.nativeSwitchOriginalAllowedByBundleID = report.updatedBaseline
                        return true
                    }
                    if baselineChanged {
                        await savePersistedState()
                    }
                } else if case .failure(let error) = restoreResult {
                    if error is CancellationError { return }
                    restoreFailure = error
                    Self.logger.error(
                        "Native switch restore before engine switch failed: \(LogRedactor.redact(error.localizedDescription), privacy: .public)"
                    )
                }
            }
        }

        if let restoreFailure {
            let message = await MainActor.run { () -> String in
                let detail = LogRedactor.redact(restoreFailure.localizedDescription)
                self.lastFailureReason = detail
                self.revision += 1
                let localized = self.localizedNativeSwitchFailureMessage(for: restoreFailure)
                self.hostActions.showToast(localized, true)
                return localized
            }
            _ = message
            return
        }

        var resolvedEngine = targetEngine
        var failureNote: String? = nil

        switch targetEngine {
        case .publicDrawerOnly:
            await MainActor.run {
                self.clockBridge?.setArmed(false)
                self.assessmentController.clear()
                self.spacerController.clear()
            }
        case .publicSpacer:
            await MainActor.run {
                self.clockBridge?.setArmed(false)
                self.assessmentController.clear()
                self.spacerController.setCollapsed(true, macOSMajorVersion: majorVersion)
            }
        case .nativeSwitches:
            await MainActor.run {
                self.clockBridge?.setArmed(false)
                self.assessmentController.clear()
                self.spacerController.clear()
            }
            let effectiveHiddenNow = resolution.effectiveHiddenBundleIDs
                .subtracting(resolution.effectiveTemporarilyRevealedBundleIDs)
                .subtracting([ownBundleID])
            let result = await nativeSwitchController.applyHiddenBundleIDs(
                effectiveHiddenNow,
                ownBundleID: ownBundleID
            )
            switch result {
            case .success(let report):
                let baselineChanged = await MainActor.run { () -> Bool in
                    guard self.persistedState.nativeSwitchOriginalAllowedByBundleID != report.updatedBaseline else {
                        return false
                    }
                    self.persistedState.nativeSwitchOriginalAllowedByBundleID = report.updatedBaseline
                    return true
                }
                if baselineChanged {
                    await savePersistedState()
                }
            case .failure(let error):
                if error is CancellationError {
                    return
                }
                resolvedEngine = .publicDrawerOnly
                Self.logger.error("MenuBar Native Switches failed: \(LogRedactor.redact(error.localizedDescription), privacy: .public)")
                let localizedFailure = await MainActor.run { () -> String in
                    let message = self.localizedNativeSwitchFailureMessage(for: error)
                    self.hostActions.showToast(message, true)
                    return message
                }
                failureNote = localizedFailure
            }
        case .assessmentSuspended:
            await MainActor.run {
                self.spacerController.clear()
                self.clockBridge?.setArmed(true)
            }
        case .assessmentMode:
            await MainActor.run {
                self.spacerController.clear()
            }
            let allowlist = MenuBarAllowlist.allowedBundleIdentifiers(
                runningBundleIDs: running,
                knownBundleIDs: state.knownBundleIDs,
                hiddenBundleIDs: resolution.effectiveHiddenBundleIDs,
                temporarilyRevealedBundleIDs: resolution.effectiveTemporarilyRevealedBundleIDs,
                ownBundleID: ownBundleID
            )
            let result = await assessmentController.applyAllowlist(
                bundleIDs: allowlist,
                systemItems: MenuBarAllowlist.systemItemsAllowAll
            )
            switch result {
            case .success:
                await MainActor.run {
                    self.clockBridge?.setArmed(true)
                }
            case .failure(let error):
                if error is CancellationError {
                    return
                }
                resolvedEngine = .publicDrawerOnly
                Self.logger.error("MenuBar Assessment Mode failed: \(LogRedactor.redact(error.localizedDescription), privacy: .public)")
                let localizedFailure = await MainActor.run { () -> String in
                    self.clockBridge?.setArmed(false)
                    let message = self.localizedAssessmentFailureMessage(for: error)
                    self.hostActions.showToast(message, true)
                    return message
                }
                failureNote = localizedFailure
            }
        }

        await MainActor.run {
            guard !self.isDeactivating else { return }
            self.lastFailureReason = failureNote
            self.engineSnapshot = MenuBarEngineSnapshot(
                activeEngine: resolvedEngine,
                installEligibility: eligibility,
                assessmentFrameworkAvailable: probe.compatible,
                assessmentDetail: probe.detail,
                nativeSwitchesAuthorized: self.nativeSwitchController.isAuthorized,
                isTemporarilyRevealed: revealed,
                activeHiddenCount: resolution.activeHiddenRunningCount,
                lastFailureReason: failureNote,
                displayEnvironment: displayEnv,
                powerState: currentPower
            )
            self.revision += 1
        }
    }
}
