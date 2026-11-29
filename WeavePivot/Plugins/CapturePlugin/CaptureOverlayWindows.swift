import AppKit
import SwiftUI

/// Borderless overlay window covering one display during interactive region selection (`CAP-01`).
final class CaptureSelectionWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(
        screen: NSScreen,
        badgeFormatter: @escaping (Int, Int, Int, Int) -> String,
        onComplete: @escaping @MainActor (CGRect) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false

        let selectionView = CaptureSelectionView(
            frame: CGRect(origin: .zero, size: screen.frame.size),
            backingScaleFactor: max(1, screen.backingScaleFactor),
            badgeFormatter: badgeFormatter,
            onComplete: onComplete,
            onCancel: onCancel
        )
        contentView = selectionView
        setFrame(screen.frame, display: true)
    }
}

/// Interactive AppKit marquee view converting drags cleanly into global screen coordinates.
final class CaptureSelectionView: NSView {
    private let backingScaleFactor: CGFloat
    private let badgeFormatter: (Int, Int, Int, Int) -> String
    private let onComplete: @MainActor (CGRect) -> Void
    private let onCancel: @MainActor () -> Void

    private var dragOriginGlobal: CGPoint?
    private var currentGlobal: CGPoint?
    private var cursorRectTracking: NSTrackingArea?

    init(
        frame: CGRect,
        backingScaleFactor: CGFloat,
        badgeFormatter: @escaping (Int, Int, Int, Int) -> String,
        onComplete: @escaping @MainActor (CGRect) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.backingScaleFactor = backingScaleFactor
        self.badgeFormatter = badgeFormatter
        self.onComplete = onComplete
        self.onCancel = onCancel
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        discardCursorRects()
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let cursorRectTracking {
            removeTrackingArea(cursorRectTracking)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        cursorRectTracking = area
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel()
            return
        }
        let bounds = window?.screen?.frame ?? .zero
        guard bounds != .zero else {
            super.keyDown(with: event)
            return
        }

        let arrowKeyCodes: Set<UInt16> = [123, 124, 125, 126]
        if dragOriginGlobal == nil || currentGlobal == nil {
            if arrowKeyCodes.contains(event.keyCode) {
                let defaultWidth = min(320, bounds.width * 0.6)
                let defaultHeight = min(200, bounds.height * 0.6)
                let initialRect = CGRect(
                    x: (bounds.midX - defaultWidth / 2).rounded(),
                    y: (bounds.midY - defaultHeight / 2).rounded(),
                    width: defaultWidth,
                    height: defaultHeight
                )
                dragOriginGlobal = initialRect.origin
                currentGlobal = CGPoint(x: initialRect.maxX, y: initialRect.maxY)
                needsDisplay = true
                return
            }
            super.keyDown(with: event)
            return
        }

        guard let origin = dragOriginGlobal, let current = currentGlobal else {
            super.keyDown(with: event)
            return
        }
        let step: CGFloat = event.modifierFlags.contains(.option) ? 1 : 10
        let resizeMode = event.modifierFlags.contains(.shift)
        let currentRect = CaptureSelectionGeometry.normalizedRect(from: origin, to: current)

        switch event.keyCode {
        case 123: // Left arrow
            let updated = resizeMode
                ? CaptureSelectionGeometry.resized(rect: currentRect, dw: -step, dh: 0, within: bounds)
                : CaptureSelectionGeometry.nudged(rect: currentRect, dx: -step, dy: 0, within: bounds)
            dragOriginGlobal = updated.origin
            currentGlobal = CGPoint(x: updated.maxX, y: updated.maxY)
            needsDisplay = true
            return
        case 124: // Right arrow
            let updated = resizeMode
                ? CaptureSelectionGeometry.resized(rect: currentRect, dw: step, dh: 0, within: bounds)
                : CaptureSelectionGeometry.nudged(rect: currentRect, dx: step, dy: 0, within: bounds)
            dragOriginGlobal = updated.origin
            currentGlobal = CGPoint(x: updated.maxX, y: updated.maxY)
            needsDisplay = true
            return
        case 125: // Down arrow (AppKit screen Y decreases downward)
            let updated = resizeMode
                ? CaptureSelectionGeometry.resized(rect: currentRect, dw: 0, dh: -step, within: bounds)
                : CaptureSelectionGeometry.nudged(rect: currentRect, dx: 0, dy: -step, within: bounds)
            dragOriginGlobal = updated.origin
            currentGlobal = CGPoint(x: updated.maxX, y: updated.maxY)
            needsDisplay = true
            return
        case 126: // Up arrow (AppKit screen Y increases upward)
            let updated = resizeMode
                ? CaptureSelectionGeometry.resized(rect: currentRect, dw: 0, dh: step, within: bounds)
                : CaptureSelectionGeometry.nudged(rect: currentRect, dx: 0, dy: step, within: bounds)
            dragOriginGlobal = updated.origin
            currentGlobal = CGPoint(x: updated.maxX, y: updated.maxY)
            needsDisplay = true
            return
        case 36, 76: // Return / Enter confirms active marquee
            if currentRect.width >= CaptureSelectionGeometry.minimumSelectionPoints,
               currentRect.height >= CaptureSelectionGeometry.minimumSelectionPoints {
                dragOriginGlobal = nil
                currentGlobal = nil
                needsDisplay = true
                onComplete(currentRect)
                return
            }
        default:
            break
        }
        super.keyDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel()
    }

