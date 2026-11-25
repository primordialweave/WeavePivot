import AppKit
import SwiftUI

/// Borderless overlay window covering one display during interactive region selection (`CAP-01`).
final class CaptureSelectionWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(
        screen: NSScreen,
        badgeFormatter: @escaping (Int, Int) -> String,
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
    private let badgeFormatter: (Int, Int) -> String
    private let onComplete: @MainActor (CGRect) -> Void
    private let onCancel: @MainActor () -> Void

    private var dragOriginGlobal: CGPoint?
    private var currentGlobal: CGPoint?
    private var cursorRectTracking: NSTrackingArea?

    init(
        frame: CGRect,
        backingScaleFactor: CGFloat,
        badgeFormatter: @escaping (Int, Int) -> String,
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
        NSColor.black.withAlphaComponent(0.24).setFill()
        scrim.fill()

        guard let rect = localSelectionRect else { return }

        let border = NSBezierPath(rect: rect.insetBy(dx: 0.75, dy: 0.75))
        border.lineWidth = 1.5
        NSColor(srgbRed: 0.145, green: 0.565, blue: 0.431, alpha: 0.95).setStroke()
        border.stroke()

        let pixelW = max(1, Int((rect.width * backingScaleFactor).rounded()))
        let pixelH = max(1, Int((rect.height * backingScaleFactor).rounded()))
        let label = badgeFormatter(pixelW, pixelH)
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
        onCollectToDesk: @escaping @MainActor () -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        let contentSize = CGSize(width: 400, height: 304)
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
    let output: CaptureOutput
    let localize: (String) -> String
    let onCopy: @MainActor () -> Void
    let onSave: @MainActor () -> Void
    let onCollectToDesk: @MainActor () -> Void
    let onDismiss: @MainActor () -> Void

    private var previewImage: NSImage {
        NSImage(
            cgImage: output.cgImage,
            size: NSSize(width: output.region.pixelWidth, height: output.region.pixelHeight)
        )
    }

    var body: some View {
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

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WeaveColorToken.textSecondary.color)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(localize("component.action.cancel"))
            }

            Image(nsImage: previewImage)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 368, maxHeight: 196)
                .clipShape(RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.sm.value), style: .continuous)
                        .strokeBorder(WeaveColorToken.borderSoft.color, lineWidth: 1)
                )

            HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                JadeButton(
                    localize("capture.action.copy"),
                    systemIcon: .clipboardCopy,
                    variant: .secondary,
                    surfaceStyle: .glass,
                    action: onCopy
                )
                JadeButton(
                    localize("capture.action.save"),
                    systemIcon: .fileExport,
                    variant: .secondary,
                    surfaceStyle: .glass,
                    action: onSave
                )
                Spacer()
                JadeButton(
                    localize("capture.action.collect"),
                    systemIcon: .fileImport,
                    variant: .primary,
                    surfaceStyle: .glass,
                    action: onCollectToDesk
                )
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .frame(width: 400, height: 304)
        .weaveGlassSurface(
            in: RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.lg.value), style: .continuous),
            tinted: false,
            interactive: true
        )
    }
}

/// Recovery prompt panel using `PermissionExplainer` when Screen Recording permission is required.
final class CapturePermissionWindow: NSPanel {
    init(
        permissionState: PermissionState,
        localize: @escaping (String) -> String,
        onRequestPermission: @escaping @MainActor () -> Void,
        onOpenSystemSettings: @escaping @MainActor () -> Void,
        onRecheck: @escaping @MainActor () -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        let size = CGSize(width: 460, height: 250)
        super.init(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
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
}
