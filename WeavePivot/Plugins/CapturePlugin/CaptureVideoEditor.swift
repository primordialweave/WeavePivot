import AppKit
import AVFoundation
import Combine
import Observation
import SwiftUI
import WeaveDesignSystem
import WeavePluginKit

/// The player draws video only. Playback, clipping and time navigation use Jade controls.
struct CaptureVideoEditor: View {
    @Environment(\.appearsActive) private var windowIsActive
    @State private var playback = CaptureVideoPlayback()
    @State private var tabIsActive = true
    @State private var range = CaptureRecordingTrimRange()
    @State private var pendingExport: CaptureRecordingTrimRange?

    let localize: (String) -> String
    let loadURL: @MainActor () async -> URL?
    let onSave: @MainActor (CaptureRecordingTrimRange) async -> WeaveAsset?
    let onQuickLook: @MainActor () -> Void

    var body: some View {
        VStack(spacing: 9) {
            ZStack {
                if playback.duration > 0 {
                    CaptureVideoSurface(player: playback.player)
                        .accessibilityHidden(true)
                } else if playback.isUnavailable {
                    VStack(spacing: 9) {
                        Text(localize("capture.video.unavailable"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                            .multilineTextAlignment(.center)
                        JadePill(localize("desk.action.preview"), icon: .play, emphasis: .soft, action: onQuickLook)
                    }
                    .padding(14)
                } else if tabIsActive {
                    JadeSpinner(size: 22, lineWidth: 2.2)
                        .accessibilityLabel(localize("capture.video.loading"))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(.rect(cornerRadius: 18))
            .jadeSurface(.inset, radius: 18)
            .accessibilityIdentifier("capture.studio.recordingPreview")

            if playback.duration > 0 {
                transport
            }
        }
        .onJadeWarmTabActiveChange(initial: true) { active in
            tabIsActive = active
            if !active { playback.pause() }
        }
        .onChange(of: windowIsActive) { _, active in
            if !active { playback.pause() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime).receive(on: RunLoop.main)) { notification in
            if let item = notification.object as? AVPlayerItem, item === playback.player.currentItem {
                playback.finish()
            }
        }
        .task(id: tabIsActive) {
            guard tabIsActive, playback.duration == 0, !playback.isUnavailable else { return }
            await playback.load(from: loadURL)
        }
        .task(id: pendingExport) {
            guard let request = pendingExport else { return }
            let saved = await onSave(request)
            guard !Task.isCancelled else { return }
            pendingExport = nil
            JadeToastPresenter.shared.show(
                localize(saved == nil ? "capture.video.trimFailed" : "capture.record.trimmedToast"),
                tone: saved == nil ? .warning : .success
            )
        }
        .onDisappear { playback.unload() }
    }

    private var transport: some View {
        HStack(spacing: 8) {
            JadeIconButton(
                icon: playback.isPlaying ? .pause : .play,
                title: localize(playback.isPlaying ? "capture.video.pause" : "capture.video.play"),
                tooltipPlacement: .top
            ) {
                playback.togglePlayback(in: range)
            }
            .accessibilityIdentifier("capture.video.playPause")

            CaptureVideoTimeline(playback: playback, range: $range, localize: localize)

            JadeBusyAction(
                title: localize("capture.video.saveClip"),
                icon: .videoTrim,
                isBusy: pendingExport != nil
            ) {
                playback.pause()
                pendingExport = range
            }
            .disabled(range.isFullRange)
            .accessibilityIdentifier("capture.video.saveClip")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .jadeSurface(.card, radius: 16)
    }
}

@MainActor
@Observable
final class CaptureVideoPlayback {
    let player = AVPlayer()
    private(set) var duration: TimeInterval = 0
    private(set) var position: TimeInterval = 0
    private(set) var isPlaying = false
    private(set) var isUnavailable = false
    @ObservationIgnored private var timeObserver: Any?

    func load(from resolveURL: @MainActor () async -> URL?) async {
        guard let url = await resolveURL(), !Task.isCancelled else {
            if !Task.isCancelled { isUnavailable = true }
            return
        }
        do {
            let asset = AVURLAsset(url: url)
            let (playable, time) = try await asset.load(.isPlayable, .duration)
            try Task.checkCancellation()
            guard playable, time.seconds.isFinite, time.seconds > 0 else {
                isUnavailable = true
                return
            }
            duration = time.seconds
            player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
            player.actionAtItemEnd = .pause
        } catch {
            if !Task.isCancelled { isUnavailable = true }
        }
    }

    func togglePlayback(in range: CaptureRecordingTrimRange) {
        if isPlaying {
            pause()
            return
        }
        guard duration > 0, player.currentItem != nil else { return }
        pause()
        let start = duration * range.startFraction
        let end = duration * range.endFraction
        if position < start || position >= end - min(0.05, (end - start) / 2) {
            seek(to: start)
        }
        player.currentItem?.forwardPlaybackEndTime = CMTime(seconds: end, preferredTimescale: 600)
        isPlaying = true

        let interval = CMTime(value: 1, timescale: 15)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            // The observer runs on the main queue specified above.
            MainActor.assumeIsolated {
                guard let self, self.isPlaying, time.seconds.isFinite else { return }
                self.position = max(0, min(time.seconds, end))
            }
        }
        player.play()
    }

    func scrub(to seconds: TimeInterval) {
        pause()
        seek(to: seconds)
    }

    private func seek(to seconds: TimeInterval) {
        position = min(duration, max(0, seconds))
        let tolerance = CMTime(value: 1, timescale: 30)
        player.seek(
            to: CMTime(seconds: position, preferredTimescale: 600),
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        )
    }

    func pause() {
        player.pause()
        isPlaying = false
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
    }

    func finish() {
        guard isPlaying, let end = player.currentItem?.forwardPlaybackEndTime.seconds else { return }
        pause()
        position = min(duration, end)
    }

    func unload() {
        pause()
        player.replaceCurrentItem(with: nil)
        duration = 0
        position = 0
    }

    isolated deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        player.pause()
    }
}

private struct CaptureVideoSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspect
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
