#if DEBUG || WEAVE_DEV_UI
import SwiftUI
import WeavePluginKit
import WeaveServices
import WeaveDesignSystem

struct GalleryFeedbackView: View {
    let text: (String) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GalleryPresentationPair {
                GalleryPresentationCard(key: "feedback.receipt", text: text) { GalleryReceiptExample(text: text) }
                GalleryPresentationCard(key: "feedback.banner", text: text) { GalleryActionNoticeExample(text: text) }
            }
            GalleryPresentationCard(key: "feedback.undo", text: text) { GalleryUndoExample(text: text) }
            GalleryPresentationPair {
                GalleryPresentationCard(key: "feedback.task", text: text) { GalleryTaskExample(text: text) }
                GalleryPresentationCard(key: "feedback.error", text: text) { GalleryErrorExample(text: text) }
            }
            GalleryPresentationCard(key: "feedback.empty", text: text) { GalleryEmptyExample(text: text) }
            GalleryPresentationCard(key: "feedback.permission", text: text) { GalleryPermissionExample(text: text) }
        }
    }
}

private struct GalleryReceiptExample: View {
    let text: (String) -> String
    @State private var location = 0
    @State private var receipt = JadeReceiptState()
    @State private var copyBuffer = ""
    @State private var announcer = VoiceOverAnnouncer()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSegmentedControl(titles: [text("gallery.present.inline"), text("gallery.present.corner")],
                                 selection: $location, style: .celadon, height: 30)
                .frame(maxWidth: 330)
            HStack {
                let done = receipt.visible?.location == .inline
                JadePill(text(done ? "gallery.present.copied" : "gallery.present.copyDemo"),
                         icon: done ? .check : .copy, emphasis: .soft, height: 32) {
                    // The sample's private copy buffer keeps the system pasteboard untouched.
                    copyBuffer = "WEAVE-01"
                    receipt.present(receipt.latest + 1, at: location == 0 ? .inline : .toast)
                    if location == 1 {
                        JadeToastPresenter.shared.show(
                            text("gallery.present.copied"),
                            tone: .success,
                            icon: .checkCircle,
                            duration: 1.8
                        )
                    }
                    _ = announcer.announce(text("gallery.present.copied"))
                }
                Spacer(minLength: 4)

            }
            .frame(minHeight: 36)
            .jadeSuccessReceipt($receipt, message: text("gallery.present.copied"))
        }
    }
}

struct GalleryActionNoticeExample: View {
    let text: (String) -> String
    @State private var paused = true

    var body: some View {
        if paused {
            JadeActionBanner(tone: .warning, icon: .pause, message: text("gallery.present.paused"),
                             actionTitle: text("gallery.present.resume")) { paused = false }
        } else {
            JadePill(text("gallery.present.pause"), icon: .pause, emphasis: .soft, height: 32) { paused = true }
        }
    }
}

private struct GalleryUndoExample: View {
    let text: (String) -> String
    @State private var current = "Weave"
    @State private var draft = "Weave 2"
    @State private var previous: String?
    @State private var showReceipt = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            JadeFoundationEditor(title: text("gallery.present.sampleText"), value: $draft)
            HStack(spacing: 8) {
                JadePill(text("gallery.present.save"), icon: .save, emphasis: .soft, height: 32) {
                    previous = current
                    current = draft
                    showReceipt = true
                }
                .disabled(current == draft)
                JadeIconButton(icon: .undo, title: text("gallery.present.undo"), size: 32, action: undo)
                    .disabled(previous == nil)
                Text(verbatim: current)
                    .font(JadeTypography.captionMedium)
                    .foregroundStyle(JadePalette.secondaryInk)
            }
            if showReceipt {
                HStack(spacing: 8) {
                    JadeActionBanner(tone: .success, message: text("gallery.present.updated"),
                                     actionTitle: text("gallery.present.undo"), action: undo)
                    JadeIconButton(icon: .xmark, title: text("gallery.present.hideNotice"), size: 28) { showReceipt = false }
                }
            }
        }
    }

    private func undo() {
        guard let previous else { return }
        current = previous
        draft = previous
        self.previous = nil
        showReceipt = false
    }
}

