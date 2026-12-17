import AppKit
import ApplicationServices
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI
import Carbon.HIToolbox
import Observation
import SwiftUI

// MARK: - Caret & Pointer Positioning Geometry (`CLP-P1-07`)

/// Pure, testable desktop geometry calculator for the Caret/Cursor Quick Menu (`CLP-P1-07`).
/// Converts Quartz top-left AX caret rects to AppKit bottom-left screen coordinates, flips above
/// the caret when bottom space is tight, and gracefully falls back to mouse pointer placement
/// when Accessibility permission is absent or the active app exposes no text caret.
enum ClipboardQuickMenuGeometry {
    static let defaultPanelSize = CGSize(width: 344, height: 396)
    static let screenMargin: CGFloat = 10
    static let caretVerticalGap: CGFloat = 6

    static func resolvedFrame(
        caretQuartzRect: CGRect?,
        pointerAppKitPoint: CGPoint,
        screenVisibleFrames: [CGRect],
        primaryScreenHeight: CGFloat,
        panelSize: CGSize = defaultPanelSize
    ) -> CGRect {
        let fallbackBounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let screens = screenVisibleFrames.isEmpty ? [fallbackBounds] : screenVisibleFrames

        if let quartz = caretQuartzRect,
           quartz.origin.x.isFinite, quartz.origin.y.isFinite,
           quartz.size.width.isFinite, quartz.size.height.isFinite,
           quartz.size.height >= 1, quartz.size.height <= 400,
           primaryScreenHeight > 0 {
            let appKitBottomY = primaryScreenHeight - quartz.maxY
            let appKitTopY = primaryScreenHeight - quartz.minY
            let caretMid = CGPoint(x: quartz.midX, y: (appKitBottomY + appKitTopY) * 0.5)
            let targetScreen = containingScreen(for: caretMid, in: screens)

            let belowY = appKitBottomY - panelSize.height - caretVerticalGap
            let aboveY = appKitTopY + caretVerticalGap
            let preferredY = (belowY >= targetScreen.minY + screenMargin) ? belowY : aboveY
            let preferredX = quartz.minX

            return clampedRect(
                origin: CGPoint(x: preferredX, y: preferredY),
                size: panelSize,
                inside: targetScreen
            )
        }

        let targetScreen = containingScreen(for: pointerAppKitPoint, in: screens)
        let preferredX = pointerAppKitPoint.x - 24
        let belowPointerY = pointerAppKitPoint.y - panelSize.height - 12
        let abovePointerY = pointerAppKitPoint.y + 14
        let preferredY = (belowPointerY >= targetScreen.minY + screenMargin) ? belowPointerY : abovePointerY

        return clampedRect(
            origin: CGPoint(x: preferredX, y: preferredY),
            size: panelSize,
            inside: targetScreen
        )
    }

    private static func containingScreen(for point: CGPoint, in screens: [CGRect]) -> CGRect {
        if let hit = screens.first(where: { $0.contains(point) }) {
            return hit
        }
        return screens.min(by: { distanceSquared(from: point, to: $0) < distanceSquared(from: point, to: $1) })
            ?? screens[0]
    }

    private static func distanceSquared(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return dx * dx + dy * dy
    }

    private static func clampedRect(origin: CGPoint, size: CGSize, inside visibleFrame: CGRect) -> CGRect {
        let usable = visibleFrame.insetBy(dx: screenMargin, dy: screenMargin)
        let width = min(size.width, max(240, usable.width))
        let height = min(size.height, max(200, usable.height))
        let maxX = max(usable.minX, usable.maxX - width)
        let maxY = max(usable.minY, usable.maxY - height)
        let clampedX = min(max(origin.x, usable.minX), maxX)
        let clampedY = min(max(origin.y, usable.minY), maxY)
        return CGRect(x: round(clampedX), y: round(clampedY), width: width, height: height)
    }
}

