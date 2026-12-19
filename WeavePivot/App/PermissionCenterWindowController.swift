import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

// MARK: - Live Permission Snapshot & State

struct LivePermissionSnapshot: Equatable, Sendable {
    var accessibility: Bool = false
    var screenRecording: Bool = false
    var pasteboard: PermissionState = .notDetermined
    var calendars: PermissionState = .notDetermined
    var automation: PermissionState = .notDetermined

    func isGranted(_ kind: OSPermissionKind) -> Bool {
        switch kind {
        case .accessibility:
            accessibility
        case .screenRecording:
            screenRecording
        case .pasteboardRead:
            pasteboard == .granted
        case .calendars:
            calendars == .granted
        case .automation:
            automation == .granted
        case .folderBookmark:
            false
        }
    }

    func state(for kind: OSPermissionKind) -> PermissionState {
        switch kind {
        case .accessibility:
            accessibility ? .granted : .notDetermined
        case .screenRecording:
            screenRecording ? .granted : .notDetermined
        case .pasteboardRead:
            pasteboard
        case .calendars:
            calendars
        case .automation:
            automation
        case .folderBookmark:
            .notDetermined
        }
    }

    func newlyGranted(comparedTo previous: LivePermissionSnapshot) -> Set<OSPermissionKind> {
        var result: Set<OSPermissionKind> = []
        for kind in [OSPermissionKind.accessibility, .screenRecording, .pasteboardRead, .calendars, .automation] {
            if isGranted(kind) && !previous.isGranted(kind) {
                result.insert(kind)
            }
        }
        return result
    }

    static func canonicalOrder(_ entries: [OSPermissionAuditEntry]) -> [OSPermissionAuditEntry] {
        let rank: [OSPermissionKind: Int] = [
            .accessibility: 0,
            .screenRecording: 1,
            .pasteboardRead: 2,
            .calendars: 3,
            .automation: 4,
            .folderBookmark: 5
        ]
        return entries.sorted { lhs, rhs in
            (rank[lhs.permission] ?? 99) < (rank[rhs.permission] ?? 99)
        }
    }

    /// Only Accessibility and Screen Recording panes in macOS System Settings expose an app list
    /// that accepts `.app` drag-and-drop. All other permissions are granted via native OS prompts.
    static func supportsDragToSystemSettings(_ kind: OSPermissionKind) -> Bool {
        switch kind {
        case .accessibility, .screenRecording:
            true
        case .pasteboardRead, .calendars, .automation, .folderBookmark:
            false
        }
    }

    /// Shows the top draggable App icon card only while a drag-supported permission is ungranted
    /// or explicitly focused, avoiding misleading drag cues for prompt-only permissions.
    func shouldShowDragHeroCard(focusedPermission: OSPermissionKind?) -> Bool {
        if let focusedPermission, Self.supportsDragToSystemSettings(focusedPermission) {
            return true
        }
        return !accessibility || !screenRecording
    }
}

@MainActor
@Observable
final class PermissionCenterModel {
    var isPresented: Bool = false
    var isMonitoring: Bool = false
    var focusedPermission: OSPermissionKind?
    var snapshot: LivePermissionSnapshot = LivePermissionSnapshot()
    var hasLoadedInitialSnapshot: Bool = false
    var isDraggingAppIcon: Bool = false
    @ObservationIgnored var isRefreshingSnapshot: Bool = false
    @ObservationIgnored var needsFollowUpRefresh: Bool = false
}

// MARK: - Floating Utility Panel

@MainActor
final class PermissionCenterPanel: NSPanel {
    init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        canHide = false
        becomesKeyOnlyIfNeeded = true
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        isMovable = true
        isMovableByWindowBackground = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func performClose(_ sender: Any?) {
        if delegate?.windowShouldClose?(self) ?? true {
            orderOut(nil)
        }
    }
}

/// Delivers the very first mouse-down into controls and drag sources inside the non-activating
/// floating panel without activating WeavePivot or letting AppKit hijack drags as window moves.
@MainActor
final class PermissionCenterFirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Non-activating AppKit drag handle for repositioning the floating Permission Center without
/// invoking SwiftUI's `WindowDragGesture().allowsWindowActivationEvents()` (which activates
/// WeavePivot and steals key focus from macOS System Settings).
private struct PermissionCenterDragHandleView: NSViewRepresentable {
    func makeNSView(context: Context) -> PermissionCenterDragHandleNSView {
        PermissionCenterDragHandleNSView()
    }

