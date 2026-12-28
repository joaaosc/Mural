import Foundation
import MuralKit

extension ItemKind {
    /// Nome do tipo nos botões de criar.
    var creationTitle: String {
        switch self {
        case .text: String(localized: "Nota", comment: "Tipo de cartão, nos botões de criar")
        case .sticky: String(localized: "Nota adesiva", comment: "Tipo de cartão: nota adesiva")
        case .checklist: String(localized: "Lista", comment: "Tipo de cartão: lista de tarefas")
        case .image: String(localized: "Imagem", comment: "Tipo de cartão")
        case .video: String(localized: "Vídeo", comment: "Tipo de cartão")
        case .audio: String(localized: "Áudio", comment: "Tipo de cartão")
        case .pdf: "PDF"
        case .book: String(localized: "Livro", comment: "Tipo de cartão")
        case .folder: String(localized: "Pasta", comment: "Tipo de cartão: pasta que guarda outros cartões")
        case .link: String(localized: "Link", comment: "Tipo de cartão: endereço da web")
        case .reminder: String(localized: "Lembrete", comment: "Tipo de cartão: lembrete do app Lembretes")
        case .music: "Apple Music"
        case .contact: String(localized: "Contato", comment: "Tipo de cartão: contato do app Contatos")
        case .fileReference: String(localized: "Referência a arquivo", comment: "Tipo de cartão: aponta para um arquivo ou pasta do Mac")
        case .appLink: String(localized: "Cartão de app", comment: "Tipo de cartão: atalho para um app da Apple")
        case .table: String(localized: "Tabela", comment: "Tipo de cartão: tabela de dados, que também pode aparecer como gráfico")
        case .plot: String(localized: "Função", comment: "Tipo de cartão: gráfico de funções digitadas, como a*sin(x)")
        }
    }

    /// Símbolo do tipo nos botões de criar.
    var creationSymbol: String {
        switch self {
        case .text: "text.document"
        case .sticky: "square.text.square"
        case .checklist: "checklist"
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        case .pdf: "richtext.page"
        case .book: "richtext.page"
        case .folder: "folder"
        case .link: "link"
        case .reminder: "checklist.checked"
        case .music: "music.note"
        case .contact: "person.crop.circle"
        case .fileReference: "document"
        case .appLink: "app"
        case .table: "tablecells"
        case .plot: "function"
        }
    }
}
