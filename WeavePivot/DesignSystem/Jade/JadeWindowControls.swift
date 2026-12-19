import AppKit

@MainActor
public extension NSWindow {
    /// Configures a transparent full-size content titlebar while keeping macOS system-native
    /// traffic light buttons visible and accessible. Passing `toolbarIdentifier` attaches an
    /// empty `.unified` `NSToolbar` so macOS 26+ places the traffic lights in their concentric
    /// modern position (`(19, 19)`) inside rounded window chrome.
    func applyJadeTitlebar(toolbarIdentifier: NSToolbar.Identifier? = nil) {
        styleMask.insert(.fullSizeContentView)
        if let toolbarIdentifier {
            if toolbar?.identifier != toolbarIdentifier {
                toolbar = NSToolbar(identifier: toolbarIdentifier)
            }
            toolbarStyle = .unified
        }
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            if let button = standardWindowButton(type) {
                button.isHidden = false
                button.alphaValue = 1.0
                button.setAccessibilityElement(true)
            }
        }
    }
}
