import Foundation
import MuralKit

extension ItemKind {
    /// A contagem com o nome do tipo, para frases como "2 imagens, 1 vídeo". Uma frase por tipo (singular e plural vêm do catálogo):
    /// o idioma decide o gênero e a concordância.
    func count(_ quantity: Int) -> String {
        switch self {
        case .image: String(localized: "\(quantity) imagens", comment: "Contagem de imagens; o valor é a quantidade")
        case .video: String(localized: "\(quantity) vídeos", comment: "Contagem de vídeos; o valor é a quantidade")
        case .audio: String(localized: "\(quantity) áudios", comment: "Contagem de áudios; o valor é a quantidade")
        case .pdf: String(localized: "\(quantity) PDFs", comment: "Contagem de PDFs; o valor é a quantidade")
        case .book: String(localized: "\(quantity) livros", comment: "Contagem de livros; o valor é a quantidade")
        case .text: String(localized: "\(quantity) notas", comment: "Contagem de notas; o valor é a quantidade")
        case .checklist: String(localized: "\(quantity) listas", comment: "Contagem de listas de tarefas; o valor é a quantidade")
        case .sticky: String(localized: "\(quantity) notas adesivas", comment: "Contagem de notas adesivas; o valor é a quantidade")
        case .link: String(localized: "\(quantity) links", comment: "Contagem de cartões de link; o valor é a quantidade")
        case .reminder: String(localized: "\(quantity) lembretes", comment: "Contagem de lembretes; o valor é a quantidade")
        case .music: String(localized: "\(quantity) músicas", comment: "Contagem de cartões de música; o valor é a quantidade")
        case .contact: String(localized: "\(quantity) contatos", comment: "Contagem de contatos; o valor é a quantidade")
        case .fileReference:
            String(
                localized: "\(quantity) referências a arquivo", comment: "Contagem de referências a arquivos do Mac; o valor é a quantidade"
            )
        case .appLink:
            String(localized: "\(quantity) cartões de app", comment: "Contagem de cartões de apps da Apple; o valor é a quantidade")
        case .table: String(localized: "\(quantity) tabelas", comment: "Contagem de tabelas; o valor é a quantidade")
        case .plot: String(localized: "\(quantity) funções", comment: "Contagem de cartões de função; o valor é a quantidade")
        case .folder: String(localized: "\(quantity) pastas", comment: "Contagem de pastas; o valor é a quantidade")
        }
    }

    /// Resumo do conteúdo de uma pasta, na ordem dos tipos ("2 imagens, 1 nota").
    static func summary(of items: [BoardItem]) -> String {
        guard !items.isEmpty else { return String(localized: "Vazia", comment: "Resumo do conteúdo de uma pasta sem nada dentro") }
        var quantities: [ItemKind: Int] = [:]
        quantities.reserveCapacity(allCases.count)
        for item in items {
            quantities[item.kind, default: 0] += 1
        }
        return
            allCases
            .compactMap { kind in
                let quantity = quantities[kind, default: 0]
                return quantity > 0 ? kind.count(quantity) : nil
            }
            .joined(separator: ", ")
    }

    /// Aviso mostrado antes de apagar um cartão. `childCount` conta os itens de todos os níveis da pasta.
    static func deleteWarning(for item: BoardItem, childCount: Int) -> String {
        if item.kind == .link {
            return String(
                localized: "O cartão e a prévia guardada pelo Buvard serão removidos. A página original não é afetada.",
                comment: "Aviso antes de apagar um cartão de link")
        }
        if item.kind == .reminder {
            return String(
                localized: "O cartão será removido. O lembrete no app Lembretes não é afetado.",
                comment: "Aviso antes de apagar um cartão de lembrete. Lembretes é o app da Apple: use o nome dele no seu idioma.")
        }
        if item.kind == .contact {
            return String(
                localized: "O cartão será removido. O contato no app Contatos não é afetado.",
                comment: "Aviso antes de apagar um cartão de contato. Contatos é o app da Apple: use o nome dele no seu idioma.")
        }
        if item.kind == .music {
            return String(
                localized: "O cartão será removido. O item no app Música não é afetado.",
                comment: "Aviso antes de apagar um cartão de música. Música é o app da Apple: use o nome dele no seu idioma.")
        }
        if item.kind == .fileReference {
            return String(
                localized: "O cartão será removido. O arquivo original não é tocado.",
                comment: "Aviso antes de apagar uma referência a arquivo do Mac")
        }
        if item.kind == .appLink {
            return String(
                localized: "O cartão será removido. O item no app de origem não é afetado.",
                comment: "Aviso antes de apagar um cartão de app da Apple")
        }
        guard item.kind == .folder else {
            return String(
                localized: "O cartão e o arquivo guardado pelo Buvard serão removidos. O arquivo original não é tocado.",
                comment: "Aviso antes de apagar um cartão com arquivo guardado (foto, vídeo, PDF, áudio, livro)")
        }
        return switch childCount {
        case 0: String(localized: "A pasta vazia será removida.", comment: "Aviso antes de apagar uma pasta sem nada dentro")
        default:
            String(
                localized: "A pasta e os \(childCount) itens dentro dela serão removidos.",
                comment: "Aviso antes de apagar uma pasta; o valor é quantos itens há dentro, de todos os níveis")
        }
    }

    /// Aviso mostrado antes de apagar vários cartões marcados: conta o que as pastas levam junto.
    static func deleteWarning(forSelection items: [BoardItem], childCount: (UUID) -> Int) -> String {
        let folders = items.filter { $0.kind == .folder }
        guard !folders.isEmpty else {
            return String(
                localized: "Os arquivos guardados pelo Buvard serão removidos; os originais não são tocados.",
                comment: "Aviso antes de apagar vários cartões marcados, sem pastas")
        }
        let inside = folders.reduce(0) { $0 + childCount($1.id) }
        let marked = ItemKind.folder.count(folders.count)
        guard inside > 0 else {
            return String(
                localized: """
                    Inclui \(marked) sem nada dentro. \
                    Os arquivos guardados pelo Buvard serão removidos; os originais não são tocados.
                    """,
                comment: "Aviso antes de apagar vários cartões marcados. O valor é a contagem de pastas, como 2 pastas.")
        }
        let contents = String(localized: "\(inside) itens", comment: "Quantos itens há numa pasta; o valor é a contagem")
        return String(
            localized: """
                Inclui \(marked) com \(contents) dentro, que também serão removidos. \
                Os arquivos guardados pelo Buvard serão removidos; os originais não são tocados.
                """,
            comment: "Aviso antes de apagar vários cartões marcados. Os valores são a contagem de pastas e a de itens dentro delas.")
    }
}
