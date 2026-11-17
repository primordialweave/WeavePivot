import AppKit
import Darwin
import NotchDomain

@MainActor
enum NativeSmokeHarness {
    static func run(_ coordinator: IslandWindowCoordinator, originalFrontmost: pid_t?) async -> Bool {
        var passed = 0
        var failed = 0
        func check(_ id: String, _ condition: @autoclosure () -> Bool) {
            let success = condition()
            success ? (passed += 1) : (failed += 1)
            emit(["check": id, "status": success ? "pass" : "fail"])
        }
        emit(["scope": "native window + injected application events; not physical mouse/keyboard/VoiceOver QA",
              "os": ProcessInfo.processInfo.operatingSystemVersionString,
              "screenCount": NSScreen.screens.count,
              "reduceMotion": coordinator.reduceMotion,
              "realMouseInputEnabled": !coordinator.automated,
              "reduceTransparency": coordinator.reduceTransparency])
        for screen in NSScreen.screens {
            let geometry = coordinator.geometry(for: screen)
            emit(["displayID": geometry.id, "frame": NSStringFromRect(screen.frame),
                  "visibleFrame": NSStringFromRect(screen.visibleFrame),
                  "safeAreaTop": screen.safeAreaInsets.top, "scale": screen.backingScaleFactor,
                  "auxiliaryLeft": screen.auxiliaryTopLeftArea.map(NSStringFromRect) ?? "none",
                  "auxiliaryRight": screen.auxiliaryTopRightArea.map(NSStringFromRect) ?? "none"])
        }
        coordinator.refreshDisplay(animated: false)
        await settle(0.1)
        coordinator.host.updateTrackingAreas()
        check("native-panel-visible", coordinator.panel.isVisible)
        emit(["visibleWindowCount": NSApp.windows.filter(\.isVisible).count,
              "visibleIslandPanelCount": NSApp.windows.filter { $0 is IslandPanel && $0.isVisible }.count])
        check("native-one-visible-island-panel", NSApp.windows.filter { $0 is IslandPanel && $0.isVisible }.count == 1)
        check("native-nonactivating-style", coordinator.panel.styleMask.contains(.nonactivatingPanel))
        check("native-passive-not-key", !coordinator.panel.isKeyWindow)
        check("native-passive-frontmost-preserved", NSWorkspace.shared.frontmostApplication?.processIdentifier == originalFrontmost)
        check("native-tracking-installed", !coordinator.host.trackingAreas.isEmpty)
        check("native-panel-accessible-name", coordinator.panel.accessibilityLabel() == L10n.text("island.title"))

        for cycle in 0..<10 {
            coordinator.send(.pointerEntered, animated: false)
            await settle(0.18)
            check("injected-hover-wake-\(cycle + 1)", coordinator.machine.presentation == .awake)
            coordinator.send(.pointerExited, animated: false)
            check("injected-hover-leave-\(cycle + 1)", coordinator.machine.presentation == .dormant)
        }
        coordinator.send(.pointerEntered, animated: false)
        coordinator.send(.pointerExited, animated: false)
        await settle(0.18)
        check("native-hover-timer-cancelled", coordinator.machine.presentation == .dormant)
        coordinator.send(.pointerEntered, animated: false)
        let hoverTask = UUID()
        coordinator.send(.taskStarted(hoverTask), animated: false)
        await settle(0.18)
        check("native-hover-rearmed-after-task-update", coordinator.machine.presentation == .awake)
        coordinator.send(.pointerExited, animated: false)
        coordinator.send(.taskCancelled(hoverTask), animated: false)
        coordinator.send(.pointerEntered, animated: false)
        let staleHoverGeneration = coordinator.machine.generation
        coordinator.send(.pointerExited, animated: false)
        coordinator.send(.pointerEntered, animated: false)
        coordinator.send(.hoverElapsed(generation: staleHoverGeneration), animated: false)
        await settle(0.18)
        check("native-stale-hover-cannot-cancel-new-timer", coordinator.machine.presentation == .awake)
        coordinator.send(.pointerExited, animated: false)

        coordinator.send(.invoke, animated: false)
        check("injected-compact-visible", coordinator.machine.presentation == .compact && coordinator.panel.isVisible)
        if let screen = NSScreen.screens.first(where: { coordinator.geometry(for: $0).id == coordinator.machine.displayID }) {
            let safeTop = min(screen.visibleFrame.maxY, screen.frame.maxY - screen.safeAreaInsets.top) - MotionTokens.spacing
            check("native-compact-below-menu", coordinator.panel.frame.maxY <= safeTop + 0.001)
            check("native-compact-on-screen", screen.frame.contains(coordinator.panel.frame))
        }
        coordinator.send(.expand, animated: false)
        check("injected-expanded", coordinator.machine.presentation == .expanded)
        check("native-expanded-width", coordinator.panel.frame.width <= 520)
        coordinator.send(.dragEntered(valid: true), animated: false)
        coordinator.send(.outsideClick, animated: false)
        check("injected-drag-protects-panel", coordinator.machine.dragActive && coordinator.machine.presentation == .expanded)
        coordinator.send(.dragEnded, animated: false)

        coordinator.invoke(expanded: true)
        await settle(0.1)
        check("native-explicit-invoke-key-window", coordinator.panel.isKeyWindow)

        let task = UUID()
        coordinator.send(.taskStarted(task), animated: false)
        if let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: coordinator.panel.windowNumber, context: nil,
                                         characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
            coordinator.panel.sendEvent(escape)
        }
        await settle(0.1)
        check("native-panel-escape-route", coordinator.machine.presentation == .dormant)
        check("native-escape-relinquishes-key", !coordinator.panel.isKeyWindow)
        check("injected-escape-preserves-task", coordinator.machine.tasks[task] == .running)
        let frontmostBeforeCompletion = NSWorkspace.shared.frontmostApplication?.processIdentifier
        coordinator.send(.taskCompleted(task), animated: false)
        check("injected-hidden-completion-stays-hidden", coordinator.machine.presentation == .dormant)
        check("native-hidden-completion-frontmost-preserved", NSWorkspace.shared.frontmostApplication?.processIdentifier == frontmostBeforeCompletion)

