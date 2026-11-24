import AppKit
import FusionDomain
import os
import QuartzCore

@MainActor
final class FrameRecorder: NSObject {
    private(set) var stamps: [CFTimeInterval] = []
    @objc func tick(_ link: CADisplayLink) { stamps.append(link.timestamp) }
}

/// How long each pass of the main run loop kept the main thread. A frame can only be
/// committed between passes, so a pass longer than one display frame is a late commit.
@MainActor
final class BusyRecorder {
    private(set) var spans: [(end: CFTimeInterval, ms: Double)] = []
    private var woke: CFTimeInterval?
    private var observers: [CFRunLoopObserver] = []

    func start() {
        // First after a wake-up and last before sleep, so a span covers everything the
        // pass did, the Core Animation commit included.
        let wake = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, CFIndex.min) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.woke = CACurrentMediaTime() }
        }
        let sleep = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self, let woke = self.woke else { return }
                let now = CACurrentMediaTime()
                self.spans.append((now, (now - woke) * 1000))
                self.woke = nil
            }
        }
        for observer in [wake, sleep].compactMap({ $0 }) {
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            observers.append(observer)
        }
    }

    func stop() {
        observers.forEach { CFRunLoopRemoveObserver(CFRunLoopGetMain(), $0, .commonModes) }
        observers = []
    }
}

/// How the scheduler treated this process during a probe. The same binary runs about twice
/// as fast on performance cores as on efficiency cores, and which ones it gets depends on how
/// it was launched, so a probe result means little without these.
struct SchedulingFacts {
    let cpu: UInt64
    let performanceCoreCPU: UInt64

    /// Raw `task_info(TASK_POWER_INFO_V2)` counters in mach time units. `libproc.h` has the
    /// same numbers but calls itself a private interface, so it is not used.
    static func now() -> SchedulingFacts? {
        var info = task_power_info_v2()
        var count = mach_msg_type_number_t(MemoryLayout<task_power_info_v2>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO_V2), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        return SchedulingFacts(cpu: info.cpu_energy.total_user + info.cpu_energy.total_system,
                               performanceCoreCPU: info.task_ptime)
    }

    /// The task role the system last requested for this process, as a `task_role_t` raw value.
    static func taskRole() -> Int? {
        var policy = task_category_policy()
        var count = mach_msg_type_number_t(MemoryLayout<task_category_policy>.size / MemoryLayout<integer_t>.size)
        var isDefault: boolean_t = 0
        let status = withUnsafeMutablePointer(to: &policy) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_policy_get(mach_task_self_, task_policy_flavor_t(TASK_CATEGORY_POLICY), $0, &count, &isDefault)
            }
        }
        return status == KERN_SUCCESS ? Int(policy.role.rawValue) : nil
    }

    static func report(from start: SchedulingFacts?, to end: SchedulingFacts?, qosAtStart: UInt32) -> [String: Any] {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        func seconds(_ ticks: UInt64) -> Double {
            ((Double(ticks) * Double(timebase.numer) / Double(max(timebase.denom, 1)) / 1e9) * 1000).rounded() / 1000
        }
        var fields: [String: Any] = [
            "mainThreadQoSAtStart": Int(qosAtStart), "mainThreadQoSAtEnd": Int(qos_class_self().rawValue),
            "taskRole": taskRole() ?? -99, "darwinBackground": getpriority(PRIO_DARWIN_PROCESS, 0) == 1,
            "lowPowerMode": ProcessInfo.processInfo.isLowPowerModeEnabled,
            "thermalState": ProcessInfo.processInfo.thermalState.rawValue,
            "activeProcessorCount": ProcessInfo.processInfo.activeProcessorCount]
        if let start, let end {
            let cpu = end.cpu - start.cpu
            fields["cpuSeconds"] = seconds(cpu)
            fields["performanceCoreCPUSeconds"] = seconds(end.performanceCoreCPU - start.performanceCoreCPU)
            fields["performanceCoreShare"] = cpu == 0 ? 0 : (Double(end.performanceCoreCPU - start.performanceCoreCPU) / Double(cpu) * 1000).rounded() / 1000
        }
        return fields
    }
}

