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
        case .warning: .bell
        case .error: .shield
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
    let tone: JadeNoticeTone
    let message: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { messageView; Spacer(minLength: 4); actionButton }
            VStack(alignment: .leading, spacing: 8) { messageView; actionButton }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.inset, radius: 12)
    }

    private var messageView: some View {
        HStack(spacing: 8) {
            JadeIcon(name: tone.icon, size: 20, style: .relief, material: tone.material)
            Text(message).font(JadeTypography.label).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actionButton: some View {
        JadePill(actionTitle, emphasis: .soft, height: 30, horizontalPadding: 10, action: action)
    }
}

struct JadeTransientNotice: View {
    let message: String

    var body: some View {
        HStack(spacing: 7) {
            JadeIcon(name: .checkCircle, size: 20, style: .relief, material: .imperialEmerald)
            Text(message).font(JadeTypography.captionMedium)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .jadeSurface(.card, radius: 16)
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
        JadeCircleButton(icon: .help, label: title, size: 32) { restoringFocus = false; open = true }
            .focusable()
            .focused($triggerFocused)
            .popover(isPresented: $open) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title).font(JadeTypography.cardTitleProminent).accessibilityAddTraits(.isHeader)
                    Text(explanation).font(JadeTypography.label).fixedSize(horizontal: false, vertical: true)
                    JadePill(closeTitle, height: 28) { restoringFocus = true; open = false }
                        .keyboardShortcut(.cancelAction)
                }
                .padding(14)
                .frame(width: 286, alignment: .leading)
            }
            .onChange(of: open) { _, shown in if !shown && restoringFocus { triggerFocused = true } }
    }
}

struct JadeLoadingPlaceholder: View {
    let label: String

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 8).frame(width: 42, height: 38)
            VStack(alignment: .leading, spacing: 6) {
                Capsule().frame(maxWidth: 148).frame(height: 8)
                Capsule().frame(maxWidth: 94).frame(height: 6)
            }
            Spacer()
        }
        .foregroundStyle(JadePalette.celadonMist)
        .padding(8)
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
        .background(JadePalette.milky)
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
        VStack(alignment: .leading, spacing: 13) {
            JadeSectionHeader(title, showsRule: true)
            editor
            HStack {
                Spacer()
                JadePill(cancelTitle, height: 32, action: cancel).keyboardShortcut(.cancelAction)
                JadePill(saveTitle, icon: .check, emphasis: .prominent, height: 32, action: save)
                    .disabled(!canSave)
                    .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(20)
        .frame(minWidth: 330, idealWidth: 400)
        .foregroundStyle(JadePalette.ink)
        .background(JadePalette.milky)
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
        VStack(alignment: .leading, spacing: 14) {
            JadeSectionHeader(title, showsRule: true)
            content
            JadePill(closeTitle, height: 32, action: dismiss)
                .keyboardShortcut(.space, modifiers: [])
        }
        .padding(20)
        .frame(minWidth: 340)
        .onExitCommand(perform: dismiss)
    }
}