        coordinator.send(.invoke, animated: false)
        let visibleTask = UUID()
        coordinator.send(.taskStarted(visibleTask), animated: false)
        coordinator.send(.taskCompleted(visibleTask), animated: false)
        check("injected-visible-result", coordinator.machine.presentation == .result)
        await settle(0.7)
        check("native-completion-timer", coordinator.machine.presentation == .dormant)
        coordinator.send(.invoke, animated: false)
        let failedTask = UUID()
        coordinator.send(.taskStarted(failedTask), animated: false)
        coordinator.send(.taskFailed(failedTask), animated: false)
        coordinator.send(.escape, animated: false)
        check("injected-error-retained", coordinator.machine.tasks[failedTask] == .failed)
        coordinator.toggleDetached()
        check("native-forced-capsule", coordinator.placement?.mode == .detachedCapsule && coordinator.panel.isVisible)
        coordinator.toggleDetached()
        check("motion-reduced-branch", MotionTokens.duration(for: .expanded, reduced: true, dragging: false) == 0)
        check("motion-drag-immediate", MotionTokens.duration(for: .expanded, reduced: false, dragging: true) == 0)
        coordinator.send(.invoke, animated: false)
        let guardedTask = UUID()
        coordinator.send(.taskStarted(guardedTask), animated: false)
        coordinator.send(.taskCompleted(guardedTask), animated: false)
        coordinator.send(.childPresented(true), animated: false)
        await settle(0.7)
        check("native-child-protects-result-timer", coordinator.machine.presentation == .result)
        coordinator.send(.childPresented(false), animated: false)
        coordinator.send(.screenChanged(999_999), animated: false)
        await settle(0.7)
        check("native-result-timer-after-display-refresh", coordinator.machine.presentation == .dormant)

        // Real idle samples, without an acceptance budget or GPU/energy claims.
        for run in 1...3 {
            let startCPU = cpuSeconds()
            let start = ProcessInfo.processInfo.systemUptime
            await settle(3)
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            emit(["idleRun": run, "seconds": elapsed,
                  "processCPUPercent": 100 * (cpuSeconds() - startCPU) / elapsed,
                  "residentBytes": residentBytes()])
        }
        coordinator.stop()
        check("native-panel-closed", !coordinator.panel.isVisible)
        emit(["total": passed + failed, "passed": passed, "failed": failed, "skipped": 0])
        return failed == 0
    }

    private static func settle(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }

    private static func residentBytes() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.resident_size : 0
    }

    static func emit(_ record: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
              let line = String(data: data, encoding: .utf8) else { return }
        print(line)
        fflush(stdout)
    }
}
