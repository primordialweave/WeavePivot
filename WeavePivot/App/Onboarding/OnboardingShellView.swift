import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit

/// Root SwiftUI shell for WeavePivot's fixed-size widescreen 4-Act "Celadon Unboxing" onboarding.
struct OnboardingShellView: View {
    let controller: ApplicationController
    let appearanceState: ShellAppearanceState
    let model: OnboardingModel
    let onPulseIsland: () -> Void
    let onSendWelcomeCard: (CGPoint?) -> Void
    let onSelectProfile: (WorkspaceProfile) -> Void
    let onTryWeft: () -> Void
    let onStartRecordingShortcut: (GlobalShortcutAction) -> Void
    let onStopRecordingShortcut: () -> Void
    let onRequestPermission: (OSPermissionKind) -> Void
    let onToggleLaunchAtLogin: (Bool) -> Void
    let onSkip: () -> Void
    let onComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let accent = appearanceState.accentMaterial
        let appearance = appearanceState.appearancePreferences
        let effectiveScheme = appearanceState.resolvedColorScheme
        let effectiveReduceMotion = reduceMotion || controller.suppressesMotion || appearance.motionRhythm == .reduced

        VStack(spacing: 0) {
            // Top chrome bar sits directly over JadeWallpaper alongside the macOS close button,
            // avoiding any double-border collision with window traffic lights.
            topChromeBar(accent: accent)
                .frame(height: 46)
                .padding(.horizontal, 18)

            // Main sculpted Liquid Celadon shell tablet holding the 4-Act stage & bottom controls.
            VStack(spacing: 0) {
                actContentStage(effectiveReduceMotion: effectiveReduceMotion)
                    .padding(.horizontal, 36)
                    .padding(.top, 22)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                JadeDivider(opacity: 0.24)
                    .padding(.horizontal, 28)

                bottomBar(accent: accent, effectiveReduceMotion: effectiveReduceMotion)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 15)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .jadeSurface(.shell, radius: 21)
            .padding([.horizontal, .bottom], 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .top)
        .background {
            JadeWallpaper(useGPULayer: true)
                .ignoresSafeArea()
        }
        .foregroundStyle(JadePalette.ink)
        .preferredColorScheme(effectiveScheme)
        .environment(\.jadeAccentMaterial, accent)
        .environment(\.jadeAppearance, appearance)
        .onChange(of: controller.islandHost.context.state) { _, newState in
            guard model.currentAct == .wakeIsland else { return }
            if newState.isInteractive {
                if !model.islandAwakened {
                    model.markIslandAwakened()
                    controller.playOnboardingCue(.islandBloom)
                }
            }
        }
        .onChange(of: controller.weftHost.isRevealed) { _, revealed in
            guard model.currentAct == .setStage, revealed else { return }
            if !model.testedWeftShortcut {
                model.testedWeftShortcut = true
                controller.playOnboardingCue(.jadeSettle)
            }
        }
    }

    private func topChromeBar(accent: JadeMaterial) -> some View {
        HStack(spacing: 12) {
            // Clear the native macOS close traffic light cleanly inside fullSizeContentView.
            Spacer().frame(width: 24)

            JadeTagPill(
                title: "\(model.currentAct.indexNumber) / \(OnboardingAct.allCases.count) · \(controller.text(model.currentAct.badgeTitleKey))",
                icon: model.currentAct.icon,
                material: accent,
                emphasis: .soft
            )

            Spacer(minLength: 12)

            JadePill(
                controller.text("onboarding.action.skip"),
                emphasis: .soft,
                height: 28,
                horizontalPadding: 12
            ) {
                onSkip()
            }
        }
    }

    @ViewBuilder
    private func actContentStage(effectiveReduceMotion: Bool) -> some View {
        let transition: AnyTransition = effectiveReduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .move(edge: model.transitionDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: model.transitionDirection >= 0 ? .leading : .trailing).combined(with: .opacity)
            )

