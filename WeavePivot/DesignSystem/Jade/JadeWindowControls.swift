import AppKit
import Combine
import SwiftUI

@MainActor
public extension NSWindow {
    /// Gives the hosted content ownership of the titlebar and keeps native window behavior.
    func applyJadeTitlebar() {
        styleMask.insert(.fullSizeContentView)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        hideStandardWindowControls()
    }

    fileprivate func hideStandardWindowControls() {
        for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            let button = standardWindowButton(type)
            button?.isHidden = true
            button?.setAccessibilityElement(false)
        }
    }
}

/// Shared visible window chrome for the app's resizable workspaces.
public struct JadeWindowControls: View {
    private weak var window: NSWindow?
    private let compact: Bool
    private let localize: (String) -> String
    @State private var isFullScreen: Bool

    public init(window: NSWindow, compact: Bool = false, localize: @escaping (String) -> String) {
        self.window = window
        self.compact = compact
        self.localize = localize
        _isFullScreen = State(initialValue: window.styleMask.contains(.fullScreen))
    }

    public var body: some View {
        JadeIconGroup {
            JadeIconButton(
                icon: .xmark,
                title: localize("component.window.close"),
                size: buttonSize,
                standAlone: false,
                shortcut: "⌘W"
            ) {
                window?.performClose(nil)
            }
            .keyboardShortcut("w", modifiers: .command)
            .accessibilityIdentifier("jade-window-close")
            .disabled(window?.styleMask.contains(.closable) != true)

            JadeIconButton(
                icon: .minus,
                title: localize("component.window.minimize"),
                size: buttonSize,
                standAlone: false,
                shortcut: "⌘M"
            ) {
                guard let window, window.attachedSheet == nil else { return }
                window.miniaturize(nil)
            }
            .keyboardShortcut("m", modifiers: .command)
            .accessibilityIdentifier("jade-window-minimize")
            .disabled(isFullScreen || window?.styleMask.contains(.miniaturizable) != true)

            JadeIconButton(
                icon: .expand,
                title: localize(isFullScreen ? "component.window.exitFullScreen" : "component.window.enterFullScreen"),
                selected: isFullScreen,
                size: buttonSize,
                standAlone: false,
                shortcut: "⌃⌘F"
            ) {
                let flags = NSApp?.currentEvent?.modifierFlags ?? []
                if flags.contains(.option), !isFullScreen {
                    zoom()
                } else if let window, window.attachedSheet == nil {
                    window.toggleFullScreen(nil)
                }
            }
            .keyboardShortcut("f", modifiers: [.command, .control])
            .accessibilityIdentifier("jade-window-full-screen")
            .accessibilityAction(named: Text(localize("component.window.zoom")), zoom)
            .jadeContextMenu {
                if !isFullScreen {
                    JadeMenuEntry.item(localize("component.window.zoom"), icon: .expand, action: zoom)
                }
            }
            .disabled(!isFullScreen && window?.styleMask.contains(.resizable) != true)
        }
        .fixedSize()
        .allowsWindowActivationEvents()
        .accessibilityElement(children: .contain)
        .onAppear(perform: synchronize)
        .onReceive(windowChanges) { notification in
            guard let sender = notification.object as? NSWindow, sender === window else { return }
            synchronize()
        }
    }

    private var buttonSize: CGFloat { compact ? 20 : 24 }

    private var windowChanges: Publishers.MergeMany<NotificationCenter.Publisher> {
        Publishers.MergeMany([
            NSWindow.didBecomeKeyNotification,
            NSWindow.willEnterFullScreenNotification,
            NSWindow.didEnterFullScreenNotification,
            NSWindow.willExitFullScreenNotification,
            NSWindow.didExitFullScreenNotification
        ].map { NotificationCenter.default.publisher(for: $0) })
    }

    private func synchronize() {
        guard let window else { return }
        window.hideStandardWindowControls()
        isFullScreen = window.styleMask.contains(.fullScreen)
    }

    private func zoom() {
        guard let window, window.attachedSheet == nil,
              window.styleMask.contains(.resizable), !window.styleMask.contains(.fullScreen) else { return }
        window.zoom(nil)
    }
}

/// Distributed across the unused portion of a custom window header.
public struct JadeWindowDragRegion: View {
    public init() {}

    public var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents()
            .accessibilityHidden(true)
    }
}
