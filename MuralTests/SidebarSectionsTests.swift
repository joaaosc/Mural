import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Seções da barra lateral")
@MainActor
struct SidebarSectionsTests {
    private let now = Date(timeIntervalSinceReferenceDate: 1_000_000)

    private func entry(_ name: String, daysAgo: Double = 0) -> BoardLibraryEntry {
        let id = BoardID()
        return BoardLibraryEntry(
            manifest: BoardManifest(id: id, name: name, updatedAt: now.addingTimeInterval(-daysAgo * 86_400)),
            route: .saved(id))
    }

    private func names(_ section: SidebarSections.Section) -> [String] { section.entries.map(\.manifest.name) }

    @Test("Poucos murais: uma lista só, em ordem alfabética")
    func fewBoardsStayInOneSection() {
        let sections = SidebarSections(entries: [entry("Viagem"), entry("Casa"), entry("Ideias")], openRoutes: [], query: "").sections
        #expect(sections.map(\.id) == ["others"])
        #expect(sections.map(\.title) == ["Murais"])
        #expect(names(sections[0]) == ["Casa", "Ideias", "Viagem"])
    }

    @Test("Os abertos nesta janela vêm primeiro, na ordem das abas, e não se repetem")
    func openBoardsComeFirst() {
        let casa = entry("Casa")
        let viagem = entry("Viagem")
        let sections = SidebarSections(entries: [casa, viagem, entry("Ideias")], openRoutes: [viagem.route, casa.route], query: "")
            .sections
        #expect(sections.map(\.id) == ["open", "others"])
        #expect(sections.map(\.title) == ["Murais abertos", "Outros murais"])
        #expect(names(sections[0]) == ["Viagem", "Casa"])
        #expect(names(sections[1]) == ["Ideias"])
    }

    @Test("Com muitos murais, os cinco mais recentes ganham a própria seção")
    func recentsAppearWithManyBoards() {
        let entries = (0..<8).map { entry("Mural \($0)", daysAgo: Double($0)) }
        let sections = SidebarSections(entries: entries.shuffled(), openRoutes: [], query: "").sections
        #expect(sections.map(\.id) == ["recent", "others"])
        #expect(sections.map(\.title) == ["Recentes", "Outros murais"])
        #expect(names(sections[0]) == ["Mural 0", "Mural 1", "Mural 2", "Mural 3", "Mural 4"])
        #expect(names(sections[1]) == ["Mural 5", "Mural 6", "Mural 7"])
    }

    @Test("A busca ignora maiúsculas e acentos e devolve uma seção só")
    func searchFiltersByName() {
        let entries = [entry("Férias 2026"), entry("Casa"), entry("ferias antigas")]
        let sections = SidebarSections(entries: entries, openRoutes: [entries[1].route], query: "  ferias ").sections
        #expect(sections.map(\.id) == ["results"])
        #expect(names(sections[0]) == ["Férias 2026", "ferias antigas"])
    }

    @Test("Busca sem resultado não tem seção nenhuma")
    func searchWithoutMatches() {
        #expect(SidebarSections(entries: [entry("Casa")], openRoutes: [], query: "xyz").sections.isEmpty)
    }

    @Test("Favoritos vêm logo depois dos abertos, na ordem em que foram favoritados")
    func favoritesFollowOpenBoards() {
        let casa = entry("Casa")
        let viagem = entry("Viagem")
        let ideias = entry("Ideias")
        let organization = LibraryOrganization(favorites: [viagem.manifest.id, ideias.manifest.id])
        let sections = SidebarSections(
            entries: [casa, viagem, ideias, entry("Receitas")], openRoutes: [casa.route], query: "", organization: organization
        ).sections
        #expect(sections.map(\.id) == ["open", "favorites", "others"])
        #expect(sections.map(\.title) == ["Murais abertos", "Favoritos", "Outros murais"])
        #expect(names(sections[1]) == ["Viagem", "Ideias"])
        // O favorito sem pasta já está à vista: não se repete na lista geral.
        #expect(names(sections[2]) == ["Receitas"])
    }