/// Marks each replayed transition inside an Instruments recording, in the recording's own
/// clock. Fixed names only; nothing the user owns is ever logged.
private let probeSignposter = OSSignposter(subsystem: "local.weavepivot.poc.island-fusion", category: .pointsOfInterest)

/// Coarse cost numbers. They bound main-thread behaviour only; GPU compositing
/// cost and frames dropped in the render server need Instruments.
@MainActor
enum Probes {
    /// Replays real animated transitions and records how long the main thread was held.
    /// The island opens and closes on screen while this runs. It never takes the keyboard.
    static func frames(_ c: IslandCoordinator, cycles: Int = 12) async {
        c.suppressKey = true
        c.model.contentHidden = c.options.outlineOnly
        c.pointerLocation = { CGPoint(x: -100_000, y: -100_000) }
        guard let view = c.panel.contentView else { return }
        // Recorded from the start: during the wait before the first transition the island draws
        // nothing, so whatever a recorder sees on the display then is not the island's doing.
        let busy = BusyRecorder()
        busy.start()
        // A longer wait lets a recorder attach, and puts launch work behind the first transition.
        let settle = 0.5
        if c.options.probeDelay > settle { try? await Task.sleep(for: .seconds(c.options.probeDelay - settle)) }
        let frames = FrameRecorder()
        let link = view.displayLink(target: frames, selector: #selector(FrameRecorder.tick(_:)))
        link.add(to: .main, forMode: .common)
        try? await Task.sleep(for: .seconds(settle))
        let measuredFrom = CACurrentMediaTime()
        InkTrace.shared.start()
        let warm = frames.stamps.count
        let cpu = cpuSeconds()
        let began = uptime()
        let schedulingStart = SchedulingFacts.now()
        let qosAtStart = qos_class_self().rawValue
        var marks: [(time: CFTimeInterval, label: String)] = []
        func step(_ name: StaticString, _ pause: Double, _ action: () -> Void) async {
            marks.append((CACurrentMediaTime(), name.description))
            probeSignposter.emitEvent(name)
            action()
            try? await Task.sleep(for: .seconds(pause))
        }
        for _ in 0..<cycles {
            await step("to-awake", 0.2) { c.send(.hoverElapsed) }
            await step("to-compact", 0.3) { c.send(.clicked) }
            await step("to-expanded", 0.4) {
                // Positive control for `hitches.py` only; zero in every real measurement.
                if c.options.probeStallMs > 0 { Thread.sleep(forTimeInterval: c.options.probeStallMs / 1000) }
                c.send(.clicked)
            }
            await step("to-dormant", 0.3) { c.send(.escape(hasQuery: false)) }
            await step("to-search", 0.3) { c.send(.hotkey) }
            await step("to-results", 0.4) { c.setQuery("c") }
            await step("search-to-dormant", 0.3) { c.send(.escape(hasQuery: false)) }
        }
        let ended = CACurrentMediaTime()
        probeSignposter.emitEvent("probe-ended")
        let schedulingEnd = SchedulingFacts.now()
        let wall = uptime() - began
        let spent = cpuSeconds() - cpu
        busy.stop()
        link.invalidate()
        let ink = InkTrace.shared.stop()
        func round2(_ value: Double) -> Double { (value * 100).rounded() / 100 }

        let fps = c.panel.screen?.maximumFramesPerSecond ?? 60
        let frame = 1000 / Double(max(fps, 1))
        var worst: [String: Double] = [:]
        var late: [String: Int] = [:]
        // Statistics cover the replayed transitions only. The pass already running at
        // `measuredFrom` is the one that performs the first transition, so it counts.
        let measured = busy.spans.filter { $0.end >= measuredFrom }
        for span in measured {
            // The pass that ran a step's own action ends after its mark, so it is attributed to that step.
            let label = marks.last { $0.time <= span.end }?.label ?? "warm-up"
            worst[label] = max(worst[label] ?? 0, round2(span.ms))
            if span.ms > frame { late[label, default: 0] += 1 }
        }
        let lengths = measured.map(\.ms).sorted()
        func pick(_ fraction: Double) -> Double { lengths.isEmpty ? 0 : lengths[min(lengths.count - 1, Int(Double(lengths.count) * fraction))] }

        // Secondary. On a variable-refresh display the link also slows down when the system
        // picks a lower cadence, so a long gap here is not by itself a stall.
        let stamps = Array(frames.stamps.dropFirst(warm))
        let gaps = zip(stamps.dropFirst(), stamps).map { ($0 - $1) * 1000 }.sorted()
        let median = gaps.isEmpty ? 0 : gaps[gaps.count / 2]

        emit(["probe": "frames", "cycles": cycles, "transitions": cycles * 7,
              "wallSeconds": round2(wall), "cpuPercent": round2(spent / wall * 100),
              "displayMaxFPS": fps, "frameMs": round2(frame),
              "passes": lengths.count, "passMedianMs": round2(pick(0.5)), "passP99Ms": round2(pick(0.99)),
              "passMaxMs": round2(lengths.last ?? 0),
              "passesOverOneFrame": lengths.filter { $0 > frame }.count,
              "passesOverTwoFrames": lengths.filter { $0 > frame * 2 }.count,
              "worstPassMsByTransition": worst, "passesOverOneFrameByTransition": late,
              // What the live mask really did: outline widths between two states prove the
              // growth is interpolated per frame; canvas draws prove the bloom is rendered.
              "inkMaskEvaluations": ink.widths.count,
              "inkDistinctOutlineWidths": Set(ink.widths.map { ($0 * 10).rounded() / 10 }).count,
              "inkCanvasDraws": ink.blurs.count, "inkBlurMax": round2(ink.blurs.max() ?? 0),
              "linkCallbacks": stamps.count, "linkGapMedianMs": round2(median),
              "linkGapsOver2xMedian": gaps.filter { $0 > median * 2 }.count,
              "outlineOnly": c.options.outlineOnly, "asyncInk": c.model.asyncInk, "stallMs": c.options.probeStallMs,
              "bloomMs": (c.model.bloomDuration * 1000).rounded(),
              "reduceMotion": c.model.reduceMotion, "reduceTransparency": c.model.reduceTransparency,
              "peakRSSMB": round2(peakResidentMegabytes()),
              "scope": "main run-loop pass length; not GPU frame time"])
        // Second record, for lining an Instruments recording of this same run up with the
        // main-thread passes. The signposts above carry the same marks in the recording's
        // clock, which gives `hitches.py` the offset between the two.
        emit(["probe": "frames-timeline", "clock": "CACurrentMediaTime seconds",
              "marks": marks.map { [$0.label, $0.time] as [Any] }, "ended": ended, "measuredFrom": measuredFrom,
              "scheduling": SchedulingFacts.report(from: schedulingStart, to: schedulingEnd, qosAtStart: qosAtStart),
              "passesOverHalfFrame": busy.spans.filter { $0.ms > frame / 2 }.map { [$0.end, round2($0.ms)] }])
    }

    /// Sits at rest with the real pointer sampler running. Reads the pointer position
    /// only, and never opens the island.
    static func idle(_ c: IslandCoordinator, seconds: Double) async {
        c.sampler.onEvent = { _ in }
        c.sampler.onInteractive = { _ in }
        func measure(_ label: String) async {
            let ticks = c.sampler.tickCount
            let cpu = cpuSeconds()
            let began = uptime()
            try? await Task.sleep(for: .seconds(seconds))
            let wall = uptime() - began
            emit(["probe": label, "wallSeconds": (wall * 100).rounded() / 100,
                  "samplesPerSecond": (Double(c.sampler.tickCount - ticks) / wall * 10).rounded() / 10,
                  "cpuPercent": ((cpuSeconds() - cpu) / wall * 10000).rounded() / 100,
                  "peakRSSMB": (peakResidentMegabytes() * 100).rounded() / 100,
                  "endState": c.model.context.state.rawValue])
        }
        await measure("idle-natural-schedule")
        c.sampler.probeInterval = PointerSamplingPolicy.active
        await measure("idle-pinned-60hz")
        c.sampler.probeInterval = PointerSamplingPolicy.idle
        await measure("idle-pinned-8hz")
        c.sampler.probeInterval = nil
    }
}
