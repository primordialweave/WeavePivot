import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

/// Unified kernel + dynamic plugin shortcut registry editor (`CORE-02`, `ADR-022`).
struct ShortcutsSettingsView: View {
    let controller: ApplicationController
    let standaloneWindow: Bool
    let onOpenPlugins: () -> Void

    @State private var recordingActionID: String?
    @State private var recorderMonitor: Any?
    @State private var recordingWindow: NSWindow?
    @State private var inlineConflictByActionID: [String: String] = [:]
    @State private var pendingResetConfirmation = false

    private struct OwnerGroup: Identifiable {
        let ownerID: String
        let title: String
        let descriptors: [PluginShortcutDescriptor]

        var id: String { ownerID }
    }

    private var allDescriptors: [PluginShortcutDescriptor] {
        controller.islandHost.activeShortcutDescriptors.isEmpty
            ? GlobalShortcutAction.allCases.map(\.descriptor)
            : controller.islandHost.activeShortcutDescriptors
    }

    private var ownerGroups: [OwnerGroup] {
        var orderedOwnerIDs: [String] = []
        var grouped: [String: [PluginShortcutDescriptor]] = [:]
        for descriptor in allDescriptors {
            if grouped[descriptor.ownerPluginID] == nil {
                orderedOwnerIDs.append(descriptor.ownerPluginID)
            }
            grouped[descriptor.ownerPluginID, default: []].append(descriptor)
        }

        return orderedOwnerIDs.map { ownerID in
            OwnerGroup(
                ownerID: ownerID,
                title: ownerDisplayTitle(for: ownerID),
                descriptors: grouped[ownerID] ?? []
            )
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(ownerGroups) { group in
                VStack(alignment: .leading, spacing: 10) {
                    JadeSectionHeader(group.title, showsRule: true)
                    VStack(spacing: 8) {
                        ForEach(Array(group.descriptors.enumerated()), id: \.element.id) { index, descriptor in
                            if index > 0 {
                                JadeDivider()
                            }
                            shortcutRow(descriptor)
                        }
                    }
                    .padding(14)
                    .jadeSurface(.card, radius: 16)
                }
            }

            if !controller.pluginState.disabledPluginIDs.isEmpty {
                HStack(spacing: 8) {
                    JadeTagPill(
                        title: controller.text("settings.shortcuts.disabledPluginsReleased"),
                        icon: .info,
                        material: .celadonJade,
                        emphasis: .soft
                    )
                    Spacer(minLength: 0)
                    JadePill(
                        controller.text("settings.tab.plugins"),
                        icon: .plugins,
                        emphasis: .soft,
                        height: 30,
                        horizontalPadding: 11
                    ) {
                        onOpenPlugins()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .jadeSurface(.inset, radius: 12)
            }

            if pendingResetConfirmation {
                HStack(spacing: 8) {
                    JadePill(
                        controller.text("settings.shortcuts.confirmResetDefaults"),
                        icon: .refresh,
                        emphasis: .destructive,
                        height: 36
                    ) {
                        stopRecordingShortcut()
                        pendingResetConfirmation = false
                        inlineConflictByActionID.removeAll()
                        controller.resetShortcuts()
                    }
                    JadePill(
                        controller.text("component.action.cancel"),
                        emphasis: .regular,
                        height: 36
                    ) {
                        pendingResetConfirmation = false
                    }
                }
            } else {
                JadePill(controller.text("settings.shortcuts.resetDefaults"), icon: .refresh, emphasis: .destructiveSoft, height: 36) {
                    stopRecordingShortcut()
                    pendingResetConfirmation = true
                }
                .disabled(!controller.hasCustomizedShortcuts)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { notification in
            guard let window = notification.object as? NSWindow else { return }
            if let recordingWindow {
                if window === recordingWindow {
                    stopRecordingShortcut()
                }
            } else if let shellKind = (window as? ShellWindow)?.kind,
                      shellKind == .settings || (!standaloneWindow && shellKind == .hub) {
                stopRecordingShortcut()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            if let window = notification.object as? NSWindow, window === recordingWindow {
                stopRecordingShortcut()
            }
        }
        .onJadeWarmTabActiveChange { active in
            if !active {
                stopRecordingShortcut()
                pendingResetConfirmation = false
            }
        }
        .onDisappear {
            stopRecordingShortcut()
            pendingResetConfirmation = false
        }
    }

    private func shortcutRow(_ descriptor: PluginShortcutDescriptor) -> some View {
        let status = shortcutStatus(for: descriptor)
        let isRecording = recordingActionID == descriptor.id
        let actionTitle = actionTitle(for: descriptor)
        let showsRestoreDefault = descriptor.defaultCombination != nil
            && controller.isShortcutCustomized(forActionID: descriptor.id)
        let conflictText = inlineConflictByActionID[descriptor.id] ?? status.conflict.map(conflictMessage(for:))

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(actionTitle)
                    .font(JadeTypography.label)
                Spacer(minLength: 12)
                if isRecording {
                    JadeTagPill(
                        title: controller.text("settings.shortcuts.recording"),
                        icon: .command,
                        material: .celadonJade,
                        emphasis: .soft
                    )
                    JadePill(controller.text("settings.shortcuts.cancelRecording"), height: 32, horizontalPadding: 12) {
                        stopRecordingShortcut()
                    }
                } else {
                    if let combination = displayCombination(for: status) {
                        JadeKeycapBadge(combination.displayString)
                        if showsRestoreDefault {
                            JadeIconButton(
                                icon: .refresh,
                                title: controller.text("settings.shortcuts.restoreDefault"),
                                size: .small
                            ) {
                                inlineConflictByActionID.removeValue(forKey: descriptor.id)
                                _ = controller.restoreDefaultShortcut(for: descriptor)
                            }
                            .controlSize(.small)
                        }
                        JadeIconButton(
                            icon: .xmark,
                            title: controller.text("settings.shortcuts.clearBinding"),
                            size: .small
                        ) {
                            inlineConflictByActionID.removeValue(forKey: descriptor.id)
                            _ = controller.rebindShortcut(nil, forActionID: descriptor.id)
                        }
                        .controlSize(.small)
                    } else {
                        Text(controller.text("settings.shortcuts.unassigned"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                        if showsRestoreDefault {
                            JadeIconButton(
                                icon: .refresh,
                                title: controller.text("settings.shortcuts.restoreDefault"),
                                size: .small
                            ) {
                                inlineConflictByActionID.removeValue(forKey: descriptor.id)
                                _ = controller.restoreDefaultShortcut(for: descriptor)
                            }
                            .controlSize(.small)
                        }
                    }
                    JadePill(
                        controller.text("settings.shortcuts.rebind"),
                        icon: .command,
                        emphasis: .soft,
                        height: 32,
                        horizontalPadding: 12
                    ) {
                        startRecordingShortcut(for: descriptor)
                    }
                    .accessibilityLabel("\(controller.text("settings.shortcuts.rebind")) \(actionTitle)")
                }
            }
            .accessibilityElement(children: .contain)

            if !isRecording, let conflictText {
                HStack(spacing: 6) {
                    JadeIcon(name: .warning, size: 16, style: .relief, material: .amberHoney)
                    Text(conflictText)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func actionTitle(for descriptor: PluginShortcutDescriptor) -> String {
        descriptor.ownerPluginID == GlobalShortcutAction.kernelOwnerID
            ? controller.text(descriptor.titleKey)
            : controller.localizedPluginText(descriptor.titleKey, pluginID: descriptor.ownerPluginID)
    }

    private func actionTitle(forActionID actionID: String) -> String {
        if let descriptor = allDescriptors.first(where: { $0.id == actionID }) {
            return actionTitle(for: descriptor)
        }
        if let builtIn = GlobalShortcutAction(namespacedID: actionID) {
            return controller.text(builtIn.titleKey)
        }
        return actionID
    }

    private func conflictMessage(for conflict: ShortcutConflict) -> String {
        switch conflict {
        case .duplicateWithinApp(let conflictingAction):
            return String(
                format: controller.text("settings.shortcuts.conflictWithAction"),
                controller.text(conflictingAction.titleKey)
            )
        case .duplicateWithinPluginAction(let conflictingActionID):
            return String(
                format: controller.text("settings.shortcuts.conflictWithAction"),
                actionTitle(forActionID: conflictingActionID)
            )
        default:
            return controller.text(conflict.localizationKey)
        }
    }

    private func shortcutStatus(for descriptor: PluginShortcutDescriptor) -> ShortcutBindingStatus {
        if let mapped = controller.islandHost.shortcutStatusesByActionID[descriptor.id] {
            return mapped
        }
        if let builtIn = GlobalShortcutAction(namespacedID: descriptor.id) {
            return controller.islandHost.shortcutStatuses[builtIn] ?? .registered(builtIn.defaultCombination)
        }
        return .unassigned
    }

    private func ownerDisplayTitle(for ownerID: String) -> String {
        if ownerID == GlobalShortcutAction.kernelOwnerID {
            return controller.text("settings.shortcuts.group.kernel")
        }
        if let snapshot = controller.pluginState.pluginSnapshots.first(where: { $0.id == ownerID }) {
            return controller.localizedPluginText(snapshot.manifest.displayNameKey, pluginID: snapshot.id)
        }
        switch ownerID {
        case BuiltInPluginID.clipboard: return controller.text("island.action.clipboard")
        case BuiltInPluginID.capture: return controller.text("capture.sidebar.title")
        case BuiltInPluginID.flow: return controller.text("flow.sidebar.title")
        case BuiltInPluginID.quickNote: return controller.text("quicknote.plugin.title")
        case BuiltInPluginID.calendar: return controller.text("calendar.plugin.title")
        case BuiltInPluginID.menuBar: return controller.text("plugin.menubar.title")
        case BuiltInPluginID.translate: return controller.text("plugin.translate.title")
        default: return ownerID
        }
    }

    private func displayCombination(for status: ShortcutBindingStatus) -> KeyCombination? {
        switch status {
        case .registered(let combination), .conflicted(let combination, _):
            combination
        case .unassigned:
            nil
        }
    }

    private func startRecordingShortcut(for descriptor: PluginShortcutDescriptor) {
        stopRecordingShortcut()
        guard let activeWindow = NSApp?.keyWindow else { return }
        pendingResetConfirmation = false
        inlineConflictByActionID.removeValue(forKey: descriptor.id)
        recordingWindow = activeWindow
        recordingActionID = descriptor.id
        controller.setShortcutRecordingSuspended(true)
        recorderMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak activeWindow] event in
            guard let activeWindow, event.window === activeWindow else { return event }
            if event.keyCode == 53 {
                stopRecordingShortcut()
                return nil
            }
            var mods: ShortcutModifiers = []
            if event.modifierFlags.contains(.control) { mods.insert(.control) }
            if event.modifierFlags.contains(.option) { mods.insert(.option) }
            if event.modifierFlags.contains(.shift) { mods.insert(.shift) }
            if event.modifierFlags.contains(.command) { mods.insert(.command) }
            let combo = KeyCombination(keyCode: UInt32(event.keyCode), modifiers: mods)
            let currentStatus = shortcutStatus(for: descriptor)
            if currentStatus.conflict == nil, displayCombination(for: currentStatus) == combo {
                stopRecordingShortcut()
                return nil
            }
            if let conflict = controller.validateShortcut(combo, forActionID: descriptor.id) {
                inlineConflictByActionID[descriptor.id] = conflictMessage(for: conflict)
                stopRecordingShortcut()
                return nil
            }
            stopRecordingShortcut()
            _ = controller.rebindShortcut(combo, forActionID: descriptor.id)
            return nil
        }
    }

    private func stopRecordingShortcut() {
        let wasRecording = recorderMonitor != nil || recordingActionID != nil
        if let recorderMonitor {
            NSEvent.removeMonitor(recorderMonitor)
            self.recorderMonitor = nil
        }
        recordingWindow = nil
        recordingActionID = nil
        if wasRecording {
            controller.setShortcutRecordingSuspended(false)
        }
    }
}
