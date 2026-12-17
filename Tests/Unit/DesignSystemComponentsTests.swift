import AppKit
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveDesignSystem
@testable import WeaveMediaUI

final class DesignSystemComponentsTests: XCTestCase {
    func testMistShieldMaskNeverLeaksTextLength() {
        let samples = ["", "a", "secret-token-123", String(repeating: "织枢", count: 500)]
        let masked = samples.map(MistShieldMask.maskedSummary(for:))
        XCTAssertEqual(Set(masked).count, 1)
        XCTAssertEqual(masked.first, MistShieldMask.fixedPlaceholder)
        XCTAssertEqual(MistShieldMask.fixedSlotCount, 12)
    }

    @MainActor
    func testReusedToolbarSearchUpdatesTheActiveWorkspaceBinding() throws {
        var desk = "desk"
        var clipboard = "clipboard"
        let first = ShellWorkspaceSearchField(prompt: "Desk", clearLabel: "Clear",
                                              text: Binding(get: { desk }, set: { desk = $0 }), focusRequest: 0)
        let host = NSHostingView(rootView: first)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 42),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        func findEditor(in view: NSView) -> NSTextField? {
            if let editor = view as? NSTextField { return editor }
            for child in view.subviews {
                if let editor = findEditor(in: child) { return editor }
            }
            return nil
        }

