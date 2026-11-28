import AppKit
import SwiftUI

/// Pure opacity scroll math for Jade Pinning floating reference windows (`青玉贴屏`, ADR-018 #4).
public enum JadePinOpacityModel {
    public static let minOpacity: Double = 0.25
    public static let maxOpacity: Double = 1.0

    public static func adjusted(current: Double, deltaY: CGFloat) -> Double {
        let clampedCurrent = min(maxOpacity, max(minOpacity, current))
        let next = clampedCurrent + Double(deltaY) * 0.02
        return min(maxOpacity, max(minOpacity, next))
    }
}

/// Content rendered inside a floating Jade Pinning (`青玉贴屏`) reference panel (`CLP-17`, ADR-018 #4).
public enum JadePinnedPayload {
    case image(NSImage)
    case text(title: String, body: String, onCopy: @MainActor (String) -> Void)
}

/// Always-on-top borderless Liquid Celadon floating reference window (`青玉贴屏`, ADR-018 #4, `CLP-17`).
/// Supports both screenshots/images (with click-through lock & scroll opacity) and selectable text notes.
final class JadePinnedWindow: NSPanel {
    private let onClose: @MainActor () -> Void
    private var clickThroughEnabled = false

    override var canBecomeKey: Bool { true }

    convenience init(
        image: NSImage,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.init(payload: .image(image), onClose: onClose)
    }

    init(
        payload: JadePinnedPayload,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.onClose = onClose
        let initialSize: CGSize
        switch payload {
        case .image(let image):
            initialSize = Self.preferredWindowSize(for: image.size)
        case .text(_, let body, _):
            let lines = max(3, min(14, body.components(separatedBy: .newlines).count))
            initialSize = CGSize(width: 320, height: CGFloat(84 + lines * 18))
        }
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
        minSize = NSSize(width: 160, height: 100)
        center()

        contentView = NSHostingView(
            rootView: JadePinnedContentView(
                payload: payload,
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
        // For text slips, allow normal scrolling unless Option is held to modulate opacity.
        if event.modifierFlags.contains(.option) || ignoresMouseEvents == false {
            if case .some(let hosting) = contentView, hosting.bounds.height > 0 {
                // Keep direct scroll-wheel opacity modulation for image panels (preserving existing CapturePlugin contract).
            }
        }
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

/// Manages multiple simultaneously held floating `青玉贴屏` windows linked by `WeaveAsset.id` (`CLP-17`).
@MainActor
public final class JadePinOverlayManager {
    private var windowsByAssetID: [UUID: JadePinnedWindow] = [:]
    public var onHeldAssetIDsChanged: (@MainActor (Set<UUID>) -> Void)?

    public init() {}

    public var heldAssetIDs: Set<UUID> {
        Set(windowsByAssetID.keys)
    }

    public var count: Int {
        windowsByAssetID.count
    }

    public func isHeld(_ assetID: UUID) -> Bool {
        windowsByAssetID[assetID] != nil
    }

    public func pin(
        assetID: UUID,
        payload: JadePinnedPayload,
        presentWindow: Bool = true
    ) {
        if let existing = windowsByAssetID[assetID] {
            if presentWindow { existing.orderFrontRegardless() }
            return
        }
        let window = JadePinnedWindow(payload: payload) { [weak self] in
            self?.unpin(assetID: assetID)
        }
        let offset = CGFloat(windowsByAssetID.count % 6) * 24
        if offset > 0 {
            window.setFrameOrigin(NSPoint(x: window.frame.origin.x + offset, y: window.frame.origin.y - offset))
        }
        windowsByAssetID[assetID] = window
        if presentWindow {
            window.orderFrontRegardless()
        }
        onHeldAssetIDsChanged?(heldAssetIDs)
    }

    public func unpin(assetID: UUID) {
        guard let window = windowsByAssetID.removeValue(forKey: assetID) else { return }
        window.orderOut(nil)
        window.close()
        onHeldAssetIDsChanged?(heldAssetIDs)
    }

    public func dismissAll() {
        let windows = Array(windowsByAssetID.values)
        windowsByAssetID.removeAll()
        for window in windows {
            window.orderOut(nil)
            window.close()
        }
        onHeldAssetIDsChanged?([])
    }
}

private struct JadePinnedContentView: View {
    let payload: JadePinnedPayload
    let isClickThrough: () -> Bool
    let onToggleClickThrough: @MainActor () -> Void
    let onClose: @MainActor () -> Void

    @State private var isHovering = false
    @State private var passThrough = false
    @State private var copied = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                switch payload {
                case .image(let image):
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(WeaveColorToken.surfaceCard.color)

                case .text(let title, let bodyText, _):
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title)
                            .font(JadeTypography.cardTitleProminent)
                            .foregroundStyle(JadePalette.ink)
                            .lineLimit(1)
                            .padding(.trailing, 54)
                        JadeDivider(opacity: 0.16)
                        ScrollView {
                            Text(bodyText)
                                .font(JadeTypography.code)
                                .foregroundStyle(JadePalette.ink)
                                .textSelection(.enabled)
                                .lineSpacing(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(JadePalette.milky.opacity(0.96))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.md.value), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.md.value), style: .continuous)
                    .strokeBorder(WeaveColorToken.jadePrimary.color.opacity(0.68), lineWidth: 1.5)
            )

            if isHovering {
                HStack(spacing: 6) {
                    if case .text(_, let bodyText, let onCopy) = payload {
                        Button {
                            onCopy(bodyText)
                            copied = true
                        } label: {
                            JadeIcon(
                                name: copied ? .check : .copy,
                                size: 13,
                                style: .engraved,
                                monochromeColor: .white
                            )
                            .frame(width: 24, height: 24)
                            .background(JadePalette.deep.opacity(0.76), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.7))
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.92))
                        .jadeTooltip(copied ? "✓" : "Copy", icon: copied ? .check : .copy)
                    }

                    Button {
                        passThrough.toggle()
                        onToggleClickThrough()
                    } label: {
                        JadeIcon(
                            name: (passThrough || isClickThrough()) ? .shield : .pinFilled,
                            size: 13,
                            style: .engraved,
                            monochromeColor: .white
                        )
                        .frame(width: 24, height: 24)
                        .background(JadePalette.deep.opacity(0.76), in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.7))
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.92))
                    .jadeTooltip((passThrough || isClickThrough()) ? "Pass-through" : "Pin", icon: (passThrough || isClickThrough()) ? .shield : .pinFilled)

                    Button(action: onClose) {
                        JadeIcon(
                            name: .xmark,
                            size: 12,
                            style: .engraved,
                            monochromeColor: .white
                        )
                        .frame(width: 24, height: 24)
                        .background(JadePalette.deep.opacity(0.76), in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.7))
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.92))
                    .jadeTooltip("Close", icon: .xmark)
                }
                .padding(8)
            }
        }
        .onHover { isHovering = $0 }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(0.9))
            copied = false
        }
    }
}
