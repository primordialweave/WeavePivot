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

public enum JadeToastPosition: Sendable, Equatable {
    case windowBottomCenter
    case screenBottomTrailing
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
        margin: CGFloat = defaultScreenMargin,
        position: JadeToastPosition = .windowBottomCenter
    ) -> CGPoint {
        let minX = visibleScreenFrame.minX + margin
        let maxX = max(minX, visibleScreenFrame.maxX - margin - toastSize.width)
        let minY = visibleScreenFrame.minY + margin
        let maxY = max(minY, visibleScreenFrame.maxY - margin - toastSize.height)

        let rawX = position == .screenBottomTrailing ? maxX : hostFrame.midX - toastSize.width / 2
        let rawY = (position == .screenBottomTrailing ? visibleScreenFrame.minY : hostFrame.minY) + bottomInset
        return CGPoint(
            x: round(Swift.min(Swift.max(rawX, minX), maxX)),
            y: round(Swift.min(Swift.max(rawY, minY), maxY))
        )
    }
}

struct JadeToastBubble: View {
    let item: JadeToastItem
    var actionTitle: String?
    var action: (@MainActor () -> Void)?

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
            if let actionTitle, let action {
                JadePill(actionTitle, emphasis: .soft, height: 27, horizontalPadding: 9, action: action)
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
                            JadePalette.milky.opacity(0.99),
                            softSpec.crown.opacity(0.55)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: flat
                        ? [JadePalette.deep.opacity(0.55), JadePalette.deep.opacity(0.55)]
                        : [.white.opacity(isDark ? 0.18 : 0.94), item.tone.material.spec.body.opacity(0.32), JadePalette.deep.opacity(0.18)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: flat ? 1.1 : 0.95
            )
            .allowsHitTesting(false)
        }
        .shadow(color: JadePalette.deep.opacity(flat ? 0.14 : 0.20), radius: flat ? 6 : 14, y: flat ? 3 : 5)
        .accessibilityElement(children: action == nil ? .combine : .contain)
    }
}

/// Nonactivating toast panel. Passive notices pass pointer events through to the app beneath.
@MainActor
public final class JadeToastPresenter {
    public static let shared = JadeToastPresenter()

    private static let shadowInset: CGFloat = 18

    private var panel: NSPanel?
    private var stageView: JadeFloatingStageView?
    private var hostingView: NSHostingView<AnyView>?
    private let surfaceMotion = JadeFloatingSurfaceMotion()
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
        in hostWindow: NSWindow? = nil,
        position: JadeToastPosition = .windowBottomCenter,
        actionTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        let item = JadeToastItem(tone: tone, icon: icon, title: title, detail: detail, duration: duration)
        show(item, in: hostWindow, position: position, actionTitle: actionTitle, action: action)
    }

    public func show(
        _ item: JadeToastItem, in explicitWindow: NSWindow? = nil,
        position: JadeToastPosition = .windowBottomCenter,
        actionTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        dismissTask?.cancel()
        currentItem = item

        let keyCandidate: NSWindow? = {
            guard let key = NSApp?.keyWindow else { return nil }
            if key is NSPanel && key.frame.height < 260 {
                return nil
            }
            return key
        }()
        let targetWindow = explicitWindow ?? keyCandidate ?? NSApp?.mainWindow
        let screen: NSScreen? = if explicitWindow == nil && position == .screenBottomTrailing {
            NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                ?? NSScreen.main
                ?? targetWindow?.screen
        } else {
            targetWindow?.screen ?? NSScreen.main
        }
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let hostFrame = targetWindow?.frame ?? visibleFrame

        let performAction: (@MainActor () -> Void)?
        if let action {
            performAction = { @MainActor [weak self] in
                guard let self, self.currentItem?.id == item.id else { return }
                self.dismiss()
                action()
            }
        } else {
            performAction = nil
        }
        let surfaceMotion = self.surfaceMotion
        let rootView = JadeFloatingSurfaceContainer(motion: surfaceMotion) {
            JadeToastBubble(item: item, actionTitle: actionTitle, action: performAction)
        }
        .padding(Self.shadowInset)
        .environment(\.jadeAppearance, JadeAppearanceRuntime.shared.preferences)
        .environment(\.colorScheme, JadeAppearanceRuntime.shared.resolvedColorScheme)
        .fontDesign(JadeAppearanceRuntime.shared.preferences.fontStyle.swiftUIDesign)

        let wrappedRoot = AnyView(rootView)
        let panel = ensurePanel()
        panel.ignoresMouseEvents = performAction == nil || actionTitle == nil
        let stage: JadeFloatingStageView
        if let existingStage = stageView {
            if panel.contentView !== existingStage { panel.contentView = existingStage }
            stage = existingStage
        } else {
            let createdStage = JadeFloatingStageView(frame: .zero)
            panel.contentView = createdStage
            stageView = createdStage
            stage = createdStage
        }
        let wasPanelVisible = panel.isVisible
        let hosting: NSHostingView<AnyView>
        if let existing = hostingView {
            existing.rootView = wrappedRoot
            hosting = existing
        } else {
            let created = JadeFirstMouseHostingView(rootView: wrappedRoot)
            created.sizingOptions = [.intrinsicContentSize]
            created.wantsLayer = true
            hostingView = created
            hosting = created
        }
        let paddedSize = hosting.fittingSize
        let toastSize = CGSize(
            width: max(1, paddedSize.width - Self.shadowInset * 2),
            height: max(1, paddedSize.height - Self.shadowInset * 2)
        )
        let origin = JadeToastPlacement.computeOrigin(
            toastSize: toastSize,
            hostFrame: hostFrame,
            visibleScreenFrame: visibleFrame,
            position: position
        )
        let frame = CGRect(
            x: origin.x - Self.shadowInset,
            y: origin.y - Self.shadowInset,
            width: paddedSize.width,
            height: paddedSize.height
        )

        panel.minSize = .zero
        stage.mountHostedView(hosting, size: paddedSize)
        panel.setFrame(frame, display: false)

        let toastSpring = Spring(duration: 0.24, bounce: 0.14)
        surfaceMotion.present(
            on: panel,
            anchor: .bottom,
            hiddenOffset: CGSize(width: 0, height: 12),
            hiddenScale: 0.94,
            enterAnimation: .spring(toastSpring),
            enterSpring: toastSpring,
            isRetargetingVisiblePanel: wasPanelVisible
        )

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

    public func dismiss(immediately: Bool = false) {
        dismissTask?.cancel()
        dismissTask = nil
        currentItem = nil
        isVisible = false
        panel?.ignoresMouseEvents = true
        if immediately {
            surfaceMotion.snapHidden(panel: panel)
            hostingView?.rootView = AnyView(EmptyView())
        } else {
            surfaceMotion.dismiss(panel: panel, exitAnimation: JadeMotion.exit)
        }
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
        created.hidesOnDeactivate = false
        created.level = .statusBar
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel = created
        return created
    }
}
