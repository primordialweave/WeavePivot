import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Each successful operation gets an increasing event number from its owner.
/// A delayed duplicate or an expired timer cannot replace a newer result.
public struct JadeReceiptState: Equatable {
    public enum Location: Sendable, Equatable { case inline, toast }
    public struct Receipt: Equatable, Sendable {
        public let number: UInt64
        public let location: Location

        public init(number: UInt64, location: Location) {
            self.number = number
            self.location = location
        }
    }
    public private(set) var latest: UInt64 = 0
    public private(set) var visible: Receipt?

    public init() {}

    public mutating func present(_ number: UInt64, at location: Location) {
        guard number > latest else { return }
        latest = number
        visible = Receipt(number: number, location: location)
    }

    public mutating func expire(_ number: UInt64) {
        guard visible?.number == number else { return }
        visible = nil
    }
}

public enum JadeNoticeTone: Sendable {
    case info, success, warning, error

    public var icon: JadeIconName {
        switch self {
        case .info: .info
        case .success: .checkCircle
        case .warning: .warning
        case .error: .errorCircle
        }
    }

    public var material: JadeMaterial {
        switch self {
        case .info: .blueWater
        case .success: .imperialEmerald
        case .warning: .amberHoney
        case .error: .cinnabarRed
        }
    }
}

