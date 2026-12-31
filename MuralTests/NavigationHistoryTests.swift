import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Histórico de navegação estilo navegador e seletor de murais")
@MainActor
struct NavigationHistoryTests {
    @Test("Voltar e Avançar percorrem galeria, abas e pastas internas sem confundir com desfazer")
    func backAndForwardAcrossGalleryTabsAndFolders() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralNavHistory-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let library = BoardLibrary(rootDirectory: directory)
        let routeA = try await library.createNamedBoard("Alpha")
        let routeB = try await library.createNamedBoard("Beta")
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))

        #expect(!tabs.canGoBack)
        #expect(!tabs.canGoForward)

        // Galeria -> Alpha
        let tabA = try #require(tabs.open(routeA, title: "Alpha"))
        await tabA.session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        for _ in 0..<3 where tabA.session.restorationPhase != .ready {
            tabA.session.restoreCanvas(boardID: tabA.session.boardID, generation: tabA.session.presentationGeneration, metrics: metrics)
        }
        #expect(tabs.canGoBack)
        #expect(!tabs.canGoForward)

        // Criar pasta em Alpha não entra nela automaticamente
        let folderID = try #require(tabA.session.createFolder(named: "Pasta"))
        #expect(tabA.session.path.isEmpty)

        // Entrar na pasta e depois abrir Beta
        tabA.session.setNavigation(path: [.collection(folderID)], filter: nil)
        let tabB = try #require(tabs.open(routeB, title: "Beta"))
        #expect(tabs.selected?.id == tabB.id)

        // Voltar: Beta -> Alpha (dentro da pasta) -> Alpha (raiz) -> Galeria
        tabs.goBack()
        #expect(tabs.selected?.id == tabA.id)
        #expect(tabA.session.path == [.collection(folderID)])
        #expect(tabs.canGoForward)

        tabs.goBack()
        #expect(tabs.selected?.id == tabA.id)
        #expect(tabA.session.path.isEmpty)

        tabs.goBack()
        #expect(tabs.showsGallery)
        #expect(!tabs.canGoBack)

        // Avançar: Galeria -> Alpha (raiz) -> Alpha (pasta) -> Beta
        tabs.goForward()
        #expect(!tabs.showsGallery && tabs.selected?.id == tabA.id && tabA.session.path.isEmpty)
        tabs.goForward()
        #expect(tabs.selected?.id == tabA.id && tabA.session.path == [.collection(folderID)])
        tabs.goForward()
        #expect(tabs.selected?.id == tabB.id)
        #expect(!tabs.canGoForward)

        await tabs.closeAll()
    }

    @Test("Nova visita limpa a pilha de Avançar e apagar um mural remove as paradas dele")
    func forwardClearedAndDeletedBoardPruned() {
        let history = NavigationHistory()
        let idA = BoardID()
        let idB = BoardID()
        let idC = BoardID()
        history.syncCurrent(.gallery(.all))
        history.visit(.board(route: .saved(idA), path: []))
        history.visit(.board(route: .saved(idB), path: []))

        #expect(history.stepBack() == .board(route: .saved(idA), path: []))
        #expect(history.canGoForward)

        // Visitar C limpa B do Avançar
        history.visit(.board(route: .saved(idC), path: []))
        #expect(!history.canGoForward)

        // Remover A limpa a parada dele do Voltar sem deixar duplicados
        history.removeBoard(idA)
        #expect(history.stepBack() == .gallery(.all))
        #expect(!history.canGoBack)
    }

    @Test("BoardPickerFilter filtra por escopo, pasta e busca por nome do mural ou da pasta")
    func boardPickerFiltering() {
        let now = Date()
        let alphaID = BoardID()
        let betaID = BoardID()
        let gammaID = BoardID()
        let alpha = BoardLibraryEntry(
            manifest: BoardManifest(id: alphaID, name: "Planejamento", updatedAt: now),
            route: .saved(alphaID))
        let beta = BoardLibraryEntry(
            manifest: BoardManifest(id: betaID, name: "Receitas", updatedAt: now.addingTimeInterval(-60)),
            route: .saved(betaID))
        let gamma = BoardLibraryEntry(
            manifest: BoardManifest(id: gammaID, name: "Estudo", updatedAt: now.addingTimeInterval(-120)),
            route: .saved(gammaID))

        let folder = BoardFolder(name: "Cozinha", color: .orange, boardIDs: [beta.manifest.id])
        let org = LibraryOrganization(favorites: [gamma.manifest.id], folders: [folder])
        let entries = [gamma, beta, alpha]

        #expect(
            BoardPickerFilter.entries(from: entries, openRoutes: [alpha.route], organization: org, scope: .open, query: "")
                .map(\.manifest.id) == [alpha.manifest.id])
        #expect(
            BoardPickerFilter.entries(from: entries, openRoutes: [], organization: org, scope: .favorites, query: "")
                .map(\.manifest.id) == [gamma.manifest.id])
        #expect(
            BoardPickerFilter.entries(from: entries, openRoutes: [], organization: org, scope: .folder(folder.id), query: "")
                .map(\.manifest.id) == [beta.manifest.id])
        // Busca pelo nome da pasta encontra o mural dentro dela
        #expect(
            BoardPickerFilter.entries(from: entries, openRoutes: [], organization: org, scope: .all, query: "cozinha")
                .map(\.manifest.id) == [beta.manifest.id])
    }
}
