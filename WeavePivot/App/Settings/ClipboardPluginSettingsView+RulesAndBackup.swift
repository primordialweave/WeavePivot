import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI


extension ClipboardPluginSettingsView {
    func openRuleEditor(for rule: ClipboardAutomationRule, settings: UserSettings) {
        editingRuleID = rule.id
        ruleNameDraft = rule.name
        ruleKindDraft = rule.matchKind
        ruleSmartGroupDraft = rule.matchSmartGroup
        ruleSourceBundleDraft = rule.matchSourceBundleID ?? ""
        ruleRegexDraft = rule.matchRegexPattern ?? ""
        ruleTagDraft = ""
        ruleBoardIDDraft = settings.clipboardPinboards.first?.id
        ruleTransformDraft = .cleanTrackingURL
        ruleWorkflowIDDraft = controller.workflowOrchestrator.workflows.first?.id
        switch rule.action {
        case .addTag(let tag):
            ruleActionTypeDraft = 0
            ruleTagDraft = tag
        case .assignToPinboard(let boardID):
            ruleActionTypeDraft = 1
            ruleBoardIDDraft = boardID
        case .pinItem:
            ruleActionTypeDraft = 2
        case .applyTextTransform(let raw):
            ruleActionTypeDraft = 3
            ruleTransformDraft = TextTransformKind(rawValue: raw) ?? .cleanTrackingURL
        case .runWorkflow(let wfID):
            ruleActionTypeDraft = 4
            ruleWorkflowIDDraft = wfID
        }
        showingRuleEditorSheet = true
    }

