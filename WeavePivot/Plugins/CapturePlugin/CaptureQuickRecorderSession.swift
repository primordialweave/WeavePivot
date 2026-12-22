import AppKit
import ApplicationServices
@preconcurrency import AVFoundation
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI
import Carbon.HIToolbox
import CoreGraphics
import CoreMedia
import Foundation
import ImageIO
import Observation
@preconcurrency import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
public final class CaptureQuickRecorderSession {
    public let hudState: CaptureRecordingHUDState
    public var onUnexpectedStop: (@MainActor (Error) -> Void)?
    private var stream: SCStream?
    private var streamOutput: StreamOutputRelay?
    private var pipeline: CaptureQuickRecorderPipeline?
    private var targetRegion: CaptureRegion?
    private var targetWindowID: CGWindowID?
    private var recordingGeneration: UInt64 = 0
    private var recordingClock = CaptureRecordingClock(startUptime: 0)

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var workspaceActivationObserver: NSObjectProtocol?
    private var hasStartedStream = false
    private var inputMonitorGeneration: UInt64 = 0
    private var clockTask: Task<Void, Never>?

    public init(options: CaptureRecordingOptions = CaptureRecordingOptions()) {
        self.hudState = CaptureRecordingHUDState(options: options)
        self.hudState.onInputOptionsChanged = { [weak self] in
            self?.synchronizeInputMonitors()
        }
    }

    isolated deinit {
        stopMonitorsAndClock()
        let activeStream = stream
        stream = nil
        streamOutput = nil
        targetRegion = nil
        targetWindowID = nil
        pipeline?.cancelAndDiscard()
        pipeline = nil
        if let activeStream {
            Task { @MainActor in
                try? await activeStream.stopCapture()
            }
        }
    }

    public var isActive: Bool {
        hudState.isRecording
    }

    /// Starts streaming the chosen region (or window) into MP4 or GIF cleanly.
    /// Transactional: any failure rolls back monitors, timers, temp files, and `hudState.isRecording` (`P1-14`).
    public func start(
        region: CaptureRegion, windowID: CGWindowID? = nil, includingOwnWindowIDs: Set<CGWindowID> = []
    ) async throws {
        try Task.checkCancellation()
        let previousStream = discardRecording()
        let generation = recordingGeneration
        if let previousStream {
            try? await previousStream.stopCapture()
        }
        try checkRecordingStartup(generation)

        hudState.isRecording = true
        hudState.isPaused = false
        hudState.elapsedSeconds = 0
        hudState.capturedFrames = 0
        hudState.statusMessage = nil

        self.targetRegion = region
        self.recordingClock = CaptureRecordingClock(startUptime: ProcessInfo.processInfo.systemUptime)

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            try checkRecordingStartup(generation)
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let config = SCStreamConfiguration()

            let filter: SCContentFilter
            if let windowID,
               let scWindow = content.windows.first(where: {
                   $0.windowID == windowID && !SystemScreenCaptureBroker.excludesOwnWindow(
                       windowID: $0.windowID, ownerPID: $0.owningApplication?.processID,
                       currentPID: ownPID, includingOwnWindowIDs: includingOwnWindowIDs
                   )
               }) {
                filter = SCContentFilter(desktopIndependentWindow: scWindow)
                self.targetWindowID = scWindow.windowID
            } else if let display = content.displays.first(where: { $0.displayID == region.displayID }) {
                self.targetWindowID = nil
                filter = SystemScreenCaptureBroker.displayFilter(
                    display, from: content, hideDesktopIcons: false, includingOwnWindowIDs: includingOwnWindowIDs
                )
                config.sourceRect = region.displayLocalSourceRect
            } else {
                throw NSError(domain: "WeavePivot.CaptureRecording", code: 1, userInfo: [NSLocalizedDescriptionKey: "No active display found"])
            }

            // Round pixel dimensions to even integers for H.264 compatibility.
            let evenW = max(16, (region.pixelWidth / 2) * 2)
            let evenH = max(16, (region.pixelHeight / 2) * 2)

            config.width = evenW
            config.height = evenH
            config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(hudState.options.effectiveFPS))
            config.showsCursor = true
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.queueDepth = 4
            if hudState.options.format == .mp4 && hudState.options.capturesSystemAudio {
                config.capturesAudio = true
                config.excludesCurrentProcessAudio = true
            }

            let mediaPipeline = CaptureQuickRecorderPipeline(
                options: hudState.options,
                width: evenW,
                height: evenH,
                startUptime: recordingClock.startUptime
            ) { [weak self] recordedCount in
                Task { @MainActor [weak self] in
                    guard let self, self.recordingGeneration == generation else { return }
                    self.hudState.capturedFrames = recordedCount
                }
            }
            try mediaPipeline.prepareMP4WriterIfNeeded()
            self.pipeline = mediaPipeline

