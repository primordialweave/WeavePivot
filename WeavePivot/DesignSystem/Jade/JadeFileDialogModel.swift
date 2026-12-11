import AppKit
import Observation
import UniformTypeIdentifiers

enum JadeFileDialogMode: Sendable {
    case open(JadeFileDialog.Selection, allowsMultiple: Bool)
    case save(String)

    var titleKey: String {
        switch self {
        case .open(.folders, _): "component.fileDialog.chooseFolder"
        case .open: "component.fileDialog.open"
        case .save: "component.fileDialog.save"
        }
    }

    var isSaving: Bool {
        if case .save = self { return true }
        return false
    }
}

struct JadeFileDialogEntry: Identifiable, Sendable {
    var id: URL { url }
    let url: URL
    let name: String
    let isFolder: Bool
    let isAlias: Bool
    let type: UTType?
}

enum JadeFileDialogFileSystem {
    enum Destination: Equatable {
        case newFile
        case existingFile
        case unavailable
    }

    private static let keys: Set<URLResourceKey> = [
        .nameKey, .isDirectoryKey, .isPackageKey, .isAliasFileKey, .isSymbolicLinkKey, .contentTypeKey,
    ]

    static func entry(at url: URL, treatsPackagesAsFolders: Bool) -> JadeFileDialogEntry? {
        guard let values = try? url.resourceValues(forKeys: keys), let isDirectory = values.isDirectory else { return nil }
        return JadeFileDialogEntry(
            url: url,
            name: values.name ?? url.lastPathComponent,
            isFolder: isDirectory && (treatsPackagesAsFolders || values.isPackage != true),
            isAlias: values.isAliasFile == true && values.isSymbolicLink != true,
            type: values.contentType ?? UTType(filenameExtension: url.pathExtension)
        )
    }

    static func openEntry(at url: URL, treatsPackagesAsFolders: Bool) -> JadeFileDialogEntry? {
        let currentURL = URL(fileURLWithPath: url.path)
        guard let current = entry(at: currentURL, treatsPackagesAsFolders: treatsPackagesAsFolders) else { return nil }
        guard current.isAlias else { return current }
        guard let resolved = try? URL(resolvingAliasFileAt: currentURL, options: [.withoutUI, .withoutMounting]),
              resolved.isFileURL else { return nil }
        return entry(at: resolved, treatsPackagesAsFolders: treatsPackagesAsFolders)
    }

    static func entries(at directory: URL, treatsPackagesAsFolders: Bool) throws -> [JadeFileDialogEntry] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            .compactMap { entry(at: $0, treatsPackagesAsFolders: treatsPackagesAsFolders) }
            .sorted { lhs, rhs in
                if lhs.isFolder != rhs.isFolder { return lhs.isFolder }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    static func isCompatible(_ type: UTType?, with types: [UTType]) -> Bool {
        types.isEmpty || type.map { candidate in types.contains { candidate.conforms(to: $0) } } == true
    }

    static func validName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"),
              raw.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return name
    }

    static func saveName(_ raw: String, types: [UTType]) -> String? {
        guard let name = validName(raw) else { return nil }
        let ext = (name as NSString).pathExtension
        if isCompatible(UTType(filenameExtension: ext), with: types) { return name }
        return types.compactMap(\.preferredFilenameExtension).first.map { "\(name).\($0)" } ?? name
    }

    static func destination(at url: URL) -> Destination {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            return attributes[.type] as? FileAttributeType == .typeRegular ? .existingFile : .unavailable
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return .newFile
        } catch {
            return .unavailable
        }
    }
}

@Observable
@MainActor
final class JadeFileDialogModel {
    enum Issue {
        case unreadable, invalidName, createFailed, invalidDestination

        var localizationKey: String {
            switch self {
            case .unreadable: "component.fileDialog.unreadable"
            case .invalidName: "component.fileDialog.invalidName"
            case .createFailed: "component.fileDialog.createFailed"
            case .invalidDestination: "component.fileDialog.invalidDestination"
            }
        }
    }

    let mode: JadeFileDialogMode
    let types: [UTType]
    let canCreateFolders: Bool
    let treatsPackagesAsFolders: Bool
    private(set) var directory = FileManager.default.homeDirectoryForCurrentUser
    private(set) var entries: [JadeFileDialogEntry] = []
    private(set) var selected: Set<URL> = []
    private(set) var focusedEntry: URL?
    private var anchor: URL?
    private(set) var isLoading = true
    private(set) var isSubmitting = false
    private(set) var issue: Issue?
    var location: String
    var fileName: String
    var replacement: URL?

    @ObservationIgnored private var generation = 0

    init(mode: JadeFileDialogMode, types: [UTType], canCreateFolders: Bool, treatsPackagesAsFolders: Bool) {
        self.mode = mode
        self.types = types
        self.canCreateFolders = canCreateFolders
        self.treatsPackagesAsFolders = treatsPackagesAsFolders
        self.location = FileManager.default.homeDirectoryForCurrentUser.path
        if case let .save(name) = mode { fileName = name } else { fileName = "" }
    }

    var isDirectoryAvailable: Bool { !isLoading && !isSubmitting && issue != .unreadable }

    var currentEntry: JadeFileDialogEntry? { entries.first { $0.id == focusedEntry } }

    var canSubmit: Bool {
        guard isDirectoryAvailable, location == directory.path else { return false }
        return mode.isSaving ? !fileName.isEmpty : !chosenURLs.isEmpty
    }

    private var chosenURLs: [URL] {
        if case .open(.folders, _) = mode, selected.isEmpty { return [directory] }
        return entries.filter { selected.contains($0.id) && canSelect($0) }.map(\.url)
    }

