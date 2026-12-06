import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - App-Wide Liquid Celadon Jade Floating Toast Presenter (P2)

public struct JadeToastItem: Identifiable, Equatable {
    public let id: UUID
    public let tone: JadeNoticeTone
    public let icon: JadeIconName?
    public let title: String
    public let detail: String?
    public let duration: TimeInterval

    public init(
        id: UUID = UUID(),
        tone: JadeNoticeTone = .success,
        icon: JadeIconName? = nil,
        title: String,
        detail: String? = nil,
        duration: TimeInterval = 2.0
    ) {
        self.id = id
        self.tone = tone
        self.icon = icon
        self.title = title
        self.detail = detail
        self.duration = duration
    }
}

enum JadeToastPlacement {
    static let defaultBottomInset: CGFloat = 28
    static let defaultScreenMargin: CGFloat = 12

    /// Computes AppKit screen-space origin (bottom-left) centered near the bottom of the host window.
    static func computeOrigin(
        toastSize: CGSize,
        hostFrame: CGRect,
        visibleScreenFrame: CGRect,
        bottomInset: CGFloat = defaultBottomInset,
        margin: CGFloat = defaultScreenMargin
    ) -> CGPoint {
        let minX = visibleScreenFrame.minX + margin
        let maxX = max(minX, visibleScreenFrame.maxX - margin - toastSize.width)
        let minY = visibleScreenFrame.minY + margin
        let maxY = max(minY, visibleScreenFrame.maxY - margin - toastSize.height)

        let rawX = hostFrame.midX - toastSize.width / 2
        let rawY = hostFrame.minY + bottomInset
        return CGPoint(
            x: round(Swift.min(Swift.max(rawX, minX), maxX)),
            y: round(Swift.min(Swift.max(rawY, minY), maxY))
        )
    }
}

struct JadeToastBubble: View {
    let item: JadeToastItem

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let softSpec = item.tone.material.resolvedSoftSelectionSpec(for: colorScheme)
        let hasDetail = !(item.detail?.isEmpty ?? true)
        let shape = RoundedRectangle(cornerRadius: hasDetail ? 14 : 18, style: .continuous)

        HStack(alignment: hasDetail ? .top : .center, spacing: 8) {
            JadeIcon(
                name: item.icon ?? item.tone.icon,
                size: 18,
                style: .relief,
                material: item.tone.material
            )
            .padding(.top, hasDetail ? 1 : 0)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(JadeTypography.controlCompact)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                if let detail = item.detail, !detail.isEmpty {
                    Text(detail)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, hasDetail ? 9 : 8)
        .background {
            if flat {
                shape.fill(JadePalette.milky)
            } else {
                shape.fill(
                    LinearGradient(
                        colors: [
                            JadePalette.milky.opacity(0.985),
                            softSpec.crown.opacity(0.55)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .shadow(.inner(color: .white.opacity(isDark ? 0.14 : 0.95), radius: 1.5, x: 0, y: 1.1))
                    .shadow(.inner(color: softSpec.deepEdge.opacity(isDark ? 0.36 : 0.16), radius: 2.4, x: 0, y: -1.4))
                )
            }
        }
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: flat
                        ? [JadePalette.deep.opacity(0.55), JadePalette.deep.opacity(0.55)]
                        : [.white.opacity(isDark ? 0.16 : 0.94), item.tone.material.spec.body.opacity(0.32), JadePalette.deep.opacity(0.18)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: flat ? 1.1 : 0.95
            )
            .allowsHitTesting(false)
        }
        .shadow(color: JadePalette.deep.opacity(flat ? 0.14 : 0.20), radius: flat ? 6 : 16, y: flat ? 3 : 6)
        .shadow(color: JadePalette.deep.opacity(flat ? 0 : 0.08), radius: 2.5, y: 1)
        .accessibilityElement(children: .combine)
    }
}

/// Shared zero-idle-CPU app-wide floating toast presenter using a mouse-transparent borderless `NSPanel`.
@MainActor
public final class JadeToastPresenter {
    public static let shared = JadeToastPresenter()

    private static let shadowInset: CGFloat = 18

    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?
    public private(set) var currentItem: JadeToastItem?
    public private(set) var isVisible = false

    private init() {}

    public func show(
        _ title: String,
        detail: String? = nil,
        tone: JadeNoticeTone = .success,
        icon: JadeIconName? = nil,
        duration: TimeInterval = 2.0,
        in hostWindow: NSWindow? = nil
    ) {
        let item = JadeToastItem(tone: tone, icon: icon, title: title, detail: detail, duration: duration)
        show(item, in: hostWindow)
    }

    public func show(_ item: JadeToastItem, in explicitWindow: NSWindow? = nil) {
        dismissTask?.cancel()
        currentItem = item

        let targetWindow = explicitWindow ?? NSApp?.keyWindow ?? NSApp?.mainWindow
        let screen = targetWindow?.screen ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let hostFrame = targetWindow?.frame ?? visibleFrame

        let rootView = JadeToastBubble(item: item)
            .padding(Self.shadowInset)
            .environment(\.jadeAppearance, JadeAppearanceRuntime.shared.preferences)
            .environment(\.colorScheme, JadeAppearanceRuntime.shared.resolvedColorScheme)
            .fontDesign(JadeAppearanceRuntime.shared.preferences.fontStyle.swiftUIDesign)

        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = [.intrinsicContentSize]
        let paddedSize = hosting.fittingSize
        let toastSize = CGSize(
            width: max(1, paddedSize.width - Self.shadowInset * 2),
            height: max(1, paddedSize.height - Self.shadowInset * 2)
        )
        let origin = JadeToastPlacement.computeOrigin(
            toastSize: toastSize,
            hostFrame: hostFrame,
            visibleScreenFrame: visibleFrame
        )
        let frame = CGRect(
            x: origin.x - Self.shadowInset,
            y: origin.y - Self.shadowInset,
            width: paddedSize.width,
            height: paddedSize.height
        )

        let panel = ensurePanel()
        panel.minSize = .zero
        hosting.frame = CGRect(origin: .zero, size: paddedSize)
        panel.setFrame(frame, display: false)
        panel.contentView = hosting
        panel.setFrame(frame, display: true)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !isVisible && !reduceMotion {
            let startFrame = frame.offsetBy(dx: 0, dy: -8)
            panel.setFrame(startFrame, display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1.0, 0.32, 1.0)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }

        isVisible = true
        let clampedDuration = max(0.6, item.duration)
        let itemID = item.id
        dismissTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(clampedDuration * 1_000_000_000))
            } catch {
                return
            }
            guard let self, self.currentItem?.id == itemID else { return }
            self.dismiss()
        }
    }

    public func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        currentItem = nil
        isVisible = false
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel { return existing }
        let created = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.minSize = .zero
        created.ignoresMouseEvents = true
        created.hidesOnDeactivate = true
        created.level = .statusBar
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel = created
        return created
    }
}
