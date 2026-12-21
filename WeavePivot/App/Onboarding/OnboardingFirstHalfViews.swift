import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit

// MARK: - Act 1 · First Sight: Brand Centerpiece + Live Jade Atelier

struct OnboardingTuneJadeActView: View {
    let controller: ApplicationController
    let appearanceState: ShellAppearanceState
    let model: OnboardingModel

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let accent = appearanceState.accentMaterial
        let spec = accent.resolvedSpec(for: colorScheme)
        let isDark = appearanceState.resolvedColorScheme == .dark
        let iconImage = JadeAppIconRenderer.image(
            for: appearanceState.appearancePreferences.appIconStyle,
            isDark: isDark
        )

        VStack(spacing: 24) {
            Spacer(minLength: 2)

            // Hero Brand Crest: Centered App Logo → Chinese Wordmark + Right Vermilion Seal → English Wordmark
            ZStack {
                if !reduceTransparency {
                    RadialGradient(
                        colors: [
                            spec.crown.opacity(isDark ? 0.24 : 0.18),
                            spec.body.opacity(isDark ? 0.08 : 0.06),
                            .clear
                        ],
                        center: .center,
                        startRadius: 10,
                        endRadius: 210
                    )
                    .frame(width: 440, height: 210)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                    Image("pattern-ruyi-cloud")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 240)
                        .foregroundStyle(spec.body.opacity(isDark ? 0.09 : 0.075))
                        .offset(y: -16)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                VStack(spacing: 14) {
                    // Sculpted Jade Logo Plinth
                    ZStack {
                        if let iconImage {
                            Image(nsImage: iconImage)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 78, height: 78)
                        } else {
                            Image("brand-weavepivot-mark-primary")
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 76, height: 76)
                        }
                    }
                    .frame(width: 96, height: 96)
                    .jadeSurface(.inset, radius: 24)
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        spec.crown.opacity(isDark ? 0.50 : 0.58),
                                        spec.body.opacity(isDark ? 0.16 : 0.22)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.0
                            )
                    }
                    .shadow(color: spec.body.opacity(isDark ? 0.34 : 0.16), radius: 18, y: 8)
                    .accessibilityHidden(true)

                    // Chinese Wordmark Centered on Axis + Vermilion Seal Nestled on Right, English Wordmark Below
                    VStack(spacing: 6) {
                        HStack(alignment: .center, spacing: 8) {
                            // Symmetric optical counter-spacer keeps「织枢」aligned strictly under the logo spine.
                            Color.clear
                                .frame(width: 22, height: 22)
                                .accessibilityHidden(true)

                            Image("brand-weavepivot-wordmark-zh")
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 36)
                                .foregroundStyle(JadePalette.ink)
                                .accessibilityLabel(controller.text("onboarding.act1.title"))

                            Image("brand-weavepivot-seal-vermilion")
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 22, height: 28)
                                .shadow(color: Color.black.opacity(isDark ? 0.36 : 0.12), radius: 4, y: 2)
                                .accessibilityHidden(true)
                        }

                        Image("brand-weavepivot-wordmark-en")
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 15)
                            .foregroundStyle(JadePalette.secondaryInk.opacity(0.90))
                            .accessibilityHidden(true)

                        Text(controller.text("onboarding.act1.tagline"))
                            .font(JadeTypography.body)
                            .foregroundStyle(JadePalette.secondaryInk)
                            .padding(.top, 4)
                    }
                }
            }

            // Interactive Dual-Craft Stage: Live Solar Eclipse + 6 Curated Jade Stones
            HStack(spacing: 16) {
                // Left: Solar Eclipse Theme Wheel
                VStack(spacing: 14) {
                    JadeIsolatedEclipseThemeToggle(
                        isDark: isDark,
                        size: .hero,
                        title: controller.text("nav.appearance.themeMode"),
                        stateValue: controller.text(isDark ? "settings.appearance.theme.obsidianDark" : "settings.appearance.theme.celadonLight"),
                        tooltipPlacement: .top
                    ) { nextDark, origin in
                        model.hasTunedAppearance = true
                        controller.updateAppearance(transitionOriginInScreen: origin) {
                            $0.themeMode = nextDark ? .obsidianDark : .celadonLight
                        }
                        controller.playOnboardingCue(.jadeSettle)
                    }

                    Text(controller.text(isDark ? "settings.appearance.theme.obsidianDark" : "settings.appearance.theme.celadonLight"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .lineLimit(1)
                }
                .frame(width: 256, height: 138)
                .jadeSurface(.card, radius: 18)

                // Right: Six Curated Jade Material Orbs
                VStack(spacing: 14) {
                    HStack(spacing: 18) {
                        ForEach(OnboardingModel.curatedMaterials, id: \.self) { stone in
                            JadeColorSwatch(
                                material: stone,
                                selected: accent == stone,
                                tooltipLabel: controller.text("jade.material.\(stone.rawValue)")
                            ) {
                                model.hasTunedAppearance = true
                                controller.setAccentMaterial(stone)
                                controller.playOnboardingCue(.jadeSettle)
                            }
                        }
                    }

                    JadeTagPill(
                        title: controller.text("jade.material.\(accent.rawValue)"),
                        icon: .jadeMaterial,
                        material: accent,
                        emphasis: .soft
                    )
                }
                .frame(maxWidth: .infinity)
                .frame(height: 138)
                .jadeSurface(.card, radius: 18)
            }
            .frame(maxWidth: 740)

            Spacer(minLength: 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Act 2 · Find the Pivot: Wake Weave Island & Live Flight

struct OnboardingWakeIslandActView: View {
    let controller: ApplicationController
    let appearanceState: ShellAppearanceState
    let model: OnboardingModel
    let onSendWelcomeCard: (CGPoint?) -> Void
    let onPulseIsland: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let accent = appearanceState.accentMaterial
        let accentBody = accent.resolvedSpec(for: colorScheme).body

        VStack(spacing: 18) {
            Spacer(minLength: 0)

            // Top Visual Direction Cue Toward Physical Notch / Top Capsule
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    JadeIcon(name: .arrowUp, size: 13, material: accent)
                    Text(controller.text(
                        model.hasPhysicalNotch
                            ? "onboarding.act2.topCue.notch"
                            : "onboarding.act2.topCue.capsule"
                    ))
                    .font(JadeTypography.captionMedium)
                    .foregroundStyle(accentBody)
                    .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .jadeSurface(.inset, radius: 11)

                Text(controller.text("onboarding.act2.title"))
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
            }

            // Two Spacious Equal-Width Hands-On Sandbox Cards
            HStack(alignment: .top, spacing: 18) {
                wakeIslandCard(accent: accent, accentBody: accentBody)
                welcomeSlipCard(accent: accent, accentBody: accentBody)
            }
            .frame(maxWidth: 740)
            .frame(height: 296)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func wakeIslandCard(accent: JadeMaterial, accentBody: Color) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                JadeIcon(
                    name: model.islandAwakened ? .checkCircle : .weaveIsland,
                    size: 18,
                    material: model.islandAwakened ? .imperialEmerald : accent
                )
                Text(controller.text("onboarding.act2.step1.title"))
                    .font(JadeTypography.cardTitle)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 6)
                JadeTagPill(
                    title: controller.text(
                        model.islandAwakened
                            ? "onboarding.state.completed"
                            : "onboarding.act2.step1.pending"
                    ),
                    material: model.islandAwakened ? .imperialEmerald : accent,
                    emphasis: model.islandAwakened ? .prominent : .soft
                )
                .fixedSize(horizontal: true, vertical: false)
            }

            // Minimal Schematic Notch/Capsule Preview
            VStack(spacing: 14) {
                Capsule()
                    .fill(Color.black.opacity(colorScheme == .dark ? 0.94 : 0.88))
                    .frame(width: model.hasPhysicalNotch ? 156 : 124, height: 28)
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                accentBody.opacity(model.islandAwakened ? 0.90 : 0.48),
                                lineWidth: model.islandAwakened ? 1.6 : 1.0
                            )
                    )
                    .overlay(
                        HStack(spacing: 8) {
                            JadeBead(
                                material: accent,
                                size: 6,
                                motion: model.islandAwakened ? .breathing : .static
                            )
                            Spacer(minLength: 0)
                            JadeIcon(name: .islandShelf, size: 12, material: accent)
                        }
                        .padding(.horizontal, 12)
                    )
                    .shadow(color: accentBody.opacity(model.islandAwakened ? 0.28 : 0.10), radius: 10, y: 3)

                Text(controller.text(
                    model.hasPhysicalNotch
                        ? "onboarding.act2.step1.hintNotch"
                        : "onboarding.act2.step1.hintCapsule"
                ))
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(16)
            .jadeSurface(.inset, radius: 14)

            HStack {
                JadePill(
                    controller.text("onboarding.act2.step1.pulseAction"),
                    icon: .activityPulse,
                    emphasis: .soft,
                    height: 32,
                    horizontalPadding: 14
                ) {
                    onPulseIsland()
                }
                Spacer(minLength: 0)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.card, radius: 18)
    }

    private func welcomeSlipCard(accent: JadeMaterial, accentBody: Color) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                JadeIcon(
                    name: model.welcomeCardDelivered ? .checkCircle : .returnFlight,
                    size: 18,
                    material: model.welcomeCardDelivered ? .imperialEmerald : accent
                )
                Text(controller.text("onboarding.act2.step2.title"))
                    .font(JadeTypography.cardTitle)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 6)
                JadeTagPill(
                    title: controller.text(
                        model.welcomeCardDelivered
                            ? "onboarding.act2.step2.done"
                            : "onboarding.act2.step2.ready"
                    ),
                    material: model.welcomeCardDelivered ? .imperialEmerald : accent,
                    emphasis: model.welcomeCardDelivered ? .prominent : .soft
                )
                .fixedSize(horizontal: true, vertical: false)
            }

            // Draggable & Clickable Celadon Welcome Slip
            OnboardingWelcomeSlipPreview(
                title: controller.text("onboarding.welcomeCard.title"),
                badgeText: controller.text("onboarding.welcomeCard.badge"),
                delivered: model.welcomeCardDelivered,
                accent: accent,
                accentBody: accentBody,
                onActivate: onSendWelcomeCard
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                JadePill(
                    controller.text(
                        model.welcomeCardDelivered
                            ? "onboarding.act2.step2.replayAction"
                            : "onboarding.act2.step2.sendAction"
                    ),
                    icon: .returnFlight,
                    emphasis: model.welcomeCardDelivered ? .soft : .prominent,
                    height: 32,
                    horizontalPadding: 14
                ) {
                    onSendWelcomeCard(nil)
                }
                .disabled(model.isDeliveringWelcomeCard)
                Spacer(minLength: 0)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.card, radius: 18)
    }
}