            let capturedClock = self.recordingClock
            let relay = StreamOutputRelay(
                handler: { [weak mediaPipeline] boxedBuffer, outputType in
                    let elapsed = capturedClock.overlayElapsed(at: ProcessInfo.processInfo.systemUptime)
                    mediaPipeline?.enqueueSampleBuffer(boxedBuffer, type: outputType, effectiveTime: elapsed)
                },
                onStopWithError: { [weak self] error in
                    Task { @MainActor [weak self] in
                        self?.handleStreamDidStopWithError(error, generation: generation)
                    }
                }
            )
            let scStream = SCStream(filter: filter, configuration: config, delegate: relay)
            let videoQueue = DispatchQueue(label: "com.weavepivot.capture.quickrecord.video", qos: .userInitiated)
            try scStream.addStreamOutput(relay, type: .screen, sampleHandlerQueue: videoQueue)
            if hudState.options.format == .mp4 && hudState.options.capturesSystemAudio {
                let audioQueue = DispatchQueue(label: "com.weavepivot.capture.quickrecord.audio", qos: .userInitiated)
                try scStream.addStreamOutput(relay, type: .audio, sampleHandlerQueue: audioQueue)
            }

            self.streamOutput = relay
            self.stream = scStream
            try await scStream.startCapture()
            if recordingGeneration != generation {
                // Cancellation may have tried to stop the stream before startCapture returned.
                try? await scStream.stopCapture()
                throw CancellationError()
            }
            try Task.checkCancellation()
            hasStartedStream = true
            synchronizeInputMonitors()
            startElapsedClockTask()
        } catch {
            if recordingGeneration == generation {
                await cancel()
            }
            throw error
        }
    }

    private func checkRecordingStartup(_ generation: UInt64) throws {
        guard recordingGeneration == generation else { throw CancellationError() }
        try Task.checkCancellation()
    }

    public func togglePause() {
        guard hudState.isRecording else { return }
        hudState.isPaused.toggle()
        recordingClock.setPaused(hudState.isPaused, at: ProcessInfo.processInfo.systemUptime)
        pipeline?.setPaused(hudState.isPaused)
        if hudState.isPaused {
            hudState.latestKeystroke = nil
        }
    }

    /// Stops recording and returns the finished MP4 or GIF payload ready for Desk & Quick Access.
    public func stopAndFinalize() async -> CaptureRecordingResult? {
        recordingGeneration &+= 1
        guard hudState.isRecording else { return nil }
        hudState.isRecording = false
        stopMonitorsAndClock()

        let activeStream = stream
        let activePipeline = pipeline
        let endUptime = ProcessInfo.processInfo.systemUptime
        let totalElapsed = recordingClock.activeElapsed(at: endUptime)
        activePipeline?.endCapture(at: recordingClock.overlayElapsed(at: endUptime))
        stream = nil
        streamOutput = nil
        pipeline = nil
        targetRegion = nil
        targetWindowID = nil
        if let activeStream {
            try? await activeStream.stopCapture()
        }

        return await activePipeline?.finish(totalElapsed: totalElapsed)
    }

    public func cancel() async {
        if let activeStream = discardRecording() {
            try? await activeStream.stopCapture()
        }
    }

    func handleStreamDidStopWithError(_ error: Error, generation: UInt64? = nil) {
        if let generation, recordingGeneration != generation { return }
        guard hudState.isRecording || stream != nil || pipeline != nil else { return }
        _ = discardRecording()
        hudState.statusMessage = LogRedactor.redact(error.localizedDescription)
        onUnexpectedStop?(error)
    }

    private func discardRecording() -> SCStream? {
        recordingGeneration &+= 1
        hudState.isRecording = false
        hudState.isPaused = false
        stopMonitorsAndClock()
        let activeStream = stream
        stream = nil
        streamOutput = nil
        targetRegion = nil
        targetWindowID = nil
        pipeline?.cancelAndDiscard()
        pipeline = nil
        return activeStream
    }

    // MARK: - Private Input & Clock Helpers

    private func currentOverlayRecordingTime() -> Double {
        recordingClock.overlayElapsed(at: ProcessInfo.processInfo.systemUptime)
    }

    private func startElapsedClockTask() {
        clockTask?.cancel()
        clockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                if let self, self.hudState.isRecording {
                    let uptime = ProcessInfo.processInfo.systemUptime
                    self.hudState.elapsedSeconds = self.recordingClock.activeElapsed(at: uptime)
                    if let badge = self.hudState.latestKeystroke {
                        if IsSecureEventInputEnabled() {
                            self.clearKeystroke()
                        } else if badge.opacity(at: self.recordingClock.overlayElapsed(at: uptime)) == 0 {
                            self.hudState.latestKeystroke = nil
                        }
                    }
                } else {
                    break
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func synchronizeInputMonitors() {
        guard hasStartedStream, hudState.isRecording else { return }
        removeInputMonitors()
        let generation = inputMonitorGeneration
        if hudState.options.showsClickRipples {
            let mouseMask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseMask) { [weak self] event in
                let pt = NSEvent.mouseLocation
                let isRight = event.type == .rightMouseDown
                Task { @MainActor [weak self] in
                    guard let self, self.inputMonitorGeneration == generation else { return }
                    self.recordMouseClick(atScreenPoint: pt, isSecondary: isRight)
                }
            }
            localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseMask) { [weak self] event in
                let pt = NSEvent.mouseLocation
                let isRight = event.type == .rightMouseDown
                self?.recordMouseClick(atScreenPoint: pt, isSecondary: isRight)
                return event
            }
        } else {
            pipeline?.clearRipples()
        }

        guard hudState.options.showsKeystrokes else {
            stopObservingWorkspaceActivation()
            hudState.needsKeystrokeAccessibility = false
            clearKeystroke()
            return
        }
        // Global key events from other apps require Accessibility trust. Prompting or opening
        // Settings remains a separate user action, and secure input never reaches the formatter.
        let isTrusted = AXIsProcessTrusted()
        hudState.needsKeystrokeAccessibility = !isTrusted
        if isTrusted {
            globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let label = Self.keystrokeLabel(for: event) else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.inputMonitorGeneration == generation else { return }
                    self.recordKeystroke(label: label)
                }
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if let label = Self.keystrokeLabel(for: event) {
                self?.recordKeystroke(label: label)
            }
            return event
        }
        if workspaceActivationObserver == nil {
            workspaceActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let needsAccessibility = !AXIsProcessTrusted()
                    guard self.hudState.needsKeystrokeAccessibility != needsAccessibility ||
                            (!needsAccessibility && self.globalKeyMonitor == nil) else { return }
                    self.synchronizeInputMonitors()
                }
            }
        }
    }

    private nonisolated static func keystrokeLabel(for event: NSEvent) -> String? {
        guard !IsSecureEventInputEnabled() else { return nil }
        return CaptureRecordingKeystrokeBadge.formatKeystroke(
            characters: event.charactersIgnoringModifiers,
            modifiers: event.modifierFlags,
            keyCode: event.keyCode
        )
    }

    private func recordMouseClick(atScreenPoint screenPoint: CGPoint, isSecondary: Bool) {
        guard hudState.isRecording, !hudState.isPaused, hudState.options.showsClickRipples,
              let region = targetRegion else { return }
        let rect = liveTargetGlobalPointsRect(fallback: region.globalPointsRect)
        guard rect.width > 1, rect.height > 1, rect.contains(screenPoint) else { return }
        let normX = (screenPoint.x - rect.minX) / rect.width
        // AppKit screen coordinates have bottom-left Y; convert to top-left normalized Y.
        let normY = 1.0 - ((screenPoint.y - rect.minY) / rect.height)
        pipeline?.appendRipple(
            CaptureRecordingClickRipple(
                normalizedPoint: CGPoint(x: normX, y: normY),
                timestamp: currentOverlayRecordingTime(),
                isSecondary: isSecondary
            )
        )
    }

    private func liveTargetGlobalPointsRect(fallback: CGRect) -> CGRect {
        guard let windowID = targetWindowID,
              let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: Any]],
              let entry = list.first,
              let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
              let quartzRect = CGRect(dictionaryRepresentation: boundsDict),
              quartzRect.width > 1, quartzRect.height > 1 else {
            return fallback
        }
        let primaryHeight = NSScreen.screens.first(where: {
            abs($0.frame.origin.x) < 0.5 && abs($0.frame.origin.y) < 0.5
        })?.frame.height ?? NSScreen.main?.frame.height ?? fallback.maxY
        return SystemScreenCaptureBroker.appKitGlobalRect(
            fromQuartzRect: quartzRect,
            primaryDisplayHeight: primaryHeight
        )
    }

    private func recordKeystroke(label: String) {
        guard hudState.isRecording, !hudState.isPaused, hudState.options.showsKeystrokes,
              !IsSecureEventInputEnabled() else { return }
        let badge = CaptureRecordingKeystrokeBadge(label: label, timestamp: currentOverlayRecordingTime())
        hudState.latestKeystroke = badge
        pipeline?.setLatestKeystroke(badge)
    }

    private func clearKeystroke() {
        hudState.latestKeystroke = nil
        pipeline?.setLatestKeystroke(nil)
    }

    private func stopMonitorsAndClock() {
        clockTask?.cancel()
        clockTask = nil
        hasStartedStream = false
        removeInputMonitors()
        stopObservingWorkspaceActivation()
        hudState.latestKeystroke = nil
        hudState.needsKeystrokeAccessibility = false
    }

    private func stopObservingWorkspaceActivation() {
        if let workspaceActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceActivationObserver)
            self.workspaceActivationObserver = nil
        }
    }

    private func removeInputMonitors() {
        inputMonitorGeneration &+= 1
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m); globalMouseMonitor = nil }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m); localMouseMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
    }
}

