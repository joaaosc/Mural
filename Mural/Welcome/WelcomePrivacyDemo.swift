import SwiftUI

/// A última página: três fatos curtos sobre onde ficam os murais e, embaixo, a grade de paletas dos Ajustes para escolher o tema
/// antes de começar. A escolha é opcional: o tema padrão continua valendo se a pessoa não tocar na grade.
struct WelcomePrivacyDemo: View {
    var body: some View {
        VStack(spacing: 20) {
            HStack(alignment: .top, spacing: 24) {
                fact(
                    "internaldrive", title: "Tudo fica no seu Mac",
                    text: "Os murais são guardados neste computador, só com você.")
                fact(
                    "icloud", title: "O iCloud é opcional",
                    text: "Ligue só se quiser ver os murais em outros Macs. Desligado, nada sai daqui.")
                fact(
                    "hand.raised", title: "A internet, só com a sua permissão",
                    text: "O que vem de fora só é buscado na rede depois que você permitir.")
            }
            VStack(spacing: 10) {
                Text("Escolha um tema, se quiser").font(.headline)
                ThemePalettePicker(selection: Bindable(ThemeStore.shared).defaultPalette, identifierPrefix: "welcome-theme")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func fact(_ symbol: String, title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(title).font(.headline)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(text)")
    }
}
