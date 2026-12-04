import SwiftUI

/// Each successful operation gets an increasing event number from its owner.
/// A delayed duplicate or an expired timer cannot replace a newer result.
struct JadeReceiptState: Equatable {
    enum Location { case inline, toast }
    struct Receipt: Equatable {
        let number: UInt64
        let location: Location
    }
    private(set) var latest: UInt64 = 0
    private(set) var visible: Receipt?

    mutating func present(_ number: UInt64, at location: Location) {
        guard number > latest else { return }
        latest = number
        visible = Receipt(number: number, location: location)
    }

    mutating func expire(_ number: UInt64) {
        guard visible?.number == number else { return }
        visible = nil
    }
}

enum JadeNoticeTone {
    case info, success, warning, error

    var icon: JadeIconName {
        switch self {
        case .info: .info
        case .success: .checkCircle
        case .warning: .warning
        case .error: .errorCircle
        }
    }

    var material: JadeMaterial {
        switch self {
        case .info: .blueWater
        case .success: .imperialEmerald
        case .warning: .amberHoney
        case .error: .cinnabarRed
        }
    }
}

/// A persistent, nonmodal message. Its host decides when the underlying condition is resolved.
struct JadeActionBanner: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    let tone: JadeNoticeTone
    var icon: JadeIconName? = nil
    let message: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    var body: some View {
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
                    softSpec.crown.opacity(flat ? 1.0 : 0.72),
                    softSpec.body.opacity(flat ? (colorScheme == .dark ? 0.92 : 0.34) : 0.24)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if flat {
                shape.fill(bannerGradient)
            } else {
                shape.fill(
                    bannerGradient
                        .shadow(.inner(color: .white.opacity(colorScheme == .dark ? 0.12 : 0.72), radius: 1.5, x: 0, y: 1))
                )
            }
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

struct JadeTransientNotice: View {
    let message: String

    var body: some View {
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

struct JadeHelpPopover: View {
    let title: String
    let explanation: String
    let closeTitle: String
    @State private var open = false
    @State private var restoringFocus = false
    @FocusState private var triggerFocused: Bool

    var body: some View {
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

struct JadeLoadingPlaceholder: View {
    let label: String

    var body: some View {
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

struct JadePopoverContent<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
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
struct JadeSheetContainer<HeaderTrailing: View, Content: View, Footer: View>: View {
    let title: String
    var icon: JadeIconName? = nil
    var iconMaterial: JadeMaterial = .celadonJade
    var minWidth: CGFloat = 340
    var idealWidth: CGFloat? = nil
    @ViewBuilder var headerTrailing: () -> HeaderTrailing
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    init(
        title: String,
        icon: JadeIconName? = nil,
        iconMaterial: JadeMaterial = .celadonJade,
        minWidth: CGFloat = 340,
        idealWidth: CGFloat? = nil,
        @ViewBuilder headerTrailing: @escaping () -> HeaderTrailing = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.title = title
        self.icon = icon
        self.iconMaterial = iconMaterial
        self.minWidth = minWidth
        self.idealWidth = idealWidth
        self.headerTrailing = headerTrailing
        self.content = content
        self.footer = footer
    }

    var body: some View {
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
                headerTrailing()
            }

            JadeDivider()

            content()

            JadeDivider()

            HStack(spacing: 10) {
                footer()
            }
        }
        .padding(20)
        .frame(minWidth: minWidth, idealWidth: idealWidth)
        .foregroundStyle(JadePalette.ink)
        .background(JadePalette.milky)
    }
}

/// Sculpted blocking alert dialog replacing macOS native `.alert(...)` (P0).
struct JadeAlertDialog: View {
    let tone: JadeNoticeTone
    var icon: JadeIconName? = nil
    let title: String
    let message: String
    let confirmTitle: String
    var cancelTitle: String? = nil
    var destructive: Bool = false
    var onCancel: (@MainActor () -> Void)? = nil
    let onConfirm: @MainActor () -> Void

    @FocusState private var cancelFocused: Bool

    var body: some View {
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
            JadeButton(
                confirmTitle,
                variant: destructive ? .destructive : .primary,
                action: onConfirm
            )
            .keyboardShortcut(.defaultAction)
        }
        .onAppear {
            if cancelTitle != nil && onCancel != nil {
                cancelFocused = true
            }
        }
    }
}

struct JadeEditSheet<Editor: View>: View {
    let title: String
    let cancelTitle: String
    let saveTitle: String
    let canSave: Bool
    let cancel: () -> Void
    let save: () -> Void
    @ViewBuilder let editor: Editor

    var body: some View {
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
    func jadeSuccessReceipt(_ receipt: Binding<JadeReceiptState>, message: String) -> some View {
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


struct JadeQuickPreviewSheet<Content: View>: View {
    let title: String
    let closeTitle: String
    let dismiss: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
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