/// Strictly non-prompting public Accessibility caret resolver (`CLP-P1-07`).
/// Returns `nil` immediately whenever Accessibility permission has not been granted by the user.
enum ClipboardCaretLocator {
    @MainActor
    static func currentCaretQuartzRect(
        isAccessibilityTrusted: () -> Bool = { AXIsProcessTrusted() }
    ) -> CGRect? {
        guard isAccessibilityTrusted() else { return nil }

        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        let focusStatus = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        )
        guard focusStatus == .success, let focusedRef,
              CFGetTypeID(focusedRef) == AXUIElementGetTypeID() else {
            return nil
        }
        let focusedElement = (focusedRef as! AXUIElement)

        var selectedRangeRef: CFTypeRef?
        let rangeStatus = AXUIElementCopyAttributeValue(
            focusedElement,
            kAXSelectedTextRangeAttribute as CFString,
            &selectedRangeRef
        )
        guard rangeStatus == .success, let selectedRangeRef else {
            return nil
        }

        var boundsRef: CFTypeRef?
        let boundsStatus = AXUIElementCopyParameterizedAttributeValue(
            focusedElement,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            selectedRangeRef,
            &boundsRef
        )
        guard boundsStatus == .success, let boundsRef,
              CFGetTypeID(boundsRef) == AXValueGetTypeID() else {
            return nil
        }
        let axValue = (boundsRef as! AXValue)
        guard AXValueGetType(axValue) == .cgRect else { return nil }

        var rect = CGRect.zero
        guard AXValueGetValue(axValue, .cgRect, &rect) else { return nil }
        guard rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.size.height >= 1, rect.size.height <= 400 else {
            return nil
        }
        return rect
    }
}

// MARK: - Pure Filtering & Ranking Catalog (`CLP-P1-07`, `CLP-P1-08`)

enum ClipboardQuickMenuCatalog {
    static let maxVisibleItems = 8

    static func filteredItems(
        from assets: [WeaveAsset],
        query: String,
        boardID: UUID?,
        sourceBundleID: String?,
        mistEnabled: Bool,
        limit: Int = maxVisibleItems
    ) -> [WeaveAsset] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveBoardID = mistEnabled ? nil : boardID
        let effectiveSource = mistEnabled ? nil : sourceBundleID

        var candidates = assets.filter { asset in
            if let effectiveBoardID, !asset.boardIDs.contains(effectiveBoardID) {
                return false
            }
            if let effectiveSource,
               asset.sourceBundleID?.caseInsensitiveCompare(effectiveSource) != .orderedSame {
                return false
            }
            if !trimmed.isEmpty {
                return ClipboardAdvancedMatcher.matches(
                    asset: asset,
                    query: trimmed,
                    mode: .standard,
                    mistEnabled: mistEnabled
                )
            }
            return true
        }

        if !mistEnabled && !trimmed.isEmpty {
            let needle = trimmed.lowercased()
            candidates.sort { lhs, rhs in
                let lhsRank = aliasRank(lhs.customAlias, needle: needle)
                let rhsRank = aliasRank(rhs.customAlias, needle: needle)
                if lhsRank != rhsRank { return lhsRank < rhsRank }
                if lhs.isPinnedInClipboard != rhs.isPinnedInClipboard { return lhs.isPinnedInClipboard && !rhs.isPinnedInClipboard }
                return lhs.updatedAt > rhs.updatedAt
            }
        } else {
            candidates.sort { lhs, rhs in
                if lhs.isPinnedInClipboard != rhs.isPinnedInClipboard { return lhs.isPinnedInClipboard && !rhs.isPinnedInClipboard }
                return lhs.updatedAt > rhs.updatedAt
            }
        }

        return Array(candidates.prefix(max(1, limit)))
    }

    private static func aliasRank(_ alias: String?, needle: String) -> Int {
        guard let alias = alias?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !alias.isEmpty else {
            return 3
        }
        if alias == needle { return 0 }
        if alias.hasPrefix(needle) { return 1 }
        if alias.contains(needle) { return 2 }
        return 3
    }
}

// MARK: - Non-Activating Caret Quick Menu Panel (`CLP-P1-07`)

