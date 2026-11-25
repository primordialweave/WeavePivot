import AppKit
import SwiftUI

/// Pure opacity scroll math for Jade Pinning floating reference windows (ADR-018 #4).
public enum JadePinOpacityModel {
    public static let minOpacity: Double = 0.25
    public static let maxOpacity: Double = 1.0

    public static func adjusted(current: Double, deltaY: CGFloat) -> Double {
        let clampedCurrent = min(maxOpacity, max(minOpacity, current))
        let next = clampedCurrent + Double(deltaY) * 0.02
        return min(maxOpacity, max(minOpacity, next))
    }
}

/// Always-on-top borderless Liquid Celadon floating reference window (`青玉贴屏`, ADR-018 #4).
/// Supports drag repositioning, scroll-wheel opacity modulation, click-through lock, and `Esc` dismiss.
final class JadePinnedWindow: NSPanel {
    private let onClose: @MainActor () -> Void
    private var clickThroughEnabled = false

    override var canBecomeKey: Bool { true }

    init(
        image: NSImage,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.onClose = onClose
        let initialSize = Self.preferredWindowSize(for: image.size)
        super.init(
            contentRect: CGRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        minSize = NSSize(width: 140, height: 100)
        center()

        contentView = NSHostingView(
            rootView: JadePinnedContentView(
                image: image,
                isClickThrough: { [weak self] in self?.clickThroughEnabled ?? false },
                onToggleClickThrough: { [weak self] in
                    guard let self else { return }
                    self.clickThroughEnabled.toggle()
                    self.ignoresMouseEvents = self.clickThroughEnabled
                },
                onClose: onClose
            )
        )
    }

    override func scrollWheel(with event: NSEvent) {
        let next = JadePinOpacityModel.adjusted(current: Double(alphaValue), deltaY: event.scrollingDeltaY)
        alphaValue = CGFloat(next)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onClose()
            return
        }
        super.keyDown(with: event)
    }

    private static func preferredWindowSize(for imageSize: CGSize) -> CGSize {
        let maxEdge: CGFloat = 380
        let safeW = max(1, imageSize.width)
        let safeH = max(1, imageSize.height)
        let scale = min(1.0, min(maxEdge / safeW, maxEdge / safeH))
        return CGSize(
            width: max(180, (safeW * scale).rounded()),
            height: max(120, (safeH * scale).rounded())
        )
    }
}

private struct JadePinnedContentView: View {
    let image: NSImage
    let isClickThrough: () -> Bool
    let onToggleClickThrough: @MainActor () -> Void
    let onClose: @MainActor () -> Void

    @State private var isHovering = false
    @State private var passThrough = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(WeaveColorToken.surfaceCard.color)
                .clipShape(RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.md.value), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.md.value), style: .continuous)
                        .strokeBorder(WeaveColorToken.jadePrimary.color.opacity(0.65), lineWidth: 1.5)
                )

            if isHovering {
                HStack(spacing: 6) {
                    Button {
                        passThrough.toggle()
                        onToggleClickThrough()
                    } label: {
                        Image(systemName: (passThrough || isClickThrough()) ? "hand.raised.slash.fill" : "pin.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(width: 24, height: 24)
                            .background(Color.black.opacity(0.62), in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 24, height: 24)
                            .background(Color.black.opacity(0.62), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(8)
            }
        }
        .onHover { isHovering = $0 }
    }
}
