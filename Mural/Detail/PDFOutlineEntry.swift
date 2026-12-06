import Foundation
import PDFKit

/// Uma linha do sumário do PDF, já achatada: o título, o nível (0 é a raiz) e a página de destino. Só valores simples: a lista é
/// entregue ao painel de leitura sem guardar nada do `PDFKit`.
struct PDFOutlineEntry: Equatable, Identifiable, Sendable {
    /// Posição na lista achatada (também o número do id de acessibilidade da linha).
    let id: Int
    let title: String
    let level: Int
    /// Índice da página de destino, a partir de 0; `nil` quando o item não aponta para uma página do documento.
    let pageIndex: Int?

    /// Tetos de um sumário vindo de fora: o arquivo pode ser de um .mural alheio, e um sumário gigante não pode travar o painel.
    static let maxLevels = 8
    static let maxEntries = 2_000
    static let maxTitleLength = 200
    static let untitled = String(localized: "Sem título", comment: "Entrada do sumário de um PDF sem título")

    /// Achata o sumário em profundidade (a ordem em que ele é lido), parando nos tetos. `root` é o `outlineRoot` do documento, que
    /// é só um contêiner sem rótulo; `nil` (PDF sem sumário) dá lista vazia.
    static func flatten(
        _ root: PDFOutline?, in document: PDFDocument, maxLevels: Int = PDFOutlineEntry.maxLevels,
        maxEntries: Int = PDFOutlineEntry.maxEntries
    ) -> [PDFOutlineEntry] {
        guard let root else { return [] }
        var entries: [PDFOutlineEntry] = []
        func visit(_ parent: PDFOutline, level: Int) {
            for position in 0..<parent.numberOfChildren {
                guard entries.count < maxEntries else { return }
                guard let child = parent.child(at: position) else { continue }
                entries.append(
                    PDFOutlineEntry(
                        id: entries.count, title: title(of: child), level: level,
                        pageIndex: pageIndex(of: child, in: document)))
                if level + 1 < maxLevels { visit(child, level: level + 1) }
            }
        }
        visit(root, level: 0)
        return entries
    }

    private static func title(of outline: PDFOutline) -> String {
        let text = outline.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? untitled : String(text.prefix(maxTitleLength))
    }

    /// O destino vem direto do item ou da ação de ir a uma página; os dois formatos aparecem em PDFs reais.
    private static func pageIndex(of outline: PDFOutline, in document: PDFDocument) -> Int? {
        let destination = outline.destination ?? (outline.action as? PDFActionGoTo)?.destination
        guard let page = destination?.page else { return nil }
        let index = document.index(for: page)
        return (0..<document.pageCount).contains(index) ? index : nil
    }
}