    override func mouseDown(with event: NSEvent) {
        guard let screenPoint = globalPoint(for: event) else { return }
        dragOriginGlobal = screenPoint
        currentGlobal = screenPoint
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragOriginGlobal != nil, let screenPoint = globalPoint(for: event) else { return }
        currentGlobal = screenPoint
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let origin = dragOriginGlobal else {
            onCancel()
            return
        }
        let endPoint = globalPoint(for: event) ?? currentGlobal ?? origin
        dragOriginGlobal = nil
        currentGlobal = nil
        needsDisplay = true

        let rect = CaptureSelectionGeometry.normalizedRect(from: origin, to: endPoint)
        if rect.width >= CaptureSelectionGeometry.minimumSelectionPoints,
           rect.height >= CaptureSelectionGeometry.minimumSelectionPoints {
            onComplete(rect)
        } else {
            onCancel()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let scrim = NSBezierPath(rect: bounds)
        var localSelectionRect: CGRect?
        if let origin = dragOriginGlobal, let current = currentGlobal, let window {
            let globalRect = CaptureSelectionGeometry.normalizedRect(from: origin, to: current)
            let windowRect = window.convertFromScreen(globalRect)
            let converted = convert(windowRect, from: nil).intersection(bounds)
            if !converted.isNull, converted.width >= 1, converted.height >= 1 {
                localSelectionRect = converted
                scrim.appendRect(converted)
            }
        }

        scrim.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.46).setFill()
        scrim.fill()

        guard let rect = localSelectionRect else { return }

        let jadeStrokeColor = NSColor(srgbRed: 0.404, green: 0.816, blue: 0.694, alpha: 1.0)
        let border = NSBezierPath(rect: rect.insetBy(dx: 1.0, dy: 1.0))
        border.lineWidth = 2.0
        jadeStrokeColor.setStroke()
        border.stroke()

        let handlePositions = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.midX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.midY),
            CGPoint(x: rect.maxX, y: rect.midY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.midX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY)
        ]
        for center in handlePositions {
            let handleRect = CGRect(x: center.x - 3.5, y: center.y - 3.5, width: 7, height: 7)
            let handlePath = NSBezierPath(ovalIn: handleRect)
            NSColor.white.setFill()
            handlePath.fill()
            handlePath.lineWidth = 1.5
            jadeStrokeColor.setStroke()
            handlePath.stroke()
        }

        let pointW = max(1, Int(rect.width.rounded()))
        let pointH = max(1, Int(rect.height.rounded()))
        let pixelW = max(1, Int((rect.width * backingScaleFactor).rounded()))
        let pixelH = max(1, Int((rect.height * backingScaleFactor).rounded()))
        let label = badgeFormatter(pointW, pointH, pixelW, pixelH)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let textSize = (label as NSString).size(withAttributes: attrs)
        let pillWidth = textSize.width + 16
        let pillHeight = textSize.height + 8
        let pillX = min(max(8, rect.maxX - pillWidth), max(8, bounds.width - pillWidth - 8))
        let pillY = rect.minY - pillHeight - 8 >= 8 ? rect.minY - pillHeight - 8 : min(bounds.height - pillHeight - 8, rect.maxY + 8)
        let pillRect = CGRect(x: pillX, y: pillY, width: pillWidth, height: pillHeight)
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillHeight / 2, yRadius: pillHeight / 2)
        NSColor(srgbRed: 0.04, green: 0.09, blue: 0.08, alpha: 0.88).setFill()
        pillPath.fill()
        (label as NSString).draw(
            at: CGPoint(x: pillRect.minX + 8, y: pillRect.minY + 4),
            withAttributes: attrs
        )
    }

    private func globalPoint(for event: NSEvent) -> CGPoint? {
        guard let window else { return nil }
        return window.convertPoint(toScreen: event.locationInWindow)
    }
}

