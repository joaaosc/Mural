import Foundation
import MuralKit

/// Os textos de acessibilidade de um cartão embutido numa nota. Funções puras, para serem conferidas sem desenhar nada.
enum EmbeddedCardWording {
    /// O nome do tipo, como a leitura de tela o diz.
    static func kindName(of card: EmbeddedCard) -> String {
        switch card {
        case .music: String(localized: "Música", comment: "Fala do tipo de um cartão embutido numa nota")
        case .reminder: String(localized: "Lembrete", comment: "Fala do tipo de um cartão embutido numa nota")
        case .link: String(localized: "Link", comment: "Fala do tipo de um cartão embutido numa nota")
        case .contact: String(localized: "Contato", comment: "Fala do tipo de um cartão embutido numa nota")
        }
    }

    /// "<tipo>, <título>": "Música, Abbey Road".
    static func label(for card: EmbeddedCard, title: String) -> String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? kindName(of: card) : "\(kindName(of: card)), \(name)"
    }

    /// A segunda linha da tira (`EmbeddedCardStrip`): o artista, a data ou a lista do lembrete, o site, a organização ou o contato
    /// da pessoa. `nil` quando não há o que dizer.
    static func detail(for card: EmbeddedCard, now: Date = .now) -> String? {
        switch card {
        case .music(let music):
            return music.subtitle.flatMap { $0.isEmpty ? nil : $0 } ?? music.detailLine
        case .reminder(let reminder):
            if reminder.isMissing {
                return String(localized: "Apagado no Lembretes", comment: "Cartão embutido: o lembrete foi apagado no app Lembretes")
            }
            return reminder.dueDescription(now: now)?.text ?? (reminder.listTitle.isEmpty ? nil : reminder.listTitle)
        case .link(let link):
            return link.displaySiteName
        case .contact(let contact):
            let organization = contact.organization.flatMap { $0.isEmpty || $0 == contact.displayName ? nil : $0 }
            return organization ?? contact.primaryPhone ?? contact.primaryEmail
        }
    }

    /// O que o botão faz; `nil` para o cartão que só mostra o estado (lembrete e contato).
    static func hint(for card: EmbeddedCard) -> String? {
        switch card {
        case .music: String(localized: "Toca ou pausa no Apple Music.", comment: "Dica falada de um cartão de música embutido numa nota")
        case .link: String(localized: "Abre o endereço no navegador.", comment: "Dica falada de um cartão de link embutido numa nota")
        case .reminder, .contact: nil
        }
    }

    /// O valor de acessibilidade da música embutida: "tocando", "pausado" ou nada.
    static func playbackValue(for phase: MusicCardPhase) -> String {
        switch phase {
        case .playing: String(localized: "tocando", comment: "Valor falado de uma música embutida que está tocando")
        case .paused: String(localized: "pausado", comment: "Valor falado de uma música embutida em pausa")
        case .idle, .loading: ""
        }
    }
}
