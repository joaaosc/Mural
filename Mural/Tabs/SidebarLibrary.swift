import Foundation
import MuralKit
import Observation

/// A lista de murais da barra lateral, guardada fora da view. A barra é destruída ao ser escondida (o `if showsSidebar` da
/// janela) e recriada ao voltar; se a lista morresse com ela, cada volta releria a biblioteca e pediria de novo as capas de todos
/// os murais, na hora da animação. Aqui a lista sobrevive, e a barra só relê quando a biblioteca mudou (`MuralTabs.libraryRevision`),
/// quando o app volta a ficar ativo ou quando a pessoa pede.
@MainActor
@Observable
final class SidebarLibrary {
    private(set) var entries: [BoardLibraryEntry] = []
    /// Pacotes que não puderam ser lidos; os outros murais continuam na lista.
    private(set) var unreadable: [BoardLibraryIssue] = []
    private(set) var error: String?
    /// A primeira leitura terminou: antes dela a lista vazia não quer dizer "nenhum mural salvo".
    private(set) var isLoaded = false
    /// A `libraryRevision` com que a última leitura bem-sucedida começou; `nil` antes dela e depois de uma falha, para a próxima
    /// vez que a barra aparecer tentar de novo.
    @ObservationIgnored private(set) var readRevision: Int?

    /// As linhas da barra com a célula na tela. Fora da observação: ver `GalleryVisibleCells`. Mora aqui, e não na view, porque a
    /// barra é destruída ao ser escondida.
    @ObservationIgnored let cells = GalleryVisibleCells()

    /// Pede ao serviço as capas das linhas visíveis (ou de todas, se a biblioteca é pequena).
    func requestCovers(tabs: MuralTabs) {
        tabs.covers?.request(CoverRequestPlan.entries(shown: entries, visible: cells.visible), from: .sidebar)
    }

    /// Relê só se a biblioteca mudou desde a última leitura. Devolve se leu.
    @discardableResult
    func refreshIfNeeded(revision: Int, tabs: MuralTabs) async -> Bool {
        guard readRevision != revision else { return false }
        await refresh(revision: revision, tabs: tabs)
        return true
    }

    /// Relê a biblioteca, pede as capas na ordem da lista e poda os favoritos e as pastas de murais que não existem mais.
    /// `revision` é a da biblioteca quando a leitura começou: uma mudança no meio dela deixa a lista pedindo nova leitura.
    func refresh(revision: Int, tabs: MuralTabs) async {
        do {
            let report = try await tabs.registry.library.listReport()
            entries = report.entries
            unreadable = report.unreadable
            error = nil
            isLoaded = true
            readRevision = revision
            // As capas em miniatura, na ordem da lista: só as das linhas na tela quando são muitas.
            requestCovers(tabs: tabs)
            // Só poda com a listagem completa: um pacote ilegível some da lista sem ter sido apagado, e seus favoritos
            // e pasta têm de sobreviver até ele voltar a abrir.
            if report.unreadable.isEmpty {
                let alive = Set(
                    report.entries.compactMap { entry -> BoardID? in
                        switch entry.route {
                        case .saved(let id), .welcomeDraft(let id): id
                        case .library: nil
                        }
                    })
                await tabs.organization?.prune(keeping: alive)
            }
        } catch let loadError {
            error = ErrorMessage.message(for: loadError)
            isLoaded = true
            readRevision = nil
        }
        await tabs.refreshDraftAvailability()
    }
}

/// O texto do aviso de ilegíveis, o mesmo na barra lateral e na galeria. O arquivo de estado da biblioteca vem na mesma
/// lista que os murais (`BoardLibrary.listReport`), mas não é um mural: contado como um, o aviso dizia "1 mural".
enum UnreadableNotice {
    /// O nome que `BoardLibrary` dá ao arquivo de estado ilegível (`libraryStateURL.lastPathComponent`).
    static let libraryStateName = "LibraryState.json"

    static func title(for issues: [BoardLibraryIssue]) -> String {
        let boards = issues.filter { $0.packageName != libraryStateName }.count
        let hasState = boards < issues.count
        guard boards > 0 else {
            return String(localized: "Os dados da biblioteca não puderam ser lidos", comment: "Alerta de biblioteca ilegível")
        }
        if hasState {
            return String(
                localized: "\(boards) murais e os dados da biblioteca não puderam ser lidos",
                comment: "Alerta de murais ilegíveis e dos dados da biblioteca; boards é a quantidade")
        }
        return String(
            localized: "\(boards) murais não puderam ser lidos",
            comment: "Alerta de murais ilegíveis; boards é a quantidade")
    }
}