/// Floating Liquid Glass capture preview bar with explicit Copy, Save, and Collect-to-Desk actions.
final class CapturePreviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(
        output: CaptureOutput,
        localize: @escaping (String) -> String,
        onCopy: @escaping @MainActor () -> Void,
        onSave: @escaping @MainActor () -> Void,
        onAnnotate: @escaping @MainActor () -> Void,
        onExtractText: @escaping @MainActor () -> Void,
        onPin: @escaping @MainActor () -> Void,
        onCollectToDesk: @escaping @MainActor () -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        let contentSize = CGSize(width: 540, height: 324)
        super.init(
            contentRect: CGRect(origin: .zero, size: contentSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false

        let hostingView = NSHostingView(
            rootView: CapturePreviewCardView(
                output: output,
                localize: localize,
                onCopy: onCopy,
                onSave: onSave,
                onAnnotate: onAnnotate,
                onExtractText: onExtractText,
                onPin: onPin,
                onCollectToDesk: onCollectToDesk,
                onDismiss: onDismiss
            )
        )
        hostingView.frame = CGRect(origin: .zero, size: contentSize)
        contentView = hostingView
        setContentSize(contentSize)

        let targetFrame = Self.preferredFrame(for: output.region, size: contentSize)
        setFrame(targetFrame, display: true)
    }

    private static func preferredFrame(for region: CaptureRegion, size: CGSize) -> CGRect {
        let targetScreen = NSScreen.screens.first {
            let num = ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            return num == region.displayID
        } ?? NSScreen.main ?? NSScreen.screens.first

        let visible = targetScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let originX = visible.midX - size.width / 2
        let originY = visible.minY + 48
        return CGRect(x: originX, y: originY, width: size.width, height: size.height)
    }
}

private struct CapturePreviewCardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    let output: CaptureOutput
    let localize: (String) -> String
    let onCopy: @MainActor () -> Void
    let onSave: @MainActor () -> Void
    let onAnnotate: @MainActor () -> Void
    let onExtractText: @MainActor () -> Void
    let onPin: @MainActor () -> Void
    let onCollectToDesk: @MainActor () -> Void
    let onDismiss: @MainActor () -> Void

    private var previewImage: NSImage {
        NSImage(
            cgImage: output.cgImage,
            size: NSSize(width: output.region.pixelWidth, height: output.region.pixelHeight)
        )
    }

    var body: some View {
        let imageOutline = colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.10)
        VStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            HStack {
                HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    WeaveIcons.system(.captureRegion)
                        .foregroundStyle(WeaveColorToken.jadeDeep.color)
                    Text("\(output.region.pixelWidth) × \(output.region.pixelHeight) px")
                        .font(WeaveTypography.compactLabel.monospacedDigitFont)
                        .foregroundStyle(WeaveColorToken.textPrimary.color)
                }

                Spacer()

                JadeIconButton(
                    icon: .xmark,
                    title: localize("component.action.cancel"),
                    size: 26,
                    standAlone: false,
                    action: onDismiss
                )
                .keyboardShortcut(.cancelAction)
            }

            Image(nsImage: previewImage)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 508, maxHeight: 212)
                .clipShape(RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
                        .inset(by: 0.5)
                        .strokeBorder(imageOutline, lineWidth: 1)
                )

            WeaveGlassGroup(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    JadeButton(
                        localize("capture.action.copy"),
                        systemIcon: .clipboardCopy,
                        shortcutHint: "⌘C",
                        variant: .secondary,
                        surfaceStyle: .glass,
                        action: onCopy
                    )
                    .keyboardShortcut("c", modifiers: .command)
                    JadeButton(
                        localize("capture.action.save"),
                        systemIcon: .fileExport,
                        shortcutHint: "⌘S",
                        variant: .secondary,
                        surfaceStyle: .glass,
                        action: onSave
                    )
                    .keyboardShortcut("s", modifiers: .command)
                    JadeButton(
                        localize("capture.action.annotate"),
                        systemIcon: .captureAnnotate,
                        variant: .secondary,
                        surfaceStyle: .glass,
                        action: onAnnotate
                    )
                    JadeButton(
                        localize("capture.action.ocr"),
                        systemIcon: .captureExtractText,
                        variant: .secondary,
                        surfaceStyle: .glass,
                        action: onExtractText
                    )
                    JadeButton(
                        localize("capture.action.pin"),
                        systemIcon: .clipboardPin,
                        variant: .secondary,
                        surfaceStyle: .glass,
                        action: onPin
                    )
                    Spacer()
                    JadeButton(
                        localize("capture.action.collect"),
                        systemIcon: .fileImport,
                        shortcutHint: "⏎",
                        variant: .primary,
                        surfaceStyle: .glass,
                        action: onCollectToDesk
                    )
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .frame(width: 540, height: 324)
        .weaveGlassSurface(
            in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.lg.value), style: .continuous),
            tinted: false,
            interactive: true
        )
        .scaleEffect(appeared ? 1.0 : 0.96)
        .opacity(appeared ? 1.0 : 0.0)
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.easeOut(duration: 0.18)) {
                    appeared = true
                }
            }
        }
    }
}

