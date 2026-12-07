import Foundation
import MuralKit

/// Como a barra lateral agrupa os murais. Com uma busca, só os que casam com o texto, numa seção só (pastas e favoritos não
/// valem ali: a busca procura em todos). Sem busca, nesta ordem:
///
/// 1. "Murais abertos": os das abas desta janela, na ordem das abas.
/// 2. "Favoritos": na ordem em que foram favoritados.
/// 3. Uma seção por pasta de murais, na ordem de criação, mesmo vazia (para a pessoa poder arrastar murais para ela).
/// 4. "Recentes": os cinco atualizados há menos tempo, só quando ainda sobra algo para a lista geral.
/// 5. "Outros murais": os demais sem pasta, em ordem alfabética. Ela se chama "Murais" quando é a única seção.
///
/// Uma seção recolhida (`LibraryOrganization.collapsedSections`) continua na lista, com os murais e a contagem, mas a barra
/// mostra só o cabeçalho. A busca não recolhe nada.
///
/// Abertos e favoritos são atalhos: um mural aberto ou favorito que está numa pasta aparece também na pasta, porque é lá que a
/// pessoa o guardou. Fora dos atalhos, cada mural aparece uma vez só: na pasta dele, em "Recentes" ou em "Outros murais".
///
/// Fica fora da view para a regra poder ser testada.
struct SidebarSections: Equatable {
    /// O que a seção agrupa: dá o ícone, o menu de contexto e o identificador estável.
    enum Kind: Equatable {
        case open
        case favorites
        case folder(BoardFolder)
        case recent
        case others
        case results
    }

    struct Section: Equatable, Identifiable {
        /// Identificador estável, o mesmo gravado em `LibraryOrganization.collapsedSections`.
        let id: String
        let kind: Kind
        let title: String
        let entries: [BoardLibraryEntry]
        /// A barra mostra só o cabeçalho.
        var isCollapsed = false
    }

    /// Quantos murais entram em "Recentes".
    static let recentLimit = 5

    static let openID = "open"
    static let favoritesID = "favorites"
    static let recentID = "recent"
    static let othersID = "others"
    static let resultsID = "results"

    static func folderID(_ folder: UUID) -> String { LibraryOrganization.sectionID(forFolder: folder) }

    let sections: [Section]

    /// - Parameters:
    ///   - entries: os murais da biblioteca, na ordem em que ela os lista.
    ///   - openRoutes: as rotas das abas abertas, na ordem das abas.
    ///   - query: o texto da busca; em branco, não há busca.
    ///   - organization: favoritos e pastas de murais.
    init(entries: [BoardLibraryEntry], openRoutes: [BoardRoute], query: String, organization: LibraryOrganization = .empty) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let matches = entries.filter { $0.manifest.name.localizedStandardContains(trimmed) }
            sections =
                matches.isEmpty
                ? []
                : [
                    Section(
                        id: Self.resultsID, kind: .results,
                        title: String(localized: "Resultados", comment: "Cabeçalho da seção com os resultados da busca"),
                        entries: Self.alphabetical(matches))
                ]
            return
        }
        var sections: [Section] = []
        let byID = Dictionary(entries.map { ($0.manifest.id, $0) }, uniquingKeysWith: { first, _ in first })

        // Atalhos: não tiram o mural do lugar onde ele mora.
        let open = openRoutes.compactMap { route in entries.first { $0.route == route } }
        if !open.isEmpty {
            sections.append(
                Section(
                    id: Self.openID, kind: .open,
                    title: String(localized: "Murais abertos", comment: "Cabeçalho da seção de murais em abas abertas"),
                    entries: open))
        }
        let favorites = organization.favorites.compactMap { byID[$0] }
        if !favorites.isEmpty {
            sections.append(
                Section(
                    id: Self.favoritesID, kind: .favorites,
                    title: String(localized: "Favoritos", comment: "Cabeçalho da seção de murais favoritos"),
                    entries: favorites))
        }

        // Lugares: cada mural fica na pasta dele ou, sem pasta, em "Recentes" ou "Outros murais".
        var placed: Set<BoardID> = []
        for folder in organization.folders {
            let inside = folder.boardIDs.compactMap { byID[$0] }
            placed.formUnion(inside.map(\.manifest.id))
            sections.append(Section(id: Self.folderID(folder.id), kind: .folder(folder), title: folder.name, entries: inside))
        }
        // Os abertos e os favoritos sem pasta já estão à vista lá em cima; repeti-los na lista geral só a alongaria.
        let shortcuts = Set((open + favorites).map(\.manifest.id))
        var remaining = entries.filter { !placed.contains($0.manifest.id) && !shortcuts.contains($0.manifest.id) }

        let recent = Array(remaining.sorted { $0.manifest.updatedAt > $1.manifest.updatedAt }.prefix(Self.recentLimit))
        // Só vale a pena separar os recentes quando ainda sobra algo para a lista geral.
        if remaining.count > Self.recentLimit, !recent.isEmpty {
            sections.append(
                Section(
                    id: Self.recentID, kind: .recent,
                    title: String(localized: "Recentes", comment: "Cabeçalho da seção de murais recentes"), entries: recent))
            remaining.removeAll { entry in recent.contains { $0.route == entry.route } }
        }

        if !remaining.isEmpty {
            // "Outros" só faz sentido se já há outra seção acima; sozinha, a lista é simplesmente "Murais".
            let title =
                sections.isEmpty
                ? String(localized: "Murais", comment: "Cabeçalho da lista geral de murais")
                : String(localized: "Outros murais", comment: "Cabeçalho da seção com os outros murais")
            sections.append(Section(id: Self.othersID, kind: .others, title: title, entries: Self.alphabetical(remaining)))
        }
        for index in sections.indices {
            sections[index].isCollapsed = organization.isCollapsed(sections[index].id)
        }
        self.sections = sections
    }

    private static func alphabetical(_ entries: [BoardLibraryEntry]) -> [BoardLibraryEntry] {
        entries.sorted { $0.manifest.name.localizedStandardCompare($1.manifest.name) == .orderedAscending }
    }
}
