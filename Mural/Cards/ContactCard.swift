import MuralKit
import SwiftUI

/// Contato no mural: o monograma (ou a foto) sobre a cor do nome, o nome em destaque, a empresa logo abaixo e, no pé, o lugar dos
/// botões de ligar, mandar mensagem e escrever um e-mail (só os que o contato permite). É conteúdo, não controle: papel comum com
/// um véu da cor do nome, sem vidro.
///
/// Os botões não estão aqui: botão dentro do botão do cartão não recebe o clique, então eles moram numa sobreposição do
/// `CardButton` (`ContactCardActions`) que cai exatamente no pé reservado por este desenho (`inset`, `actionSide`). As fontes são
/// fixas, como nas outras miniaturas.
struct ContactCard: View {
    let contact: ContactSnapshot

    /// Recuo do cartão, lado do botão redondo e vão entre eles; o pé do cartão e a sobreposição dos botões usam os mesmos números.
    static let inset: CGFloat = 10
    static let actionSide: CGFloat = 28
    static let actionSpacing: CGFloat = 8

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                ContactAvatar(contact: contact, diameter: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(contact.displayName)
                        .font(CardType.title)
                        .lineLimit(2)
                    if let organization {
                        Text(organization).font(CardType.caption).foregroundStyle(Theme.cardMetadata).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            // O pé dos botões: o espaço existe só quando há o que ligar ou escrever.
            Color.clear.frame(height: contact.quickActions.isEmpty ? 0 : Self.actionSide)
        }
        .padding(Self.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { paper }
        .cardShadow()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    /// A empresa, quando não é o próprio nome mostrado.
    private var organization: String? {
        guard let organization = contact.organization, !organization.isEmpty, organization != contact.displayName else { return nil }
        return organization
    }

    /// O papel com um véu da cor do nome que nasce no canto de cima e some antes do meio: o cartão fica pessoal sem perder o papel.
    private var paper: some View {
        let tint = Color(ContactTint(name: contact.displayName).monogram(dark: colorScheme == .dark).top)
        return ThemeFill(\.paper, in: Theme.cardShape)
            .overlay {
                Theme.cardShape.fill(
                    LinearGradient(
                        colors: [tint.opacity(colorScheme == .dark ? 0.22 : 0.16), tint.opacity(0)],
                        startPoint: .topLeading, endPoint: UnitPoint(x: 0.75, y: 0.8)))
            }
    }

    private var accessibilityText: String {
        ([String(localized: "Contato", comment: "Fala do tipo do cartão de contato"), contact.displayName] + contact.spokenDetails)
            .joined(separator: ", ")
    }
}

#if DEBUG
/// Os cartões como o mural os mostra: o cartão e, por cima, os botões que o `CardButton` põe.
private struct ContactCardRow: View {
    private let contacts = [
        ContactSnapshot(
            givenName: "Beatriz", familyName: "Almeida", organization: "Ateliê Almeida",
            phones: [LabeledValue(label: "celular", value: "+55 21 99999-0000")], emails: [LabeledValue(value: "beatriz@example.com")]),
        ContactSnapshot(organization: "Marcenaria Silva", emails: [LabeledValue(value: "contato@silva.example")]),
        ContactSnapshot(givenName: "Carlos Eduardo", familyName: "Albuquerque de Mello e Souza"),
        ContactSnapshot(givenName: "José", familyName: "Ribeiro", phones: [LabeledValue(value: "(11) 3333-4444")]),
    ]

    var body: some View {
        HStack(spacing: 16) {
            ForEach(contacts, id: \.dedupeKey) { contact in
                ContactCard(contact: contact)
                    .frame(width: 240, height: 120)
                    .overlay(alignment: .bottomLeading) { ContactCardActions(contact: contact, onFailure: { _ in }) }
            }
        }
        .padding(24)
        .background(Theme.canvas)
    }
}

#Preview("Contatos, claro", traits: .fixedLayout(width: 760, height: 150)) {
    ContactCardRow().preferredColorScheme(.light)
}

#Preview("Contatos, escuro", traits: .fixedLayout(width: 760, height: 150)) {
    ContactCardRow().preferredColorScheme(.dark)
}
#endif
