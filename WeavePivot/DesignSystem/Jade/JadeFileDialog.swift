import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit

/// App-owned file selection for the unsandboxed host. The chosen file URL is passed
/// to the caller's existing authorization and import/export checks.
@MainActor
public final class JadeFileDialog {
    public enum Selection: Equatable, Sendable {
        case files
        case folders
        case filesAndFolders
    }

    public static func open(
        selection: Selection = .files,
        types: [UTType] = [],
        allowsMultiple: Bool = false,
        canCreateFolders: Bool = false,
        treatsPackagesAsFolders: Bool = false,
        prompt: String? = nil,
        message: String? = nil
    ) -> [URL] {
        JadeFileDialog(
            mode: .open(selection, allowsMultiple: allowsMultiple),
            types: types,
            canCreateFolders: canCreateFolders,
            treatsPackagesAsFolders: treatsPackagesAsFolders,
            prompt: prompt,
            message: message
        ).run()
    }

    public static func save(suggestedName: String, types: [UTType] = []) -> URL? {
        JadeFileDialog(mode: .save(suggestedName), types: types, canCreateFolders: true).run().first
    }

    /// Presents the same Jade content document-modally when the editor has a host.
    public static func beginSave(
        suggestedName: String,
        types: [UTType] = [],
        relativeTo host: NSWindow?,
        completion: @escaping @MainActor (URL?) -> Void
    ) -> JadeFileDialog {
        let dialog = JadeFileDialog(mode: .save(suggestedName), types: types, canCreateFolders: true)
        dialog.begin(relativeTo: host) { completion($0.first) }
        return dialog
    }

    private let panel: JadeFileDialogPanel
    private let model: JadeFileDialogModel
    private var result: [URL]?
    private var modalIsRunning = false
    private weak var sheetHost: NSWindow?

    private init(
        mode: JadeFileDialogMode,
        types: [UTType],
        canCreateFolders: Bool,
        treatsPackagesAsFolders: Bool = false,
        prompt: String? = nil,
        message: String? = nil
    ) {
        model = JadeFileDialogModel(
            mode: mode,
            types: types,
            canCreateFolders: canCreateFolders,
            treatsPackagesAsFolders: treatsPackagesAsFolders
        )
        let runtime = JadeAppearanceRuntime.shared
        let languageCode: String? = switch runtime.language {
        case .system: nil
        case .en: "en"
        case .zhHans: "zh-Hans"
        }
        let bundle = languageCode.flatMap { Bundle.main.path(forResource: $0, ofType: "lproj") }
            .flatMap(Bundle.init(path:)) ?? .main
        let localize: (String) -> String = { bundle.localizedString(forKey: $0, value: nil, table: nil) }
        let title = localize(mode.titleKey)
        panel = JadeFileDialogPanel(
            title: title,
            size: CGSize(width: 700, height: 510),
            minimumSize: CGSize(width: 480, height: 340)
        )
        panel.isFloatingPanel = false
        panel.level = .normal
        panel.hidesOnDeactivate = false
        panel.onClose = { [weak self] in self?.cancel() }
        let chooser = JadeFileDialogContent(
            model: model,
            message: message,
            prompt: prompt ?? title,
            localize: localize,
            complete: { [weak self] in self?.finish($0) }
        )
        let root = JadeUtilityWindowContent(title: title, closeTitle: localize("component.action.cancel"), onClose: { [weak self] in
            self?.cancel()
        }) { chooser }
            .environment(\.jadeAppearance, runtime.preferences)
            .environment(\.colorScheme, runtime.resolvedColorScheme)
            .fontDesign(runtime.preferences.fontStyle.swiftUIDesign)
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        panel.contentView = hosting
    }

    public func cancel() {
        finish([])
    }

    private func run() -> [URL] {
        guard result == nil, let application = NSApp else { return result ?? [] }
        panel.level = .modalPanel
        model.navigate(to: model.directory)
        modalIsRunning = true
        let response = application.runModal(for: panel)
        modalIsRunning = false
        model.invalidate()
        panel.orderOut(nil)
        return response == .OK ? result ?? [] : []
    }

    private func begin(relativeTo host: NSWindow?, completion: @escaping @MainActor ([URL]) -> Void) {
        if let host, host.isVisible, host.attachedSheet == nil {
            sheetHost = host
            model.navigate(to: model.directory)
            host.beginSheet(panel) { [weak self] response in
                guard let self else { return }
                self.sheetHost = nil
                self.model.invalidate()
                self.panel.orderOut(nil)
                completion(response == .OK ? self.result ?? [] : [])
            }
        } else {
            DispatchQueue.main.async { [self] in completion(run()) }
        }
    }

    private func finish(_ urls: [URL]) {
        guard result == nil else { return }
        result = urls
        model.invalidate()
        let response: NSApplication.ModalResponse = urls.isEmpty ? .cancel : .OK
        if let sheetHost, sheetHost.attachedSheet === panel {
            sheetHost.endSheet(panel, returnCode: response)
        } else if modalIsRunning {
            NSApp?.stopModal(withCode: response)
        }
    }
}

private final class JadeFileDialogPanel: JadeUtilityPanel {
    var onClose: (() -> Void)?

    override func performClose(_ sender: Any?) { onClose?() }
}

private struct JadeFileDialogContent: View {
    @Bindable var model: JadeFileDialogModel
    let message: String?
    let prompt: String
    let localize: (String) -> String
    let complete: @MainActor @Sendable ([URL]) -> Void

