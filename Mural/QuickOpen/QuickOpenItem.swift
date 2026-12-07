import Foundation
import MuralSearch

/// Uma linha possível do Abrir Rápido: um mural, um cartão do mural aberto ou um comando do app.
struct QuickOpenItem: Identifiable {
    enum Kind: String {
        case board
        case card
        case command

        /// Como o VoiceOver diz o tipo da linha.
        var spokenName: LocalizedStringResource {
            switch self {
            case .board: LocalizedStringResource("mural", comment: "Tipo de resultado: quadro de cartões da biblioteca")
            case .card: "cartão"
            case .command: "comando"
            }
        }
    }

    let id: String
    let kind: Kind
    let title: String
    /// Contexto que acompanha o título, mais discreto: a pasta de um cartão, por exemplo.
    let detail: String?
    let symbol: String
    /// O atalho de teclado de um comando, já escrito como no menu ("⇧⌘N").
    let shortcut: String?
    /// O título já normalizado para a busca aproximada: montado uma vez, comparado a cada tecla.
    let candidate: FuzzyMatch.Candidate
    let action: @MainActor () -> Void

    init(
        id: String, kind: Kind, title: String, detail: String? = nil, symbol: String, shortcut: String? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.shortcut = shortcut
        self.candidate = FuzzyMatch.Candidate(title)
        self.action = action
    }
}