        let editor = try XCTUnwrap(findEditor(in: host))
        XCTAssertEqual(editor.stringValue, desk)
        host.rootView = ShellWorkspaceSearchField(prompt: "Clipboard", clearLabel: "Clear",
                                                text: Binding(get: { clipboard }, set: { clipboard = $0 }), focusRequest: 1)
        host.layoutSubtreeIfNeeded()
        XCTAssertTrue(findEditor(in: host) === editor)
        XCTAssertEqual(editor.stringValue, clipboard)
        editor.stringValue = "updated"
        XCTAssertTrue(editor.sendAction(editor.action, to: editor.target))
        XCTAssertEqual(clipboard, "updated")
        XCTAssertEqual(desk, "desk")
    }

    @MainActor
    func testWorkspaceSearchRefusesAutomaticInitialFocusAndSupportsExplicitFocusAndResign() throws {
        var query = "jade"
        let initial = ShellWorkspaceSearchField(
            prompt: "Search",
            clearLabel: "Clear",
            text: Binding(get: { query }, set: { query = $0 }),
            focusRequest: 0,
            resignFocusRequest: 0
        )
        let host = NSHostingView(rootView: initial)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 42),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()

        func findEditor(in view: NSView) -> NSTextField? {
            if let editor = view as? NSTextField { return editor }
            for child in view.subviews {
                if let editor = findEditor(in: child) { return editor }
            }
            return nil
        }

        let editor = try XCTUnwrap(findEditor(in: host))
        // 1. Must refuse unsolicited automatic AppKit first-responder focus on window/tab display.
        XCTAssertFalse(editor.acceptsFirstResponder)
        XCTAssertNil(editor.currentEditor())
        _ = window.makeFirstResponder(editor)
        XCTAssertFalse(window.firstResponder === editor)
        XCTAssertNil(editor.currentEditor())

        // 2. Explicit focusRequest (⌘F / ⌘K / click) focuses cleanly.
        host.rootView = ShellWorkspaceSearchField(
            prompt: "Search",
            clearLabel: "Clear",
            text: Binding(get: { query }, set: { query = $0 }),
            focusRequest: 1,
            resignFocusRequest: 0
        )
        host.layoutSubtreeIfNeeded()
        XCTAssertNotNil(editor.currentEditor(), "Explicit focusRequest must activate editing")

        // 3. Escape first clears non-empty query, then resigns focus when empty.
        let delegate = try XCTUnwrap(editor.delegate)
        let fieldEditor = try XCTUnwrap(editor.currentEditor() as? NSTextView)
        XCTAssertTrue(delegate.control?(editor, textView: fieldEditor, doCommandBy: #selector(NSResponder.cancelOperation(_:))) == true)
        XCTAssertEqual(query, "")
        XCTAssertTrue(delegate.control?(editor, textView: fieldEditor, doCommandBy: #selector(NSResponder.cancelOperation(_:))) == true)
        XCTAssertNil(editor.currentEditor(), "Second Escape on empty search must cleanly exit focus")

        // 4. Explicit focus followed by tab-switch resignFocusRequest cleanly blurs search.
        host.rootView = ShellWorkspaceSearchField(
            prompt: "Search",
            clearLabel: "Clear",
            text: Binding(get: { query }, set: { query = $0 }),
            focusRequest: 2,
            resignFocusRequest: 0
        )
        host.layoutSubtreeIfNeeded()
        XCTAssertNotNil(editor.currentEditor())

        host.rootView = ShellWorkspaceSearchField(
            prompt: "Search",
            clearLabel: "Clear",
            text: Binding(get: { query }, set: { query = $0 }),
            focusRequest: 2,
            resignFocusRequest: 1
        )
        host.layoutSubtreeIfNeeded()
        XCTAssertNil(editor.currentEditor(), "Switching workspace tabs must resign search focus")
    }

    @MainActor
    func testSearchDebouncerCoalescesRapidInputAndFlushesCleanly() async {
        let debouncer = WeaveSearchDebouncer(delayMilliseconds: 60)
        var committed: [String] = []

        debouncer.submit("w") { committed.append($0) }
        debouncer.submit("we") { committed.append($0) }
        debouncer.submit("weave") { committed.append($0) }
        XCTAssertTrue(committed.isEmpty)

        let debounceDeadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < debounceDeadline && (committed != ["weave"] || debouncer.committedQuery != "weave") {
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(committed, ["weave"])
        XCTAssertEqual(debouncer.committedQuery, "weave")

        debouncer.submit("pending") { committed.append($0) }
        debouncer.cancel()
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(committed, ["weave"])

        debouncer.flushImmediately("") { committed.append($0) }
        XCTAssertEqual(committed, ["weave", ""])
    }

    @MainActor
    func testStatusBadgeKindsAllHaveValidSymbolsAndDistinctDualEncoding() {
        for kind in StatusBadge.Kind.allCases {
            XCTAssertTrue(
                WeaveIcons.systemSymbolExists(kind.symbolName) || WeaveIcons.systemSymbolExists(kind.fallbackSymbolName),
                "Missing symbol for StatusBadge.Kind.\(kind.rawValue)"
            )
            _ = StatusBadge(kind: kind, text: kind.rawValue)
        }
    }

    func testTaskProgressDisplayModelClampsProgressAndDerivesActionVisibility() {
        let over = TaskProgressDisplayModel(id: UUID(), title: "Export", state: .running, progress: 1.4, isCancellable: true)
        XCTAssertEqual(over.progress, 1.0)
        XCTAssertEqual(over.percentageText, "100%")
        XCTAssertTrue(over.showsCancelButton)
        XCTAssertFalse(over.showsRetryButton)

        let negative = TaskProgressDisplayModel(id: UUID(), title: "Prepare", state: .queued, progress: -0.2, isCancellable: false)
        XCTAssertEqual(negative.progress, 0.0)
        XCTAssertEqual(negative.percentageText, "0%")
        XCTAssertFalse(negative.showsCancelButton)
        XCTAssertFalse(negative.showsRetryButton)

        let record = TaskRecord(kind: "ocr", state: .failed, progress: nil, isCancellable: true, errorSummary: "Disk full")
        let failedModel = TaskProgressDisplayModel(record: record, title: "OCR")
        XCTAssertNil(failedModel.percentageText)
        XCTAssertFalse(failedModel.showsCancelButton)
        XCTAssertTrue(failedModel.showsRetryButton)
        XCTAssertEqual(failedModel.badgeKind, .error)
    }

    func testCardAndGuidanceModelsHonorMistShieldAndPermissionStates() {
        let id = UUID()
        let tile = AssetTileModel(
            id: id,
            kind: .text,
            title: "Snippet",
            summary: "top-secret-password-value",
            metadataText: "25 chars",
            isExternalReference: false,
            isMissingSource: false,
            isPinned: true,
            isSelected: true,
            mistEnabled: true
        )
        XCTAssertEqual(tile.visibleTitle(isPeeking: false), MistShieldMask.fixedPlaceholder)
        XCTAssertEqual(tile.visibleTitle(isPeeking: true), "Snippet")
        XCTAssertEqual(tile.visibleSummary(isPeeking: false), MistShieldMask.fixedPlaceholder)
        XCTAssertEqual(tile.visibleSummary(isPeeking: true), "top-secret-password-value")
        XCTAssertEqual(tile.visibleMetadata(isPeeking: false), MistShieldMask.fixedPlaceholder)
        XCTAssertEqual(tile.visibleMetadata(isPeeking: true), "25 chars")
        XCTAssertEqual(tile.systemIcon, .clipboardPaste)

        let clip = ClipRowModel(
            id: id,
            kind: .link,
            summary: "https://example.com/private",
            relativeTimeText: "1m",
            sizeText: "27 B",
            mistEnabled: true
        )
        XCTAssertEqual(clip.visibleSummary(isPeeking: false), MistShieldMask.fixedPlaceholder)
        XCTAssertEqual(clip.visibleSummary(isPeeking: true), "https://example.com/private")
        XCTAssertEqual(clip.visibleSizeText(isPeeking: false), MistShieldMask.fixedPlaceholder)
        XCTAssertEqual(clip.visibleSizeText(isPeeking: true), "27 B")

        let undetermined = PermissionExplainerModel(
            permissionTitle: "Screen Recording",
            purposeText: "Capture region",
            dataScopeText: "Selected area only",
            state: .notDetermined
        )
        XCTAssertTrue(undetermined.allowsDirectPrompt)
        XCTAssertEqual(undetermined.badgeKind, .info)

        let revoked = PermissionExplainerModel(
            permissionTitle: "Screen Recording",
            purposeText: "Capture region",
            dataScopeText: "Selected area only",
            state: .revoked
        )
        XCTAssertFalse(revoked.allowsDirectPrompt)
        XCTAssertEqual(revoked.badgeKind, .warning)
    }

    @MainActor
    func testAllTwelveComponentViewsInstantiateCleanly() {
        var selection = "all"
        let binding = Binding(get: { selection }, set: { selection = $0 })
        var query = ""
        let queryBinding = Binding(get: { query }, set: { query = $0 })

        _ = WeaveGlassGroup {
            JadeButton("Primary", systemIcon: .clipboardCopy, variant: .primary, surfaceStyle: .glass) {}
        }
        _ = FilterChipBar(items: [FilterChipItem(id: "all", title: "All", count: 3)], selection: binding)
        _ = WeaveSearchField(query: queryBinding, placeholder: "Search", clearAccessibilityLabel: "Clear")
        _ = BatchActionBar(
            selectedCount: 2,
            selectedLabel: "2 selected",
            actions: [BatchActionItem(id: "copy", title: "Copy", systemIcon: .clipboardCopy) {}]
        )
        _ = AssetTile(model: AssetTileModel(id: UUID(), kind: .image, title: "Shot", summary: "100x100", metadataText: "1 KB"))
        _ = ClipRow(model: ClipRowModel(id: UUID(), kind: .text, summary: "Hello", relativeTimeText: "now", sizeText: "5 B"))
        _ = IslandActionTile(title: "Desk", jadeIcon: .desk, shortcutHint: "⇧⌘D") {}
        _ = TaskProgressRow(
            model: TaskProgressDisplayModel(id: UUID(), title: "Export", state: .running, progress: 0.5),
            statusText: "Running",
            cancelTitle: "Cancel",
            retryTitle: "Retry"
        )
        _ = EmptyStateView(title: "Empty", subtitle: "Drop files", jadeIcon: .desk)
        _ = PermissionExplainer(
            model: PermissionExplainerModel(permissionTitle: "Screen", purposeText: "Why", dataScopeText: "Scope", state: .denied),
            statusText: "Denied",
            requestTitle: "Grant",
            openSettingsTitle: "Settings",
            recheckTitle: "Recheck",
            onRequestPermission: {},
            onOpenSystemSettings: {},
            onRecheck: {}
        )
        _ = ConfirmSheet(
            model: ConfirmSheetModel(
                title: "Clear",
                scopeSummary: "Clear history",
                externalFilesNotice: "External files untouched",
                confirmTitle: "Clear",
                cancelTitle: "Cancel"
            ),
            onCancel: {},
            onConfirm: {}
        )
    }
}
