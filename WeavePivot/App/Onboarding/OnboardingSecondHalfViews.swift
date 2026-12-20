import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit

// MARK: - Act 3 · Set Your Stage: Workspace Profile & Live Hotkeys

struct OnboardingStageActView: View {
    let controller: ApplicationController
    let appearanceState: ShellAppearanceState
    let model: OnboardingModel
    let onSelectProfile: (WorkspaceProfile) -> Void
    let onTryWeft: () -> Void
    let onStartRecordingShortcut: (GlobalShortcutAction) -> Void
    let onStopRecordingShortcut: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let accent = appearanceState.accentMaterial
        let accentBody = accent.resolvedSpec(for: colorScheme).body

        VStack(spacing: 20) {
            Spacer(minLength: 0)

            Text(controller.text("onboarding.act3.title"))
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(JadePalette.ink)
                .lineLimit(1)

            // 3 Spacious Equal-Width Workspace Profile Cards (Zero Tag Truncation)
            HStack(alignment: .top, spacing: 16) {
                ForEach(OnboardingProfileCardSpec.featured) { spec in
                    profileCard(spec: spec, accent: accent, accentBody: accentBody)
                }
            }
            .frame(maxWidth: 740)
            .frame(height: 158)

            // Signature Hotkey Test & Inline Rebind Card
            VStack(spacing: 12) {
                shortcutRow(
                    action: .showClipboard,
                    icon: .goldenWeft,
                    title: controller.text("onboarding.act3.shortcut.weft"),
                    tested: model.testedWeftShortcut,
                    accent: accent,
                    tryTitle: controller.text("onboarding.act3.shortcut.tryWeft"),
                    onTry: onTryWeft
                )

                JadeDivider(opacity: 0.22)

                shortcutRow(
                    action: .captureRegion,
                    icon: .cameraLens,
                    title: controller.text("onboarding.act3.shortcut.capture"),
                    tested: model.testedCaptureShortcut,
                    accent: accent,
                    tryTitle: nil,
                    onTry: nil
                )

                if let feedback = model.shortcutFeedbackText, !feedback.isEmpty {
                    HStack(spacing: 6) {
                        JadeIcon(name: .info, size: 12, material: accent)
                        Text(feedback)
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(18)
            .frame(maxWidth: 740)
            .jadeSurface(.card, radius: 18)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func profileCard(
        spec: OnboardingProfileCardSpec,
        accent: JadeMaterial,
        accentBody: Color
    ) -> some View {
        let selected = model.selectedProfile == spec.profile
        return Button {
            onSelectProfile(spec.profile)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    ZStack {
                        JadeIcon(
                            name: spec.icon,
                            size: 19,
                            material: selected ? accent : .celadonJade
                        )
                    }
                    .frame(width: 36, height: 36)
                    .jadeSurface(.inset, radius: 10)

                    Spacer(minLength: 0)

                    if selected {
                        JadeIcon(name: .checkCircle, size: 17, material: accent)
                    }
                }

                Text(controller.text(spec.profile.localizationKey))
                    .font(JadeTypography.cardTitle)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    ForEach(spec.tagKeys, id: \.self) { tagKey in
                        JadeTagPill(
                            title: controller.text(tagKey),
                            material: selected ? accent : nil,
                            emphasis: selected ? .soft : .neutral,
                            compact: true
                        )
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .jadeSurface(.card, radius: 18)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        selected ? accentBody.opacity(0.88) : Color.clear,
                        lineWidth: selected ? 1.8 : 0
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func shortcutRow(
        action: GlobalShortcutAction,
        icon: JadeIconName,
        title: String,
        tested: Bool,
        accent: JadeMaterial,
        tryTitle: String?,
        onTry: (() -> Void)?
    ) -> some View {
        let isRecording = model.recordingAction == action
        let bindingText = shortcutDisplayString(for: action)

        return HStack(spacing: 12) {
            JadeIcon(
                name: tested ? .checkCircle : icon,
                size: 17,
                material: tested ? .imperialEmerald : accent
            )

            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
                .lineLimit(1)

            Spacer(minLength: 10)

            if let tryTitle, let onTry {
                JadePill(
                    tryTitle,
                    icon: .play,
                    emphasis: tested ? .soft : .regular,
                    height: 29,
                    horizontalPadding: 12
                ) {
                    onTry()
                }
            }

            if isRecording {
                JadePill(
                    controller.text("onboarding.act3.shortcut.pressKeys"),
                    icon: .command,
                    emphasis: .prominent,
                    height: 29,
                    horizontalPadding: 12
                ) {
                    onStopRecordingShortcut()
                }
            } else {
                Button {
                    onStartRecordingShortcut(action)
                } label: {
                    HStack(spacing: 6) {
                        WeaveKeycapBadge(bindingText)
                        JadeIcon(name: .pencil, size: 12, material: accent)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(controller.text("onboarding.act3.shortcut.editA11y"))
            }
        }
    }

    private func shortcutDisplayString(for action: GlobalShortcutAction) -> String {
        if case .registered(let combo) = controller.islandHost.shortcutStatuses[action] {
            return combo.displayString
        }
        return action.defaultCombination.displayString
    }
}

// MARK: - Act 4 · Privacy Pact & Optional Permissions

struct OnboardingPrivacyActView: View {
    let controller: ApplicationController
    let appearanceState: ShellAppearanceState
    let model: OnboardingModel
    let onRequestPermission: (OSPermissionKind) -> Void
    let onToggleLaunchAtLogin: (Bool) -> Void

    var body: some View {
        let accent = appearanceState.accentMaterial

        VStack(spacing: 18) {
            Spacer(minLength: 0)

            VStack(spacing: 12) {
                Text(controller.text("onboarding.act4.title"))
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)

                // Three Privacy Pillar Badges
                HStack(spacing: 10) {
                    JadeTagPill(
                        title: controller.text("onboarding.act4.pillar.offline"),
                        icon: .wifiOffline,
                        material: .imperialEmerald,
                        emphasis: .soft
                    )
                    JadeTagPill(
                        title: controller.text("onboarding.act4.pillar.nonDestructive"),
                        icon: .shield,
                        material: .celadonJade,
                        emphasis: .soft
                    )
                    JadeTagPill(
                        title: controller.text("onboarding.act4.pillar.mist"),
                        icon: .mistVeil,
                        material: .blueWater,
                        emphasis: .soft
                    )
                }
            }

            // Optional macOS Permissions Card (ADR-006 Point-of-Use Consent)
            VStack(spacing: 11) {
                ForEach(Array(OnboardingModel.featuredPermissions.enumerated()), id: \.element) { index, kind in
                    if index > 0 {
                        JadeDivider(opacity: 0.22)
                    }
                    permissionRow(kind: kind, accent: accent)
                }
            }
            .padding(18)
            .frame(maxWidth: 740)
            .jadeSurface(.card, radius: 18)

            // Opt-in Launch at Login Strip (Default OFF)
            HStack(spacing: 12) {
                JadeIcon(name: .power, size: 16, material: accent)
                Text(controller.text("onboarding.act4.launchAtLogin"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                Spacer(minLength: 10)
                Toggle(
                    "",
                    isOn: Binding(
                        get: { model.launchAtLoginEnabled },
                        set: { onToggleLaunchAtLogin($0) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.jadeSwitch)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: 740)
            .jadeSurface(.inset, radius: 14)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func permissionRow(kind: OSPermissionKind, accent: JadeMaterial) -> some View {
        let granted = model.permissionSnapshot.isGranted(kind)
        return HStack(spacing: 12) {
            JadeIcon(
                name: granted ? .checkCircle : icon(for: kind),
                size: 18,
                material: granted ? .imperialEmerald : accent
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(controller.text(titleKey(for: kind)))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                Text(controller.text(purposeKey(for: kind)))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .lineLimit(1)
            }

            Spacer(minLength: 10)

            if granted {
                JadeTagPill(
                    title: controller.text("onboarding.act4.permission.granted"),
                    material: .imperialEmerald,
                    emphasis: .prominent
                )
            } else {
                JadePill(
                    controller.text("onboarding.act4.permission.grant"),
                    icon: .permissionKey,
                    emphasis: .soft,
                    height: 30,
                    horizontalPadding: 13
                ) {
                    onRequestPermission(kind)
                }
            }
        }
    }

    private func icon(for kind: OSPermissionKind) -> JadeIconName {
        switch kind {
        case .accessibility: .accessibility
        case .screenRecording: .screenRecord
        case .pasteboardRead: .clipboard
        case .calendars: .calendar
        case .automation: .terminalBridge
        case .folderBookmark: .folderOpen
        }
    }

    private func titleKey(for kind: OSPermissionKind) -> String {
        switch kind {
        case .accessibility: "onboarding.act4.perm.accessibility.title"
        case .screenRecording: "onboarding.act4.perm.screenRecording.title"
        case .pasteboardRead: "onboarding.act4.perm.pasteboard.title"
        case .calendars, .automation, .folderBookmark: kind.titleKey
        }
    }

    private func purposeKey(for kind: OSPermissionKind) -> String {
        switch kind {
        case .accessibility: "onboarding.act4.perm.accessibility.purpose"
        case .screenRecording: "onboarding.act4.perm.screenRecording.purpose"
        case .pasteboardRead: "onboarding.act4.perm.pasteboard.purpose"
        case .calendars: "onboarding.act4.permission.optional"
        case .automation: "onboarding.act4.permission.optional"
        case .folderBookmark: "onboarding.act4.permission.optional"
        }
    }
}