    @FocusState private var listFocused: Bool
    @State private var creatingFolder = false
    @State private var folderName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            if let message {
                Text(message)
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.secondaryInk)
            }
            locations
            fileList
            if let issue = model.issue {
                Text(localize(issue.localizationKey))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
            }
            if model.mode.isSaving {
                JadeTextField(
                    placeholder: localize("component.fileDialog.fileName"),
                    text: $model.fileName,
                    autoFocusOnAppear: true,
                    onSubmit: submit
                )
                .onChange(of: model.fileName) { _, _ in model.clearFileNameIssue() }
            }
            if creatingFolder { folderEditor } else { actions }
        }
        .padding(JadeSpacing.md)
        .disabled(model.replacement != nil)
        .accessibilityHidden(model.replacement != nil)
        .overlay {
            if let replacement = model.replacement {
                JadeAlertDialog(
                    tone: .warning,
                    title: localize("component.fileDialog.replaceTitle"),
                    message: localize("component.fileDialog.replaceMessage"),
                    confirmTitle: localize("component.fileDialog.replace"),
                    cancelTitle: localize("component.action.cancel"),
                    destructive: true,
                    onCancel: { model.replacement = nil },
                    onConfirm: { model.confirmReplacement(replacement, completion: complete) }
                )
                .frame(maxWidth: 440)
            }
        }
        .defaultFocus($listFocused, !model.mode.isSaving)
        .onExitCommand {
            if model.replacement != nil {
                model.replacement = nil
            } else if creatingFolder {
                creatingFolder = false
            } else {
                complete([])
            }
        }
        .accessibilityIdentifier("jade.fileDialog")
    }

    private var locations: some View {
        HStack(spacing: JadeSpacing.sm) {
            JadeIconButton(icon: .arrowUp, title: localize("component.fileDialog.up"), size: .regular) {
                model.navigate(to: model.directory.deletingLastPathComponent())
            }
            .disabled(model.directory.path == "/")

            JadeTextField(
                placeholder: localize("component.fileDialog.path"),
                text: $model.location,
                onSubmit: navigateToLocation
            )
            JadeButton(localize("component.fileDialog.go"), variant: .secondary, action: navigateToLocation)
        }
    }

    private var fileList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 3) {
                    if model.isLoading {
                        Text(localize("component.fileDialog.loading"))
                            .foregroundStyle(JadePalette.secondaryInk)
                            .padding(JadeSpacing.sm)
                    } else if model.entries.isEmpty, model.issue == nil {
                        Text(localize("component.fileDialog.empty"))
                            .foregroundStyle(JadePalette.secondaryInk)
                            .padding(JadeSpacing.sm)
                    } else {
                        ForEach(model.entries) { entry in
                            row(entry).id(entry.id)
                        }
                    }
                }
                .padding(JadeSpacing.xs)
            }
            .onChange(of: model.focusedEntry) { _, entry in
                if let entry { proxy.scrollTo(entry) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .jadeSurface(.inset, radius: 14)
        .focusable()
        .focused($listFocused)
        .onKeyPress(.upArrow) { move(by: -1) }
        .onKeyPress(.downArrow) { move(by: 1) }
        .onKeyPress(.return) {
            if let entry = model.currentEntry, entry.isFolder {
                model.navigate(to: entry.url)
            } else {
                submit()
            }
            return .handled
        }
    }

    private func row(_ entry: JadeFileDialogEntry) -> some View {
        JadeSelectableRow(entry.name, selected: model.selected.contains(entry.id), height: 30) {
            listFocused = true
            model.select(
                entry,
                extending: NSEvent.modifierFlags.contains(.shift),
                toggling: NSEvent.modifierFlags.contains(.command)
            )
        } leading: {
            JadeIcon(name: entry.isFolder ? .folderOpen : .document, size: 16, style: .duoJade)
        } trailing: {
            if entry.isFolder {
                JadeIcon(name: .chevronRight, size: 12, style: .engraved, monochromeColor: JadePalette.muted)
            }
        }
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            if entry.isFolder {
                model.navigate(to: entry.url)
            } else if !model.mode.isSaving {
                model.select(entry, extending: false, toggling: false)
                submit()
            }
        })
    }

    private var actions: some View {
        HStack {
            if model.canCreateFolders {
                JadeButton(localize("component.fileDialog.newFolder"), jadeIcon: .plus, variant: .secondary) {
                    folderName = ""
                    creatingFolder = true
                }
                .disabled(!model.isDirectoryAvailable)
            }
            Spacer()
            JadeButton(localize("component.action.cancel"), variant: .secondary) { complete([]) }
            JadeButton(prompt, variant: .primary, action: submit)
                .disabled(!model.canSubmit)
        }
    }

    private var folderEditor: some View {
        HStack {
            JadeTextField(
                placeholder: localize("component.fileDialog.folderName"),
                text: $folderName,
                autoFocusOnAppear: true,
                onSubmit: createFolder
            )
            JadeButton(localize("component.action.cancel"), variant: .secondary) { creatingFolder = false }
            JadeButton(localize("component.fileDialog.create"), variant: .primary, action: createFolder)
                .disabled(!model.isDirectoryAvailable)
        }
    }

    private func submit() {
        model.submit(completion: complete)
    }

    private func createFolder() {
        model.createFolder(named: folderName) { creatingFolder = false }
    }

    private func navigateToLocation() {
        model.navigateToLocation()
        listFocused = true
    }

    private func move(by offset: Int) -> KeyPress.Result {
        model.moveSelection(by: offset)
        return .handled
    }
}
