import Foundation
import SwiftUI

/// A última página: três fatos curtos sobre onde ficam os murais e, embaixo, a grade de paletas dos Ajustes para escolher o tema
/// antes de começar. A escolha é opcional: o tema padrão continua valendo se a pessoa não tocar na grade.
struct WelcomePrivacyDemo: View {
    var body: some View {
        VStack(spacing: 24) {
            HStack(alignment: .top, spacing: 24) {
                fact(
                    "internaldrive", title: String(localized: "Murais no seu Mac"),
                    text: String(localized: "Os murais são salvos neste computador e podem ter cópias no iCloud."))
                fact(
                    "icloud", title: String(localized: "Sincronização pelo iCloud"),
                    text: String(localized: "Os murais sincronizados ou compartilhados usam sua conta do iCloud."))
                fact(
                    "hand.raised", title: String(localized: "Conteúdo da internet"),
                    text: String(localized: "Prévias de links, mapas, livros, música e tempo consultam serviços online."))
            }
            VStack(spacing: 12) {
                Text("Escolha um tema, se quiser").font(.headline)
                ThemePalettePicker(selection: Bindable(ThemeStore.shared).defaultPalette, identifierPrefix: "welcome-theme")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func fact(_ symbol: String, title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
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
        .accessibilityLabel(
            String(
                localized: "\(title). \(text)",
                comment: "Título e descrição de um recurso de privacidade, lidos juntos pelo VoiceOver."
            )
        )
    }
}
