import AppKit
import MuralKit
import SwiftUI

/// Página de um contato: o mesmo cabeçalho do cartão (foto ou monograma, nome, empresa e os botões de ligar, mensagem e e-mail) e,
/// abaixo, todos os telefones e e-mails, cada um com "Copiar" e os botões que abrem a ligação (`tel:`), a mensagem (`sms:`) ou o
/// e-mail (`mailto:`) no app do sistema. Mostra o que o vCard trouxe; o Buvard não consulta o app Contatos.
struct ContactDetailView: View {
    let item: BoardItem
    @Environment(\.readingLayout) private var layout
    @Environment(\.detailTextScale) private var textScale
    @Environment(\.colorScheme) private var colorScheme
    @State private var failure: String?
    @State private var isShowingFailure = false

    var body: some View {
        let contact = item.contact
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let contact {
                    header(contact)
                } else {
                    Text(item.title)
                        .detailFont(.largeTitle, weight: .bold)
                        .accessibilityAddTraits(.isHeader)
                }
                if let contact {
                    section("Telefones", values: contact.phones, actions: [.call, .message])
                    section("E-mails", values: contact.emails, actions: [.email])
                }
            }
            .detailFont(.body)
            .frame(maxWidth: layout.formWidth(scale: textScale), alignment: .leading)
            .padding(.top, 100)
            .padding(.bottom, 110)
            .padding(.horizontal, 40)
            .frame(maxWidth: .infinity)
        }
        .discreetScrollIndicators()
        .alert("Não foi possível abrir", isPresented: $isShowingFailure) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    // MARK: Cabeçalho

    private func header(_ contact: ContactSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 20) {
                ContactAvatar(contact: contact, diameter: 96, maxPixelSize: 480)
                VStack(alignment: .leading, spacing: 4) {
                    Text(contact.displayName)
                        .detailFont(.largeTitle, weight: .bold)
                        .accessibilityAddTraits(.isHeader)
                        .textSelection(.enabled)
                    if let organization = contact.organization, !organization.isEmpty, organization != contact.displayName {
                        Text(organization).detailFont(.title3).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
            let links = contact.quickActions
            if !links.isEmpty {
                HStack(spacing: 10) {
                    ForEach(links) { link in
                        Button {
                            open(link)
                        } label: {
                            Label(link.action.title, systemImage: link.action.symbol)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .tint(Color(ContactTint(name: contact.displayName).accent(dark: colorScheme == .dark)))
                        .help("\(link.action.title): \(link.value)")
                        .accessibilityLabel(link.action.spokenTitle(for: contact.displayName))
                        .accessibilityIdentifier("contact-detail-\(link.action.identifier)")
                    }
                }
            }
        }
    }

    // MARK: Valores

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, values: [LabeledValue], actions: [ContactAction]) -> some View {
        if !values.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).detailFont(.headline)
                ForEach(Array(values.enumerated()), id: \.offset) { _, entry in
                    row(entry, actions: actions)
                }
            }
        }
    }

    private func row(_ entry: LabeledValue, actions: [ContactAction]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let label = entry.label, !label.isEmpty {
                    Text(label).detailFont(.caption).foregroundStyle(.secondary)
                }
                Text(entry.value).detailFont(.body).textSelection(.enabled)
            }
            Spacer(minLength: 12)
            Button("Copiar") { copy(entry.value) }
                .accessibilityLabel("Copiar \(entry.value)")
            ForEach(actions, id: \.self) { action in
                if let link = ContactActionLink.make(action, value: entry.value) {
                    Button(action.title) { open(link) }
                        .accessibilityLabel("\(action.title): \(entry.value)")
                }
            }
        }
    }

    private func open(_ link: ContactActionLink) {
        guard let message = ContactActionOpener.open(link) else { return }
        failure = message
        isShowingFailure = true
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