/// Recovery prompt panel using `PermissionExplainer` when Screen Recording permission is required.
final class CapturePermissionWindow: NSPanel, NSWindowDelegate {
    private let onDismissHandler: @MainActor () -> Void
    private var dismissedExplicitly = false

    init(
        permissionState: PermissionState,
        localize: @escaping (String) -> String,
        onRequestPermission: @escaping @MainActor () -> Void,
        onOpenSystemSettings: @escaping @MainActor () -> Void,
        onRecheck: @escaping @MainActor () -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.onDismissHandler = onDismiss
        let size = CGSize(width: 460, height: 250)
        super.init(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        delegate = self
        title = localize("capture.permission.title")
        isFloatingPanel = true
        level = .floating
        isReleasedWhenClosed = false
        center()

        let statusKey: String
        switch permissionState {
        case .granted:
            statusKey = "capture.permission.status.granted"
        case .notDetermined:
            statusKey = "capture.permission.status.notDetermined"
        case .denied, .revoked:
            statusKey = "capture.permission.status.denied"
        }

        let model = PermissionExplainerModel(
            permissionTitle: localize("capture.permission.title"),
            purposeText: localize("capture.permission.purpose"),
            dataScopeText: localize("capture.permission.dataScope"),
            state: permissionState
        )

        contentView = NSHostingView(
            rootView: VStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                PermissionExplainer(
                    model: model,
                    statusText: localize(statusKey),
                    requestTitle: localize("component.permission.request"),
                    openSettingsTitle: localize("component.permission.openSettings"),
                    recheckTitle: localize("component.permission.recheck"),
                    onRequestPermission: onRequestPermission,
                    onOpenSystemSettings: onOpenSystemSettings,
                    onRecheck: onRecheck
                )
                HStack {
                    Spacer()
                    JadeButton(localize("component.action.cancel"), variant: .quiet, action: onDismiss)
                }
            }
            .padding(CGFloat(WeaveSpacing.md.rawValue))
            .frame(width: size.width)
        )
    }

    func suppressDismissOnClose() {
        dismissedExplicitly = true
    }

    func windowWillClose(_ notification: Notification) {
        guard !dismissedExplicitly else { return }
        dismissedExplicitly = true
        onDismissHandler()
    }
}
