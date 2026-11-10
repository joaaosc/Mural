import MuralKit
import SwiftUI

/// Os botões redondos de ligar, mandar mensagem e escrever um e-mail, no pé do cartão de contato. Ficam numa sobreposição do
/// `CardButton`, fora do botão do cartão (botão dentro de botão não recebe o clique), no lugar que `ContactCard` reserva. O cartão
/// inteiro continua abrindo a página do contato.
///
/// Somem com o mural muito afastado: abaixo de `minimumZoom` o botão ficaria menor que o ponteiro e só atrapalharia.
struct ContactCardActions: View {
    let contact: ContactSnapshot
    /// Chamado com a frase do aviso quando o sistema não abre a ação.
    let onFailure: (String) -> Void

    @Environment(\.canvasZoom) private var canvasZoom

    /// O zoom abaixo do qual os botões não aparecem (28 pt × 0,6 ≈ 17 pt na tela).
    static let minimumZoom: CGFloat = 0.6

    var body: some View {
        let links = contact.quickActions
        if !links.isEmpty, canvasZoom >= Self.minimumZoom {
            HStack(spacing: ContactCard.actionSpacing) {
                ForEach(links) { link in
                    ContactActionButton(link: link, name: contact.displayName, tint: ContactTint(name: contact.displayName)) {
                        if let failure = ContactActionOpener.open(link) { onFailure(failure) }
                    }
                }
            }
            .padding(ContactCard.inset)
        }
    }
}

/// Um botão redondo de 28 pt, com o ícone na cor do nome sobre um véu da mesma cor. Cor de ícone com contraste sobre o papel nos
/// dois modos (`ContactTint.accent`); com "Aumentar contraste" ganha contorno.
struct ContactActionButton: View {
    let link: ContactActionLink
    let name: String
    let tint: ContactTint
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let accent = Color(tint.accent(dark: colorScheme == .dark))
        Button(action: action) {
            Image(systemName: link.action.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: ContactCard.actionSide, height: ContactCard.actionSide)
        }
        .buttonStyle(RoundActionStyle(accent: accent, isIncreasedContrast: contrast == .increased, reduceMotion: reduceMotion))
        .help("\(link.action.title): \(link.value)")
        .accessibilityLabel(link.action.spokenTitle(for: name))
        .accessibilityIdentifier(link.action.identifier)
    }
}

/// O visual do botão redondo: véu da cor, mais forte enquanto pressionado, e um leve encolher (sem ele com Reduzir Movimento).
private struct RoundActionStyle: ButtonStyle {
    let accent: Color
    let isIncreasedContrast: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(accent.opacity(configuration.isPressed ? 0.30 : 0.15), in: .circle)
            .overlay { Circle().strokeBorder(accent.opacity(isIncreasedContrast ? 0.9 : 0), lineWidth: 1) }
            .contentShape(.circle)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: configuration.isPressed)
    }
}