struct SendableSampleBufferBox: @unchecked Sendable {
    let buffer: CMSampleBuffer
}

private final class StreamOutputRelay: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let handler: @Sendable (SendableSampleBufferBox, SCStreamOutputType) -> Void
    private let onStopWithError: @Sendable (Error) -> Void

    init(
        handler: @escaping @Sendable (SendableSampleBufferBox, SCStreamOutputType) -> Void,
        onStopWithError: @escaping @Sendable (Error) -> Void
    ) {
        self.handler = handler
        self.onStopWithError = onStopWithError
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        handler(SendableSampleBufferBox(buffer: sampleBuffer), type)
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        onStopWithError(error)
    }
}

@MainActor
private final class CaptureRecordingHUDFirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Floating Liquid Celadon pill HUD displayed at screen bottom-center while Quick Recording is active (`CAP-P3-04`).
@MainActor
public final class CaptureRecordingHUDPanel: NSPanel {
    public init(
        state: CaptureRecordingHUDState,
        localize: @escaping (String) -> String,
        stopShortcut: @escaping @MainActor () -> String? = { nil },
        onTogglePause: @escaping @MainActor () -> Void,
        onStop: @escaping @MainActor () -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        let size = CGSize(width: 544, height: 52)
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = CGPoint(x: screen.midX - size.width * 0.5, y: screen.minY + 28)
        super.init(
            contentRect: CGRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true

        contentView = CaptureRecordingHUDFirstMouseHostingView(
            rootView: CaptureRecordingHUDView(
                state: state,
                localize: localize,
                stopShortcut: stopShortcut,
                onTogglePause: onTogglePause,
                onStop: onStop,
                onCancel: onCancel
            )
            .environment(\.jadeTooltipActiveAlways, true)
        )
    }
}

private struct CaptureRecordingHUDView: View {
    @Bindable var state: CaptureRecordingHUDState
    let localize: (String) -> String
    let stopShortcut: @MainActor () -> String?
    let onTogglePause: @MainActor () -> Void
    let onStop: @MainActor () -> Void
    let onCancel: @MainActor () -> Void

