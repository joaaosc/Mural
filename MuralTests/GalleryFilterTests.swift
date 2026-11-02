import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Filtro e ordem da galeria de murais")
@MainActor
struct GalleryFilterTests {
    private let now = Date(timeIntervalSinceReferenceDate: 1_000_000)

    private func entry(_ name: String, hoursAgo: Double = 0) -> BoardLibraryEntry {
        let id = BoardID()
        return BoardLibraryEntry(
            manifest: BoardManifest(id: id, name: name, updatedAt: now.addingTimeInterval(-hoursAgo * 3_600)),
            route: .saved(id))
    }

    private func names(_ entries: [BoardLibraryEntry]) -> [String] { entries.map(\.manifest.name) }

    @Test("Todos: do atualizado há menos tempo ao mais antigo, empate pelo nome")
    func allSortsByUpdateThenName() {
        let entries = [entry("Casa", hoursAgo: 5), entry("Viagem", hoursAgo: 1), entry("Beta", hoursAgo: 3), entry("Alfa", hoursAgo: 3)]
        let shown = GalleryFilter.all.entries(from: entries, openRoutes: [], query: "", organization: .empty)
        #expect(names(shown) == ["Viagem", "Alfa", "Beta", "Casa"])
    }

    @Test("Favoritos, abertos e pasta mostram só os seus murais")
    func filtersPickTheirBoards() {
        let casa = entry("Casa", hoursAgo: 1)
        let viagem = entry("Viagem", hoursAgo: 2)
        let ideias = entry("Ideias", hoursAgo: 3)
        let folder = BoardFolder(name: "Trabalho", color: .blue, boardIDs: [ideias.manifest.id, casa.manifest.id])
        let organization = LibraryOrganization(favorites: [viagem.manifest.id], folders: [folder])
        let entries = [casa, viagem, ideias]
        #expect(
            names(GalleryFilter.favorites.entries(from: entries, openRoutes: [], query: "", organization: organization))
                == ["Viagem"])
        #expect(
            names(GalleryFilter.open.entries(from: entries, openRoutes: [ideias.route], query: "", organization: organization))
                == ["Ideias"])
        #expect(
            names(GalleryFilter.folder(folder.id).entries(from: entries, openRoutes: [], query: "", organization: organization))
                == ["Casa", "Ideias"])
    }

    @Test("A busca filtra dentro do filtro, sem diferenciar acentos")
    func queryNarrowsTheFilter() {
        let entries = [entry("Férias 2026"), entry("Casa"), entry("ferias antigas", hoursAgo: 2)]
        let organization = LibraryOrganization(favorites: entries.map(\.manifest.id))
        let shown = GalleryFilter.favorites.entries(from: entries, openRoutes: [], query: " ferias ", organization: organization)
        #expect(names(shown) == ["Férias 2026", "ferias antigas"])
    }

    @Test("Pasta apagada enquanto filtrava vale como todos os murais")
    func missingFolderFallsBackToAll() {
        let entries = [entry("Casa"), entry("Viagem", hoursAgo: 1)]
        let filter = GalleryFilter.folder(UUID())
        #expect(filter.entries(from: entries, openRoutes: [], query: "", organization: .empty).count == 2)
        #expect(filter.title(in: .empty) == "Todos os murais")
    }

    @Test("Títulos do cabeçalho da galeria")
    func titles() {
        let folder = BoardFolder(name: "Trabalho", color: .blue)
        let organization = LibraryOrganization(folders: [folder])
        #expect(GalleryFilter.all.title(in: organization) == "Todos os murais")
        #expect(GalleryFilter.favorites.title(in: organization) == "Favoritos")
        #expect(GalleryFilter.open.title(in: organization) == "Murais abertos")
        #expect(GalleryFilter.folder(folder.id).title(in: organization) == "Trabalho")
    }

    @Test("Só abertos, favoritos e pastas filtram; as outras seções não")
    func sectionsThatFilter() {
        let folder = BoardFolder(name: "Trabalho", color: .blue)
        #expect(GalleryFilter(section: .open) == .open)
        #expect(GalleryFilter(section: .favorites) == .favorites)
        #expect(GalleryFilter(section: .folder(folder)) == .folder(folder.id))
        #expect(GalleryFilter(section: .recent) == nil)
        #expect(GalleryFilter(section: .others) == nil)
        #expect(GalleryFilter(section: .results) == nil)
    }

    @Test("As setas andam um por vez na horizontal e uma linha na vertical, sem passar das bordas")
    func arrowNavigation() {
        #expect(GalleryFilter.index(after: nil, moving: .down, count: 7, columns: 3) == 0)
        #expect(GalleryFilter.index(after: 0, moving: .right, count: 7, columns: 3) == 1)
        #expect(GalleryFilter.index(after: 1, moving: .down, count: 7, columns: 3) == 4)
        #expect(GalleryFilter.index(after: 4, moving: .down, count: 7, columns: 3) == 4)
        #expect(GalleryFilter.index(after: 4, moving: .up, count: 7, columns: 3) == 1)
        #expect(GalleryFilter.index(after: 0, moving: .left, count: 7, columns: 3) == 0)
        #expect(GalleryFilter.index(after: 6, moving: .right, count: 7, columns: 3) == 6)
        #expect(GalleryFilter.index(after: nil, moving: .left, count: 0, columns: 3) == nil)
    }

    @Test("Colunas da grade adaptável")
    func columns() {
        #expect(GalleryFilter.columns(width: 0, minimum: 220, spacing: 16) == 1)
        #expect(GalleryFilter.columns(width: 219, minimum: 220, spacing: 16) == 1)
        #expect(GalleryFilter.columns(width: 456, minimum: 220, spacing: 16) == 2)
        #expect(GalleryFilter.columns(width: 940, minimum: 220, spacing: 16) == 4)
    }
}