private struct GalleryTaskExample: View {
    let text: (String) -> String
    @State private var generation = 0
    @State private var state: TaskState = .queued
    @State private var started = false
    @State private var progress: Double?
    @State private var taskID = UUID()

    private var busy: Bool { started && !state.isTerminal }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            JadeBusyAction(title: text(busy ? "gallery.present.loading" : "gallery.present.loadPreview"),
                           icon: .eye, isBusy: busy) {
                guard !busy else { return }
                taskID = UUID()
                progress = nil
                state = .queued
                started = true
                generation += 1
            }
            if started {
                TaskProgressRow(model: .init(id: taskID, title: text("gallery.present.preview"), state: state, progress: progress),
                                statusText: text("gallery.present.task." + state.rawValue),
                                cancelTitle: text("gallery.present.cancel"), retryTitle: text("gallery.present.retry"),
                                cancelAction: { state = .cancelled; progress = nil; generation += 1 }, retryAction: nil)
            }
            Group {
                if busy {
                    JadeLoadingPlaceholder(label: text("gallery.present.loading"))
                } else if state == .succeeded {
                    HStack { JadeGlyph(.image, size: 38); Text(text("gallery.present.previewReady")) }
                }
            }
            .frame(minHeight: 44)
        }
        .task(id: generation) {
            guard busy else { return }
            do {
                try await Task.sleep(for: .milliseconds(400))
                state = .running
                try await Task.sleep(for: .milliseconds(650))
                progress = 0.5
                try await Task.sleep(for: .milliseconds(850))
                progress = 1
                state = .succeeded
            } catch { return }
        }
        .onDisappear { if busy { state = .cancelled; progress = nil } }
    }
}

private struct GalleryErrorExample: View {
    let text: (String) -> String
    @State private var recoverability = 0
    @State private var state: TaskState = .failed
    @State private var attempt = 0
    @State private var taskID = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            JadeSegmentedControl(titles: [text("gallery.present.retryable"), text("gallery.present.needsLocation")],
                                 selection: $recoverability, style: .celadon, height: 30)
                .frame(maxWidth: 420)
                .disabled(state == .running)
                .onChange(of: recoverability) { _, _ in state = .failed }
            TaskProgressRow(model: .init(id: taskID, title: text("gallery.present.export"), state: state,
                                         isCancellable: false, errorSummary: text(recoverability == 0 ? "gallery.present.exportBusy" : "gallery.present.unwritable")),
                            statusText: text("gallery.present.task." + state.rawValue),
                            cancelTitle: text("gallery.present.cancel"), retryTitle: text("gallery.present.retry"),
                            cancelAction: nil, retryAction: recoverability == 0 ? start : nil)
            if recoverability == 1, state == .failed {
                JadePill(text("gallery.present.useDemoFolder"), icon: .folderOpen, height: 30, action: start)
            } else if state == .succeeded {
                JadePill(text("gallery.present.repeatError"), icon: .errorCircle, height: 30) { state = .failed }
            }
        }
        .task(id: attempt) {
            guard state == .running else { return }
            do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
            state = .succeeded
        }
        .onDisappear { if state == .running { state = .failed } }
    }

    private func start() {
        guard state == .failed else { return }
        taskID = UUID()
        state = .running
        attempt += 1
    }
}

