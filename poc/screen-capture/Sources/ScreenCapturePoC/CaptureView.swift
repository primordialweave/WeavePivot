import SwiftUI

enum L10n {
    static func text(_ key: String) -> String { NSLocalizedString(key, bundle: .module, comment: "Capture PoC") }
}

struct CaptureView: View {
    @ObservedObject var model: CaptureModel
    @FocusState private var actionFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Button(L10n.text("capture.select")) { model.beginRegion() }
                    .focused($actionFocused)
                if model.image != nil {
                    Button(L10n.text("capture.copy")) { model.copy() }
                    Button(L10n.text("capture.save")) { model.save() }
                }
                Spacer()
                Button(L10n.text("capture.cancel")) { model.cancel() }.keyboardShortcut(.escape, modifiers: [])
            }
            .disabled(model.automated)
            if model.session.phase == .permissionNeeded {
                Text(L10n.text("permission.explain"))
                HStack {
                    Button(L10n.text("permission.request")) { model.requestPermission() }
                    Button(L10n.text("permission.settings")) { model.openSettings() }
                    Button(L10n.text("permission.retry")) { model.beginRegion() }
                }.disabled(model.automated)
            }
            if let message = model.message { Text(message).foregroundStyle(.secondary) }
            if let image = model.image {
                Image(image, scale: 1, label: Text(L10n.text("capture.preview"))).resizable().scaledToFit()
            } else if model.session.phase == .capturing {
                ProgressView().accessibilityLabel(L10n.text("capture.progress"))
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(minWidth: 560, minHeight: 360)
        .onAppear { actionFocused = !model.automated }
    }
}
