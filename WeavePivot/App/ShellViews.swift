import SwiftUI

enum ShellHubSidebarTab: String, CaseIterable, Hashable, Identifiable {
    case desk
    case clipboard

    var id: String { rawValue }
}

struct ShellHubView: View {
    let controller: ApplicationController
    @State private var selectedTab: ShellHubSidebarTab = .desk

    var body: some View {
        let _ = controller.state.language
        NavigationSplitView {
            List(ShellHubSidebarTab.allCases, selection: $selectedTab) { tab in
                switch tab {
                case .clipboard:
                    Label {
                        Text(controller.text("island.action.clipboard"))
                    } icon: {
                        WeaveIcons.system(.clipboardHistory)
                            .foregroundStyle(WeaveColorToken.jadeDeep.color)
                    }
                    .tag(tab)
                case .desk:
                    Label {
                        Text(controller.text("island.action.desk"))
                    } icon: {
                        WeaveIcons.feature(.weaveDesk)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 15, height: 15)
                            .foregroundStyle(WeaveColorToken.jadeDeep.color)
                    }
                    .tag(tab)
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 220)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    JadeButton(controller.text("settings.title"), variant: .quiet) {
                        controller.apply(.openSettings)
                    }
                    .keyboardShortcut(",", modifiers: .command)
                    Spacer()
                }
                .padding(.horizontal, CGFloat(WeaveSpacing.sm.rawValue))
                .padding(.vertical, CGFloat(WeaveSpacing.xs.rawValue))
            }
        } detail: {
            switch selectedTab {
            case .desk:
                DeskHubView(
                    store: controller.deskStore,
                    localize: { key in controller.text(key) },
                    onToggleMist: { enabled in controller.setMistEnabled(enabled) }
                )
            case .clipboard:
                ClipboardHubView(store: controller.clipboardStore) { key in
                    controller.text(key)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(controller.automated)
    }
}

struct ShellSettingsView: View {
    let controller: ApplicationController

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

            Toggle(controller.text("clipboard.mode.memoryOnly"), isOn: Binding(
                get: { controller.clipboardStore.isMemoryOnly },
                set: { next in Task { await controller.clipboardStore.setMemoryOnly(next) } }
            ))

            Toggle(controller.text("island.action.mist"), isOn: Binding(
                get: { controller.clipboardStore.mistEnabled },
                set: { controller.setMistEnabled($0) }
            ))

            Text(controller.text("settings.clipboard.retention"))
                .font(WeaveTypography.caption.font)
                .foregroundStyle(WeaveColorToken.textSecondary.color)
        }
        .padding(24)
        .disabled(controller.automated)
    }
}
