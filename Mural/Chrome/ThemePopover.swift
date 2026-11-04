import MuralKit
import SwiftUI

/// O popover do tema do mural da aba ativa, aberto pelo botão Tema da barra da janela (`WindowToolbar`): a aparência do app
/// (Automática, Clara, Escura), a paleta do mural, que fica guardada no estado de visualização dele, e "Usar o padrão do app",
/// que tira o tema próprio (o padrão em si muda nos Ajustes).
struct ThemePopover: View {
    let session: BoardWindowSession
    let store: ThemeStore
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Claro ou escuro vale para o app inteiro (não só para este mural), como nos Ajustes.
            HStack {
                Text("Aparência")
                Spacer(minLength: 12)
                AppAppearancePicker(identifier: "theme-appearance")
                    .labelsHidden()
                    .fixedSize()
            }
            Divider()
            ThemePalettePicker(
                optionalSelection: Binding(
                    get: { session.themePalette.flatMap(ThemePalette.init(rawValue:)) },
                    // Escolher a paleta que já vale por padrão também grava: o mural passa a ter tema próprio.
                    set: { if let palette = $0 { session.setThemePalette(palette.rawValue) } }
                ),
                identifierPrefix: "theme")
            Divider()
            Button("Usar o padrão do app") {
                session.setThemePalette(nil)
                dismiss()
            }
            .disabled(session.themePalette == nil)
            .accessibilityIdentifier("theme-use-default")
        }
        .padding(16)
        .frame(minWidth: 220)
    }
}
