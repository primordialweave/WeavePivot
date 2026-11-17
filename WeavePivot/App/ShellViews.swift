import SwiftUI

struct ShellHubView: View {
    @ObservedObject var controller: ApplicationController
    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "square.stack.3d.up").font(.largeTitle).accessibilityHidden(true)
            Text(controller.text("app.name")).font(.title2)
            Button { controller.apply(.openSettings) } label: {
                Label(controller.text("settings.title"), systemImage: "gearshape")
            }.keyboardShortcut(",", modifiers: .command)
            Spacer()
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).disabled(controller.automated)
    }
}

struct ShellSettingsView: View {
    @ObservedObject var controller: ApplicationController
    var body: some View {
        Form {
            Picker(controller.text("settings.language"), selection: Binding(
                get: { controller.state.language },
                set: { controller.apply(.chooseLanguage($0)) }
            )) {
                Text(controller.text("language.system")).tag(ShellLanguage.system)
                Text("English").tag(ShellLanguage.en)
                Text("简体中文").tag(ShellLanguage.zhHans)
            }
        }.padding(24).disabled(controller.automated)
    }
}
