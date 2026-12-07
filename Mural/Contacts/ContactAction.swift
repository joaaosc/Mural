import Foundation
import MuralKit

/// Uma ação rápida do contato: ligar, mandar mensagem ou escrever um e-mail. Cada uma abre o app do sistema pelo esquema de URL
/// (`ContactDialing`).
nonisolated enum ContactAction: String, CaseIterable, Sendable {
    case call, message, email

    var symbol: String {
        switch self {
        case .call: "phone.fill"
        case .message: "message.fill"
        case .email: "envelope.fill"
        }
    }

    /// O nome curto, para a dica de ferramenta e para o botão com texto da página.
    var title: String {
        switch self {
        case .call: String(localized: "Ligar", comment: "Ação rápida de contato")
        case .message: String(localized: "Mensagem", comment: "Ação rápida de contato")
        case .email: String(localized: "E-mail", comment: "Ação rápida de contato")
        }
    }

    /// O rótulo falado, com o nome da pessoa: "Ligar para Ana".
    func spokenTitle(for name: String) -> String {
        switch self {
        case .call: String(localized: "Ligar para \(name)", comment: "Rótulo falado da ação de ligar; valor: nome da pessoa")
        case .message:
            String(localized: "Enviar mensagem para \(name)", comment: "Rótulo falado da ação de enviar mensagem; valor: nome da pessoa")
        case .email: String(localized: "Escrever para \(name)", comment: "Rótulo falado da ação de escrever e-mail; valor: nome da pessoa")
        }
    }

    /// O id estável, para os testes de interface.
    var identifier: String { "contact-action-\(rawValue)" }
}

/// Uma ação já resolvida para o contato: o endereço validado que ela abre e o valor, como o contato o guarda, para a dica.
nonisolated struct ContactActionLink: Identifiable, Equatable, Sendable {
    let action: ContactAction
    let url: URL
    let value: String
    var id: ContactAction { action }
}

extension ContactActionLink {
    /// A ação resolvida para um valor (telefone ou e-mail), ou `nil` se o valor não passa pela validação do endereço.
    nonisolated static func make(_ action: ContactAction, value: String) -> ContactActionLink? {
        let url: URL? =
            switch action {
            case .call: ContactDialing.telURL(value)
            case .message: ContactDialing.smsURL(value)
            case .email: ContactDialing.mailURL(value)
            }
        return url.map { ContactActionLink(action: action, url: $0, value: value) }
    }
}

extension ContactSnapshot {
    /// As ações que este contato permite, na ordem ligar, mensagem e e-mail: só as que têm um valor válido (o primeiro telefone ou
    /// e-mail que passa pela validação). Contato sem telefone nem e-mail não tem nenhuma.
    nonisolated var quickActions: [ContactActionLink] {
        [
            phones.lazy.compactMap { ContactActionLink.make(.call, value: $0.value) }.first,
            phones.lazy.compactMap { ContactActionLink.make(.message, value: $0.value) }.first,
            emails.lazy.compactMap { ContactActionLink.make(.email, value: $0.value) }.first,
        ].compactMap { $0 }
    }
}