        ZStack {
            switch model.currentAct {
            case .tuneJade:
                OnboardingTuneJadeActView(
                    controller: controller,
                    appearanceState: appearanceState,
                    model: model
                )
                .id(OnboardingAct.tuneJade)
                .transition(transition)

            case .wakeIsland:
                OnboardingWakeIslandActView(
                    controller: controller,
                    appearanceState: appearanceState,
                    model: model,
                    onSendWelcomeCard: onSendWelcomeCard,
                    onPulseIsland: onPulseIsland
                )
                .id(OnboardingAct.wakeIsland)
                .transition(transition)

            case .setStage:
                OnboardingStageActView(
                    controller: controller,
                    appearanceState: appearanceState,
                    model: model,
                    onSelectProfile: onSelectProfile,
                    onTryWeft: onTryWeft,
                    onStartRecordingShortcut: onStartRecordingShortcut,
                    onStopRecordingShortcut: onStopRecordingShortcut
                )
                .id(OnboardingAct.setStage)
                .transition(transition)

            case .privacyPact:
                OnboardingPrivacyActView(
                    controller: controller,
                    appearanceState: appearanceState,
                    model: model,
                    onRequestPermission: onRequestPermission,
                    onToggleLaunchAtLogin: onToggleLaunchAtLogin
                )
                .id(OnboardingAct.privacyPact)
                .transition(transition)
            }
        }
        .clipped()
    }

    private func bottomBar(accent: JadeMaterial, effectiveReduceMotion: Bool) -> some View {
        let accentBody = accent.resolvedSpec(for: colorScheme).body
        let stepAnimation: Animation? = effectiveReduceMotion ? nil : JadeMotion.Preset.page.animation

        return HStack(spacing: 12) {
            Group {
                if model.currentAct.previous != nil {
                    JadePill(
                        controller.text("onboarding.action.back"),
                        icon: .arrowLeft,
                        emphasis: .soft,
                        height: 36,
                        horizontalPadding: 15
                    ) {
                        onStopRecordingShortcut()
                        withAnimation(stepAnimation) {
                            _ = model.goPrevious()
                        }
                        controller.playOnboardingCue(.jadeSettle)
                    }
                } else {
                    Color.clear.frame(width: 112, height: 36)
                }
            }
            .frame(minWidth: 112, alignment: .leading)

            Spacer(minLength: 8)

            // Four Clickable Celadon Step Beads
            HStack(spacing: 8) {
                ForEach(OnboardingAct.allCases) { act in
                    let isCurrent = act == model.currentAct
                    let isPast = act.rawValue < model.currentAct.rawValue
                    Button {
                        onStopRecordingShortcut()
                        withAnimation(stepAnimation) {
                            model.jump(to: act)
                        }
                        controller.playOnboardingCue(.jadeSettle)
                    } label: {
                        Capsule(style: .continuous)
                            .fill(
                                isCurrent
                                    ? accentBody
                                    : (isPast ? accentBody.opacity(0.45) : JadePalette.muted.opacity(0.32))
                            )
                            .frame(width: isCurrent ? 26 : 8, height: 8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(controller.text(act.badgeTitleKey))
                }
            }

            Spacer(minLength: 8)

            Group {
                if model.currentAct.next != nil {
                    JadePill(
                        controller.text("onboarding.action.next"),
                        icon: .arrowRight,
                        emphasis: .prominent,
                        height: 36,
                        horizontalPadding: 18
                    ) {
                        onStopRecordingShortcut()
                        withAnimation(stepAnimation) {
                            _ = model.goNext()
                        }
                        controller.playOnboardingCue(.jadeSettle)
                    }
                } else {
                    JadePill(
                        controller.text("onboarding.action.start"),
                        icon: .play,
                        emphasis: .prominent,
                        height: 36,
                        horizontalPadding: 18
                    ) {
                        onComplete()
                    }
                    .disabled(model.isCompleting)
                }
            }
            .frame(minWidth: 112, alignment: .trailing)
        }
    }
}