/// Interactive jade note slip inside Act 2 that supports both real macOS drag-to-Island
/// and one-click curved Return Flight (`SIG-02`).
private struct OnboardingWelcomeSlipPreview: View {
    let title: String
    let badgeText: String
    let delivered: Bool
    let accent: JadeMaterial
    let accentBody: Color
    let onActivate: (CGPoint?) -> Void

    @State private var isHovered = false

    var body: some View {
        Button {
            onActivate(currentMouseOriginInScreen())
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    JadeIcon(
                        name: delivered ? .checkCircle : .saveToDesk,
                        size: 18,
                        material: delivered ? .imperialEmerald : accent
                    )
                    Text(title)
                        .font(JadeTypography.cardTitle)
                        .foregroundStyle(JadePalette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    JadeIcon(name: .arrowUp, size: 14, material: accent)
                }

                Spacer(minLength: 0)

                HStack(spacing: 8) {
                    JadeTagPill(
                        title: badgeText,
                        icon: .desk,
                        material: accent,
                        emphasis: .soft
                    )
                    Spacer(minLength: 0)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .jadeSurface(.inset, radius: 14)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        accentBody.opacity(isHovered ? 0.68 : 0.24),
                        lineWidth: isHovered ? 1.4 : 0.9
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .draggable(title)
    }

    private func currentMouseOriginInScreen() -> CGPoint? {
        guard let window = NSApp?.keyWindow else { return nil }
        let location = NSEvent.mouseLocation
        return window.frame.contains(location) ? location : CGPoint(x: window.frame.midX, y: window.frame.midY)
    }
}
