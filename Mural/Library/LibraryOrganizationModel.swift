import MuralKit
import Observation
import SwiftUI

/// Favoritos e pastas de murais para as telas. Envolve o `LibraryOrganizationStore` (arquivo na raiz da biblioteca) e
/// avisa a interface quando algo muda. Cada operação aplica a mutação pura na memória na hora, para a tela reagir sem
/// esperar o disco, e só então grava; falha de gravação não é propagada, mas acende `saveFailed` (a lista avisa; no pior caso vale
/// o último arquivo gravado).
@MainActor
@Observable
final class LibraryOrganizationModel {
    /// O valor atual. Fora da leitura do disco, parte de `.empty`.
    private(set) var organization = LibraryOrganization.empty
    /// Sobe a cada mudança: serve de gatilho para quem precisa reagir sem comparar o valor inteiro.
    private(set) var revision = 0
    /// O arquivo é de uma versão futura do app ou existe mas não abriu: o índice fica só na memória e nada é gravado.
    private(set) var isReadOnly = false
    private(set) var isLoaded = false
    // Os testes trocam para contar as falas.
    @ObservationIgnored var announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    /// "Recomeçar…" não conseguiu guardar o arquivo antigo ao lado: nada foi mexido e o índice segue somente leitura.
    private(set) var startOverFailed = false
    /// A última gravação falhou (disco cheio, pasta sem permissão): a memória está certa, o arquivo não. A próxima mudança tenta
    /// de novo, e o aviso some quando uma gravação passa.
    private(set) var saveFailed = false
    /// O texto do aviso da lista e da fala: mora aqui porque é o modelo que anuncia, uma vez, quando a falha começa.
    static var saveFailedMessage: String {
        String(
            localized:
                "Favoritos e pastas não foram gravados e podem se perder ao fechar o app. Confira o espaço em disco; a próxima mudança tenta de novo.",
            comment: "Aviso na barra lateral e fala de acessibilidade quando favoritos e pastas não puderam ser gravados no disco")
    }

    /// A lista de murais avisa que favoritos e pastas não puderam ser lidos ou gravados. Só depois da leitura inicial: antes dela
    /// o valor ainda é o de partida, e o aviso piscaria a cada abertura.
    // shortcut: o nome diz só leitura mas cobre a falha de gravação; renomear junto com a MuralsSidebar.
    var showsReadOnlyNotice: Bool { isLoaded && (isReadOnly || saveFailed) }

    @ObservationIgnored private let store: LibraryOrganizationStore
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var activationObserver: Task<Void, Never>?
    @ObservationIgnored private var isReloading = false

    init(directory: URL) {
        store = LibraryOrganizationStore(rootDirectory: directory)
        loadTask = Task { [weak self] in await self?.performLoad() }
        // "Não consegui ler" pode ser passageiro (disco, arquivo ainda só na nuvem): a volta ao app é a hora de tentar de novo.
        activationObserver = Task { @MainActor [weak self] in
            let activations = NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification)
            for await _ in activations {
                guard let self else { return }
                await self.reloadIfReadOnly()
            }
        }
    }

    isolated deinit {
        activationObserver?.cancel()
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

    /// Relê o arquivo se ele estava somente leitura e, se agora abre, troca a memória pelo que está no disco. O que mudou na
    /// memória durante o somente leitura (montado sobre o índice vazio, nunca gravado) dá lugar ao arquivo, que é o completo.
    /// Uma releitura por vez; enquanto ela não troca a memória, nada é gravado (`commit`), para o índice vazio não ir por cima.
    func reloadIfReadOnly() async {
        await load()
        guard isReadOnly, !isReloading else { return }
        isReloading = true
        defer { isReloading = false }
        let loaded = await store.load()
        // "Recomeçar…" pode ter liberado o store durante a releitura: a memória dele já vale e não volta ao que o disco tinha.
        guard isReadOnly, !(await store.isReadOnly) else { return }
        organization = loaded
        isReadOnly = false
        revision &+= 1
    }

    /// Saída do somente leitura (botão "Recomeçar…" do aviso): o arquivo atual é guardado ao lado, sem apagar nada, e a lista
    /// começa vazia e gravável. Se o arquivo não pôde ser guardado, nada muda e `startOverFailed` acende o aviso.
    func startOver() async {
        await load()
        guard isReadOnly, !isReloading else { return }
        do {
            try await store.startOver()
        } catch {
            startOverFailed = true
            return
        }
        startOverFailed = false
        organization = .empty
        isReadOnly = false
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

    // MARK: Operações

    func setFavorite(_ board: BoardID, _ isFavorite: Bool) async {
        await apply { $0.settingFavorite(board, isFavorite) }
    }

    func toggleFavorite(_ board: BoardID) async {
        await apply { $0.settingFavorite(board, !$0.isFavorite(board)) }
    }

    /// Cria a pasta e devolve a pasta criada.
    @discardableResult
    func createFolder(named name: String, color: TagColor? = nil, icon: BoardFolderIcon? = nil) async -> BoardFolder {
        await load()
        let (updated, folder) = organization.addingFolder(named: name, color: color, icon: icon)
        await commit(updated)
        return folder
    }

    func renameFolder(_ id: UUID, to name: String) async {
        await apply { $0.renamingFolder(id, to: name) }
    }

    /// `nil` volta a pasta para "Automática" (cor de destaque do sistema).
    func recolorFolder(_ id: UUID, to color: TagColor?) async {
        await apply { $0.recoloringFolder(id, to: color) }
    }

    /// Nome, cor e ícone numa gravação só (a folha de edição).
    func editFolder(_ id: UUID, name: String, color: TagColor?, icon: BoardFolderIcon?) async {
        await apply { $0.editingFolder(id, name: name, color: color, icon: icon) }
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

    /// Atualiza a memória na hora e grava só se algo mudou e o índice não é somente leitura.
    private func commit(_ updated: LibraryOrganization) async {
        guard updated != organization else { return }
        organization = updated
        revision &+= 1
        // O arquivo pode já ter voltado a abrir numa releitura em curso: só ela libera a gravação, junto com a troca da memória.
        guard !isReadOnly else { return }
        // Fila estrita de gravação: mudanças concorrentes nunca sobrescrevem o disco fora de ordem, e gravações intermediárias
        // já superadas por uma revisão mais nova são puladas.
        let mine = revision
        let previous = saveTask
        let current = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, self.revision == mine, !self.isReadOnly else { return }
            do {
                try await self.store.save(updated)
                guard self.revision == mine else { return }
                self.saveFailed = false
            } catch {
                guard self.revision == mine else { return }
                // Só na passagem para "falhou": a lista reconstrói o aviso ao rolar, buscar ou mudar de janela, e cada gravação
                // seguinte que falha repetiria a fala sem a pessoa ter feito nada novo.
                if !self.saveFailed { self.announce(Self.saveFailedMessage) }
                self.saveFailed = true
            }
        }
        saveTask = current
        await current.value
    }
}
