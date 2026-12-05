import AppKit
import Observation
import QuickLookUI
import SwiftUI

/// Offscreen 1×1 invisible non-activating panel used as a key-window sink so visible non-activating
/// panels (`WeaveWeftPanel` / `IslandPanel`) can cleanly relinquish `NSApp.keyWindow` without ever
/// calling `orderOut(nil); orderFrontRegardless()` (which flashes the visible window and tears down
/// AppKit tracking areas) and without calling `resignKey()` directly.
@MainActor
final class NonActivatingKeyReleaseSink {
    static let shared = NonActivatingKeyReleaseSink()

    private final class SinkPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
            frameRect
        }
    }

    private var isReleasing = false

    private lazy var sink: SinkPanel = {
        let panel = SinkPanel(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 1, height: 1),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.alphaValue = 0
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        return panel
    }()

    private init() {}

    func releaseKey(from panel: NSPanel) {
        guard !isReleasing, panel.isKeyWindow else { return }
        isReleasing = true
        defer { isReleasing = false }
        if NSApp.isActive,
           let mainWindow = NSApp.mainWindow,
           mainWindow !== panel,
           mainWindow.isVisible,
           mainWindow.isOnActiveSpace,
           !mainWindow.isMiniaturized,
           mainWindow.canBecomeKey {
            mainWindow.makeKey()
            return
        }
        // Transfer key momentarily to an offscreen 1×1 invisible non-activating panel and immediately
        // order it out: AppKit resets `NSApp.keyWindow = nil` cleanly while `panel` stays continuously
        // ordered on screen with zero visual flicker and zero tracking-area teardown.
        sink.orderFrontRegardless()
        sink.makeKey()
        sink.orderOut(nil)
    }
}

/// Transparent full-width top-edge panel hosting the Golden Weft (`金纬`, `ADR-021`, `CLP-13`..`CLP-16`).
/// Non-activating panel that receives key events only while the host requests keyboard ownership.
@MainActor
final class WeaveWeftPanel: NSPanel {
    var holdsKey = false
    var onScroll: ((NSEvent) -> Void)?
    var onKeyEvent: ((NSEvent) -> Bool)?
    var onRightClick: ((NSEvent) -> Bool)?
    var onEscape: (() -> Void)?
    var onKeyFocusLost: (() -> Void)?

    override var canBecomeKey: Bool { holdsKey }
    override var canBecomeMain: Bool { false }

    init(contentView: NSView) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
        self.contentView = contentView
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, let onScroll {
            onScroll(event)
            return
        }
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            if onRightClick?(event) == true {
                return
            }
        }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        if routeKeyEvent(event) { return }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        guard shouldRouteKeyEvent(in: self, characters: nil, modifiers: []) else { return }
        onEscape?()
    }

    func routeKeyEvent(_ event: NSEvent) -> Bool {
        guard shouldRouteKeyEvent(
            in: event.window,
            characters: event.charactersIgnoringModifiers,
            modifiers: event.modifierFlags
        ) else { return false }
        return onKeyEvent?(event) == true
    }

    func shouldRouteKeyEvent(in window: NSWindow?, characters: String?, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard window === self else { return false }
        if let textView = firstResponder as? NSTextView {
            if textView.hasMarkedText() { return false }
            if modifiers.contains(.command), let character = characters?.lowercased(),
               character == "z" || character == "c" {
                return false
            }
        }
        return true
    }

    override func resignKey() {
        super.resignKey()
        if holdsKey {
            onKeyFocusLost?()
        }
    }

    func releaseKeyboard() {
        holdsKey = false
        if isKeyWindow {
            NonActivatingKeyReleaseSink.shared.releaseKey(from: self)
        }
    }

    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated {
            holdsKey || isVisible
        }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let sharedPanel = QLPreviewPanel.shared() else { return }
            (ClipboardQuickLookController.activeController ?? .shared).beginControl(for: sharedPanel)
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let sharedPanel = QLPreviewPanel.shared() else { return }
            (ClipboardQuickLookController.activeController ?? .shared).endControl(for: sharedPanel)
        }
    }
}