    var automationRuleEditorSheet: some View {
        let currentSettings = controller.currentUserSettings
        let boards = currentSettings.clipboardPinboards
        let workflows = controller.workflowOrchestrator.workflows
        let anyLabel = controller.text("settings.clipboard.ruleMatchAny")
        let kindChoices: [(AssetKind?, String)] = [
            (nil, anyLabel),
            (.text, controller.text("clipboard.filter.text")),
            (.image, controller.text("clipboard.filter.image")),
            (.link, controller.text("clipboard.filter.link")),
            (.file, controller.text("clipboard.filter.file"))
        ]
        let smartChoices: [(ClipboardRuleSmartGroup?, String)] = [(nil, anyLabel)]
            + ClipboardRuleSmartGroup.allCases.map { ($0, controller.text($0.localizationKey)) }
        let actionChoices: [(Int, String)] = [
            (0, controller.text("settings.clipboard.ruleActionTag")),
            (1, controller.text("settings.clipboard.ruleActionBoard")),
            (2, controller.text("settings.clipboard.ruleActionPin")),
            (3, controller.text("settings.clipboard.ruleActionTransform")),
            (4, controller.text("settings.clipboard.ruleActionFlow"))
        ]
        let trimmedRegex = ruleRegexDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let regexValid = trimmedRegex.isEmpty || ClipboardAdvancedMatcher.isValidRegex(trimmedRegex)
        let hasCondition = ruleKindDraft != nil
            || ruleSmartGroupDraft != nil
            || !ruleSourceBundleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !trimmedRegex.isEmpty
        let resolvedAction: ClipboardRuleAction? = {
            switch ruleActionTypeDraft {
            case 0:
                let tag = ruleTagDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                return tag.isEmpty ? nil : .addTag(tag)
            case 1:
                let selectedBoardID = boards.first(where: { $0.id == ruleBoardIDDraft })?.id ?? boards.first?.id
                return selectedBoardID.map { .assignToPinboard($0) }
            case 2:
                return .pinItem
            case 3:
                return .applyTextTransform(ruleTransformDraft.rawValue)
            case 4:
                let selectedWorkflowID = workflows.first(where: { $0.id == ruleWorkflowIDDraft })?.id ?? workflows.first?.id
                return selectedWorkflowID.map { .runWorkflow($0) }
            default:
                return nil
            }
        }()

        return JadeSheetContainer(
            title: controller.text(editingRuleID == nil ? "settings.clipboard.rulesAdd" : "settings.clipboard.ruleEdit"),
            icon: .bolt,
            minWidth: 460,
            idealWidth: 480
        ) {
            VStack(alignment: .leading, spacing: 11) {
                JadeTextField(
                    placeholder: controller.text("settings.clipboard.ruleNamePlaceholder"),
                    text: $ruleNameDraft,
                    height: 32,
                    clearLabel: controller.text("component.search.clear")
                )

                SettingsDropdownRow(
                    title: controller.text("settings.clipboard.ruleMatchKind"),
                    selection: Binding(
                        get: { kindChoices.first(where: { $0.0 == ruleKindDraft })?.1 ?? anyLabel },
                        set: { label in ruleKindDraft = kindChoices.first(where: { $0.1 == label })?.0 }
                    ),
                    options: kindChoices.map(\.1)
                )

                SettingsDropdownRow(
                    title: controller.text("settings.clipboard.ruleMatchSmartGroup"),
                    selection: Binding(
                        get: { smartChoices.first(where: { $0.0 == ruleSmartGroupDraft })?.1 ?? anyLabel },
                        set: { label in ruleSmartGroupDraft = smartChoices.first(where: { $0.1 == label })?.0 }
                    ),
                    options: smartChoices.map(\.1)
                )

                JadeTextField(
                    placeholder: controller.text("settings.clipboard.ruleMatchSourcePlaceholder"),
                    text: $ruleSourceBundleDraft,
                    monospaced: true,
                    height: 32,
                    clearLabel: controller.text("component.search.clear")
                )

                JadeTextField(
                    placeholder: controller.text("settings.clipboard.ruleMatchRegexPlaceholder"),
                    text: $ruleRegexDraft,
                    icon: .regexSparkles,
                    monospaced: true,
                    height: 32,
                    clearLabel: controller.text("component.search.clear")
                )
                if !regexValid {
                    Text(controller.text("settings.clipboard.customRegexError"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                }

                JadeDivider(opacity: 0.20)

                SettingsDropdownRow(
                    title: controller.text("settings.clipboard.ruleAction"),
                    selection: Binding(
                        get: { actionChoices.first(where: { $0.0 == ruleActionTypeDraft })?.1 ?? actionChoices[0].1 },
                        set: { label in ruleActionTypeDraft = actionChoices.first(where: { $0.1 == label })?.0 ?? 0 }
                    ),
                    options: actionChoices.map(\.1)
                )

                if ruleActionTypeDraft == 0 {
                    JadeTextField(
                        placeholder: controller.text("settings.clipboard.ruleTagPlaceholder"),
                        text: $ruleTagDraft,
                        height: 32,
                        clearLabel: controller.text("component.search.clear")
                    )
                } else if ruleActionTypeDraft == 1 {
                    if boards.isEmpty {
                        Text(controller.text("settings.clipboard.ruleNoBoardsHint"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        SettingsDropdownRow(
                            title: controller.text("clipboard.boards.section"),
                            selection: Binding(
                                get: { boards.first(where: { $0.id == ruleBoardIDDraft })?.name ?? boards[0].name },
                                set: { name in ruleBoardIDDraft = boards.first(where: { $0.name == name })?.id }
                            ),
                            options: boards.map(\.name)
                        )
                    }
                } else if ruleActionTypeDraft == 3 {
                    SettingsDropdownRow(
                        title: controller.text("clipboard.action.transform"),
                        selection: Binding(
                            get: { controller.text(ruleTransformDraft.localizationKey) },
                            set: { label in
                                if let match = TextTransformKind.allCases.first(where: { controller.text($0.localizationKey) == label }) {
                                    ruleTransformDraft = match
                                }
                            }
                        ),
                        options: TextTransformKind.allCases.map { controller.text($0.localizationKey) }
                    )
                } else if ruleActionTypeDraft == 4 {
                    if workflows.isEmpty {
                        Text(controller.text("settings.clipboard.ruleNoFlowsHint"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        SettingsDropdownRow(
                            title: controller.text("settings.clipboard.ruleActionFlow"),
                            selection: Binding(
                                get: { workflows.first(where: { $0.id == ruleWorkflowIDDraft })?.name ?? workflows[0].name },
                                set: { name in ruleWorkflowIDDraft = workflows.first(where: { $0.name == name })?.id }
                            ),
                            options: workflows.map(\.name)
                        )
                    }
                }
            }
        } footer: {
            Spacer()
            JadePill(controller.text("component.action.cancel"), height: 32) {
                editingRuleID = nil
                showingRuleEditorSheet = false
            }
            .keyboardShortcut(.cancelAction)
            JadePill(controller.text("component.action.confirm"), emphasis: .prominent, height: 32) {
                guard let action = resolvedAction, hasCondition, regexValid else { return }
                var updated = controller.settingsStore.current.userSettings
                if let editID = editingRuleID,
                   let idx = updated.clipboardAutomationRules.firstIndex(where: { $0.id == editID }) {
                    updated.clipboardAutomationRules[idx] = ClipboardAutomationRule(
                        id: editID,
                        name: ruleNameDraft,
                        isEnabled: updated.clipboardAutomationRules[idx].isEnabled,
                        matchKind: ruleKindDraft,
                        matchSourceBundleID: ruleSourceBundleDraft,
                        matchSmartGroup: ruleSmartGroupDraft,
                        matchRegexPattern: trimmedRegex.isEmpty ? nil : trimmedRegex,
                        action: action
                    )
                } else {
                    let rule = ClipboardAutomationRule(
                        name: ruleNameDraft,
                        isEnabled: true,
                        matchKind: ruleKindDraft,
                        matchSourceBundleID: ruleSourceBundleDraft,
                        matchSmartGroup: ruleSmartGroupDraft,
                        matchRegexPattern: trimmedRegex.isEmpty ? nil : trimmedRegex,
                        action: action
                    )
                    updated.clipboardAutomationRules.append(rule)
                }
                controller.updateClipboardSettings(updated)
                editingRuleID = nil
                showingRuleEditorSheet = false
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!hasCondition || !regexValid || resolvedAction == nil)
        }
    }

    var clipboardBackupExportSheet: some View {
        let passwordValid = backupPasswordDraft.count >= ClipboardBackupService.minPasswordLength
        let passwordsMatch = !backupPasswordConfirmDraft.isEmpty && backupPasswordDraft == backupPasswordConfirmDraft
        let canExport = passwordValid && passwordsMatch && !isRunningBackup && !controller.clipboardStore.mistEnabled

        return JadeSheetContainer(
            title: controller.text("settings.clipboard.backup.exportTitle"),
            icon: .export,
            minWidth: 420,
            idealWidth: 440
        ) {
            VStack(alignment: .leading, spacing: 11) {
                SettingsSegmentedRow(
                    title: controller.text("settings.clipboard.backup.scope"),
                    options: ClipboardBackupScope.allCases.map { controller.text($0.localizationKey) },
                    selection: Binding(
                        get: { backupScopeDraft == .pinnedAndBoards ? 0 : 1 },
                        set: { backupScopeDraft = ($0 == 0) ? .pinnedAndBoards : .allHistory }
                    )
                )

                JadeTextField(
                    placeholder: controller.text("settings.clipboard.backup.passwordPlaceholder"),
                    text: $backupPasswordDraft,
                    icon: .permissionKey,
                    isSecure: true,
                    height: 34,
                    autoFocusOnAppear: true
                )

                JadeTextField(
                    placeholder: controller.text("settings.clipboard.backup.confirmPlaceholder"),
                    text: $backupPasswordConfirmDraft,
                    icon: .permissionKey,
                    isSecure: true,
                    height: 34
                )

                if !backupPasswordConfirmDraft.isEmpty && !passwordsMatch {
                    Text(controller.text("settings.clipboard.backup.passwordMismatch"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                } else if let error = backupErrorMessage {
                    Text(error)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                }
            }
        } footer: {
            Spacer()
            JadePill(controller.text("component.action.cancel"), height: 32) {
                showingBackupExportSheet = false
            }
            .keyboardShortcut(.cancelAction)
            JadePill(controller.text("settings.clipboard.backup.chooseFile"), icon: .export, emphasis: .prominent, height: 32) {
                runBackupExport()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!canExport)
        }
    }

    var clipboardBackupImportSheet: some View {
        let canImport = !backupPasswordDraft.isEmpty && !isRunningBackup && !controller.clipboardStore.mistEnabled

        return JadeSheetContainer(
            title: controller.text("settings.clipboard.backup.importTitle"),
            icon: .importFile,
            minWidth: 420,
            idealWidth: 440
        ) {
            VStack(alignment: .leading, spacing: 11) {
                JadeTextField(
                    placeholder: controller.text("settings.clipboard.backup.passwordPlaceholder"),
                    text: $backupPasswordDraft,
                    icon: .permissionKey,
                    isSecure: true,
                    height: 34,
                    autoFocusOnAppear: true,
                    onSubmit: {
                        if canImport { runBackupImport() }
                    }
                )

                if let error = backupErrorMessage {
                    Text(error)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                }
            }
        } footer: {
            Spacer()
            JadePill(controller.text("component.action.cancel"), height: 32) {
                showingBackupImportSheet = false
            }
            .keyboardShortcut(.cancelAction)
            JadePill(controller.text("settings.clipboard.backup.chooseImport"), icon: .importFile, emphasis: .prominent, height: 32) {
                runBackupImport()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!canImport)
        }
    }

    func runBackupExport() {
        let password = backupPasswordDraft
        let scope = backupScopeDraft
        let type = UTType(filenameExtension: ClipboardBackupService.fileExtension)
        let name = "WeavePivot-Clipboard.\(ClipboardBackupService.fileExtension)"

        Task { @MainActor in
            guard let destinationURL = await JadeFileDialog.save(suggestedName: name, types: type.map { [$0] } ?? []) else { return }
            isRunningBackup = true
            backupErrorMessage = nil
            defer { isRunningBackup = false }
            do {
                let report = try await controller.clipboardStore.exportEncryptedBackup(
                    to: destinationURL,
                    password: password,
                    scope: scope
                )
                backupPasswordDraft = ""
                backupPasswordConfirmDraft = ""
                showingBackupExportSheet = false
                JadeToastPresenter.shared.show(
                    String(
                        format: controller.text("settings.clipboard.backup.exportSuccess"),
                        report.exportedItemCount,
                        report.exportedPinboardCount
                    ),
                    tone: .success
                )
            } catch let backupError as ClipboardBackupError {
                backupErrorMessage = localizedBackupError(backupError)
            } catch {
                backupErrorMessage = controller.text("settings.clipboard.backup.failed")
            }
        }
    }

    func runBackupImport() {
        let password = backupPasswordDraft
        let type = UTType(filenameExtension: ClipboardBackupService.fileExtension)

        Task { @MainActor in
            guard let sourceURL = await JadeFileDialog.open(types: type.map { [$0] } ?? []).first else { return }
            isRunningBackup = true
            backupErrorMessage = nil
            defer { isRunningBackup = false }
            do {
                let report = try await controller.clipboardStore.importEncryptedBackup(
                    from: sourceURL,
                    password: password
                )
                backupPasswordDraft = ""
                showingBackupImportSheet = false
                JadeToastPresenter.shared.show(
                    String(
                        format: controller.text("settings.clipboard.backup.importSuccess"),
                        report.importedItemCount,
                        report.skippedDuplicateCount,
                        report.mergedPinboardCount
                    ),
                    tone: .success
                )
            } catch let backupError as ClipboardBackupError {
                backupErrorMessage = localizedBackupError(backupError)
            } catch {
                backupErrorMessage = controller.text("settings.clipboard.backup.failed")
            }
        }
    }

    func localizedBackupError(_ error: ClipboardBackupError) -> String {
        switch error {
        case .blockedByMistShield:
            return controller.text("settings.clipboard.backup.blockedMist")
        case .authenticationFailed, .invalidArchiveFormat, .unsupportedVersion:
            return controller.text("settings.clipboard.backup.wrongPassword")
        default:
            return controller.text("settings.clipboard.backup.failed")
        }
    }

    func ruleConditionSummary(_ rule: ClipboardAutomationRule) -> String {
        var parts: [String] = []
        if let kind = rule.matchKind {
            let key: String = switch kind {
            case .text: "clipboard.filter.text"
            case .image: "clipboard.filter.image"
            case .file: "clipboard.filter.file"
            case .link: "clipboard.filter.link"
            }
            parts.append(controller.text(key))
        }
        if let group = rule.matchSmartGroup {
            parts.append(controller.text(group.localizationKey))
        }
        if let bundle = rule.matchSourceBundleID {
            parts.append(SourceAppMetadataResolver.shared.resolve(bundleID: bundle, fallbackName: bundle).displayName)
        }
        if let regex = rule.matchRegexPattern {
            parts.append("/\(regex)/")
        }
        return parts.joined(separator: " · ")
    }

    func ruleActionSummary(_ action: ClipboardRuleAction, settings: UserSettings) -> String {
        switch action {
        case .addTag(let tag):
            return "#\(tag)"
        case .assignToPinboard(let boardID):
            return settings.clipboardPinboards.first(where: { $0.id == boardID })?.name
                ?? controller.text("settings.clipboard.ruleActionBoard")
        case .pinItem:
            return controller.text("settings.clipboard.ruleActionPin")
        case .applyTextTransform(let raw):
            if let kind = TextTransformKind(rawValue: raw) {
                return controller.text(kind.localizationKey)
            }
            return controller.text("settings.clipboard.ruleActionTransform")
        case .runWorkflow(let wfID):
            return controller.workflowOrchestrator.workflows.first(where: { $0.id == wfID })?.name
                ?? controller.text("settings.clipboard.ruleActionFlow")
        }
    }

    func clipboardTypeCheckbox(_ key: String, _ setting: WritableKeyPath<UserSettings, Bool>) -> some View {
        Toggle(isOn: Binding(
            get: { controller.currentUserSettings[keyPath: setting] },
            set: { setClipboardPreference(setting, $0) }
        )) {
            Text(controller.text(key))
                .font(JadeTypography.label)
        }
        .toggleStyle(.jadeCheckbox)
    }

    var clipboardRecordingStatus: some View {
        let store = controller.clipboardStore
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                JadeIcon(
                    name: store.captureState.isAccessRestricted ? .permissionKey : (store.isPaused ? .pause : .clipboard),
                    size: 18,
                    style: .relief,
                    useSemanticMaterial: true
                )
                .accessibilityHidden(true)
                Text(store.captureState.localizedTitle(using: controller.text))
                    .font(JadeTypography.label)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                switch store.captureState {
                case .paused:
                    JadePill(controller.text("clipboard.resume"), icon: .play, emphasis: .soft, height: 30, horizontalPadding: 11) {
                        store.resume()
                    }
                case .skippingNextCopy:
                    JadePill(controller.text("clipboard.action.cancelSkipNextCopy"), emphasis: .soft, height: 30, horizontalPadding: 11) {
                        store.cancelSkippingNextCopy()
                    }
                case .recording:
                    JadeCommandMenu(title: controller.text("clipboard.pause"), icon: .pause, height: 30) {
                        JadeMenuEntry.item(controller.text("clipboard.pause.15m"), icon: .clock) {
                            store.pause(duration: 15 * 60)
                        }
                        JadeMenuEntry.item(controller.text("clipboard.pause.1h"), icon: .hourglass) {
                            store.pause(duration: 60 * 60)
                        }
                        JadeMenuEntry.item(controller.text("clipboard.pause.untilResume"), icon: .pause) {
                            store.pause(duration: nil)
                        }
                        if !store.isSkipNextCopyArmed {
                            JadeMenuEntry.divider(id: "settings.clipboard.skipNext.divider")
                            JadeMenuEntry.item(controller.text("clipboard.action.skipNextCopy"), icon: .skipNext) {
                                store.skipNextCopy()
                            }
                        }
                    }
                case .systemAccessRestricted(.notDetermined):
                    JadePill(controller.text("clipboard.access.start"), icon: .play, emphasis: .soft, height: 30, horizontalPadding: 11) {
                        if store.requestInitialSystemAccess() == .systemAccessRestricted(.notDetermined) {
                            JadeToastPresenter.shared.show(controller.text("clipboard.access.copyFirstHint"), tone: .info, duration: 3.2)
                        }
                    }
                case .systemAccessRestricted:
                    JadePill(controller.text("clipboard.access.openSettings"), icon: .permissionKey, emphasis: .soft, height: 30, horizontalPadding: 11) {
                        store.openSystemSettingsForClipboardAccess()
                    }
                case .inactive:
                    EmptyView()
                }
            }
            if store.captureState.isAccessRestricted {
                let hint = store.captureState == .systemAccessRestricted(.notDetermined)
                    ? "clipboard.access.startHint" : "clipboard.access.systemLocation"
                HStack(spacing: 8) {
                    Text(controller.text(hint))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    JadeInlineAction(title: controller.text("settings.tab.privacy")) {
                        onOpenPrivacy()
                    }
                }
            }
        }
    }

}