/// A persistent, nonmodal message. Its host decides when the underlying condition is resolved.
public struct JadeActionBanner: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public let tone: JadeNoticeTone
    public var icon: JadeIconName? = nil
    public let message: String
    public var subtitle: String? = nil
    public var actionTitle: String? = nil
    public var action: (() -> Void)? = nil

    public init(
        tone: JadeNoticeTone,
        icon: JadeIconName? = nil,
        message: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.tone = tone
        self.icon = icon
        self.message = message
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
    }

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    public var body: some View {
        let softSpec = tone.material.resolvedSoftSelectionSpec(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)

        Group {
            if let actionTitle, let action {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        messageView
                        Spacer(minLength: 6)
                        JadePill(actionTitle, emphasis: .regular, height: 30, horizontalPadding: 12, action: action)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        messageView
                        JadePill(actionTitle, emphasis: .regular, height: 30, horizontalPadding: 12, action: action)
                    }
                }
            } else {
                messageView
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let bannerGradient = LinearGradient(
                colors: [
                    softSpec.crown.opacity(flat ? 1.0 : 0.74),
                    softSpec.body.opacity(flat ? (colorScheme == .dark ? 0.92 : 0.34) : 0.24)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            shape.fill(bannerGradient)
        }
        .overlay {
            shape.strokeBorder(
                softSpec.deepEdge.opacity(flat ? 0.58 : 0.34),
                lineWidth: 1
            )
            .allowsHitTesting(false)
        }
    }

    private var messageView: some View {
        HStack(alignment: subtitle == nil ? .center : .top, spacing: 9) {
            JadeIcon(name: icon ?? tone.icon, size: 20, style: .relief, material: tone.material)
            VStack(alignment: .leading, spacing: 2) {
                Text(message)
                    .font(JadeTypography.label)
                    .foregroundStyle(tone.material.resolvedSoftSelectionSpec(for: colorScheme).foreground)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

public struct JadeTransientNotice: View {
    public let message: String

    public init(message: String) {
        self.message = message
    }

    public var body: some View {
        HStack(spacing: 7) {
            JadeIcon(name: .checkCircle, size: 19, style: .relief, material: .imperialEmerald)
            Text(message)
                .font(JadeTypography.captionMedium)
                .foregroundStyle(JadePalette.ink)
        }
        .padding(.horizontal, 13)
        .frame(minHeight: 33)
        .background {
            JadeStoneSurface(shape: Capsule(), material: .muttonFatWhite, elevation: 0.95)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message)
        .accessibilityAddTraits(.isStaticText)
    }
}

public struct JadeHelpPopover: View {
    public let title: String
    public let explanation: String
    public let closeTitle: String
    @State private var open = false
    @State private var restoringFocus = false
    @FocusState private var triggerFocused: Bool

    public init(title: String, explanation: String, closeTitle: String) {
        self.title = title
        self.explanation = explanation
        self.closeTitle = closeTitle
    }

    public var body: some View {
        let isTriggerFocused = triggerFocused
        JadeCircleButton(icon: .help, label: title, size: 32) { restoringFocus = false; open.toggle() }
            .focusable()
            .focused($triggerFocused)
            .jadeFocusRing(isTriggerFocused, in: Circle())
            .jadePopover(isPresented: $open, edge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 7) {
                        JadeIcon(name: .lightbulbHint, size: 19, style: .relief, material: .celadonJade)
                        Text(title)
                            .font(JadeTypography.cardTitleProminent)
                            .foregroundStyle(JadePalette.ink)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Text(explanation)
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Spacer()
                        JadePill(closeTitle, emphasis: .regular, height: 28, horizontalPadding: 12) {
                            restoringFocus = true
                            open = false
                        }
                        .keyboardShortcut(.cancelAction)
                    }
                }
                .padding(14)
                .frame(width: 286, alignment: .leading)
                .foregroundStyle(JadePalette.ink)
            }
            .onChange(of: open) { _, shown in if !shown && restoringFocus { triggerFocused = true } }
    }
}

public struct JadeLoadingPlaceholder: View {
    public let label: String

    public init(label: String) {
        self.label = label
    }

    public var body: some View {
        HStack(spacing: 11) {
            JadeSkeleton(width: 42, height: 38, cornerRadius: 9)
            VStack(alignment: .leading, spacing: 7) {
                JadeSkeleton(width: 152, height: 9, cornerRadius: 4.5)
                JadeSkeleton(width: 96, height: 7, cornerRadius: 3.5)
            }
            Spacer()
        }
        .padding(10)
        .jadeSurface(.inset, radius: 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

public struct JadePopoverContent<Content: View>: View {
    public let title: String
    @ViewBuilder public let content: Content

    public init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(title)
            content
        }
        .padding(14)
        .frame(minWidth: 220, idealWidth: 274)
        .foregroundStyle(JadePalette.ink)
    }
}

/// Unified sculpted Liquid Celadon Jade sheet chrome shared across modal editors, previews, and alerts (P1).
public struct JadeSheetContainer<HeaderTrailing: View, Content: View, Footer: View>: View {
    public let title: String
    public var icon: JadeIconName? = nil
    public var iconMaterial: JadeMaterial = .celadonJade
    public var minWidth: CGFloat = 340
    public var idealWidth: CGFloat? = nil
    public var showsFooter: Bool = true
    public let headerTrailing: HeaderTrailing
    public let content: Content
    public let footer: Footer

    public init(
        title: String,
        icon: JadeIconName? = nil,
        iconMaterial: JadeMaterial = .celadonJade,
        minWidth: CGFloat = 340,
        idealWidth: CGFloat? = nil,
        showsFooter: Bool = true,
        @ViewBuilder headerTrailing: () -> HeaderTrailing = { EmptyView() },
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.icon = icon
        self.iconMaterial = iconMaterial
        self.minWidth = minWidth
        self.idealWidth = idealWidth
        self.showsFooter = showsFooter
        self.headerTrailing = headerTrailing()
        self.content = content()
        self.footer = footer()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                if let icon {
                    JadeGlyph(icon, size: 32, material: iconMaterial)
                }
                Text(title)
                    .font(JadeTypography.sectionHeader)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                headerTrailing
            }

            JadeDivider()

            content

            if showsFooter && Footer.self != EmptyView.self {
                JadeDivider()

                HStack(spacing: 10) {
                    footer
                }
            }
        }
        .padding(20)
        .frame(minWidth: minWidth, idealWidth: idealWidth)
        .foregroundStyle(JadePalette.ink)
        .background(JadePalette.milky)
    }
}

/// Sculpted blocking alert dialog replacing macOS native `.alert(...)` (P0).
public struct JadeAlertDialog: View {
    public let tone: JadeNoticeTone
    public var icon: JadeIconName? = nil
    public let title: String
    public let message: String
    public let confirmTitle: String
    public var cancelTitle: String? = nil
    public var destructive: Bool = false
    public var onCancel: (@MainActor () -> Void)? = nil
    public let onConfirm: @MainActor () -> Void

    @FocusState private var cancelFocused: Bool

    public init(
        tone: JadeNoticeTone,
        icon: JadeIconName? = nil,
        title: String,
        message: String,
        confirmTitle: String,
        cancelTitle: String? = nil,
        destructive: Bool = false,
        onCancel: (@MainActor () -> Void)? = nil,
        onConfirm: @escaping @MainActor () -> Void
    ) {
        self.tone = tone
        self.icon = icon
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
        self.destructive = destructive
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    public var body: some View {
        let isCancelFocused = cancelFocused
        JadeSheetContainer(
            title: title,
            icon: icon ?? tone.icon,
            iconMaterial: tone.material,
            minWidth: 380,
            idealWidth: 420
        ) {
            Text(message)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        } footer: {
            Spacer()
            if let cancelTitle, let onCancel {
                JadeButton(cancelTitle, variant: .secondary, action: onCancel)
                    .focusable()
                    .focused($cancelFocused)
                    .jadeFocusRing(isCancelFocused, in: Capsule())
                    .keyboardShortcut(.cancelAction)
            }
            if destructive {
                JadeButton(
                    confirmTitle,
                    variant: .destructive,
                    action: onConfirm
                )
            } else {
                JadeButton(
                    confirmTitle,
                    variant: .primary,
                    action: onConfirm
                )
                .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            if cancelTitle != nil && onCancel != nil {
                cancelFocused = true
            }
        }
    }
}

public struct JadeEditSheet<Editor: View>: View {
    public let title: String
    public let cancelTitle: String
    public let saveTitle: String
    public let canSave: Bool
    public let cancel: () -> Void
    public let save: () -> Void
    @ViewBuilder public let editor: Editor

    public init(
        title: String,
        cancelTitle: String,
        saveTitle: String,
        canSave: Bool,
        cancel: @escaping () -> Void,
        save: @escaping () -> Void,
        @ViewBuilder editor: () -> Editor
    ) {
        self.title = title
        self.cancelTitle = cancelTitle
        self.saveTitle = saveTitle
        self.canSave = canSave
        self.cancel = cancel
        self.save = save
        self.editor = editor()
    }

    public var body: some View {
        JadeSheetContainer(
            title: title,
            icon: .pencil,
            minWidth: 330,
            idealWidth: 400
        ) {
            editor
        } footer: {
            Spacer()
            JadePill(cancelTitle, emphasis: .regular, height: 32, action: cancel).keyboardShortcut(.cancelAction)
            JadePill(saveTitle, icon: .save, emphasis: .prominent, height: 32, action: save)
                .disabled(!canSave)
                .keyboardShortcut(.return, modifiers: .command)
        }
    }
}

extension View {
    /// Install on the result's owning surface, away from persistent command bars.
    public func jadeSuccessReceipt(_ receipt: Binding<JadeReceiptState>, message: String) -> some View {
        overlay(alignment: .topTrailing) {
            if receipt.wrappedValue.visible?.location == .toast {
                JadeTransientNotice(message: message)
                    .allowsHitTesting(false)
            }
        }
        .task(id: receipt.wrappedValue.visible?.number) {
            guard let number = receipt.wrappedValue.visible?.number else { return }
            do { try await Task.sleep(for: .milliseconds(950)) } catch { return }
            receipt.wrappedValue.expire(number)
        }
        .onDisappear {
            if let number = receipt.wrappedValue.visible?.number { receipt.wrappedValue.expire(number) }
        }
    }
}


public struct JadeQuickPreviewSheet<Content: View>: View {
    public let title: String
    public let closeTitle: String
    public let dismiss: () -> Void
    @ViewBuilder public let content: Content

    public init(
        title: String,
        closeTitle: String,
        dismiss: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.closeTitle = closeTitle
        self.dismiss = dismiss
        self.content = content()
    }

    public var body: some View {
        JadeSheetContainer(
            title: title,
            icon: .eye,
            minWidth: 360
        ) {
            content
        } footer: {
            Spacer()
            JadePill(closeTitle, emphasis: .regular, height: 32, action: dismiss)
                .keyboardShortcut(.space, modifiers: [])
        }
        .onExitCommand(perform: dismiss)
    }
}