private struct GalleryEmptyExample: View {
    let text: (String) -> String
    @State private var kind = 0
    private enum Phase { case loading, empty, populated }
    @State private var phase = Phase.loading
    @State private var revision = 0
    @State private var hasSample = false
    private let kinds = ["empty", "noMatches", "missing"]
    private let actions = ["addExample", "clearFilter", "relocateExample"]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            JadeSegmentedControl(titles: kinds.map { text("gallery.present." + $0) },
                                 selection: $kind, style: .celadon, height: 30)
                .onChange(of: kind) { _, _ in load(hasSample: false) }
            if phase == .loading {
                JadeLoadingPlaceholder(label: text("gallery.present.loading"))
            } else if phase == .populated {
                HStack { JadeGlyph(.document, size: 32); Text(verbatim: "Weave.txt"); Spacer()
                    JadePill(text("gallery.present.reset"), height: 30) { load(hasSample: false) }
                }
            } else {
                let emptyIcon: JadeIconName = kind == 0 ? .desk : (kind == 1 ? .search : .missingFile)
                VStack(spacing: 14) {
                    JadeGlyph(emptyIcon, size: 54)
                        .accessibilityHidden(true)
                    VStack(spacing: 5) {
                        Text(text("gallery.present." + kinds[kind]))
                            .font(JadeTypography.cardTitleProminent)
                            .foregroundStyle(JadePalette.ink)
                        Text(text("gallery.present." + kinds[kind] + "Hint"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 360)
                    }
                    JadeDivider()
                        .frame(width: 132)
                    JadePill(text("gallery.present." + actions[kind]), emphasis: .prominent, height: 34, horizontalPadding: 16) {
                        load(hasSample: true)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity)
                .jadeSurface(.inset, radius: 16)
            }
        }
        .task(id: revision) {
            guard phase == .loading else { return }
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            phase = hasSample ? .populated : .empty
        }
    }

    private func load(hasSample: Bool) {
        self.hasSample = hasSample
        phase = .loading
        revision += 1
    }
}

struct GalleryPermissionExample: View {
    let text: (String) -> String
    @State private var state: PermissionState = .notDetermined
    @State private var requestOpen = false
    @State private var resumed = false
    @State private var checked = false
    @State private var simulatedSystem: PermissionState = .notDetermined
    private let options: [PermissionState] = [.notDetermined, .granted, .denied, .revoked]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            JadeDropdown(label: text("gallery.present.permissionState"), value: Binding(
                get: { title(state) },
                set: { name in if let choice = options.first(where: { title($0) == name }) { state = choice; simulatedSystem = choice; resumed = false; checked = false } }
            ), options: options.map(title), height: 32, fixedWidth: 190)
            PermissionExplainer(model: .init(permissionTitle: text("gallery.present.capturePermission"),
                                             purposeText: text("gallery.present.capturePurpose"),
                                             dataScopeText: text("gallery.present.captureScope"), state: state),
                                statusText: title(state), compact: true,
                                requestTitle: text("gallery.present.request"), openSettingsTitle: text("gallery.present.demoSettings"),
                                recheckTitle: text(state == .granted ? "gallery.present.continue" : "gallery.present.recheck"),
                                onRequestPermission: { requestOpen = true }, onOpenSystemSettings: { requestOpen = true },
                                onRecheck: recheck)
            if resumed {
                JadeTagPill(title: text("gallery.present.resumed"), icon: .checkCircle)
            } else if checked {
                Text(text("gallery.present.checked") + " · " + title(state)).font(JadeTypography.caption)
            }
        }
        .jadeModal(isPresented: $requestOpen, onDismiss: recheck) {
            VStack(alignment: .leading, spacing: 14) {
                JadeSectionHeader(text("gallery.present.demoPermission"), showsRule: true)
                Text(text("gallery.present.captureScope")).font(JadeTypography.label).foregroundStyle(JadePalette.secondaryInk)
                HStack(spacing: 8) {
                    Spacer()
                    JadePill(text("gallery.present.cancel"), emphasis: .regular, height: 32) { requestOpen = false }.keyboardShortcut(.cancelAction)
                    JadePill(text("gallery.present.deny"), emphasis: .regular, height: 32) { simulatedSystem = .denied; requestOpen = false }
                    JadePill(text("gallery.present.allow"), emphasis: .prominent, height: 32) {
                        simulatedSystem = .granted; requestOpen = false
                    }
                }
            }
            .padding(20)
            .frame(minWidth: 360)
            .foregroundStyle(JadePalette.ink)
            .background(JadePalette.milky)
        }
    }

    private func recheck() {
        state = simulatedSystem
        checked = true
        resumed = state == .granted
    }

    private func title(_ state: PermissionState) -> String { text("gallery.present.permission." + state.rawValue) }
}
#endif
