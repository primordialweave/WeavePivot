import SwiftUI

/// Brand About page and one-click redacted diagnostics export (`ADR-010`, `ADR-022`).
struct AboutSettingsView: View {
    let controller: ApplicationController

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var diagnosticsCopied = false
    @State private var versionTapCount = 0

    var body: some View {
        let usesEnglishWordmark: Bool = switch controller.state.language {
        case .en: true
        case .zhHans: false
        case .system: !(Locale.preferredLanguages.first?.hasPrefix("zh") ?? false)
        }
        let wordmarkAsset = usesEnglishWordmark ? "brand-weavepivot-wordmark-en" : "brand-weavepivot-wordmark-zh"
        let hideDecorativeArt = reduceTransparency || colorSchemeContrast == .increased
        let isDark = colorScheme == .dark
        let cardShape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        return VStack(spacing: 16) {
            VStack(spacing: 12) {
                if let iconImage = JadeAppIconRenderer.image(
                    for: controller.appearancePreferences.appIconStyle,
                    isDark: isDark
                ) {
                    Image(nsImage: iconImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 78, height: 78)
                        .accessibilityHidden(true)
                } else {
                    JadeBrandMark()
                        .frame(width: 76, height: 76)
                }

                Image(wordmarkAsset)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 30)
                    .foregroundStyle(JadePalette.ink)
                    .accessibilityLabel(controller.text("app.name"))
                    .overlay(alignment: .trailing) {
                        Image("brand-weavepivot-seal-vermilion")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                            .offset(x: 28)
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                    }

                VStack(spacing: 5) {
                    #if DEBUG || WEAVE_DEV_UI
                    Text(controller.text("settings.about.version"))
                        .onTapGesture {
                            versionTapCount += 1
                            if versionTapCount >= 5 {
                                versionTapCount = 0
                                controller.toggleDeveloperMode()
                                let key = controller.developerModeEnabled
                                    ? "settings.about.devModeEnabled"
                                    : "settings.about.devModeDisabled"
                                JadeToastPresenter.shared.show(controller.text(key), tone: .info)
                            }
                        }
                    #else
                    Text(controller.text("settings.about.version"))
                    #endif
                    Text(controller.text("settings.about.copyright"))
                    Text(controller.text("settings.about.localOnly"))
                }
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background {
                if !hideDecorativeArt {
                    Image("bg-celadon-empty")
                        .resizable()
                        .scaledToFill()
                        .opacity(isDark ? 0.08 : 0.24)
                        .clipShape(cardShape)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .jadeSurface(.card, radius: 18)

            JadePill(
                controller.text(diagnosticsCopied ? "settings.about.diagnosticsCopied" : "settings.about.copyDiagnostics"),
                icon: diagnosticsCopied ? .check : .copy,
                emphasis: diagnosticsCopied ? .prominent : .soft,
                height: 38
            ) {
                Task {
                    let json = await controller.buildDiagnosticJSON()
                    controller.writeSuppressedTextToPasteboard(json)
                    diagnosticsCopied = true
                    try? await Task.sleep(for: .seconds(1.5))
                    diagnosticsCopied = false
                }
            }
        }
    }
}