    func updateNSView(_ nsView: PermissionCenterDragHandleNSView, context: Context) {}
}

@MainActor
final class PermissionCenterDragHandleNSView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

// MARK: - Window Controller

@MainActor
final class PermissionCenterWindowController: NSObject, NSWindowDelegate {
    private weak var controller: ApplicationController?
    let model = PermissionCenterModel()
    private(set) var panel: PermissionCenterPanel?

    init(controller: ApplicationController) {
        self.controller = controller
        super.init()
    }

    isolated deinit {
        model.isMonitoring = false
        model.isPresented = false
        if let existing = panel {
            panel = nil
            existing.delegate = nil
            existing.contentViewController = nil
            existing.contentView = nil
            existing.orderOut(nil)
        }
    }

    static func resolveFloatingFrame(
        on visibleArea: CGRect?,
        size: CGSize = CGSize(width: 440, height: 520)
    ) -> CGRect {
        guard let area = visibleArea, area.width > 0, area.height > 0 else {
            return CGRect(origin: CGPoint(x: 160, y: 160), size: size)
        }
        let clampedWidth = min(size.width, max(360, area.width - 48))
        let clampedHeight = min(size.height, max(380, area.height - 64))
        let originX = max(area.minX + 24, area.maxX - clampedWidth - 36)
        let originY = area.midY - clampedHeight / 2
        return CGRect(x: originX, y: originY, width: clampedWidth, height: clampedHeight)
    }

    func present(
        focusing permission: OSPermissionKind? = nil,
        openSystemSettings: Bool = false,
        source: WindowLaunchSource? = nil
    ) {
        guard let controller else { return }
        controller.cancelPendingForegroundYield()
        model.focusedPermission = permission
        model.isPresented = true

        if controller.automated {
            return
        }

        let targetFrame = Self.resolveFloatingFrame(on: activeVisibleScreenFrame())
        let wasIdleVisible = panel.map {
            $0.isVisible && !controller.windowPortalCoordinator.isFlightActive(for: $0)
        } ?? false
        if panel == nil {
            let newPanel = PermissionCenterPanel(contentRect: targetFrame)
            let hostingView = PermissionCenterFirstMouseHostingView(
                rootView: PermissionCenterView(
                    controller: controller,
                    model: model,
                    onGrant: { [weak self] kind in
                        self?.grant(kind)
                    },
                    onClose: { [weak self] in
                        self?.dismiss()
                    }
                )
            )
            hostingView.frame = CGRect(origin: .zero, size: targetFrame.size)
            newPanel.contentViewController = JadePortalViewStageController(hostedView: hostingView)
            newPanel.setFrame(targetFrame, display: false)
            newPanel.invalidateShadow()
            newPanel.delegate = self
            panel = newPanel
        } else if let existing = panel, !existing.isVisible,
                  !controller.windowPortalCoordinator.isFlightActive(for: existing) {
            existing.setFrame(targetFrame, display: false)
            existing.invalidateShadow()
        }

        model.isMonitoring = true
        if let activePanel = panel {
            activePanel.title = controller.text("settings.permissionCenter.title")
            if wasIdleVisible {
                activePanel.orderFrontRegardless()
            } else {
                let launchSource = source ?? controller.makePermissionCenterLaunchSource()
                let reduceMotion = controller.suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                controller.windowPortalCoordinator.present(
                    window: activePanel,
                    source: launchSource,
                    activate: false,
                    rhythm: controller.currentUserSettings.appearance.motionRhythm,
                    reduceMotion: reduceMotion
                ) { [weak activePanel] in
                    activePanel?.invalidateShadow()
                }
            }
        }
        if openSystemSettings, let permission {
            grant(permission)
        }
    }

    func grant(_ permission: OSPermissionKind) {
        guard let controller else { return }
        model.focusedPermission = permission
        if !controller.automated {
            panel?.orderFrontRegardless()
        }
        controller.triggerPermissionGrantFlow(for: permission)
    }

