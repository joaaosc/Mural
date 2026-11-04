import MuralKit
import Observation
import SwiftUI

/// Favoritos e pastas de murais para as telas. Envolve o `LibraryOrganizationStore` (arquivo na raiz da biblioteca) e
/// avisa a interface quando algo muda. Cada operação aplica a mutação pura na memória na hora, para a tela reagir sem
/// esperar o disco, e só então grava; falha de gravação não é propagada (no pior caso vale o último arquivo gravado).
@MainActor
@Observable
final class LibraryOrganizationModel {
    /// O valor atual. Fora da leitura do disco, parte de `.empty`.
    private(set) var organization = LibraryOrganization.empty
    /// Sobe a cada mudança: serve de gatilho para quem precisa reagir sem comparar o valor inteiro.
    private(set) var revision = 0
    /// O arquivo é de uma versão futura do app: o índice fica só na memória e nada é gravado.
    private(set) var isReadOnly = false
    private(set) var isLoaded = false

    @ObservationIgnored private let store: LibraryOrganizationStore
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(directory: URL) {
        store = LibraryOrganizationStore(rootDirectory: directory)
        loadTask = Task { [weak self] in await self?.performLoad() }
    }

    /// Espera a leitura inicial (única, mesmo com várias chamadas).
    func load() async {
        await loadTask?.value
    }

    private func performLoad() async {
        let loaded = await store.load()
        isReadOnly = await store.isReadOnly
        // Uma mudança feita antes da leitura terminar não pode ser perdida: as operações esperam `load()`, então aqui
        // a memória ainda é a inicial.
        organization = loaded
        isLoaded = true
        revision &+= 1
    }

    // MARK: Consulta

    func isFavorite(_ board: BoardID) -> Bool {
        _ = revision
        return organization.isFavorite(board)
    }

    /// A pasta do mural; `nil` se está sem pasta.
    func folder(of board: BoardID) -> BoardFolder? {
        _ = revision
        guard let id = organization.folderID(of: board) else { return nil }
        return organization.folder(withID: id)
    }

    /// A cor de uma pasta nova: a primeira da paleta, em sequência (começando pelo azul), que nenhuma pasta usa, para pastas
    /// vizinhas não ficarem iguais nem depois de apagar uma do meio. O vermelho fica por último porque é a cor do coração dos
    /// favoritos. Com todas em uso, recomeça a sequência.
    static func nextFolderColor(after folders: [BoardFolder]) -> TagColor {
        let order: [TagColor] = [.blue, .green, .orange, .purple, .yellow, .gray, .red]
        let used = Set(folders.map(\.color))
        return order.first { !used.contains($0) } ?? order[folders.count % order.count]
    }

    // MARK: Operações

    func setFavorite(_ board: BoardID, _ isFavorite: Bool) async {
        await apply { $0.settingFavorite(board, isFavorite) }
    }

    func toggleFavorite(_ board: BoardID) async {
        await apply { $0.settingFavorite(board, !$0.isFavorite(board)) }
    }

    /// Cria a pasta e devolve a pasta criada.
    @discardableResult
    func createFolder(named name: String, color: TagColor) async -> BoardFolder {
        await load()
        let (updated, folder) = organization.addingFolder(named: name, color: color)
        await commit(updated)
        return folder
    }

    func renameFolder(_ id: UUID, to name: String) async {
        await apply { $0.renamingFolder(id, to: name) }
    }

    func recolorFolder(_ id: UUID, to color: TagColor) async {
        await apply { $0.recoloringFolder(id, to: color) }
    }

    func deleteFolder(_ id: UUID) async {
        await apply { $0.deletingFolder(id) }
    }

    /// Move o mural para a pasta; `nil` o deixa sem pasta.
    func move(board: BoardID, to folderID: UUID?) async {
        await apply { $0.moving(board, to: folderID) }
    }

    /// Dá a cor à etiqueta com nome em todos os murais deste Mac; `nil` tira a cor.
    func setTagColor(_ color: TagColor?, for name: String) async {
        await apply { $0.settingTagColor(color, for: name) }
    }

    func setSection(_ section: String, collapsed: Bool) async {
        await apply { $0.settingSection(section, collapsed: collapsed) }
    }

    /// Tira do índice os murais que não existem mais.
    func prune(keeping alive: Set<BoardID>) async {
        await apply { $0.pruned(keeping: alive) }
    }

    /// O mural foi apagado: some dos favoritos e das pastas.
    func forget(_ board: BoardID) async {
        await apply { $0.settingFavorite(board, false).moving(board, to: nil) }
    }

    // MARK: Interno

    private func apply(_ change: (LibraryOrganization) -> LibraryOrganization) async {
        await load()
        await commit(change(organization))
    }

    /// Atualiza a memória na hora e grava só se algo mudou.
    private func commit(_ updated: LibraryOrganization) async {
        guard updated != organization else { return }
        organization = updated
        revision &+= 1
        try? await store.save(updated)
    }
}
