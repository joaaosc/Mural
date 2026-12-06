import Foundation
import MuralBook

/// Uma linha do sumário do livro, já achatada e ligada aos capítulos do leitor: o título, o nível (0 é a raiz), o capítulo de
/// destino e a âncora dentro dele. Só valores simples: a lista chega ao painel de leitura sem guardar nada do pacote do livro.
nonisolated struct BookOutlineEntry: Equatable, Identifiable, Sendable {
    /// Posição na lista achatada (também o número do id de acessibilidade da linha).
    let id: Int
    let title: String
    let level: Int
    /// Posição do capítulo na ordem de leitura do leitor; `nil` quando o item aponta para um arquivo que o leitor não mostra
    /// (fora da ordem de leitura, ou que não é XHTML): a linha fica apagada.
    let chapterIndex: Int?
    /// Âncora (`id`) dentro do capítulo, sem o `#`.
    let fragment: String?
    /// A linha seguinte é um nível abaixo: a linha pode ser recolhida.
    let hasChildren: Bool

    static let maxTitleLength = 200
    static let untitled = String(localized: "Sem título", comment: "Entrada do sumário de um livro sem título")

    /// Liga as entradas do sumário aos capítulos do leitor (`chapterPaths`, na ordem de leitura).
    static func entries(from outline: EpubOutline, chapterPaths: [String]) -> [BookOutlineEntry] {
        let chapters = Dictionary(chapterPaths.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let source = outline.entries
        return source.enumerated().map { position, entry in
            let text = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let isParent = source.indices.contains(position + 1) && source[position + 1].level > entry.level
            return BookOutlineEntry(
                id: position, title: text.isEmpty ? untitled : String(text.prefix(maxTitleLength)), level: entry.level,
                chapterIndex: chapters[entry.path], fragment: entry.fragment, hasChildren: isParent)
        }
    }

    /// O primeiro título do sumário de cada capítulo (rótulo dos achados da busca); vazio onde o sumário não cobre.
    static func titles(of entries: [BookOutlineEntry], chapterCount: Int) -> [String] {
        var titles = Array(repeating: "", count: chapterCount)
        for entry in entries {
            if let chapter = entry.chapterIndex, titles.indices.contains(chapter), titles[chapter].isEmpty {
                titles[chapter] = entry.title
            }
        }
        return titles
    }

    /// As linhas à vista, com os filhos das linhas recolhidas (`collapsed`, por id) escondidos.
    static func visible(_ entries: [BookOutlineEntry], collapsed: Set<Int>) -> [BookOutlineEntry] {
        var shown: [BookOutlineEntry] = []
        // Nível da linha recolhida cujos filhos estão sendo pulados.
        var hiding: Int?
        for entry in entries {
            if let level = hiding {
                if entry.level > level { continue }
                hiding = nil
            }
            shown.append(entry)
            if entry.hasChildren, collapsed.contains(entry.id) { hiding = entry.level }
        }
        return shown
    }

    /// A linha do capítulo que se lê agora: a primeira do capítulo mais adiantado que já começou (`chapterIndex <= chapter`).
    /// Capítulo sem linha própria (o sumário só cita o primeiro de cada parte) fica sob a linha da parte em que está.
    static func currentID(in entries: [BookOutlineEntry], chapter: Int) -> Int? {
        var best: BookOutlineEntry?
        for entry in entries {
            guard let index = entry.chapterIndex, index <= chapter else { continue }
            if best.flatMap(\.chapterIndex).map({ index > $0 }) ?? true { best = entry }
        }
        return best?.id
    }

    /// Os ids das linhas que contêm a de `id` (do pai direto até a raiz): abrir o caminho até a linha atual.
    static func ancestorIDs(of id: Int, in entries: [BookOutlineEntry]) -> [Int] {
        guard entries.indices.contains(id) else { return [] }
        var level = entries[id].level
        var ancestors: [Int] = []
        var position = id - 1
        while position >= 0, level > 0 {
            if entries[position].level < level {
                ancestors.append(entries[position].id)
                level = entries[position].level
            }
            position -= 1
        }
        return ancestors
    }
}