/// First-mouse hosting view so single/right clicks on Golden Weft cards work immediately without activating the app.
@MainActor
final class WeaveWeftFirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Drop-accepting root NSView hosting `WeaveWeftView` so Finder files can be dropped onto the Golden Weft (`CLP-15`).
@MainActor
final class WeaveWeftDropHostView: NSView {
    private let hostingView: WeaveWeftFirstMouseHostingView<AnyView>
    var onFilesDropped: (([URL]) -> Void)?
    var onDragHoverChanged: ((Bool) -> Void)?

    init(rootView: AnyView) {
        self.hostingView = WeaveWeftFirstMouseHostingView(rootView: rootView)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        hostingView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        registerForDraggedTypes([.fileURL])
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil,
              sender.draggingPasteboard.types?.contains(.fileURL) == true else {
            return []
        }
        onDragHoverChanged?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil,
              sender.draggingPasteboard.types?.contains(.fileURL) == true else {
            return []
        }
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onDragHoverChanged?(false)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        onDragHoverChanged?(false)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        sender.draggingSource == nil
            && sender.draggingPasteboard.types?.contains(.fileURL) == true
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        defer { onDragHoverChanged?(false) }
        guard sender.draggingSource == nil else { return false }
        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty else {
            return false
        }
        onFilesDropped?(urls)
        return true
    }
}

/// Optional centered hover-zoom floating preview panel (`CLP-15`).
@MainActor
final class WeaveWeftZoomPanel: NSPanel {
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Stage coordinator for WeavePivot's Golden Weft (`金纬`, `ADR-021`, `CLP-13`..`CLP-17`).
/// Strictly decoupled from feature plugins through callback injection wired in `ApplicationController`.

struct WeaveWeftZoomPreviewView: View {
    let asset: WeaveAsset
    @Bindable var host: WeaveWeftHost
    let accentMaterial: JadeMaterial

    var body: some View {
        let _ = host.thumbnailRevision
        let thumbnail = host.thumbnailProvider?(asset.id)
        let isVideo = JadeIconName.forAsset(asset) == .video

        VStack(alignment: .leading, spacing: 8) {
            if asset.isMultiFileBundle {
                let paths = asset.allExternalFilePaths
                let gridPaths = Array(paths.prefix(4))
                let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(Array(gridPaths.enumerated()), id: \.offset) { _, path in
                        let tileThumb = host.filePathThumbnailProvider?(path)
                            ?? (path == paths.first ? thumbnail : nil)
                        let tileVideo = WeftSlipcasePreviewTileView.isVideoPath(path)
                        let tileImage = WeftSlipcasePreviewTileView.isImagePath(path)
                        VStack(spacing: 4) {
                            ZStack {
                                if let tileThumb {
                                    Color.clear
                                        .overlay(alignment: (!tileVideo && !tileImage) ? .top : .center) {
                                            Image(nsImage: tileThumb)
                                                .resizable()
                                                .interpolation(.high)
                                                .scaledToFill()
                                        }
                                        .clipped()
                                        .overlay {
                                            if tileVideo {
                                                JadeVideoPlayBadge(diameter: 24)
                                            }
                                        }
                                } else {
                                    Image(nsImage: JadeFileIconCache.shared.icon(forFilePath: path))
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 44, height: 44)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .jadeSurface(.inset, radius: 9)

                            Text(URL(fileURLWithPath: path).lastPathComponent)
                                .font(JadeTypography.micro)
                                .foregroundStyle(JadePalette.secondaryInk)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else if let thumbnail {
                ZStack {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if isVideo {
                        JadeVideoPlayBadge(diameter: 44)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .jadeSurface(.inset, radius: 12)
            } else {
                Text(asset.preferredDisplayTitle)
                    .font(JadeTypography.cardTitleProminent)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                ScrollView {
                    Text(asset.readableText ?? asset.defaultSearchableText)
                        .font(JadeTypography.code)
                        .foregroundStyle(JadePalette.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .jadeSurface(.inset, radius: 12)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .jadeSurface(.card, radius: 18, selected: true)
        .environment(\.jadeAccentMaterial, accentMaterial)
        .environment(\.jadeAppearance, JadeAppearanceRuntime.shared.preferences)
        .environment(\.colorScheme, JadeAppearanceRuntime.shared.resolvedColorScheme)
        .fontDesign(JadeAppearanceRuntime.shared.preferences.fontStyle.swiftUIDesign)
        .onAppear {
            if ThumbnailService.supportsThumbnail(for: asset) {
                host.requestThumbnail?(asset)
            }
        }
    }
}