    private func canSelect(_ entry: JadeFileDialogEntry) -> Bool {
        (!mode.isSaving && entry.isAlias) || canChoose(entry)
    }

    func canChoose(_ entry: JadeFileDialogEntry) -> Bool {
        let selection: JadeFileDialog.Selection
        switch mode {
        case let .open(kind, _): selection = kind
        case .save: selection = .files
        }
        if entry.isFolder { return selection != .files }
        return selection != .folders && JadeFileDialogFileSystem.isCompatible(entry.type, with: types)
    }

    func select(_ entry: JadeFileDialogEntry, extending: Bool, toggling: Bool) {
        guard entries.contains(where: { $0.id == entry.id }) else { return }
        focusedEntry = entry.id
        if case .save = mode, !entry.isFolder { fileName = entry.url.lastPathComponent }
        if case .open(_, true) = mode, extending, let anchor,
           let first = entries.firstIndex(where: { $0.id == anchor }),
           let last = entries.firstIndex(where: { $0.id == entry.id }) {
            let range = entries[min(first, last)...max(first, last)].filter(canSelect).map(\.id)
            selected = toggling ? selected.union(range) : Set(range)
        } else {
            if case .open(_, true) = mode, toggling, canSelect(entry) {
                if selected.remove(entry.id) == nil { selected.insert(entry.id) }
            } else {
                selected = [entry.id]
            }
            anchor = entry.id
        }
    }

    func moveSelection(by offset: Int) {
        guard !entries.isEmpty else { return }
        let current = entries.firstIndex(where: { $0.id == focusedEntry }) ?? (offset > 0 ? -1 : entries.count)
        select(entries[min(entries.count - 1, max(0, current + offset))], extending: false, toggling: false)
    }

    func navigateToLocation() {
        let input = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { location = directory.path; return }
        let path = (input as NSString).expandingTildeInPath
        navigate(to: URL(fileURLWithPath: path, isDirectory: true, relativeTo: directory))
    }

    func navigate(to next: URL) {
        directory = next.standardizedFileURL
        location = directory.path
        entries = []
        selected = []
        focusedEntry = nil
        anchor = nil
        issue = nil
        replacement = nil
        isLoading = true
        isSubmitting = false
        generation += 1
        let request = generation
        let target = directory
        let packages = treatsPackagesAsFolders

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let children = try? JadeFileDialogFileSystem.entries(at: target, treatsPackagesAsFolders: packages)
            Self.deliver { [weak self] in
                guard let self, generation == request else { return }
                isLoading = false
                entries = children?.filter { $0.isFolder || canSelect($0) } ?? []
                if children == nil { issue = .unreadable }
            }
        }
    }

    func createFolder(named raw: String, completion: @escaping @MainActor () -> Void) {
        guard isDirectoryAvailable, canCreateFolders else { return }
        guard let name = JadeFileDialogFileSystem.validName(raw) else { issue = .invalidName; return }
        let target = directory.appendingPathComponent(name, isDirectory: true)
        let request = generation
        isSubmitting = true
        issue = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let created = (try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)) != nil
            Self.deliver { [weak self] in
                guard let self, generation == request else { return }
                isSubmitting = false
                if created {
                    completion()
                    navigate(to: target)
                } else {
                    issue = .createFailed
                }
            }
        }
    }

    func submit(completion: @escaping @MainActor ([URL]) -> Void) {
        guard canSubmit else { return }
        if mode.isSaving {
            guard let name = JadeFileDialogFileSystem.saveName(fileName, types: types) else { issue = .invalidName; return }
            checkDestination(directory.appendingPathComponent(name), replacementConfirmed: false, completion: completion)
        } else {
            let URLs = chosenURLs
            let packages = treatsPackagesAsFolders
            let request = generation
            isSubmitting = true
            issue = nil
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let refreshed = URLs.compactMap {
                    JadeFileDialogFileSystem.openEntry(at: $0, treatsPackagesAsFolders: packages)
                }
                Self.deliver { [weak self] in
                    guard let self, generation == request else { return }
                    isSubmitting = false
                    if refreshed.count == URLs.count, refreshed.allSatisfy(canChoose) {
                        completion(refreshed.map(\.url))
                    } else {
                        issue = .invalidDestination
                    }
                }
            }
        }
    }

    func confirmReplacement(_ url: URL, completion: @escaping @MainActor ([URL]) -> Void) {
        guard replacement == url, !isSubmitting else { return }
        replacement = nil
        checkDestination(url, replacementConfirmed: true, completion: completion)
    }

    private func checkDestination(
        _ url: URL,
        replacementConfirmed: Bool,
        completion: @escaping @MainActor ([URL]) -> Void
    ) {
        let request = generation
        isSubmitting = true
        issue = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let destination = JadeFileDialogFileSystem.destination(at: url)
            Self.deliver { [weak self] in
                guard let self, generation == request else { return }
                isSubmitting = false
                switch destination {
                case .newFile: completion([url])
                case .existingFile where replacementConfirmed: completion([url])
                case .existingFile: replacement = url
                case .unavailable: issue = .invalidDestination
                }
            }
        }
    }

    func invalidate() { generation += 1 }

    func clearFileNameIssue() {
        if issue == .invalidName || issue == .invalidDestination { issue = nil }
    }

    /// Application-modal file requests service the modal run loop as well as the normal one.
    private nonisolated static func deliver(_ completion: @escaping @MainActor @Sendable () -> Void) {
        RunLoop.main.perform(inModes: [.default, .modalPanel, .eventTracking]) {
            MainActor.assumeIsolated { completion() }
        }
    }
}