    @Test("Pastas vêm na ordem de criação, mesmo vazias, e guardam os murais delas")
    func foldersKeepTheirBoards() {
        let casa = entry("Casa")
        let obra = entry("Obra")
        let viagem = entry("Viagem")
        let trabalho = BoardFolder(name: "Trabalho", color: .blue, boardIDs: [obra.manifest.id, casa.manifest.id])
        let vazia = BoardFolder(name: "Vazia", color: .green)
        let organization = LibraryOrganization(favorites: [casa.manifest.id], folders: [trabalho, vazia])
        let sections = SidebarSections(
            entries: [casa, obra, viagem], openRoutes: [], query: "", organization: organization
        ).sections
        #expect(
            sections.map(\.id) == [
                "favorites", SidebarSections.folderID(trabalho.id), SidebarSections.folderID(vazia.id), "others",
            ])
        #expect(sections.map(\.title) == ["Favoritos", "Trabalho", "Vazia", "Outros murais"])
        // A pasta mostra os murais na ordem dela, inclusive o favorito.
        #expect(names(sections[1]) == ["Obra", "Casa"])
        #expect(sections[2].entries.isEmpty)
        #expect(names(sections[3]) == ["Viagem"])
        #expect(sections[1].kind == .folder(trabalho))
    }

    @Test("Ids de murais que não estão mais na lista são ignorados")
    func missingBoardsAreSkipped() {
        let casa = entry("Casa")
        let folder = BoardFolder(name: "Pasta", color: .blue, boardIDs: [BoardID(), casa.manifest.id])
        let organization = LibraryOrganization(favorites: [BoardID()], folders: [folder])
        let sections = SidebarSections(entries: [casa], openRoutes: [], query: "", organization: organization).sections
        #expect(sections.map(\.id) == [SidebarSections.folderID(folder.id)])
        #expect(names(sections[0]) == ["Casa"])
    }

    @Test("Recentes contam só os murais sem pasta")
    func recentsOnlyCountBoardsWithoutFolder() {
        let entries = (0..<8).map { entry("Mural \($0)", daysAgo: Double($0)) }
        let folder = BoardFolder(name: "Pasta", color: .blue, boardIDs: [entries[0].manifest.id, entries[1].manifest.id])
        let sections = SidebarSections(
            entries: entries, openRoutes: [], query: "", organization: LibraryOrganization(folders: [folder])
        ).sections
        #expect(sections.map(\.id) == [SidebarSections.folderID(folder.id), "recent", "others"])
        #expect(names(sections[1]) == ["Mural 2", "Mural 3", "Mural 4", "Mural 5", "Mural 6"])
        #expect(names(sections[2]) == ["Mural 7"])
    }

    @Test("A busca procura em todos os murais, sem pastas nem favoritos")
    func searchIgnoresOrganization() {
        let casa = entry("Casa da praia")
        let obra = entry("Casa nova")
        let folder = BoardFolder(name: "Pasta", color: .blue, boardIDs: [obra.manifest.id])
        let organization = LibraryOrganization(favorites: [casa.manifest.id], folders: [folder])
        let sections = SidebarSections(
            entries: [casa, obra, entry("Viagem")], openRoutes: [], query: "casa", organization: organization
        ).sections
        #expect(sections.map(\.id) == ["results"])
        #expect(names(sections[0]) == ["Casa da praia", "Casa nova"])
    }

    @Test("Seção recolhida continua na lista, com os murais e a contagem, e só ela fica marcada")
    func collapsedSectionsKeepTheirEntries() {
        let casa = entry("Casa")
        let viagem = entry("Viagem")
        let folder = BoardFolder(name: "Pasta", color: .blue, boardIDs: [viagem.manifest.id])
        let organization = LibraryOrganization(
            favorites: [casa.manifest.id], folders: [folder],
            collapsedSections: ["favorites", SidebarSections.folderID(folder.id)])
        let sections = SidebarSections(
            entries: [casa, viagem, entry("Ideias")], openRoutes: [], query: "", organization: organization
        ).sections
        #expect(sections.map(\.id) == ["favorites", SidebarSections.folderID(folder.id), "others"])
        #expect(sections.map(\.isCollapsed) == [true, true, false])
        #expect(names(sections[0]) == ["Casa"])
        #expect(names(sections[1]) == ["Viagem"])
    }

    @Test("A busca não recolhe nada")
    func searchIgnoresCollapsedSections() {
        let organization = LibraryOrganization(collapsedSections: ["others", "results"])
        let sections = SidebarSections(entries: [entry("Casa")], openRoutes: [], query: "casa", organization: organization).sections
        #expect(sections.map(\.id) == ["results"])
        #expect(sections[0].isCollapsed == false)
    }

    @Test("Sem murais, nada")
    func empty() {
        #expect(SidebarSections(entries: [], openRoutes: [], query: "").sections.isEmpty)
    }
}
