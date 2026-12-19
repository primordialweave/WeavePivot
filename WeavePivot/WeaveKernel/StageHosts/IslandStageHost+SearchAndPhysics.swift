import AppKit
import Observation
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

/// Lightweight recent item rendered inside the expanded Weave Island Shelf compartment.

@MainActor
extension IslandStageHost {
    // MARK: - Search

    func handleQueryChanged(_ next: String, previousQuery: String) {
        searchSession.setQuery(next)
        let hasQuery = !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hadQuery = !previousQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if context.state == .compact && context.holdsKey && hasQuery {
            dispatch(.firstCharacterTyped)
        }
        refreshSearchHits(searchModeChanged: hasQuery != hadQuery)
    }

    func refreshSearchHits(searchModeChanged: Bool = false) {
        retainedSearchTask?.cancel()
        retainedSearchTask = nil
        let query = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        let masked = mistEnabled
        // Synchronously filter the fast in-memory catalog so recent clipboard/desk hits stay
        // immediately visible and selectable without flickering to command-only hits during debounce.
        let previousHitCount = searchHits.count
        searchHits = IslandSearchEngine.search(query, in: searchCatalog, mistEnabled: masked)
        moveSearchSelection(delta: 0)
        if context.state == .expanded && (searchModeChanged || previousHitCount != searchHits.count) {
            recomputeLayout(for: activeScreen(), animation: IslandMotion.compartmentSwitch(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm))
        }
        guard !query.isEmpty, let onSearchRetainedAssets else { return }
        let commands = searchCatalog.filter { $0.group == .command }
        retainedSearchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let hits = await onSearchRetainedAssets(query, masked)
            guard let self, !Task.isCancelled, self.mistEnabled == masked,
                  self.queryText.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
            let commandHits = IslandSearchEngine.search(query, in: commands, mistEnabled: masked)
            let beforeAsyncCount = self.searchHits.count
            self.searchHits = hits + commandHits
            self.moveSearchSelection(delta: 0)
            if self.context.state == .expanded && beforeAsyncCount != self.searchHits.count {
                self.recomputeLayout(
                    for: self.activeScreen(),
                    animation: IslandMotion.compartmentSwitch(reduceMotion: self.reduceMotion, rhythm: self.appearance.motionRhythm)
                )
            }
        }
    }

    func rebuildCommandSearchCatalog() {
        searchCatalog = [
            IslandSearchItem(
                id: "cmd.openHub",
                group: .command,
                title: text("island.command.openHub"),
                body: "weave desk hub",
                kindLabel: shortcutHint(for: .openHub) ?? ""
            ),
            IslandSearchItem(
                id: "cmd.openSettings",
                group: .command,
                title: text("island.command.openSettings"),
                body: "settings preferences",
                kindLabel: "⌘,"
            ),
            IslandSearchItem(
                id: "cmd.toggleMist",
                group: .command,
                title: text("island.command.toggleMist"),
                body: "mist shield privacy",
                kindLabel: shortcutHint(for: .toggleMist) ?? ""
            )
        ] + pluginCommandItems + searchCatalog.filter { $0.group != .command }
    }

    // MARK: - 120 Hz Fluid Impulse & Interactive Gesture Physics (Zero Polling Timers)

    func triggerSwallowReceptiveDip() {
        guard !reduceMotion else { return }
        swallowResetTask?.cancel()
        let usesWukongSwallow = islandPreferences.companionMode.usesRuyiStaffProps
        withAnimation(IslandMotion.interactiveFollow(reduceMotion: reduceMotion)) {
            motion.swallowHeightDelta = usesWukongSwallow ? WukongLiquidSwallowSpec.receptiveHeightDelta : 3.5
            motion.swallowWidthDelta = usesWukongSwallow ? WukongLiquidSwallowSpec.receptiveWidthDelta : 0
        }
    }

    func triggerSwallowSettle() {
        guard !reduceMotion else {
            motion.swallowHeightDelta = 0
            motion.swallowWidthDelta = 0
            return
        }
        swallowResetTask?.cancel()
        let usesWukongSwallow = isWukongVisorEnabled
        if isWukongVisorEnabled {
            motion.applyWukongShellImpulse(earVelocity: 9.5, jellyVelocity: 11.0, tailVelocity: 7.5, reduceMotion: reduceMotion)
        }
        withAnimation(IslandMotion.interactiveFollow(reduceMotion: reduceMotion)) {
            motion.swallowHeightDelta = usesWukongSwallow ? WukongLiquidSwallowSpec.impactHeightDelta : -3.0
            motion.swallowWidthDelta = usesWukongSwallow ? WukongLiquidSwallowSpec.impactWidthDelta : 0
        }
        swallowResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(75))
            guard let self, !Task.isCancelled else { return }
            withAnimation(IslandMotion.swallowSettle(reduceMotion: self.reduceMotion)) {
                self.motion.swallowHeightDelta = 0
                self.motion.swallowWidthDelta = 0
            }
        }
    }

    // MARK: - Wukong Companion Gaze, Non-Activating 3-Poke & Turning-Point Shake (`ADR-029`)

    /// True whenever the Wukong Golden Visor renders on the Island (`.wukong` and `.goldenZen`).
    /// `.wukong` additionally keeps Wukong perched left of the notch in wingless `.dormant` (`showsResidentWukong`).
    var isWukongVisorEnabled: Bool {
        islandPreferences.companionMode.usesRuyiStaffProps
    }

    func screenPointToPanelCanvas(_ screenPoint: CGPoint) -> CGPoint {
        CGPoint(
            x: screenPoint.x - layout.panelFrame.minX,
            y: layout.panelFrame.maxY - screenPoint.y
        )
    }

    func triggerTemporaryWukongTemperament(_ temperament: WukongTemperament, duration: TimeInterval = 1.25) {
        guard isWukongVisorEnabled else { return }
        wukongTemperamentResetTask?.cancel()
        motion.cancelWukongBackflip()
        motion.wukongOverrideTemperament = temperament
        motion.applyWukongShellImpulse(earVelocity: 7.8, jellyVelocity: 6.8, tailVelocity: 7.0, reduceMotion: reduceMotion)
        wukongTemperamentResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, !Task.isCancelled else { return }
            if self.motion.wukongOverrideTemperament == temperament {
                self.motion.wukongOverrideTemperament = nil
            }
        }
    }

    /// Brief playful wink when the pointer directly greets Wukong while open or in Golden Weft (debounced).
    func handleWukongHoverGreeting() {
        guard isWukongVisorEnabled,
              !mistEnabled,
              context.state != .error,
              (context.state != .dormant || isWeftVisible),
              motion.wukongOverrideTemperament == nil,
              !motion.isWukongBackflipping else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastWukongHoverGreetingAt >= 4.0 else { return }
        lastWukongHoverGreetingAt = now
        triggerTemporaryWukongTemperament(.cheekyWink, duration: 1.15)
    }

    /// Projects active Live Activity pulses and dormant widget live wings into a semantic Wukong expression hint
    /// so Wukong serves as the expressive left-wing feature icon while the right wing stays clean and compact (`ADR-034`).
    var activeWukongLiveActivityHint: WukongLiveActivityHint? {
        guard !mistEnabled, context.activeTasks == 0 else { return nil }
        if context.state != .expanded, let pulse = activeTransientPulse {
            if let hint = Self.wukongLiveActivityHint(iconName: pulse.iconName, isDestructive: pulse.tone == .destructive, isTransientPulse: true) {
                return hint
            }
        }
        guard !hasPendingPasteQueueItems, context.state != .expanded, let wing = activeWidgetLiveWing else {
            return nil
        }
        return Self.wukongLiveActivityHint(iconName: wing.iconName, isDestructive: false, isTransientPulse: false)
    }

    static func wukongLiveActivityHint(
        iconName: String,
        isDestructive: Bool,
        isTransientPulse: Bool
    ) -> WukongLiveActivityHint? {
        switch iconName {
        case "volumeMuted", "microphoneMuted":
            return .acousticMuted
        case "volume":
            return .acoustic
        case "stopwatch":
            return .focusClock
        case "download":
            return .downloadFlow
        case "cameraLens", "microphone":
            return .sentinel
        case "batteryCharge":
            if isDestructive || !isTransientPulse {
                return .lowBattery
            }
            return .charging
        case "headphones":
            return .headset
        case "wifi", "shield":
            return .network
        case "wifiOffline":
            return .networkOffline
        case "desktop":
            return .display
        case "focusQuiet":
            return .focusQuiet
        case "inputMethod", "capsLock":
            return .inputSwitch
        case "externalDrive":
            return .externalDrive
        case "agentBot":
            return (isDestructive || isTransientPulse) ? .agentAttention : .agentWorking
        case "brightness":
            return .sunBright
        case "keyboardBacklight":
            return .keyGlow
        default:
            return nil
        }
    }

    var currentWukongVisorExpression: WukongVisorExpression {
        let shellState: WukongShellState = switch context.state {
        case .dormant: .dormant
        case .awake: .awake
        case .compact: .compact
        case .expanded: .expanded
        case .result: .result
        case .error: .error
        }
        let hasQuery = !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isMediaPlaying = isMediaPlaybackActive
        let proj = WukongStateProjector.project(
            state: shellState,
            isDetachedCapsule: layout.mode == .detachedCapsule,
            companionMode: islandPreferences.companionMode,
            isDragMagnetActive: context.isDragMagnetActive,
            activeTasks: previewTaskBeamActive ? max(1, context.activeTasks) : context.activeTasks,
            mistEnabled: mistEnabled,
            isWeftVisible: isWeftVisible,
            isHoveringDormant: isHoveringDormantIsland,
            rakeLockTarget: motion.wukongRakeLockTargetInPanel,
            isMediaPlaying: isMediaPlaying,
            searchRowIndex: hasQuery ? searchSelection : nil,
            searchRowCount: hasQuery ? searchHits.count : 0,
            overrideTemperament: motion.wukongOverrideTemperament
        )
        return WukongVisorExpression.resolve(
            temperament: proj.temperament,
            state: shellState,
            isBackflipping: motion.isWukongBackflipping,
            isSentinelActive: isScreenRecordingActive || context.state == .error,
            isSearchingOrScanning: hasQuery || mistEnabled || context.activeTasks > 0,
            isDraggingOrBentoEditing: context.isDragMagnetActive || isBentoEditing || isWeftVisible,
            liveActivityHint: activeWukongLiveActivityHint
        )
    }

    func handleWukongPoke() {
        guard isWukongVisorEnabled,
              (context.state != .dormant || isWeftVisible) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let reaction = wukongPokeTracker.registerPoke(at: now)
        wukongTemperamentResetTask?.cancel()
        motion.wukongOverrideTemperament = reaction.temperament

        if reaction.triggersBackflip {
            motion.triggerWukongBackflip(reduceMotion: reduceMotion)
            performHaptic(.confirmation)
        } else {
            motion.cancelWukongBackflip()
            motion.applyWukongShellImpulse(
                earVelocity: reaction.streak == 2 ? 11.0 : 8.5,
                jellyVelocity: 7.5,
                tailVelocity: 9.0,
                reduceMotion: reduceMotion
            )
            performHaptic(.alignment)
        }

        let holdSeconds = reaction.holdDuration
        wukongTemperamentResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(holdSeconds))
            guard let self, !Task.isCancelled else { return }
            if self.motion.wukongOverrideTemperament == reaction.temperament {
                self.motion.wukongOverrideTemperament = nil
            }
        }
    }

    func updateWukongSearchSelectionGaze() {
        guard isWukongVisorEnabled,
              !mistEnabled,
              (context.state == .compact || context.state == .expanded),
              !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !searchHits.isEmpty else { return }
        let clampedRow = min(max(0, searchSelection), searchHits.count - 1)
        let headOrigin = IslandWukongStageOverlay.wukongHeadCenter(
            liveIslandRect: layout.islandRect,
            layout: layout,
            state: context.state
        )
        let rowTarget = CGPoint(
            x: layout.islandRect.midX,
            y: layout.islandRect.minY + 64 + CGFloat(min(clampedRow, 5)) * 30
        )
        let gaze = WukongSphericalGaze.project(
            from: headOrigin,
            to: rowTarget,
            gain: CGFloat(islandPreferences.companionLiveliness.motionGain)
        )
        motion.setWukongGazeTarget(gaze, reduceMotion: reduceMotion)
    }

    func updateWukongPointerGazeAndShake(screenPoint: CGPoint, timestamp: TimeInterval, primaryButtonDown: Bool) {
        guard isWukongVisorEnabled || context.pointerInside else { return }
        if mistEnabled || (context.state == .dormant && !context.pointerInside && !isWeftVisible && motion.wukongRakeLockTargetInPanel == nil) {
            wukongShakeDetector.reset()
            return
        }

        // 1. Turning-point cursor shake -> dizzy golden spiral eyes (`>= 24 pt`, 4 reversals in 580 ms).
        if !reduceMotion,
           !primaryButtonDown,
           (context.state != .dormant || isWeftVisible),
           !context.isDragMagnetActive,
           motion.wukongRakeLockTargetInPanel == nil {
            let nearIsland = (layout.screenFrame.maxY - screenPoint.y) <= (layout.panelFrame.height + 40)
                && abs(screenPoint.x - layout.islandScreenRect.midX) <= (layout.panelFrame.width * 0.62)
            if nearIsland, wukongShakeDetector.ingest(x: screenPoint.x, timestamp: timestamp) {
                wukongTemperamentResetTask?.cancel()
                motion.triggerWukongDizzy(reduceMotion: reduceMotion)
                performHaptic(.alignment)
            }
        } else {
            wukongShakeDetector.reset()
        }

        // 2. Spherical Rodrigues eye-lead + 64% delayed head-follow.
        let headOrigin = IslandWukongStageOverlay.wukongHeadCenter(
            liveIslandRect: layout.islandRect,
            layout: layout,
            state: context.state
        )
        let targetInPanel = motion.wukongRakeLockTargetInPanel ?? screenPointToPanelCanvas(screenPoint)
        let hasActiveSearchRows = (context.state == .compact || context.state == .expanded)
            && !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !searchHits.isEmpty
        if !hasActiveSearchRows || motion.wukongRakeLockTargetInPanel != nil {
            let gaze = WukongSphericalGaze.project(
                from: headOrigin,
                to: targetInPanel,
                gain: CGFloat(islandPreferences.companionLiveliness.motionGain)
            )
            motion.setWukongGazeTarget(gaze, reduceMotion: reduceMotion)
        }
    }

    var shouldRunWukongWakeMicroIdle: Bool {
        liveMonitoringEnabled
            && !reduceMotion
            && !mistEnabled
            && isWukongVisorEnabled
            && islandPreferences.companionLiveliness != .serene
            && (context.state != .dormant || isWeftVisible)
            && context.state != .error
    }

    func syncWukongWakeMicroIdleLoop() {
        wukongMicroIdleTask?.cancel()
        wukongMicroIdleTask = nil
        wukongMicroIdleGeneration &+= 1
        let generation = wukongMicroIdleGeneration

        guard shouldRunWukongWakeMicroIdle else {
            motion.wukongMicroIdle = .none
            return
        }

        let intervalSeconds: TimeInterval = islandPreferences.companionLiveliness == .playful ? 2.2 : 3.0
        wukongMicroIdleTask = Task { @MainActor [weak self] in
            var cycle = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(intervalSeconds))
                guard let self,
                      !Task.isCancelled,
                      self.wukongMicroIdleGeneration == generation,
                      (self.context.state != .dormant || self.isWeftVisible) else { break }

                if self.context.isDragMagnetActive
                    || self.motion.wukongRakeLockTargetInPanel != nil
                    || self.motion.wukongOverrideTemperament != nil
                    || self.motion.isWukongBackflipping {
                    continue
                }

                cycle += 1
                switch cycle % 4 {
                case 1:
                    self.motion.wukongMicroIdle = .filletScratch
                    self.motion.wukongOverrideTemperament = .cheekyWink
                    self.motion.applyWukongShellImpulse(earVelocity: 7.2, jellyVelocity: 3.6, tailVelocity: 6.2, reduceMotion: self.reduceMotion)
                    try? await Task.sleep(for: .milliseconds(1250))
                    guard !Task.isCancelled, self.wukongMicroIdleGeneration == generation else { break }
                    if self.motion.wukongOverrideTemperament == .cheekyWink {
                        self.motion.wukongOverrideTemperament = nil
                    }
                case 2:
                    self.motion.wukongMicroIdle = .lookAround
                    self.motion.wukongOverrideTemperament = .curiousBlink
                    self.motion.applyWukongShellImpulse(earVelocity: 6.0, jellyVelocity: 3.2, tailVelocity: 6.8, reduceMotion: self.reduceMotion)
                    try? await Task.sleep(for: .milliseconds(1350))
                    guard !Task.isCancelled, self.wukongMicroIdleGeneration == generation else { break }
                    if self.motion.wukongOverrideTemperament == .curiousBlink {
                        self.motion.wukongOverrideTemperament = nil
                    }
                case 3:
                    self.motion.wukongMicroIdle = .earTwitch
                    self.motion.wukongOverrideTemperament = .playfulSquint
                    self.motion.applyWukongShellImpulse(earVelocity: 8.6, jellyVelocity: 4.0, tailVelocity: 6.6, reduceMotion: self.reduceMotion)
                    try? await Task.sleep(for: .milliseconds(1300))
                    guard !Task.isCancelled, self.wukongMicroIdleGeneration == generation else { break }
                    if self.motion.wukongOverrideTemperament == .playfulSquint {
                        self.motion.wukongOverrideTemperament = nil
                    }
                default:
                    self.motion.wukongMicroIdle = .yawn
                    self.motion.wukongOverrideTemperament = .yawnStretch
                    try? await Task.sleep(for: .milliseconds(1350))
                    guard !Task.isCancelled, self.wukongMicroIdleGeneration == generation else { break }
                    if self.motion.wukongOverrideTemperament == .yawnStretch {
                        self.motion.wukongOverrideTemperament = nil
                    }
                }
            }
        }
    }

    @discardableResult
    func handleVerticalScrollSample(_ sample: IslandVerticalPullRecognizer.EventSample) -> Bool {
        guard islandPreferences.verticalSwipeEnabled,
              livePreviewMode == .off,
              !context.isDragMagnetActive,
              context.state != .error else {
            if isVerticalGestureActive {
                verticalPullRecognizer.reset()
                isVerticalGestureActive = false
                cancelVerticalGestureStretch()
                updatePanelMousePassthrough(pointer: latestPointerLocation)
            }
            return false
        }

        let isCollapsed = context.state == .dormant || context.state == .awake
        let allowsExpandFurther = context.state == .compact
        let effectiveSample = isCollapsed
            ? IslandVerticalPullRecognizer.EventSample(
                isBeganOrMayBegin: sample.isBeganOrMayBegin,
                isEndedOrCancelled: sample.isEndedOrCancelled,
                isMomentum: sample.isMomentum,
                hasPreciseDeltas: sample.hasPreciseDeltas,
                deltaX: sample.deltaX,
                deltaY: sample.deltaY,
                isDirectionInverted: sample.isDirectionInverted,
                isInsideVerticalScrollable: false,
                timestamp: sample.timestamp
            )
            : sample

        switch verticalPullRecognizer.process(
            effectiveSample,
            isCollapsed: isCollapsed,
            allowsExpandFurther: allowsExpandFurther
        ) {
        case .passThrough:
            if isVerticalGestureActive {
                isVerticalGestureActive = false
                cancelVerticalGestureStretch()
                updatePanelMousePassthrough(pointer: latestPointerLocation)
            }
            return false
        case .pulling(_, let rawDistance, let crossed):
            handleVerticalGestureStretch(rawSignedDistance: rawDistance, crossedThreshold: crossed)
            return true
        case .pushing(_, let rawDistance, let crossed):
            handleVerticalGestureStretch(rawSignedDistance: -rawDistance, crossedThreshold: crossed)
            return true
        case .commitOpen(let expanded):
            isVerticalGestureActive = false
            pendingReleaseVelocityPtPerSec = verticalPullRecognizer.lastReleaseVelocity
            performHaptic(.alignment)
            playAcousticCue(.islandBloom)
            dispatch(.verticalPullCommitted(expanded: expanded))
            return true
        case .commitDismiss:
            isVerticalGestureActive = false
            pendingReleaseVelocityPtPerSec = verticalPullRecognizer.lastReleaseVelocity
            performHaptic(.alignment)
            dispatch(.verticalPushDismissed)
            return true
        case .cancel:
            isVerticalGestureActive = false
            cancelVerticalGestureStretch(releaseVelocityPtPerSec: verticalPullRecognizer.lastReleaseVelocity)
            updatePanelMousePassthrough(pointer: latestPointerLocation)
            return true
        }
    }

    func handleVerticalGestureStretch(rawSignedDistance: CGFloat, crossedThreshold: Bool) {
        let beganGesture = !isVerticalGestureActive
        isVerticalGestureActive = true

        // Cancel any pending hover-wake timer so Golden Weft never pops open mid-pull.
        if hoverWakeTimer != nil {
            hoverWakeTimer?.invalidate()
            hoverWakeTimer = nil
        }

        // Strict ADR-021 mutual exclusion: when pulling downward from the notch while Golden Weft
        // is revealed, dismiss Weft immediately and bring IslandPanel above the dismissing WeftPanel.
        if rawSignedDistance > 0 && isWeftVisible {
            onWeftDismissRequested?()
            if liveMonitoringEnabled {
                panel?.orderFrontRegardless()
            }
        } else if beganGesture && rawSignedDistance > 0 && liveMonitoringEnabled {
            panel?.orderFrontRegardless()
        }

        if beganGesture {
            updatePanelMousePassthrough(pointer: latestPointerLocation)
        }

        if crossedThreshold {
            performHaptic(.alignment)
        }
        guard !reduceMotion else { return }
        let signedStretch: CGFloat
        if rawSignedDistance >= 0 {
            signedStretch = IslandRubberBandPhysics.stretch(distance: rawSignedDistance, coefficient: 48, maxOutput: 42)
        } else {
            signedStretch = -IslandRubberBandPhysics.stretch(distance: -rawSignedDistance, coefficient: 42, maxOutput: 24)
        }
        let widthDelta: CGFloat
        if (context.state == .dormant || context.state == .awake) && signedStretch > 0 {
            // Gently bloom outward from the physical notch rather than pinching inside the camera cutout.
            widthDelta = min(32, signedStretch * 0.85)
        } else {
            widthDelta = IslandRubberBandPhysics.widthDelta(forPullDeltaY: signedStretch)
        }
        withAnimation(IslandMotion.interactiveFollow(reduceMotion: reduceMotion)) {
            motion.pullDeltaY = signedStretch
            motion.pullWidthDelta = widthDelta
        }
    }

    func cancelVerticalGestureStretch(releaseVelocityPtPerSec: CGFloat = 0) {
        guard motion.pullDeltaY != 0 || motion.pullWidthDelta != 0 else { return }
        let normalized = MotionVelocityTracker.normalizedSpringVelocity(
            velocityPtPerSec: releaseVelocityPtPerSec,
            remainingDistancePt: -motion.pullDeltaY
        )
        withAnimation(
            IslandMotion.collapse(
                reduceMotion: reduceMotion,
                rhythm: appearance.motionRhythm,
                style: islandPreferences.motionStyle,
                initialVelocityNormalized: normalized
            )
        ) {
            motion.pullDeltaY = 0
            motion.pullWidthDelta = 0
        }
    }

    func handleSwipeScrub(offsetX: CGFloat) {
        guard !reduceMotion else { return }
        motion.swipeScrubOffset = offsetX
    }

    func cancelSwipeScrub(releaseVelocityPtPerSec: CGFloat = 0) {
        guard motion.swipeScrubOffset != 0 else { return }
        if reduceMotion {
            motion.swipeScrubOffset = 0
            return
        }
        let normalized = MotionVelocityTracker.normalizedSpringVelocity(
            velocityPtPerSec: releaseVelocityPtPerSec,
            remainingDistancePt: -motion.swipeScrubOffset
        )
        withAnimation(
            IslandMotion.compartmentSwitch(
                reduceMotion: reduceMotion,
                rhythm: appearance.motionRhythm,
                style: islandPreferences.motionStyle,
                initialVelocityNormalized: normalized
            )
        ) {
            motion.swipeScrubOffset = 0
        }
    }

    // MARK: - Panel Callbacks & System Observers

    var isDormantOrAwakeClickEligible: Bool {
        context.state == .dormant
            || (context.state == .awake && !context.isDragMagnetActive && !isWeftVisible)
    }

    func containsDormantOrAwakeClickPoint(_ screenPoint: CGPoint) -> Bool {
        if context.state == .awake && !context.isDragMagnetActive {
            return layout.containsInteractivePoint(screenPoint)
        }
        // Let direct clicks inside the below-notch transient pulse action banner route straight to
        // its SwiftUI Open / Reveal / Collect buttons instead of hijacking them to open the Island.
        if context.state == .dormant,
           showsTransientPulseActionStrip,
           layout.transientPulseActionStripScreenRect?.contains(screenPoint) == true {
            return false
        }
        return layout.containsDormantClickPoint(screenPoint, isWeftVisible: isWeftVisible)
    }

    func configurePanelCallbacks() {
        panelCallbacks.isOutboundDragActive = { [weak self] in
            self?.isOutboundDragActive == true
        }
        panelCallbacks.isDormantForClick = { [weak self] in
            self?.isDormantOrAwakeClickEligible == true
        }
        panelCallbacks.isDormantClickHit = { [weak self] screenPoint in
            self?.containsDormantOrAwakeClickPoint(screenPoint) == true
        }
        panelCallbacks.onDormantClick = { [weak self] in
            self?.handleIslandTap()
        }
        panelCallbacks.onShellContextMenu = { [weak self] screenPoint in
            guard let self, let panel = self.panel, !self.isWeftVisible,
                  !self.isOutboundDragActive, !self.context.isDragMagnetActive else { return false }
            let isInIsland = self.isDormantOrAwakeClickEligible
                ? self.containsDormantOrAwakeClickPoint(screenPoint)
                : self.layout.containsInteractivePoint(screenPoint)
            guard isInIsland else { return false }
            JadeMenuPresenter.shared.presentContextMenu(
                at: screenPoint, in: panel, entries: self.islandShellContextMenuEntries(),
                accentMaterial: .obsidianGold, surfacePalette: .obsidianGold
            )
            return true
        }
        panelCallbacks.isExpandedForSwipe = { [weak self] in
            guard let self else { return false }
            return self.context.state == .expanded && self.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        panelCallbacks.swipeEdgeAvailability = { [weak self] in
            self?.currentSwipeEdgeAvailability() ?? (canStepPrevious: true, canStepNext: true)
        }
        panelCallbacks.onSwipeScrub = { [weak self] offsetX in
            self?.handleSwipeScrub(offsetX: offsetX)
        }
        panelCallbacks.onSwipeScrubCancelled = { [weak self] releaseVelocity in
            self?.cancelSwipeScrub(releaseVelocityPtPerSec: releaseVelocity)
        }
        panelCallbacks.onSwipeCompartment = { [weak self] delta, releaseVelocity in
            self?.stepCompartment(delta: delta, releaseVelocity: releaseVelocity)
        }
        panelCallbacks.onVerticalScrollSample = { [weak self] sample in
            self?.handleVerticalScrollSample(sample) == true
        }
        panelCallbacks.onDragEntered = { [weak self] location in
            guard let self, self.context.state != .error else { return false }
            guard let zone = self.layout.dropZone(
                atWindowPoint: location,
                panelHeight: self.panel?.frame.height,
                previousZone: self.context.hoveredDropZone,
                flowSlotIDs: self.pinnedDropFlows.map(\.id)
            ) else {
                return false
            }
            self.enteredDropInCurrentPress = true
            self.dispatch(.dragHoverChanged(true))
            self.dispatch(.dropZoneChanged(zone))
            return true
        }
        panelCallbacks.onDragLocationChanged = { [weak self] location in
            guard let self else { return false }
            let zone = self.layout.dropZone(
                atWindowPoint: location,
                panelHeight: self.panel?.frame.height,
                previousZone: self.context.hoveredDropZone,
                flowSlotIDs: self.pinnedDropFlows.map(\.id)
            )
            if let zone {
                self.enteredDropInCurrentPress = true
                if !self.context.isDropHovered {
                    self.dispatch(.dragHoverChanged(true))
                }
                if zone != self.context.hoveredDropZone {
                    self.dispatch(.dropZoneChanged(zone))
                    self.performHaptic(.alignment)
                }
                return true
            }
            if self.context.isDropHovered || self.context.hoveredDropZone != nil {
                self.dispatch(.dragHoverChanged(false))
            }
            if !self.dragDetector.isNear && !self.pendingDropEnd && self.context.isDragMagnetActive {
                self.dispatch(.dragRetreated)
            }
            return false
        }
        panelCallbacks.onDragExited = { [weak self] in
            guard let self else { return }
            self.dispatch(.dragHoverChanged(false))
            if !self.dragDetector.isNear && !self.pendingDropEnd && self.context.isDragMagnetActive {
                self.dispatch(.dragRetreated)
            }
        }
        panelCallbacks.onDragDropped = { [weak self] urls, location in
            guard let self, !urls.isEmpty else { return false }
            let resolvedZone = self.layout.dropZone(
                atWindowPoint: location,
                panelHeight: self.panel?.frame.height,
                previousZone: self.context.hoveredDropZone,
                flowSlotIDs: self.pinnedDropFlows.map(\.id)
            ) ?? self.context.hoveredDropZone ?? .desk
            self.droppedInCurrentPress = true
            let rawFileLabel: String
            switch resolvedZone {
            case .flow(let workflowID):
                let flowName = self.pinnedDropFlows.first(where: { $0.id == workflowID })?.name
                    ?? self.text("flow.sidebar.title")
                rawFileLabel = "\(flowName) · \(urls.count)"
            case .weft:
                rawFileLabel = urls.count == 1
                    ? urls[0].lastPathComponent
                    : "\(urls.count) \(self.text("island.result.hungToWeft"))"
            case .desk:
                rawFileLabel = urls.count == 1
                    ? urls[0].lastPathComponent
                    : "\(urls.count) \(self.text("island.result.collected"))"
            }
            let fileLabel = self.mistEnabled ? MistShieldMask.fixedPlaceholder : rawFileLabel
            self.latestResultPreview = IslandResultPreview(
                assetUUID: nil,
                kind: .file,
                summary: fileLabel,
                isPinned: false,
                destination: resolvedZone
            )
            self.latestResultThumbnail = nil
            switch resolvedZone {
            case .weft:
                if let onFilesHungToWeft = self.onFilesHungToWeft {
                    onFilesHungToWeft(urls)
                } else {
                    self.onFilesCollected(urls)
                }
            case .desk:
                self.onFilesCollected(urls)
            case .flow(let workflowID):
                if let onFilesDroppedToFlow = self.onFilesDroppedToFlow {
                    onFilesDroppedToFlow(workflowID, urls)
                } else {
                    self.onFilesCollected(urls)
                }
            }
            self.dispatch(.dragDropped(fileCount: urls.count, summary: fileLabel))
            self.playAcousticCue(.liquidSwallow)
            JadeDragFeedback.performDropSettleHaptic(reduceMotion: self.reduceMotion)
            if self.pendingDropEnd {
                self.finalizeDragEnd(at: ProcessInfo.processInfo.systemUptime)
            }
            return true
        }
        panelCallbacks.onDragSessionEnded = { [weak self] in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let signals = self.dragDetector.sessionEnded()
            for signal in signals {
                self.handleDragSignal(signal, now: now)
            }
            if self.pendingDropEnd {
                self.finalizeDragEnd(at: now)
            }
        }
        panelCallbacks.onEscapePressed = { [weak self] in
            _ = self?.handleEscape()
        }
        panelCallbacks.onFocusSearch = { [weak self] in
            self?.focusSearch() ?? false
        }
        panelCallbacks.onMoveSelection = { [weak self] delta in
            self?.moveSearchSelection(delta: delta)
        }
        panelCallbacks.onSubmitSelection = { [weak self] in
            self?.submitCurrentSearchSelection()
        }
        panelCallbacks.onKeyFocusLost = { [weak self] in
            self?.dispatch(.keyFocusLost)
        }
    }

    func installWorkspaceAndAppObservers() {
        let nc = NotificationCenter.default
        let wnc = NSWorkspace.shared.notificationCenter

        observers.append(
            nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dispatch(.screenConfigurationChanged)
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshAccessibilityFlags()
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isScreenAsleep = true
                    self?.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isScreenAsleep = false
                    self.refreshFullScreenStateIfStale(force: true)
                    self.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isSessionInactive = true
                    self?.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isSessionInactive = false
                    self.refreshFullScreenStateIfStale(force: true)
                    self.syncGoldRimAmbientState()
                }
            }
        )
        if let panel {
            installPanelOcclusionObserver(for: panel)
        }
        observers.append(
            wnc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.refreshFullScreenStateIfStale(force: true)
                    self.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.refreshFullScreenStateIfStale(force: true)
                    self.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            nc.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let inDrag = self.dragDetector.phase == .draggingFiles || self.pendingDropEnd
                    if let target = self.dragGuard.becameActive(at: ProcessInfo.processInfo.systemUptime, dragInProgress: inDrag) {
                        self.immediateHandBack(to: target)
                    }
                }
            }
        )
    }

    func installShortcuts(useSystemRegistrar: Bool) {
        let registrar: any GlobalShortcutRegistrar = useSystemRegistrar
            ? CarbonGlobalShortcutRegistrar()
            : NoOpShortcutRegistrar()
        let manager = GlobalShortcutManager(registrar: registrar)
        manager.onTrigger = { [weak self] action in
            self?.triggerShortcut(action)
        }
        manager.onDynamicTrigger = { [weak self] actionID in
            self?.onDynamicShortcutTriggered?(actionID)
        }
        manager.applyDefaults()
        if case .conflicted = manager.status(for: .toggleIsland),
           let alt = GlobalShortcutAction.toggleIsland.suggestedAlternative {
            _ = manager.bind(alt, to: .toggleIsland)
        }
        self.shortcutManager = manager
        updateShortcutStatuses(manager.statuses)
    }

    func applyCustomShortcuts(_ custom: [GlobalShortcutAction: KeyCombination]) {
        var mapped: [String: KeyCombination] = [:]
        for (action, combo) in custom {
            mapped[action.namespacedID] = combo
        }
        applyCustomShortcutBindings(mapped)
    }

    func applyCustomShortcutBindings(
        _ bindings: [String: KeyCombination],
        clearedActionIDs: Set<String> = []
    ) {
        guard let shortcutManager else { return }
        shortcutManager.resetToDefaults()
        let toggleIslandID = GlobalShortcutAction.toggleIsland.namespacedID
        if case .conflicted = shortcutManager.status(for: .toggleIsland),
           bindings[toggleIslandID] == nil,
           !clearedActionIDs.contains(toggleIslandID),
           let alt = GlobalShortcutAction.toggleIsland.suggestedAlternative {
            _ = shortcutManager.bind(alt, to: .toggleIsland)
        }
        for (actionID, combo) in bindings {
            _ = shortcutManager.bindDynamic(combo, to: actionID)
        }
        for clearedID in clearedActionIDs where bindings[clearedID] == nil {
            _ = shortcutManager.bindDynamic(nil, to: clearedID)
        }
        updateShortcutStatuses(shortcutManager.statuses)
    }

    func syncPluginShortcuts(
        activeDescriptors: [PluginShortcutDescriptor],
        disabledOwnerIDs: Set<String>,
        persistedBindings: [String: KeyCombination],
        clearedActionIDs: Set<String> = []
    ) {
        guard let shortcutManager else { return }
        for ownerID in disabledOwnerIDs {
            shortcutManager.unregisterPluginShortcuts(ownerID: ownerID)
        }
        let activeByOwner = Dictionary(grouping: activeDescriptors, by: \.ownerPluginID)
        let existingDynamicOwners = Set(shortcutManager.dynamicDescriptors.values.map(\.ownerPluginID))
        for ownerID in existingDynamicOwners where !disabledOwnerIDs.contains(ownerID) {
            let keepIDs = Set((activeByOwner[ownerID] ?? []).map(\.id))
            shortcutManager.pruneDynamicShortcuts(ownerID: ownerID, keeping: keepIDs)
        }
        for (ownerID, descriptors) in activeByOwner where !disabledOwnerIDs.contains(ownerID) {
            shortcutManager.registerPluginShortcuts(
                descriptors,
                persistedBindings: persistedBindings,
                clearedActionIDs: clearedActionIDs,
                allowDefaults: ownerID.hasPrefix("builtin.") || ownerID == GlobalShortcutAction.kernelOwnerID
            )
        }
        updateShortcutStatuses(shortcutManager.statuses)
    }

    func validateShortcut(_ combination: KeyCombination, forActionID actionID: String) -> ShortcutConflict? {
        shortcutManager?.validateDynamic(combination, for: actionID)
    }

    func setShortcutRecordingSuspended(_ suspended: Bool) {
        shortcutManager?.setRecordingSuspended(suspended)
    }

    @discardableResult
    func rebindShortcut(_ combination: KeyCombination?, for action: GlobalShortcutAction) -> ShortcutBindingStatus {
        rebindShortcut(combination, forActionID: action.namespacedID)
    }

    @discardableResult
    func rebindShortcut(_ combination: KeyCombination?, forActionID actionID: String) -> ShortcutBindingStatus {
        guard let shortcutManager else { return .unassigned }
        let status = shortcutManager.bindDynamic(combination, to: actionID)
        updateShortcutStatuses(shortcutManager.statuses)
        return status
    }

    func resetShortcutsToDefaults() {
        guard let shortcutManager else { return }
        shortcutManager.resetToDefaults()
        if case .conflicted = shortcutManager.status(for: .toggleIsland),
           let alt = GlobalShortcutAction.toggleIsland.suggestedAlternative {
            _ = shortcutManager.bind(alt, to: .toggleIsland)
        }
        updateShortcutStatuses(shortcutManager.statuses)
    }

    func updateShortcutStatuses(_ statuses: [GlobalShortcutAction: ShortcutBindingStatus]) {
        shortcutStatuses = statuses
        shortcutStatusesByActionID = shortcutManager?.allStatusesByActionID ?? [:]
        activeShortcutDescriptors = shortcutManager?.activeDescriptors() ?? GlobalShortcutAction.allCases.map(\.descriptor)
        rebuildCommandSearchCatalog()
        refreshSearchHits()
    }

}