@MainActor
private final class ClipboardQuickMenuPanel: NSPanel {
    var onKeyEvent: ((NSEvent) -> Bool)?
    var onEscape: (() -> Void)?
    var onKeyFocusLost: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(contentView: NSView) {
        super.init(
            contentRect: CGRect(origin: .zero, size: ClipboardQuickMenuGeometry.defaultPanelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        self.contentView = contentView
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func keyDown(with event: NSEvent) {
        if routeKeyEvent(event) { return }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if let textView = firstResponder as? NSTextView, textView.hasMarkedText() {
            return
        }
        onEscape?()
    }

    func routeKeyEvent(_ event: NSEvent) -> Bool {
        if let textView = firstResponder as? NSTextView, textView.hasMarkedText() {
            return false
        }
        return onKeyEvent?(event) == true
    }

    override func resignKey() {
        super.resignKey()
        onKeyFocusLost?()
    }
}

// MARK: - Caret Quick Menu Host Controller (`CLP-P1-07`, `CLP-P1-08`)

struct ClipboardQuickMenuTemplateFill: Equatable {
    let asset: WeaveAsset
    let fields: [SnippetTemplateField]
    let plainTextOverride: Bool?
}

@MainActor
@Observable
final class ClipboardQuickMenuHost {
    static let prefersPlainTextDidChangeNotification = Notification.Name(
        "com.primordialweave.WeavePivot.clipboardPrefersPlainTextDidChange"
    )
    static let requestPrefersPlainTextSyncNotification = Notification.Name(
        "com.primordialweave.WeavePivot.requestClipboardPrefersPlainTextSync"
    )

    private(set) var isVisible = false
    private(set) var mistEnabled = false
    private(set) var prefersPlainText = false
    private(set) var pinboards: [ClipboardPinboard] = []
    private(set) var selectedBoardID: UUID? = nil
    private(set) var followFrontmostApp = false
    private(set) var activeExternalBundleID: String? = nil
    private(set) var activeExternalAppName: String? = nil
    private(set) var selectedIndex = 0
    private(set) var accentMaterial: JadeMaterial = .celadonJade
    private(set) var appearance: AppearancePreferences = .defaults
    private(set) var resolvedColorScheme: ColorScheme = .light
    private(set) var revision: UInt64 = 0
    private(set) var lastFrame: CGRect = .zero
    private(set) var pendingTemplateFill: ClipboardQuickMenuTemplateFill? = nil
    var templateFieldValues: [String: String] = [:]

    var searchQuery: String = "" {
        didSet {
            if searchQuery != oldValue {
                recomputeVisibleItems()
            }
        }
    }

    private(set) var visibleItems: [WeaveAsset] = []

    @ObservationIgnored private var allClipboardAssets: [WeaveAsset] = []
    @ObservationIgnored private let localize: @MainActor (String) -> String
    @ObservationIgnored private var panel: ClipboardQuickMenuPanel?
    @ObservationIgnored private var globalClickMonitor: Any?
    @ObservationIgnored private var localClickMonitor: Any?
    @ObservationIgnored private var localKeyMonitor: Any?
    @ObservationIgnored private var plainTextPreferenceObserver: NSObjectProtocol?
    @ObservationIgnored private var isInstalled = false
    @ObservationIgnored private var liveMonitoringEnabled = false

    @ObservationIgnored var onBeforeReveal: (@MainActor () -> Void)?
    @ObservationIgnored var onSelectAsset: (@MainActor (WeaveAsset, Bool?, Bool) async -> DirectPasteOutcome)?
    @ObservationIgnored var onOpenClipboardHub: (@MainActor () -> Void)?
    @ObservationIgnored var onFollowFrontmostChanged: (@MainActor (Bool) -> Void)?
    @ObservationIgnored var caretRectProvider: @MainActor () -> CGRect? = {
        ClipboardCaretLocator.currentCaretQuartzRect()
    }

    init(localize: @escaping @MainActor (String) -> String) {
        self.localize = localize
        plainTextPreferenceObserver = NotificationCenter.default.addObserver(
            forName: Self.prefersPlainTextDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let prefers = note.userInfo?["prefersPlainText"] as? Bool
            MainActor.assumeIsolated {
                if let prefers {
                    self?.prefersPlainText = prefers
                }
            }
        }
    }

    isolated deinit {
        tearDownEventMonitors()
        if let plainTextPreferenceObserver {
            NotificationCenter.default.removeObserver(plainTextPreferenceObserver)
        }
    }

    func setPrefersPlainText(_ prefers: Bool) {
        prefersPlainText = prefers
    }

    func shiftPlainTextOverride(shiftHeld: Bool) -> Bool? {
        shiftHeld ? !prefersPlainText : nil
    }

    func install(liveMonitoring: Bool) {
        isInstalled = true
        liveMonitoringEnabled = liveMonitoring
    }

    func shutDown() {
        dismiss()
        panel?.orderOut(nil)
        panel = nil
        isInstalled = false
    }

    func setAccentMaterial(_ material: JadeMaterial) {
        accentMaterial = material
        revision &+= 1
    }

    func setAppearance(_ preferences: AppearancePreferences, colorScheme: ColorScheme) {
        if appearance != preferences {
            appearance = preferences
        }
        if resolvedColorScheme != colorScheme {
            resolvedColorScheme = colorScheme
        }
        // Only invalidate the floating quick menu's AppKit appearance & SwiftUI view when visible;
        // `reveal()` applies `appearance.themeMode.nsAppearance` before ordering front.
        guard isVisible else { return }
        let targetNSAppearance = preferences.themeMode.nsAppearance
        if panel?.appearance?.name != targetNSAppearance?.name {
            panel?.appearance = targetNSAppearance
        }
        revision &+= 1
    }

    func setMistEnabled(_ enabled: Bool) {
        mistEnabled = enabled
        if enabled {
            searchQuery = ""
            selectedBoardID = nil
            pendingTemplateFill = nil
            templateFieldValues = [:]
        }
        recomputeVisibleItems()
    }

    func setPinboards(_ boards: [ClipboardPinboard]) {
        pinboards = boards.sorted { $0.sortOrder < $1.sortOrder }
        if let active = selectedBoardID, !pinboards.contains(where: { $0.id == active }) {
            selectedBoardID = nil
        }
        recomputeVisibleItems()
    }

    func setFollowFrontmostApp(_ follow: Bool) {
        guard followFrontmostApp != follow else { return }
        followFrontmostApp = follow
        recomputeVisibleItems()
    }

    func updateActiveExternalApp(bundleID: String?, displayName: String? = nil) {
        let trimmed = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized: String? = (trimmed?.isEmpty == false && trimmed != Bundle.main.bundleIdentifier) ? trimmed : nil
        activeExternalBundleID = normalized
        if let displayName, !displayName.isEmpty {
            activeExternalAppName = displayName
        } else if let normalized {
            activeExternalAppName = SourceAppMetadataResolver.shared.resolve(
                bundleID: normalized,
                fallbackName: normalized
            ).displayName
        } else {
            activeExternalAppName = nil
        }
        if followFrontmostApp && !mistEnabled {
            recomputeVisibleItems()
        }
    }

    func updateAssets(_ assets: [WeaveAsset]) {
        allClipboardAssets = assets
        recomputeVisibleItems()
    }

    func toggle(
        caretRectOverride: CGRect? = nil,
        pointerPointOverride: CGPoint? = nil
    ) {
        if isVisible {
            dismiss()
        } else {
            reveal(caretRectOverride: caretRectOverride, pointerPointOverride: pointerPointOverride)
        }
    }

    func reveal(
        caretRectOverride: CGRect? = nil,
        pointerPointOverride: CGPoint? = nil
    ) {
        onBeforeReveal?()
        NotificationCenter.default.post(name: Self.requestPrefersPlainTextSyncNotification, object: nil)
        pendingTemplateFill = nil
        templateFieldValues = [:]
        searchQuery = ""
        selectedIndex = 0
        recomputeVisibleItems()

        let caretRect = caretRectOverride ?? caretRectProvider()
        let pointerPoint = pointerPointOverride ?? NSEvent.mouseLocation
        let screens = NSScreen.screens.map(\.visibleFrame)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
        let frame = ClipboardQuickMenuGeometry.resolvedFrame(
            caretQuartzRect: caretRect,
            pointerAppKitPoint: pointerPoint,
            screenVisibleFrames: screens,
            primaryScreenHeight: primaryHeight
        )
        lastFrame = frame
        isVisible = true

        guard liveMonitoringEnabled else { return }
        let targetPanel = ensurePanel()
        targetPanel.appearance = appearance.themeMode.nsAppearance
        targetPanel.setFrame(frame, display: true)
        targetPanel.orderFrontRegardless()
        targetPanel.makeKey()
        installEventMonitors()
    }

    func dismiss() {
        tearDownEventMonitors()
        if let panel {
            if panel.isKeyWindow {
                NonActivatingKeyReleaseSink.shared.releaseKey(from: panel)
            }
            panel.orderOut(nil)
        }
        isVisible = false
        pendingTemplateFill = nil
        templateFieldValues = [:]
        searchQuery = ""
        selectedIndex = 0
        JadeActiveCursorCoordinator.shared.refreshForCurrentPointer()
    }

    func toggleFollowFrontmostApp() {
        guard !mistEnabled else { return }
        followFrontmostApp.toggle()
        onFollowFrontmostChanged?(followFrontmostApp)
        recomputeVisibleItems()
    }

    func selectBoard(_ boardID: UUID?) {
        guard !mistEnabled else { return }
        selectedBoardID = boardID
        selectedIndex = 0
        recomputeVisibleItems()
    }

    func cyclePinboard(reverse: Bool = false) {
        guard !mistEnabled, !pinboards.isEmpty else { return }
        let slots: [UUID?] = [nil] + pinboards.map { Optional($0.id) }
        let currentIdx = slots.firstIndex(of: selectedBoardID) ?? 0
        let nextIdx = reverse
            ? (currentIdx - 1 + slots.count) % slots.count
            : (currentIdx + 1) % slots.count
        selectBoard(slots[nextIdx])
    }

    func selectIndex(_ index: Int) {
        guard visibleItems.indices.contains(index) else { return }
        selectedIndex = index
    }

    func moveSelection(delta: Int) {
        guard !visibleItems.isEmpty else {
            selectedIndex = 0
            return
        }
        let next = min(max(0, selectedIndex + delta), visibleItems.count - 1)
        selectedIndex = next
    }

    func activateItem(at index: Int, plainTextOverride: Bool? = nil) {
        guard visibleItems.indices.contains(index) else { return }
        let asset = visibleItems[index]
        if !mistEnabled,
           let raw = asset.readableText {
            let fields = ClipboardSnippetTemplateEngine.extractInputFields(from: raw)
            if !fields.isEmpty {
                var defaults: [String: String] = [:]
                for field in fields {
                    defaults[field.key] = field.defaultValue
                }
                templateFieldValues = defaults
                pendingTemplateFill = ClipboardQuickMenuTemplateFill(
                    asset: asset,
                    fields: fields,
                    plainTextOverride: plainTextOverride
                )
                return
            }
        }
        dismiss()
        guard let onSelectAsset else { return }
        Task { @MainActor in
            _ = await onSelectAsset(asset, plainTextOverride, true)
        }
    }

    func renderPendingTemplatePreview() -> String {
        guard let pending = pendingTemplateFill,
              let raw = pending.asset.readableText else {
            return ""
        }
        let clipboardText = liveMonitoringEnabled ? (NSPasteboard.general.string(forType: .string) ?? "") : ""
        return ClipboardSnippetTemplateEngine.render(
            raw,
            inputs: templateFieldValues,
            clipboardText: clipboardText
        )
    }

    func cancelPendingTemplateFill() {
        pendingTemplateFill = nil
        templateFieldValues = [:]
    }

    func confirmPendingTemplateFill() {
        guard let pending = pendingTemplateFill else { return }
        let rendered = renderPendingTemplatePreview()
        let renderedAsset = WeaveAsset(
            id: pending.asset.id,
            kind: .text,
            scopes: pending.asset.scopes,
            payloadLocation: .inlineText(rendered),
            plainText: rendered,
            contentFingerprint: "template-expand-\(pending.asset.id.uuidString)",
            sourceBundleID: pending.asset.sourceBundleID,
            pinnedScopes: pending.asset.pinnedScopes,
            byteCount: Int64(rendered.utf8.count),
            customAlias: pending.asset.customAlias,
            tags: pending.asset.tags,
            boardIDs: pending.asset.boardIDs
        )
        let plainTextChoice = pending.plainTextOverride ?? true
        dismiss()
        guard let onSelectAsset else { return }
        Task { @MainActor in
            _ = await onSelectAsset(renderedAsset, plainTextChoice, true)
        }
    }

    func activateSelected(plainTextOverride: Bool? = nil) {
        if pendingTemplateFill != nil {
            confirmPendingTemplateFill()
            return
        }
        activateItem(at: selectedIndex, plainTextOverride: plainTextOverride)
    }

    func openFullHub() {
        dismiss()
        onOpenClipboardHub?()
    }

    func text(_ key: String) -> String {
        localize(key)
    }

    private func recomputeVisibleItems() {
        let sourceFilter = (!mistEnabled && followFrontmostApp) ? activeExternalBundleID : nil
        visibleItems = ClipboardQuickMenuCatalog.filteredItems(
            from: allClipboardAssets,
            query: searchQuery,
            boardID: selectedBoardID,
            sourceBundleID: sourceFilter,
            mistEnabled: mistEnabled,
            limit: ClipboardQuickMenuCatalog.maxVisibleItems
        )
        if visibleItems.isEmpty {
            selectedIndex = 0
        } else if selectedIndex >= visibleItems.count {
            selectedIndex = visibleItems.count - 1
        }
        revision &+= 1
    }

    private func ensurePanel() -> ClipboardQuickMenuPanel {
        if let panel { return panel }
        let rootView = ClipboardQuickMenuView(host: self)
            .environment(\.jadeCursorActiveAlways, true)
        let hosting = JadeFirstMouseHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        let created = ClipboardQuickMenuPanel(contentView: hosting)
        created.onEscape = { [weak self] in
            self?.handleEscapeKey()
        }
        created.onKeyEvent = { [weak self] event in
            self?.handleKeyEvent(event) ?? false
        }
        created.onKeyFocusLost = { [weak self] in
            guard let self, self.isVisible else { return }
            self.dismiss()
        }
        panel = created
        return created
    }

    private func handleEscapeKey() {
        if pendingTemplateFill != nil {
            cancelPendingTemplateFill()
        } else if !searchQuery.isEmpty {
            searchQuery = ""
        } else {
            dismiss()
        }
    }

    @discardableResult
    func handleKeyEvent(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if pendingTemplateFill != nil {
            switch Int(event.keyCode) {
            case kVK_Escape:
                handleEscapeKey()
                return true
            case kVK_Return, kVK_ANSI_KeypadEnter:
                confirmPendingTemplateFill()
                return true
            default:
                return false
            }
        }
        switch Int(event.keyCode) {
        case kVK_Escape:
            handleEscapeKey()
            return true
        case kVK_DownArrow:
            moveSelection(delta: 1)
            return true
        case kVK_UpArrow:
            moveSelection(delta: -1)
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            let plainOverride = shiftPlainTextOverride(shiftHeld: modifiers.contains(.shift))
            activateSelected(plainTextOverride: plainOverride)
            return true
        case kVK_Tab:
            if !mistEnabled && !pinboards.isEmpty {
                cyclePinboard(reverse: modifiers.contains(.shift))
                return true
            }
            return false
        default:
            break
        }

        // `⌘1..8` triggers instant paste (`⇧⌘1..8` inverts the default plain-text preference);
        // bare digits always reach the auto-focused search field.
        if modifiers.contains(.command),
           let chars = event.charactersIgnoringModifiers,
           let digit = Int(chars), (1...8).contains(digit) {
            let plainOverride = shiftPlainTextOverride(shiftHeld: modifiers.contains(.shift))
            activateItem(at: digit - 1, plainTextOverride: plainOverride)
            return true
        }
        return false
    }

    private func installEventMonitors() {
        tearDownEventMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isVisible else { return }
                self.dismiss()
            }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, self.isVisible, let panel = self.panel else { return event }
            if event.window !== panel {
                self.dismiss()
            }
            return event
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.isVisible, let panel = self.panel, event.window === panel else {
                return event
            }
            return panel.routeKeyEvent(event) ? nil : event
        }
    }

    private func tearDownEventMonitors() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        if let monitor = localClickMonitor {
            NSEvent.removeMonitor(monitor)
            localClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}

// MARK: - Caret Quick Menu View (`L1 .floatingGlass`, `CLP-P1-07`)

struct ClipboardQuickMenuView: View {
    @Bindable var host: ClipboardQuickMenuHost
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let pending = host.pendingTemplateFill {
                templateFillView(for: pending)
            } else {
                headerBar

                JadeDivider()

                if host.visibleItems.isEmpty {
                    VStack(spacing: 6) {
                        JadeIcon(name: .clipboard, size: 22, style: .duoJade)
                        Text(host.text("clipboard.quickMenu.empty"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 3) {
                        ForEach(Array(host.visibleItems.enumerated()), id: \.element.id) { index, asset in
                            quickMenuRow(asset: asset, index: index, selected: index == host.selectedIndex)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }

                footerBar
            }
        }
        .padding(10)
        .frame(
            width: ClipboardQuickMenuGeometry.defaultPanelSize.width,
            height: ClipboardQuickMenuGeometry.defaultPanelSize.height,
            alignment: .topLeading
        )
        .jadeSurface(.floatingGlass, radius: 18)
        .environment(\.jadeAccentMaterial, host.accentMaterial)
        .preferredColorScheme(host.resolvedColorScheme)
    }

    private func templateFillView(for pending: ClipboardQuickMenuTemplateFill) -> some View {
        let preview = host.renderPendingTemplatePreview()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                JadeIcon(name: .code, size: 16, style: .duoJade)
                Text(host.text("clipboard.template.fillTitle"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                JadeIconButton(
                    icon: .xmark,
                    title: host.text("component.action.cancel"),
                    size: 24,
                    standAlone: false
                ) {
                    host.cancelPendingTemplateFill()
                }
            }

            JadeDivider()

            JadeScrollViewport {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(pending.fields.enumerated()), id: \.element.id) { idx, field in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(field.label)
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.secondaryInk)
                            JadeTextField(
                                placeholder: field.defaultValue.isEmpty
                                    ? host.text("clipboard.template.fieldPlaceholder")
                                    : field.defaultValue,
                                text: Binding(
                                    get: { host.templateFieldValues[field.key] ?? field.defaultValue },
                                    set: { host.templateFieldValues[field.key] = $0 }
                                ),
                                height: 30,
                                radius: 10,
                                clearLabel: host.text("component.search.clear"),
                                autoFocusOnAppear: idx == 0,
                                onSubmit: {
                                    host.confirmPendingTemplateFill()
                                }
                            )
                        }
                    }

                    Text(preview)
                        .font(JadeTypography.code)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .jadeSurface(.inset, radius: 10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 6) {
                Spacer(minLength: 0)
                JadePill(host.text("component.action.cancel"), height: 28, horizontalPadding: 10) {
                    host.cancelPendingTemplateFill()
                }
                JadePill(host.text("component.action.confirm"), emphasis: .prominent, height: 28, horizontalPadding: 12) {
                    host.confirmPendingTemplateFill()
                }
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 6) {
            JadeTextField(
                placeholder: host.text(host.mistEnabled ? "clipboard.mist.searchPlaceholder" : "clipboard.quickMenu.searchPlaceholder"),
                text: $host.searchQuery,
                icon: .search,
                height: 30,
                radius: 10,
                clearLabel: host.text("component.search.clear"),
                autoFocusOnAppear: true,
                onSubmit: {
                    host.activateSelected()
                }
            )
            .disabled(host.mistEnabled)

            if !host.mistEnabled {
                JadeIconButton(
                    icon: .sourceApp,
                    title: host.text("clipboard.filter.followFrontmost"),
                    selected: host.followFrontmostApp,
                    size: 30
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        host.toggleFollowFrontmostApp()
                    }
                }
            }
        }
    }

    private func quickMenuRow(asset: WeaveAsset, index: Int, selected: Bool) -> some View {
        let rowTitle = resolvedRowTitle(for: asset)
        let isTemplate = !host.mistEnabled
            && (asset.readableText.map { ClipboardSnippetTemplateEngine.hasTemplateVariables(in: $0) } ?? false)
        let sourceInfo: SourceAppInfo? = (!host.mistEnabled && asset.sourceBundleID != nil)
            ? SourceAppMetadataResolver.shared.resolve(bundleID: asset.sourceBundleID, fallbackName: asset.sourceBundleID ?? "")
            : nil

        return JadeSelectableRow(
            rowTitle,
            selected: selected,
            height: 34,
            radius: 10,
            fontSize: 13.5,
            horizontalPadding: 8,
            spacing: 7
        ) {
            let shiftHeld = NSEvent.modifierFlags.contains(.shift)
            host.activateItem(at: index, plainTextOverride: host.shiftPlainTextOverride(shiftHeld: shiftHeld))
        } leading: {
            if let icon = sourceInfo?.icon {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 15, height: 15)
                    .accessibilityHidden(true)
            } else {
                JadeIcon(
                    name: iconName(for: asset),
                    size: 15,
                    style: selected ? .relief : .duoJade,
                    useSemanticMaterial: true
                )
                .frame(width: 16)
            }
        } trailing: {
            HStack(spacing: 5) {
                if isTemplate {
                    Text("{{}}")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(JadePalette.secondaryInk)
                }
                if asset.isPinnedInClipboard {
                    JadeIcon(name: .pinFilled, size: 11, style: .duoJade, material: .amberHoney)
                }
                Text("⌘\(index + 1)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(JadePalette.muted)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .opacity(selected ? 1.0 : (reduceTransparency ? 0.96 : 0.92))
        .onHover { hovering in
            if hovering {
                host.selectIndex(index)
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: 6) {
            if !host.mistEnabled && !host.pinboards.isEmpty {
                let activeBoard = host.pinboards.first(where: { $0.id == host.selectedBoardID })
                JadePill(
                    activeBoard?.name ?? host.text("clipboard.boards.all"),
                    icon: activeBoard.map { JadeIconName.resolve($0.iconName, fallback: .bookmark) } ?? .bookmark,
                    selected: activeBoard != nil,
                    emphasis: .soft,
                    height: 24,
                    horizontalPadding: 8
                ) {
                    host.cyclePinboard(reverse: false)
                }
            }

            if !host.mistEnabled, host.followFrontmostApp, let appName = host.activeExternalAppName {
                JadeTagPill(title: appName, icon: .sourceApp, emphasis: .soft) {
                    host.toggleFollowFrontmostApp()
                }
            }

            Spacer(minLength: 0)

            JadeIconButton(
                icon: .expand,
                title: host.text("clipboard.quickMenu.openHub"),
                size: 24,
                standAlone: false
            ) {
                host.openFullHub()
            }
        }
    }

    private func resolvedRowTitle(for asset: WeaveAsset) -> String {
        if host.mistEnabled {
            return MistShieldMask.fixedPlaceholder
        }
        if let alias = asset.customAlias?.trimmingCharacters(in: .whitespacesAndNewlines), !alias.isEmpty {
            return alias
        }
        if let text = asset.readableText {
            let collapsed = text
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !collapsed.isEmpty {
                return String(collapsed.prefix(80))
            }
        }
        return asset.defaultDisplayTitle
    }

    private func iconName(for asset: WeaveAsset) -> JadeIconName {
        switch asset.kind {
        case .text: .text
        case .image: .image
        case .link: .link
        case .file: .document
        }
    }
}