    func dismiss(immediate: Bool = false) {
        let closingPanel = panel
        let wasVisible = closingPanel?.isVisible == true
        model.isMonitoring = false
        model.isPresented = false
        model.focusedPermission = nil

        guard let closingPanel else { return }
        if immediate || controller?.automated != false || !wasVisible {
            controller?.windowPortalCoordinator.cancelImmediate(for: closingPanel, approveFinalClose: true)
            closingPanel.orderOut(nil)
            if wasVisible {
                controller?.scheduleForegroundYieldIfNoInteractiveWindowsRemain(excluding: closingPanel)
            }
            return
        }

        if let controller {
            let reduceMotion = controller.suppressesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let closeNow = controller.windowPortalCoordinator.interceptClose(
                window: closingPanel,
                rhythm: controller.currentUserSettings.appearance.motionRhythm,
                reduceMotion: reduceMotion
            ) { [weak self, weak closingPanel] in
                closingPanel?.orderOut(nil)
                self?.controller?.scheduleForegroundYieldIfNoInteractiveWindowsRemain(excluding: closingPanel)
            }
            if closeNow {
                closingPanel.orderOut(nil)
                controller.scheduleForegroundYieldIfNoInteractiveWindowsRemain(excluding: closingPanel)
            }
        } else {
            closingPanel.orderOut(nil)
        }
    }

    func shutDown() {
        dismiss(immediate: true)
        if let existing = panel {
            controller?.windowPortalCoordinator.forget(window: existing)
            panel = nil
            existing.delegate = nil
            existing.contentViewController = nil
            existing.contentView = nil
            existing.orderOut(nil)
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        dismiss()
        return false
    }

    private func activeVisibleScreenFrame() -> CGRect? {
        let mouse = NSEvent.mouseLocation
        if let hit = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            return hit.visibleFrame
        }
        return NSScreen.main?.visibleFrame ?? NSScreen.screens.first?.visibleFrame
    }
}

// MARK: - Draggable App Bundle Icon (AppKit NSDraggingSource)

private struct DraggableAppBundleIconView: NSViewRepresentable {
    let bundleURL: URL
    let accessibilityLabel: String
    let onDraggingChanged: (Bool) -> Void

    func makeNSView(context: Context) -> DraggableAppBundleNSView {
        let view = DraggableAppBundleNSView(bundleURL: bundleURL)
        view.onDraggingChanged = onDraggingChanged
        view.setAccessibilityLabel(accessibilityLabel)
        return view
    }

    func updateNSView(_ nsView: DraggableAppBundleNSView, context: Context) {
        nsView.bundleURL = bundleURL
        nsView.onDraggingChanged = onDraggingChanged
        nsView.setAccessibilityLabel(accessibilityLabel)
    }
}

@MainActor
final class DraggableAppBundleNSView: NSView, NSDraggingSource {
    var bundleURL: URL {
        didSet { needsDisplay = true }
    }
    var onDraggingChanged: ((Bool) -> Void)?

    private var mouseDownPoint: NSPoint?
    private var mouseDownEvent: NSEvent?
    private var didStartDrag = false

    init(bundleURL: URL) {
        self.bundleURL = bundleURL
        super.init(frame: NSRect(x: 0, y: 0, width: 68, height: 68))
        clipsToBounds = true
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let icon = resolvedIconImage()
        let inset = bounds.insetBy(dx: 6, dy: 6)
        icon.draw(in: inset, from: .zero, operation: .sourceOver, fraction: didStartDrag ? 0.65 : 1.0)
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        mouseDownEvent = event
        didStartDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag, let start = mouseDownPoint else { return }
        let current = convert(event.locationInWindow, from: nil)
        let dx = current.x - start.x
        let dy = current.y - start.y
        guard hypot(dx, dy) >= 2 else { return }

        let initiatingEvent = mouseDownEvent ?? event
        didStartDrag = true
        needsDisplay = true

        let item = Self.makeDraggingItem(
            for: bundleURL,
            icon: resolvedIconImage(),
            frame: bounds.insetBy(dx: 6, dy: 6)
        )
        let session = beginDraggingSession(with: [item], event: initiatingEvent, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        onDraggingChanged?(true)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownPoint = nil
        mouseDownEvent = nil
        didStartDrag = false
        needsDisplay = true
    }

    static func makeDraggingItem(for bundleURL: URL, icon: NSImage, frame: NSRect) -> NSDraggingItem {
        let item = NSDraggingItem(pasteboardWriter: bundleURL.standardizedFileURL as NSURL)
        item.setDraggingFrame(frame, contents: icon)
        return item
    }

    nonisolated static func dragOperationMask(for context: NSDraggingContext) -> NSDragOperation {
        switch context {
        case .outsideApplication:
            [.copy, .link, .generic]
        case .withinApplication:
            [.copy, .generic]
        @unknown default:
            [.copy, .link, .generic]
        }
    }

    nonisolated func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        Self.dragOperationMask(for: context)
    }

    nonisolated func ignoreModifierKeys(for session: NSDraggingSession) -> Bool {
        true
    }