    var body: some View {
        HStack(spacing: 8) {
            JadeBead(
                material: state.isPaused ? .amberHoney : .cinnabarRed,
                size: 9,
                motion: state.isPaused ? .static : .breathing
            )

            Text(state.formattedElapsed)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(JadePalette.ink)

            JadeTagPill(title: state.options.format.displayLabel, material: .imperialEmerald, emphasis: .soft)
                .fixedSize(horizontal: true, vertical: false)

            JadeIconButton(
                icon: .clickRipple,
                title: localize("capture.record.clickRipples"),
                selected: state.options.showsClickRipples,
                size: 28
            ) {
                state.options.showsClickRipples.toggle()
            }

            JadePill(
                localize("capture.record.keystrokes"),
                icon: .command,
                selected: state.options.showsKeystrokes,
                height: 28,
                horizontalPadding: 8,
                fontSize: 11
            ) {
                state.options.showsKeystrokes.toggle()
            }
            .accessibilityAddTraits(state.options.showsKeystrokes ? .isSelected : [])

            if let badge = state.latestKeystroke {
                JadeKeycapBadge(badge.label)
                    .accessibilityHidden(true)
            } else if state.needsKeystrokeAccessibility {
                JadePill(
                    localize("capture.record.keystrokes.grantAccess"),
                    height: 28,
                    horizontalPadding: 8,
                    fontSize: 11
                ) {
                    if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(settings)
                    }
                }
                .jadeTooltip(
                    localize("capture.record.keystrokes.grantAccess"),
                    detail: localize("capture.record.keystrokes.permissionDetail")
                )
                .accessibilityHint(localize("capture.record.keystrokes.permissionDetail"))
            }

            Spacer(minLength: 4)

            JadeIconButton(
                icon: state.isPaused ? .play : .pause,
                title: localize(state.isPaused ? "capture.record.resume" : "capture.record.pause"),
                size: 28
            ) {
                onTogglePause()
            }

            JadePill(
                localize("capture.record.stop"),
                icon: .stop,
                emphasis: .prominent,
                height: 30,
                horizontalPadding: 11
            ) {
                onStop()
            }
            .jadeTooltip(localize("capture.record.stop"), icon: .stop, shortcut: stopShortcut())

            JadeIconButton(
                icon: .xmark,
                title: localize("component.action.cancel"),
                size: 28
            ) {
                onCancel()
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .jadeSurface(.floatingGlass, radius: 26)
    }
}
