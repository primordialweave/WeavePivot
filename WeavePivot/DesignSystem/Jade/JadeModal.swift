import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public extension View {
    /// Presents a window-scoped Jade dialog. Exiting the dialog clears the binding.
    func jadeModal<Dialog: View>(
        isPresented: Binding<Bool>,
        isDismissDisabled: Bool = false,
        onDismiss: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Dialog
    ) -> some View {
        let item: Binding<JadeModalPresence?> = Binding(
            get: { isPresented.wrappedValue ? .presented : nil },
            set: { isPresented.wrappedValue = $0 != nil }
        )
        return jadeModal(item: item, isDismissDisabled: isDismissDisabled, onDismiss: onDismiss) { _ in
            content()
        }
    }

    /// Presents the selected item's dialog and restarts its content state when the identity changes.
    func jadeModal<Item: Identifiable, Dialog: View>(
        item: Binding<Item?>,
        isDismissDisabled: Bool = false,
        onDismiss: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Dialog
    ) -> some View {
        modifier(JadeModalModifier(
            item: item,
            isDismissDisabled: isDismissDisabled,
            onDismiss: onDismiss,
            dialog: content
        ))
    }
}

private enum JadeModalPresence: Identifiable {
    case presented
    var id: Self { self }
}

private struct JadeModalModifier<Item: Identifiable, Dialog: View>: ViewModifier {
    @Environment(\.jadeAccentMaterial) private var accent
    @Environment(\.jadeAppearance) private var appearance
    @Environment(\.jadeLanguage) private var language
    @Environment(\.jadeTypography) private var typography
    @Environment(\.jadeSurfacePalette) private var palette
    @Environment(\.jadeForceOpaqueFallback) private var opaque
    @Environment(\.jadeWarmTabActivity) private var activity
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityEnabled) private var accessibilityEnabled
    @Environment(\.locale) private var locale

    let item: Binding<Item?>
    let isDismissDisabled: Bool
    let onDismiss: (@MainActor () -> Void)?
    let dialog: (Item) -> Dialog

    func body(content: Content) -> some View {
        content.background {
            if let value = item.wrappedValue {
                JadeModalAnchor(request: request(for: value))
                    .accessibilityHidden(true)
            }
        }
    }

    private func request(for value: Item) -> JadeModalRequest {
        let content = dialog(value).id(value.id)
        return JadeModalRequest(
            makeSurface: { dismiss in
                AnyView(
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .jadeSurface(.shell, radius: 21)
                        .onExitCommand(perform: dismiss)
                        .environment(\.jadeAccentMaterial, accent)
                        .environment(\.jadeAppearance, appearance)
                        .environment(\.jadeLanguage, language)
                        .environment(\.jadeTypography, typography)
                        .fontDesign(appearance.fontStyle.swiftUIDesign)
                        .environment(\.jadeSurfacePalette, palette)
                        .environment(\.jadeForceOpaqueFallback, opaque)
                        .environment(\.colorScheme, colorScheme)
                        .environment(\.accessibilityEnabled, accessibilityEnabled)
                        .environment(\.locale, locale)
                )
            },
            activity: activity,
            isDismissDisabled: isDismissDisabled,
            clearItem: {
                if item.wrappedValue?.id == value.id {
                    item.wrappedValue = nil
                }
            },
            onDismiss: onDismiss
        )
    }
}

@MainActor
struct JadeModalRequest {
    let makeSurface: (@escaping @MainActor () -> Void) -> AnyView
    let activity: JadeWarmTabSlotActivity?
    let isDismissDisabled: Bool
    let clearItem: @MainActor () -> Void
    let onDismiss: (@MainActor () -> Void)?
}

private struct JadeModalAnchor: NSViewRepresentable {
    final class AnchorView: NSView {
        weak var presenter: JadeModalPresenter?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            presenter?.setOwner(window)
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    let request: JadeModalRequest

    func makeCoordinator() -> JadeModalPresenter {
        JadeModalPresenter()
    }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.presenter = context.coordinator
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        context.coordinator.setOwner(view.window)
        context.coordinator.setRequest(request)
    }

    static func dismantleNSView(_ view: AnchorView, coordinator: JadeModalPresenter) {
        view.presenter = nil
        coordinator.discard()
    }
}

/// The window supplies document-modal keyboard and focus routing. Its entire visible surface is Jade.
@MainActor
final class JadeModalPanel: JadeUtilityPanel {
    override var canBecomeMain: Bool { false }
    var onRequestDismiss: (@MainActor () -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onRequestDismiss?()
    }

    override func performClose(_ sender: Any?) {
        onRequestDismiss?()
    }
}

@MainActor
final class JadeModalPresenter {
    private struct Presentation {
        weak var owner: NSWindow?
        let panel: JadeModalPanel
        let hosting: NSHostingView<AnyView>
        let activity: JadeWarmTabSlotActivity?
        let activityToken: UUID?
        var onDismiss: (@MainActor () -> Void)?
    }

    private weak var owner: NSWindow?
    private var request: JadeModalRequest?
    private var presentation: Presentation?
    private var needsUpdate = false

    func setOwner(_ owner: NSWindow?) {
        guard self.owner !== owner else { return }
        self.owner = owner
        scheduleUpdate()
    }

    func setRequest(_ request: JadeModalRequest?) {
        self.request = request
        if request != nil || presentation != nil { scheduleUpdate() }
    }

    func discard() {
        request = nil
        owner = nil
        dismiss()
    }

    private func scheduleUpdate() {
        guard !needsUpdate else { return }
        needsUpdate = true
        Task { @MainActor [weak self] in
            self?.reconcile()
        }
    }

    private func reconcile() {
        needsUpdate = false

        guard let owner, let request, request.activity.isActive else {
            dismiss()
            return
        }

        let close: @MainActor () -> Void = { [weak self] in self?.requestDismissal() }
        if let current = presentation, current.owner === owner {
            current.hosting.rootView = request.makeSurface(close)
            presentation?.onDismiss = request.onDismiss
            return
        }

        dismiss()
        let hosting = JadeFirstMouseHostingView(rootView: request.makeSurface(close))
        let panel = JadeModalPanel(title: "", size: hosting.fittingSize)
        panel.isFloatingPanel = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.level = owner.level
        panel.contentView = hosting
        panel.onRequestDismiss = close
        let activityToken = request.activity?.subscribe { [weak self] active in
            if !active { self?.requestDismissal(ignoringDismissDisabled: true) }
        }
        presentation = Presentation(
            owner: owner,
            panel: panel,
            hosting: hosting,
            activity: request.activity,
            activityToken: activityToken,
            onDismiss: request.onDismiss
        )
        owner.beginSheet(panel) { [weak self, weak panel] _ in
            guard let self, let panel, self.presentation?.panel === panel else { return }
            self.requestDismissal(ignoringDismissDisabled: true)
        }
    }

    private func requestDismissal(ignoringDismissDisabled: Bool = false) {
        guard let request, ignoringDismissDisabled || !request.isDismissDisabled else { return }
        self.request = nil
        request.clearItem()
        dismiss()
    }

    private func dismiss() {
        guard let current = presentation else { return }
        presentation = nil
        current.panel.onRequestDismiss = nil
        if let token = current.activityToken {
            current.activity?.unsubscribe(token)
        }
        if let parent = current.owner, parent.sheets.contains(current.panel) {
            parent.endSheet(current.panel, returnCode: .cancel)
        }
        current.panel.orderOut(nil)
        if let onDismiss = current.onDismiss {
            Task { @MainActor in onDismiss() }
        }
    }
}
