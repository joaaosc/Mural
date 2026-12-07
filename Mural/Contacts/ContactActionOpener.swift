import AppKit
import MuralKit

/// Entrega a ação de um contato ao sistema. A política de endereços externos vale também aqui (só `tel:`, `sms:` e `mailto:`), e
/// o resultado diz o que mostrar à pessoa quando o sistema não abre nada (sem app de e-mail configurado, por exemplo).
@MainActor
enum ContactActionOpener {
    /// A frase do aviso quando o sistema não abriu a ação; `nil` quando abriu.
    static func open(
        _ link: ContactActionLink, opener: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    ) -> String? {
        guard ExternalURLPolicy.allowsOpening(link.url), opener(link.url) else {
            switch link.action {
            case .call: return String(localized: "O Mac não conseguiu iniciar a ligação.")
            case .message: return String(localized: "O Mac não conseguiu abrir o app Mensagens.")
            case .email: return String(localized: "O Mac não conseguiu abrir um app de e-mail.")
            }
        }
        return nil
    }
}
