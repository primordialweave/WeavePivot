import AppKit
import SwiftUI

/// A keyable floating window whose chrome is entirely supplied by its hosted content.
@MainActor
open class JadeUtilityPanel: NSPanel {
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }

    public init(title: String, size: CGSize, minimumSize: CGSize? = nil) {
        let visibleFrame = NSScreen.main?.visibleFrame
        let available = visibleFrame?.insetBy(dx: 12, dy: 12).size ?? size
        let fittedSize = CGSize(width: min(size.width, available.width), height: min(size.height, available.height))
        super.init(
            contentRect: CGRect(origin: .zero, size: fittedSize),
            styleMask: minimumSize == nil ? .borderless : [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        self.title = title
        isFloatingPanel = true
        level = .floating
        isReleasedWhenClosed = false
        isRestorable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true

        if let minimumSize {
            minSize = CGSize(
                width: min(minimumSize.width, fittedSize.width),
                height: min(minimumSize.height, fittedSize.height)
            )
        }
        if let visibleFrame {
            setFrameOrigin(CGPoint(x: visibleFrame.midX - fittedSize.width / 2, y: visibleFrame.midY - fittedSize.height / 2))
        } else {
            center()
        }
    }

    public override func performClose(_ sender: Any?) {
        if delegate?.windowShouldClose?(self) ?? true {
            close()
        }
    }
}

public struct JadeUtilityWindowContent<Content: View>: View {
    @Environment(\.jadeSurfacePalette) private var palette
    let title: String
    let closeTitle: String
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    public init(
        title: String,
        closeTitle: String,
        onClose: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.closeTitle = closeTitle
        self.onClose = onClose
        self.content = content
    }

    public var body: some View {
        VStack(spacing: JadeSpacing.xs) {
            Text(title)
                .font(JadeTypography.sectionHeader)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 44)
                .frame(maxWidth: .infinity, minHeight: 34)
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
                .allowsWindowActivationEvents()
                .overlay(alignment: .leading) {
                    JadeIconButton(icon: .xmark, title: closeTitle, size: 27, shortcut: "⌘W", action: onClose)
                        .keyboardShortcut("w", modifiers: .command)
                }

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .jadeSurface(.shell, radius: 21)
        }
        .padding(JadeSpacing.sm)
        .foregroundStyle(JadePalette.ink)
        .background {
            if palette == .obsidianGold {
                JadeMaterial.obsidianGold.resolvedSpec(for: .dark).deepEdge
            } else {
                JadeWallpaper()
            }
        }
        .clipShape(.rect(cornerRadius: 22))
    }
}