    nonisolated func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        Task { @MainActor [weak self] in
            self?.mouseDownPoint = nil
            self?.mouseDownEvent = nil
            self?.didStartDrag = false
            self?.needsDisplay = true
            self?.onDraggingChanged?(false)
        }
    }

    private func resolvedIconImage() -> NSImage {
        if let appIcon = NSApp?.applicationIconImage {
            return appIcon
        }
        return NSWorkspace.shared.icon(forFile: bundleURL.path)
    }
}

// MARK: - Permission Center View

struct PermissionCenterView: View {
    let controller: ApplicationController
    let model: PermissionCenterModel
    let onGrant: (OSPermissionKind) -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var entries: [OSPermissionAuditEntry] {
        LivePermissionSnapshot.canonicalOrder(controller.resolvedPermissionAuditEntries())
    }

    private var liveBundleURL: URL {
        Bundle.main.bundleURL
    }

    private var allCoreGranted: Bool {
        let trackable = entries.filter { $0.permission != .folderBookmark }
        guard !trackable.isEmpty else { return true }
        return trackable.allSatisfy { model.snapshot.isGranted($0.permission) }
    }

    var body: some View {
        let appearanceState = controller.appearanceState
        let _ = appearanceState.language
        let accent = appearanceState.accentMaterial
        let appearance = appearanceState.appearancePreferences
        let resolvedScheme = appearanceState.resolvedColorScheme

        ZStack {
            JadeWallpaper()

            VStack(spacing: 12) {
                headerBar
                if model.snapshot.shouldShowDragHeroCard(focusedPermission: model.focusedPermission) {
                    dragHeroCard(accent: accent, scheme: resolvedScheme)
                }
                permissionsListCard(accent: accent, scheme: resolvedScheme)
                footerBar(accent: accent, scheme: resolvedScheme)
            }
            .padding(14)
        }
        .jadeSurface(.shell, radius: 21)
        .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
        .frame(minWidth: 400, idealWidth: 440, minHeight: 420, idealHeight: 520)
        .foregroundStyle(JadePalette.ink)
        .tint(accent.resolvedSpec(for: resolvedScheme).body)
        .environment(\.jadeAccentMaterial, accent)
        .environment(\.jadeAppearance, appearance)
        .environment(\.jadeTypography, JadeTypographyScale(preferences: appearance))
        .environment(\.jadeLanguage, appearanceState.language)
        .environment(\.colorScheme, resolvedScheme)
        .environment(\.jadeCursorActiveAlways, true)
        .environment(\.jadeTooltipActiveAlways, true)
        .fontDesign(appearance.fontStyle.swiftUIDesign)
        .task(id: model.isMonitoring) {
            guard model.isMonitoring else { return }
            await pollPermissionsWhileOpen()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard model.isMonitoring else { return }
            Task { @MainActor in
                await JadeTransitionActivity.shared.waitUntilTransitionsSettle()
                guard !Task.isCancelled, model.isMonitoring else { return }
                await refreshLiveSnapshot()
            }
        }
        .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.accessibility.api"))) { _ in
            guard model.isMonitoring else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))
                guard model.isMonitoring else { return }
                await refreshLiveSnapshot()
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            JadeIconButton(
                icon: .xmark,
                title: controller.text("component.window.close"),
                size: 26,
                standAlone: true
            ) {
                onClose()
            }
            .accessibilityIdentifier("permission-center-close")

            HStack(spacing: 8) {
                JadeIcon(name: .shield, size: 17, style: .relief, useSemanticMaterial: true)
                    .accessibilityHidden(true)

                Text(controller.text("settings.permissionCenter.title"))
                    .font(JadeTypography.panelTitle)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28)
            .overlay(PermissionCenterDragHandleView())
        }
        .frame(height: 30)
    }

    private func dragHeroCard(accent: JadeMaterial, scheme: ColorScheme) -> some View {
        let accentSpec = accent.resolvedSpec(for: scheme)
        return HStack(spacing: 14) {
            ZStack {
                DraggableAppBundleIconView(
                    bundleURL: liveBundleURL,
                    accessibilityLabel: controller.text("settings.permissionCenter.dragTitle"),
                    onDraggingChanged: { dragging in
                        model.isDraggingAppIcon = dragging
                    }
                )
                .frame(width: 68, height: 68)
            }
            .frame(width: 68, height: 68)
            .jadeSurface(.inset, radius: 15)
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(
                        model.isDraggingAppIcon ? accentSpec.body : JadePalette.divider.opacity(0.65),
                        lineWidth: model.isDraggingAppIcon ? 1.5 : 0.75
                    )
                    .allowsHitTesting(false)
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(controller.text("settings.permissionCenter.dragTitle"))
                        .font(JadeTypography.label)
                    JadeIcon(name: .arrowRight, size: 13, style: .duoJade, useSemanticMaterial: true)
                        .accessibilityHidden(true)
                }

                JadePill(
                    compactBundleDisplayPath(liveBundleURL),
                    icon: .folderOpen,
                    emphasis: .soft,
                    height: 26,
                    horizontalPadding: 9,
                    fontSize: 12
                ) {
                    NSWorkspace.shared.activateFileViewerSelecting([liveBundleURL])
                }
                .accessibilityLabel(controller.text("settings.permissionCenter.revealBundle"))
                .accessibilityIdentifier("permission-center-reveal-bundle")
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .jadeSurface(.card, radius: 16)
    }

    private func permissionsListCard(accent: JadeMaterial, scheme: ColorScheme) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        JadeDivider()
                            .padding(.vertical, 9)
                    }
                    permissionRow(entry, accent: accent, scheme: scheme)
                }
            }
            .padding(12)
        }
        .scrollIndicators(.hidden)
        .jadeSurface(.card, radius: 16)
    }

    private func permissionRow(
        _ entry: OSPermissionAuditEntry,
        accent: JadeMaterial,
        scheme: ColorScheme
    ) -> some View {
        let isGranted = model.snapshot.isGranted(entry.permission)
        let isFocused = model.focusedPermission == entry.permission && !isGranted
        let accentSpec = accent.resolvedSpec(for: scheme)
        let visibleRequesters = Array(entry.requesters.prefix(3))
        let overflowCount = max(0, entry.requesters.count - visibleRequesters.count)

        return HStack(alignment: .center, spacing: 10) {
            JadeIcon(name: permissionIcon(entry.permission), size: 20, style: .relief, useSemanticMaterial: true)
                .frame(width: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(controller.text(entry.permission.titleKey))
                    .font(JadeTypography.label)
                    .lineLimit(1)

                PermissionRequesterWrapLayout(horizontalSpacing: 5, verticalSpacing: 4) {
                    ForEach(visibleRequesters) { requester in
                        JadeTagPill(
                            title: controller.localizedPluginText(requester.displayNameKey, pluginID: requester.pluginID),
                            material: JadePluginTagPalette.material(forPluginID: requester.pluginID),
                            emphasis: .soft
                        )
                    }
                    if overflowCount > 0 {
                        JadeTagPill(
                            title: String(
                                format: controller.text("settings.permissionCenter.moreRequesters"),
                                overflowCount
                            ),
                            material: .celadonJade,
                            emphasis: .soft
                        )
                        .accessibilityIdentifier("permission-center-overflow-\(entry.permission.rawValue)")
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            if isGranted {
                JadeTagPill(
                    title: controller.text("settings.privacy.status.granted"),
                    icon: .checkCircle,
                    material: .imperialEmerald,
                    emphasis: .soft
                )
                .fixedSize()
                .layoutPriority(1)
                .accessibilityIdentifier("permission-center-granted-\(entry.permission.rawValue)")
            } else if entry.permission == .folderBookmark {
                HStack(spacing: 6) {
                    JadeTagPill(
                        title: controller.text("settings.privacy.status.onDemand"),
                        icon: .info,
                        material: .celadonJade,
                        emphasis: .soft
                    )
                    JadeIconButton(
                        icon: .arrowDiagonal,
                        title: controller.text("clipboard.access.openSettings"),
                        size: 26,
                        standAlone: true
                    ) {
                        onGrant(entry.permission)
                    }
                    .accessibilityIdentifier("permission-center-grant-\(entry.permission.rawValue)")
                }
                .fixedSize()
                .layoutPriority(1)
            } else {
                let usesDirectPrompt = !LivePermissionSnapshot.supportsDragToSystemSettings(entry.permission)
                    && model.snapshot.state(for: entry.permission) == .notDetermined
                JadePill(
                    controller.text(usesDirectPrompt
                        ? "settings.privacy.requestAccess"
                        : "settings.permissionCenter.grant"),
                    icon: usesDirectPrompt ? .shield : .arrowDiagonal,
                    emphasis: isFocused ? .prominent : .soft,
                    height: 30,
                    horizontalPadding: 11
                ) {
                    onGrant(entry.permission)
                }
                .fixedSize()
                .layoutPriority(1)
                .accessibilityIdentifier("permission-center-grant-\(entry.permission.rawValue)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isFocused ? accentSpec.body.opacity(0.08) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isFocused ? accentSpec.body.opacity(0.42) : Color.clear, lineWidth: 1)
        )
        .animation(reduceMotion ? nil : JadeMotion.micro, value: isGranted)
        .animation(reduceMotion ? nil : JadeMotion.micro, value: isFocused)
    }

    private func footerBar(accent: JadeMaterial, scheme: ColorScheme) -> some View {
        let dotColor = allCoreGranted
            ? JadeMaterial.imperialEmerald.resolvedSpec(for: scheme).body
            : accent.resolvedSpec(for: scheme).body

        return HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)

            Text(controller.text(
                allCoreGranted
                    ? "settings.permissionCenter.allGranted"
                    : "settings.permissionCenter.autoDetecting"
            ))
            .font(JadeTypography.caption)
            .foregroundStyle(JadePalette.secondaryInk)

            Spacer(minLength: 8)

            JadePill(
                controller.text("settings.permissionCenter.done"),
                emphasis: allCoreGranted ? .prominent : .soft,
                height: 30,
                horizontalPadding: 14
            ) {
                onClose()
            }
            .accessibilityIdentifier("permission-center-done")
        }
        .padding(.horizontal, 4)
    }

    private func pollPermissionsWhileOpen() async {
        await refreshLiveSnapshot()
        while !Task.isCancelled && model.isMonitoring {
            try? await Task.sleep(for: .milliseconds(750))
            guard !Task.isCancelled && model.isMonitoring else { break }
            await refreshLiveSnapshot()
        }
    }

    @MainActor
    private func refreshLiveSnapshot() async {
        guard model.isMonitoring else { return }
        if model.isRefreshingSnapshot {
            model.needsFollowUpRefresh = true
            return
        }

        model.isRefreshingSnapshot = true
        defer {
            model.isRefreshingSnapshot = false
            model.needsFollowUpRefresh = false
        }

        while !Task.isCancelled && model.isMonitoring {
            model.needsFollowUpRefresh = false
            let next = await controller.probeAllLivePermissionsAsync()
            guard !Task.isCancelled && model.isMonitoring else { return }

            let previous = model.snapshot
            let hadLoaded = model.hasLoadedInitialSnapshot
            model.snapshot = next
            model.hasLoadedInitialSnapshot = true

            if hadLoaded {
                let newlyGranted = next.newlyGranted(comparedTo: previous)
                if !newlyGranted.isEmpty {
                    if let focused = model.focusedPermission, newlyGranted.contains(focused) {
                        model.focusedPermission = nil
                    }
                    await controller.handleLivePermissionsGranted(newlyGranted)
                }
            }

            if !model.needsFollowUpRefresh {
                break
            }
        }
    }

    private func permissionIcon(_ permission: OSPermissionKind) -> JadeIconName {
        switch permission {
        case .pasteboardRead: .clipboard
        case .accessibility: .accessibility
        case .screenRecording: .capture
        case .folderBookmark: .folderOpen
        case .calendars: .calendar
        case .automation: .music
        }
    }

    private func compactBundleDisplayPath(_ url: URL) -> String {
        let parent = url.deletingLastPathComponent().lastPathComponent
        let name = url.lastPathComponent
        if parent.isEmpty || parent == "/" {
            return name
        }
        return "\(parent)/\(name)"
    }
}

private struct PermissionRequesterWrapLayout: Layout {
    var horizontalSpacing: CGFloat = 5
    var verticalSpacing: CGFloat = 4

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + horizontalSpacing + size.width > maxWidth {
                currentX = 0
                currentY += lineHeight + verticalSpacing
                lineHeight = 0
            }
            if currentX > 0 {
                currentX += horizontalSpacing
            }
            currentX += size.width
            lineHeight = max(lineHeight, size.height)
            totalWidth = max(totalWidth, currentX)
        }

        let totalHeight = subviews.isEmpty ? 0 : currentY + lineHeight
        let resolvedWidth = proposal.width ?? totalWidth
        return CGSize(width: resolvedWidth, height: totalHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + horizontalSpacing + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += lineHeight + verticalSpacing
                lineHeight = 0
            }
            if currentX > bounds.minX {
                currentX += horizontalSpacing
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                proposal: ProposedViewSize(size)
            )
            currentX += size.width
            lineHeight = max(lineHeight, size.height)
        }
    }
}
